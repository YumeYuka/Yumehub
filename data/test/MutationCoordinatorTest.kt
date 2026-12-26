package moe.yumeyuka.yumehub.data.cache

import java.io.IOException
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ConcurrentLinkedQueue
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.Json
import moe.yumeyuka.yumehub.data.network.GithubNotSent
import moe.yumeyuka.yumehub.data.network.githubPreflight
import moe.yumeyuka.yumehub.data.storage.mmkv.MMKVProvider
import moe.yumeyuka.yumehub.data.storage.mmkv.MarkerPhase
import moe.yumeyuka.yumehub.data.storage.mmkv.MemoryStorage
import moe.yumeyuka.yumehub.data.storage.mmkv.MutationMarker
import moe.yumeyuka.yumehub.data.storage.mmkv.PagingSnapshotStore
import moe.yumeyuka.yumehub.data.storage.mmkv.PendingMutationStore
import moe.yumeyuka.yumehub.data.storage.mmkv.SnapshotStore
import moe.yumeyuka.yumehub.data.storage.mmkv.TokenStore
import moe.yumeyuka.yumehub.data.storage.mmkv.testSnapshots
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import retrofit2.HttpException
import retrofit2.Response

class MutationCoordinatorTest {
    @get:Rule val temporary = TemporaryFolder()

    @Test
    fun readStampFromAnIdenticalTargetInAnotherCoordinatorIsRejected() = scenario {
        open { cache, coordinator ->
            val other =
                MutationCoordinator(
                    Account,
                    cache.sessionGeneration(),
                    cache,
                    cache.pendingMutations,
                    Json,
                    CoroutineScope(currentCoroutineContext()),
                )
            other.ready.first { it }
            val current = coordinator.beginRead(StateKey)
            val foreign = other.beginRead(StateKey)
            assertEquals(current.epoch, foreign.epoch)
            assertEquals(current.sequence, foreign.sequence)
            assertFalse(coordinator.publishConfirmed(StateKey, foreign, 99))
            assertTrue(coordinator.publishConfirmed(StateKey, current, 1))
            assertEquals(1, coordinator.current(StateKey).confirmed)
        }
    }

    @Test
    fun recoveryBarrierFailureKeepsTheJournalVisibleAndBlocksNewSends() = scenario {
        val unresolved = marker(StateKey, 1, MarkerPhase.MAY_HAVE_SENT)
        seed(listOf(unresolved))
        failNextInvalidationSync = true

        open { _, coordinator ->
            assertTrue(coordinator.recoveryFailed.value)
            assertEquals(unresolved.operationId, coordinator.pending.value.single().operationId)
            assertEquals(WritePhase.UNCERTAIN, coordinator.current(StateKey).phase)
            val freshKey = StateKey.copy(target = "new-state")
            assertEquals(
                WriteOutcome.Rejected(MutationCoordinator.MutationRecoveryFailed),
                coordinator.write(1, key = freshKey, send = { error("失效屏障未完成") }).await(),
            )
            assertEquals(listOf(unresolved), durableMarkers())
        }

        open { _, coordinator ->
            assertFalse(coordinator.recoveryFailed.value)
            assertEquals(unresolved.operationId, coordinator.pending.value.single().operationId)
            assertEquals(listOf(unresolved), durableMarkers())
        }
    }

    @Test
    fun returningToInFlightValueReplacesQueuedIntentWithoutResending() = scenario {
        open { _, coordinator ->
            val entered = CompletableDeferred<Unit>()
            val release = CompletableDeferred<Unit>()
            val sent = ConcurrentLinkedQueue<Int>()
            val first =
                coordinator.write(
                    1,
                    send = {
                        dispatch()
                        sent.add(it)
                        entered.complete(Unit)
                        release.await()
                        it
                    },
                )
            entered.await()
            val replaced =
                coordinator.write(
                    2,
                    send = {
                        sent.add(it)
                        it
                    },
                )
            assertEquals(2, coordinator.current(StateKey).visible)
            val latest =
                coordinator.write(
                    1,
                    send = {
                        sent.add(it)
                        it
                    },
                )
            assertEquals(WriteOutcome.NotSent, replaced.await())
            assertEquals(1, coordinator.current(StateKey).visible)
            release.complete(Unit)
            assertEquals(WriteOutcome.Confirmed, first.await())
            assertEquals(WriteOutcome.Confirmed, latest.await())
            assertEquals(listOf(1), sent.toList())
            assertEquals(WriteState(confirmed = 1), coordinator.current(StateKey))
            assertTrue(durableMarkers().isEmpty())
        }
    }

    @Test
    fun differentQueuedValueWaitsForTheFirstMarkerToBeCleared() = scenario {
        open { cache, coordinator ->
            val firstMarker = CompletableDeferred<MutationMarker>()
            val secondMarker = CompletableDeferred<MutationMarker>()
            val release = CompletableDeferred<Unit>()
            val first =
                coordinator.write(
                    1,
                    send = {
                        dispatch()
                        firstMarker.complete(durableMarkers().single())
                        release.await()
                        it
                    },
                )
            val marker = firstMarker.await()
            assertEquals(MarkerPhase.MAY_HAVE_SENT, marker.phase)
            assertTrue(cache.invalidationStore.revision(Account, listOf(Tag.diskValue())) > 0)
            assertTrue(invalidationSyncs.get() > 0)
            val second =
                coordinator.write(
                    2,
                    send = {
                        dispatch()
                        secondMarker.complete(durableMarkers().single())
                        it
                    },
                )
            assertEquals(listOf(marker), durableMarkers())
            assertFalse(secondMarker.isCompleted)
            release.complete(Unit)
            assertEquals(WriteOutcome.Confirmed, first.await())
            assertEquals(WriteOutcome.Confirmed, second.await())
            assertNotEquals(marker.operationId, secondMarker.await().operationId)
            assertEquals(MarkerPhase.MAY_HAVE_SENT, secondMarker.await().phase)
            assertEquals(WriteState(confirmed = 2), coordinator.current(StateKey))
            assertTrue(durableMarkers().isEmpty())
        }
    }

    @Test
    fun slowBaselineDiscardsSupersededIntentAndSkipsAnAlreadyConfirmedValue() = scenario {
        open { _, coordinator ->
            val entered = CompletableDeferred<Unit>()
            val release = CompletableDeferred<Unit>()
            val sent = AtomicInteger()
            val first =
                coordinator.write(
                    1,
                    confirmed = null,
                    send = {
                        sent.incrementAndGet()
                        it
                    },
                    readBack = {
                        entered.complete(Unit)
                        release.await()
                        0
                    },
                )
            entered.await()
            assertTrue(durableMarkers().isEmpty())
            val latest =
                coordinator.write(
                    0,
                    confirmed = null,
                    send = {
                        sent.incrementAndGet()
                        it
                    },
                    readBack = { 0 },
                )
            release.complete(Unit)
            assertEquals(WriteOutcome.NotSent, first.await())
            assertEquals(WriteOutcome.Confirmed, latest.await())
            assertEquals(0, sent.get())
            assertTrue(durableMarkers().isEmpty())
            assertEquals(WriteState(confirmed = 0), coordinator.current(StateKey))
        }
    }

    @Test
    fun baselineAndPreflightFailuresAreNotSentAndDoNotReadBack() = scenario {
        open { _, coordinator ->
            val baselineReads = AtomicInteger()
            val sent = AtomicInteger()
            val baseline =
                coordinator.write(
                    1,
                    confirmed = null,
                    send = {
                        sent.incrementAndGet()
                        it
                    },
                    readBack = {
                        baselineReads.incrementAndGet()
                        throw httpFailure(404)
                    },
                )
            assertEquals(WriteOutcome.NotSent, baseline.await())
            coordinator.drainStateReadBack()
            assertEquals(0, sent.get())
            assertEquals(1, baselineReads.get())
            assertEquals(WritePhase.REJECTED, coordinator.current(StateKey).phase)
            assertNull(coordinator.current(StateKey).visible)
            assertTrue(durableMarkers().isEmpty())

            for (fail in
                listOf<suspend () -> Nothing>(
                    { throw GithubNotSent(IOException("admission denied")) },
                    { githubPreflight { throw httpFailure(403) } },
                )) {
                val reads = AtomicInteger()
                val blocked =
                    coordinator.write(
                        1,
                        send = { fail() },
                        readBack = {
                            reads.incrementAndGet()
                            1
                        },
                    )
                assertEquals(WriteOutcome.NotSent, blocked.await())
                coordinator.drainStateReadBack()
                assertEquals(0, reads.get())
                assertEquals(
                    WriteState(
                        0,
                        phase = WritePhase.REJECTED,
                        message = MutationCoordinator.MutationNotSubmitted,
                    ),
                    coordinator.current(StateKey),
                )
                assertTrue(coordinator.pending.value.isEmpty())
                assertTrue(durableMarkers().isEmpty())
            }
        }
    }

    @Test
    fun commandLocalRejectionKeepsItsReceiptAndNeverCommitsDraftCleanup() = scenario {
        open { _, coordinator ->
            val entered = CompletableDeferred<Unit>()
            val release = CompletableDeferred<Unit>()
            val reads = AtomicInteger()
            val cleaned = AtomicInteger()
            val receipt =
                checkNotNull(
                    coordinator.submitCommand(
                        CommandKey,
                        Tags,
                        onConfirmed = { cleaned.incrementAndGet() },
                        send = {
                            entered.complete(Unit)
                            release.await()
                            throw GithubNotSent(IOException("cooldown"))
                        },
                        readBack = {
                            reads.incrementAndGet()
                            "result"
                        },
                    ),
                )
            entered.await()
            val id = coordinator.currentCommand(CommandKey).submissionId
            assertNotNull(id)
            release.complete(Unit)
            assertEquals(
                CommandState<String>(
                    phase = WritePhase.REJECTED,
                    message = MutationCoordinator.MutationNotSubmitted,
                    submissionId = id,
                ),
                receipt.await(),
            )
            coordinator.drainCommandReadBack()
            assertEquals(0, reads.get())
            assertEquals(0, cleaned.get())
            assertTrue(coordinator.pending.value.isEmpty())
            assertTrue(durableMarkers().isEmpty())
        }
    }

    @Test
    fun explicitWriteRejectionPreservesBusinessMessageForBothOperations() = scenario {
        open { _, coordinator ->
            val reads = AtomicInteger()
            val message = "The branch is protected"
            val state =
                coordinator.write(
                    1,
                    send = {
                        dispatch()
                        throw MutationRejectedException(message)
                    },
                    readBack = {
                        reads.incrementAndGet()
                        1
                    },
                )
            assertEquals(WriteOutcome.Rejected(message), state.await())
            assertEquals(
                WriteState(0, phase = WritePhase.REJECTED, message = message),
                coordinator.current(StateKey),
            )
            val command =
                checkNotNull(
                        coordinator.submitCommand(
                            CommandKey,
                            Tags,
                            send = {
                                githubPreflight { throw MutationRejectedException(message) }
                            },
                            readBack = {
                                reads.incrementAndGet()
                                "result"
                            },
                        ),
                    )
                    .await()
            assertEquals(WritePhase.REJECTED, command.phase)
            assertEquals(message, command.message)
            coordinator.drainStateReadBack()
            coordinator.drainCommandReadBack()
            assertEquals(0, reads.get())
            assertTrue(coordinator.pending.value.isEmpty())
            assertTrue(durableMarkers().isEmpty())
        }
    }

    @Test
    fun sentWriteWithReadFailureRetainsItsOwnIntentAndDropsTheQueuedValue() = scenario {
        open { _, coordinator ->
            val dispatched = CompletableDeferred<Unit>()
            val release = CompletableDeferred<Unit>()
            val reading = CompletableDeferred<Unit>()
            val finishRead = CompletableDeferred<Unit>()
            val sent = AtomicInteger()
            val first =
                coordinator.write(
                    1,
                    send = {
                        dispatch()
                        sent.incrementAndGet()
                        dispatched.complete(Unit)
                        release.await()
                        githubPreflight { throw httpFailure(403) }
                    },
                    readBack = {
                        reading.complete(Unit)
                        finishRead.await()
                        throw httpFailure(404)
                    },
                )
            dispatched.await()
            val queued =
                coordinator.write(
                    2,
                    send = {
                        sent.incrementAndGet()
                        it
                    },
                )
            release.complete(Unit)
            assertEquals(WriteOutcome.Uncertain, first.await())
            assertEquals(WriteOutcome.NotSent, queued.await())
            reading.await()
            val duplicateReads = AtomicInteger()
            val reconcile =
                coordinator.reconcile(StateKey) {
                    duplicateReads.incrementAndGet()
                    9
                }
            finishRead.complete(Unit)
            reconcile.join()
            assertEquals(0, duplicateReads.get())
            val state = coordinator.current(StateKey)
            assertEquals(WritePhase.UNCERTAIN, state.phase)
            assertEquals(1, state.desired)
            assertEquals(0, state.visible)
            assertEquals(1, sent.get())
            assertEquals(
                durableMarkers().single().operationId,
                coordinator.pending.value.single().operationId,
            )
            assertEquals(
                WriteOutcome.NotSent,
                coordinator
                    .write(
                        2,
                        send = {
                            sent.incrementAndGet()
                            it
                        },
                    )
                    .await(),
            )
            assertEquals(1, sent.get())
        }
    }

    @Test
    fun checkpointSurvivesASecondStepBlockedBeforeTransport() = scenario {
        open { cache, _ ->
            val detail =
                cache.resource(
                    Account,
                    "detail",
                    Int.serializer(),
                    tags = Tags,
                    retention = CacheRetention.Snapshot,
                )
            assertEquals(0, detail.await { 0 })
            cache.writeQueue.awaitIdle()
        }
        open { cache, coordinator ->
            val detail =
                cache.resource(
                    Account,
                    "detail",
                    Int.serializer(),
                    tags = Tags,
                    retention = CacheRetention.Snapshot,
                )
            assertEquals(0, detail.restore())
            val reconciled = CompletableDeferred<Unit>()
            val cleaned = AtomicInteger()
            val outcome =
                coordinator.write(
                    2,
                    send = {
                        detail.update(1)
                        coordinator.confirmStep(StateKey, 1)
                        checkNotNull(ConfirmedWrites.current.get()).onCommit {
                            cleaned.incrementAndGet()
                        }
                        throw GithubNotSent(IOException("second step blocked"))
                    },
                    readBack = {
                        reconciled.complete(Unit)
                        throw httpFailure(404)
                    },
                )
            assertEquals(WriteOutcome.Uncertain, outcome.await())
            reconciled.await()
            assertEquals(
                WriteState(1, 2, WritePhase.UNCERTAIN, MutationCoordinator.MutationUncertain),
                coordinator.current(StateKey),
            )
            assertEquals(1, detail.cached)
            assertEquals(1L, cache.changes(Account).versions.value[Tag.domain])
            assertEquals(0, cleaned.get())
            assertEquals(MarkerPhase.MAY_HAVE_SENT, durableMarkers().single().phase)
        }
        open { cache, coordinator ->
            assertNull(
                cache
                    .resource(
                        Account,
                        "detail",
                        Int.serializer(),
                        tags = Tags,
                        retention = CacheRetention.Snapshot,
                    )
                    .restore(),
            )
            assertEquals(WritePhase.UNCERTAIN, coordinator.current(StateKey).phase)
            assertEquals(StateKey.target, coordinator.pending.value.single().target)
        }
    }

    @Test
    fun failedMarkerRemovalKeepsStateAndCommandBlockedUntilAcknowledgment() = scenario {
        open { cache, coordinator ->
            val sent = AtomicInteger()
            val entered = CompletableDeferred<Unit>()
            val release = CompletableDeferred<Unit>()
            val state =
                coordinator.write(
                    1,
                    send = {
                        entered.complete(Unit)
                        release.await()
                        throw GithubNotSent(IOException("cooldown"))
                    },
                )
            entered.await()
            val queued =
                coordinator.write(
                    2,
                    send = {
                        sent.incrementAndGet()
                        it
                    },
                )
            markerStorage.rejectWrites = true
            release.complete(Unit)
            assertEquals(WriteOutcome.Uncertain, state.await())
            assertEquals(WriteOutcome.NotSent, queued.await())
            assertEquals(0, sent.get())
            val stateId = coordinator.pending.value.single().operationId
            coordinator.acknowledge(stateId).join()
            assertEquals(WritePhase.UNCERTAIN, coordinator.current(StateKey).phase)
            assertEquals(stateId, durableMarkers().single().operationId)
            markerStorage.rejectWrites = false
            coordinator.acknowledge(stateId).join()
            assertEquals(WritePhase.IDLE, coordinator.current(StateKey).phase)
            assertTrue(durableMarkers().isEmpty())

            val cleaned = AtomicInteger()
            val command =
                checkNotNull(
                        coordinator.submitCommand(
                            CommandKey,
                            Tags,
                            onConfirmed = { cleaned.incrementAndGet() },
                            send = {
                                dispatch()
                                markerStorage.failNextSync = true
                                "created"
                            },
                            readBack = { null },
                        ),
                    )
                    .await()
            assertEquals(WritePhase.UNCERTAIN, command.phase)
            assertEquals(0, cleaned.get())
            assertEquals(command.submissionId, durableMarkers().single().operationId)
            assertEquals(
                command.submissionId,
                cache.pendingMutations.markers(Account).single().operationId,
            )
            assertNull(
                coordinator.submitCommand(
                    CommandKey,
                    Tags,
                    send = { "duplicate" },
                    readBack = { null },
                ),
            )
            val commandId = coordinator.pending.first { it.isNotEmpty() }.single().operationId
            coordinator.acknowledge(commandId).join()
            assertEquals(WritePhase.IDLE, coordinator.currentCommand(CommandKey).phase)
            assertTrue(durableMarkers().isEmpty())
        }
    }

    @Test
    fun failedSendBarriersAreNotSentAndDoNotReadBack() = scenario {
        open { cache, coordinator ->
            val sent = AtomicInteger()
            val reads = AtomicInteger()
            failNextInvalidationSync = true
            val state =
                coordinator.write(
                    desired = 1,
                    send = {
                        sent.incrementAndGet()
                        it
                    },
                    readBack = {
                        reads.incrementAndGet()
                        1
                    },
                )
            assertEquals(WriteOutcome.NotSent, state.await())
            assertEquals(0, coordinator.current(StateKey).visible)
            assertTrue(cache.pendingMutations.markers(Account).isEmpty())

            markerStorage.failNextSync = true
            val command =
                checkNotNull(
                        coordinator.submitCommand(
                            CommandKey,
                            Tags,
                            send = {
                                sent.incrementAndGet()
                                "created"
                            },
                            readBack = {
                                reads.incrementAndGet()
                                null
                            },
                        ),
                    )
                    .await()
            assertEquals(WritePhase.REJECTED, command.phase)
            assertEquals(MutationCoordinator.MutationNotSubmitted, command.message)
            assertNotNull(command.submissionId)
            assertEquals(0, sent.get())
            coordinator.drainStateReadBack()
            coordinator.drainCommandReadBack()
            assertEquals(0, reads.get())
            assertTrue(coordinator.pending.value.isEmpty())
            assertTrue(cache.pendingMutations.markers(Account).isEmpty())
            assertTrue(durableMarkers().isEmpty())
        }
    }

    @Test
    fun confirmedReceiptsStillRequirePersistedInvalidationMarkAndSync() = scenario {
        open { _, coordinator ->
            val reads = AtomicInteger()
            val state =
                coordinator.write(
                    1,
                    send = {
                        dispatch()
                        failNextInvalidationEncode = true
                        it
                    },
                    readBack = {
                        reads.incrementAndGet()
                        1
                    },
                )
            assertEquals(WriteOutcome.Uncertain, state.await())
            assertEquals(1, coordinator.current(StateKey).confirmed)
            assertEquals(
                WriteOutcome.NotSent,
                coordinator.write(2, send = { error("重复发送") }).await(),
            )

            val command =
                checkNotNull(
                        coordinator.submitCommand(
                            CommandKey,
                            Tags,
                            send = {
                                dispatch()
                                failNextInvalidationSync = true
                                "created"
                            },
                            readBack = {
                                reads.incrementAndGet()
                                null
                            },
                        ),
                    )
                    .await()
            assertEquals(WritePhase.UNCERTAIN, command.phase)
            assertEquals("created", command.result)
            assertNull(
                coordinator.submitCommand(
                    CommandKey,
                    Tags,
                    send = { error("重复发送") },
                    readBack = { null },
                ),
            )
            assertEquals(
                setOf(StateKey.target, CommandKey.target),
                durableMarkers().map { it.target }.toSet(),
            )
            coordinator.drainStateReadBack()
            coordinator.drainCommandReadBack()
            assertEquals(0, reads.get())
        }
    }

    @Test
    fun optionalSnapshotFailureDoesNotPreventCommitOrDraftCleanup() = scenario {
        val attempted = CompletableDeferred<Unit>()
        val disk =
            SnapshotStore(temporary.newFolder(), Json) { operation, _ ->
                if (operation == SnapshotStore.Operation.Write) {
                    attempted.complete(Unit)
                    throw IOException("无法写入可重建快照")
                }
            }
        open(PagingSnapshotStore(disk, Json)) { cache, coordinator ->
            val detail =
                cache.resource(
                    Account,
                    "optional-detail",
                    Int.serializer(),
                    retention = CacheRetention.Snapshot,
                )
            val cleaned = AtomicInteger()
            val command =
                checkNotNull(
                        coordinator.submitCommand(
                            CommandKey,
                            Tags,
                            send = {
                                dispatch()
                                checkNotNull(ConfirmedWrites.current.get()).onCommit {
                                    cleaned.incrementAndGet()
                                }
                                detail.await { 7 }.toString()
                            },
                            readBack = { error("不应读回已确认的命令") },
                        ),
                    )
                    .await()
            attempted.await()
            cache.writeQueue.awaitIdle()
            assertEquals(WritePhase.IDLE, command.phase)
            assertEquals("7", command.result)
            assertTrue(durableMarkers().isEmpty())
            assertEquals(1, cleaned.get())
            assertEquals(7, detail.cached)
        }
    }

    @Test
    fun evictionAndTrimKeepHeldFlowsReadStampsAndUnsettledTargets() = scenario {
        open { cache, coordinator ->
            val watchedKey = StateKey.copy(target = "watched-state")
            val watched = coordinator.observe(watchedKey)
            val observedCommandKey = CommandKey.copy(target = "watched-command")
            val observedCommand = coordinator.observeCommand(observedCommandKey)
            val readKey = StateKey.copy(target = "reading-state")
            val previous = coordinator.beginRead(readKey)
            val stamp = coordinator.beginRead(readKey)

            val entered = CompletableDeferred<Unit>()
            val release = CompletableDeferred<Unit>()
            val first =
                coordinator.write(
                    1,
                    send = {
                        dispatch()
                        entered.complete(Unit)
                        release.await()
                        throw IOException("回执丢失")
                    },
                )
            entered.await()
            val queued = coordinator.write(2, send = { error("未知操作阻止排队写") })
            val command =
                checkNotNull(
                        coordinator.submitCommand(
                            CommandKey,
                            Tags,
                            send = {
                                dispatch()
                                throw IOException("回执丢失")
                            },
                            readBack = { null },
                        ),
                    )
                    .await()
            assertEquals(WritePhase.UNCERTAIN, command.phase)

            repeat(1024) { index ->
                coordinator.current(StateKey.copy(target = "idle-state-$index"))
                coordinator.currentCommand(CommandKey.copy(target = "idle-command-$index"))
            }
            assertEquals(64 to 64, coordinator.idleSlotCounts())
            cache.trimMemory()
            assertEquals(0 to 0, coordinator.idleSlotCounts())
            assertSame(watched, coordinator.observe(watchedKey))
            assertSame(observedCommand, coordinator.observeCommand(observedCommandKey))
            assertFalse(coordinator.publishConfirmed(readKey, previous, 9))
            assertTrue(coordinator.publishConfirmed(readKey, stamp, 7))
            assertEquals(7, coordinator.current(readKey).confirmed)
            assertEquals(WritePhase.PENDING, coordinator.current(StateKey).phase)
            assertEquals(2, coordinator.current(StateKey).visible)
            assertEquals(command.submissionId, coordinator.currentCommand(CommandKey).submissionId)
            assertNull(
                coordinator.submitCommand(
                    CommandKey,
                    Tags,
                    send = { error("重复发送") },
                    readBack = { null },
                ),
            )

            release.complete(Unit)
            assertEquals(WriteOutcome.Uncertain, first.await())
            assertEquals(WriteOutcome.NotSent, queued.await())
            cache.trimMemory()
            assertEquals(1, coordinator.current(StateKey).desired)
            assertEquals(
                setOf(StateKey.target, CommandKey.target),
                coordinator.pending.value.map { it.target }.toSet(),
            )
        }
    }

    @Test
    fun successfulCommandsWithEqualResultsAreDistinctAndCleanDraftOnlyAfterCommit() = scenario {
        open { _, coordinator ->
            val sent = AtomicInteger()
            val durableCountsAtCleanup = ConcurrentLinkedQueue<Int>()
            val confirmed =
                (1..2).map {
                    checkNotNull(
                            coordinator.submitCommand(
                                CommandKey,
                                Tags,
                                onConfirmed = {
                                    durableCountsAtCleanup.add(durableMarkers().size)
                                },
                                send = {
                                    dispatch()
                                    sent.incrementAndGet()
                                    "same-result"
                                },
                                readBack = { null },
                            ),
                        )
                        .await()
                }
            assertEquals(listOf(WritePhase.IDLE, WritePhase.IDLE), confirmed.map { it.phase })
            assertEquals(listOf("same-result", "same-result"), confirmed.map { it.result })
            assertNotEquals(confirmed[0].submissionId, confirmed[1].submissionId)
            assertEquals(2, sent.get())
            assertEquals(listOf(0, 0), durableCountsAtCleanup.toList())
        }
    }

    @Test
    fun cancellationAndDisconnectLeaveOnlyReadBackAfterRestart() = scenario {
        val sent = AtomicInteger()
        open { _, coordinator ->
            val request = CompletableDeferred<Job>()
            val state =
                coordinator.write(
                    1,
                    send = {
                        dispatch()
                        sent.incrementAndGet()
                        request.complete(checkNotNull(currentCoroutineContext()[Job]))
                        awaitCancellation()
                    },
                    readBack = { throw IOException("disconnected") },
                )
            request.await().cancel()
            assertEquals(WriteOutcome.Uncertain, state.await())
            val command =
                checkNotNull(
                        coordinator.submitCommand(
                            CommandKey,
                            Tags,
                            send = {
                                dispatch()
                                sent.incrementAndGet()
                                throw IOException("lost response")
                            },
                            readBack = { null },
                        ),
                    )
                    .await()
            assertEquals(WritePhase.UNCERTAIN, command.phase)
            assertEquals(2, durableMarkers().size)
        }
        simulateCrash()
        open { _, coordinator ->
            val recovered = coordinator.pending.first { it.size == 2 }
            assertEquals(
                setOf(StateKey.target, CommandKey.target),
                recovered.map { it.target }.toSet(),
            )
            assertEquals(
                WriteOutcome.NotSent,
                coordinator
                    .write(
                        1,
                        send = {
                            sent.incrementAndGet()
                            it
                        },
                    )
                    .await(),
            )
            assertNull(
                coordinator.submitCommand(
                    CommandKey,
                    Tags,
                    send = {
                        sent.incrementAndGet()
                        "duplicate"
                    },
                    readBack = { null },
                ),
            )
            val reads = AtomicInteger()
            val entered = CompletableDeferred<Unit>()
            val release = CompletableDeferred<Unit>()
            val readBack =
                coordinator.reconcileCommand(CommandKey) {
                    reads.incrementAndGet()
                    entered.complete(Unit)
                    release.await()
                    "found by read-back"
                }
            entered.await()
            assertSame(
                readBack,
                coordinator.reconcileCommand(CommandKey) {
                    reads.incrementAndGet()
                    null
                },
            )
            release.complete(Unit)
            readBack.join()
            coordinator.reconcile(StateKey) { 1 }.join()
            assertEquals(1, reads.get())
            assertEquals(2, sent.get())
            assertEquals(1, coordinator.current(StateKey).visible)
            assertEquals(WritePhase.UNCERTAIN, coordinator.current(StateKey).phase)
            assertEquals("found by read-back", coordinator.currentCommand(CommandKey).result)
            assertEquals(WritePhase.UNCERTAIN, coordinator.currentCommand(CommandKey).phase)
            assertEquals(2, durableMarkers().size)
        }
    }

    @Test
    fun lateReceiptFromAnEarlierLoginCannotConfirmTheRecoveredIntent() = scenario {
        open { cache, original ->
            val operation = CompletableDeferred<Job>()
            val dispatched = CompletableDeferred<Unit>()
            val release = CompletableDeferred<Unit>()
            val cleanup = AtomicInteger()
            original.write(
                desired = 1,
                confirmed = null,
                send = {
                    dispatch()
                    checkNotNull(ConfirmedWrites.current.get()).onCommit {
                        cleanup.incrementAndGet()
                    }
                    withContext(NonCancellable) {
                        dispatched.complete(Unit)
                        release.await()
                        it
                    }
                },
                readBack = {
                    operation.complete(checkNotNull(currentCoroutineContext()[Job]))
                    0
                },
            )
            dispatched.await()
            val id = durableMarkers().single().operationId
            val relogged =
                try {
                    tokens.selectAccount(OtherAccount)
                    val other = cache.mutations(OtherAccount)
                    other.ready.first { it }
                    assertTrue(other.pending.value.isEmpty())
                    assertEquals(WritePhase.IDLE, other.current(StateKey).phase)
                    tokens.selectAccount(Account)
                    cache.mutations(Account).also {
                        assertEquals(
                            id,
                            it.pending
                                .first { pending -> pending.isNotEmpty() }
                                .single()
                                .operationId,
                        )
                    }
                } finally {
                    release.complete(Unit)
                }
            operation.await().join()
            assertEquals(WritePhase.UNCERTAIN, relogged.current(StateKey).phase)
            assertNull(relogged.current(StateKey).confirmed)
            assertEquals(id, durableMarkers().single().operationId)
            assertEquals(0, cleanup.get())
        }
    }

    @Test
    fun untaggedFailuresAndDispatchedProtocolFailuresAreNotRejections() = scenario {
        open { _, coordinator ->
            val failures =
                listOf<suspend () -> Nothing>(
                    { throw IOException("operation has no transport tag") },
                    {
                        dispatch()
                        throw httpFailure(503)
                    },
                    {
                        dispatch()
                        throw IllegalArgumentException("invalid receipt")
                    },
                )
            for ((index, fail) in failures.withIndex()) {
                val key = CommandKey.copy(target = "failure-$index")
                val receipt =
                    checkNotNull(
                            coordinator.submitCommand(
                                key,
                                Tags,
                                send = { fail() },
                                readBack = { null },
                            ),
                        )
                        .await()
                assertEquals(WritePhase.UNCERTAIN, receipt.phase)
                assertNull(receipt.result)
                assertTrue(durableMarkers().any { it.operationId == receipt.submissionId })
            }
        }
    }

    @Test
    fun recoveryClearsPreparedButDoesNotEvictMayHaveSentMarkers() = scenario {
        val prepared = marker(StateKey, 0, MarkerPhase.PREPARED)
        val unknown =
            (1..511).map {
                marker(CommandKey.copy(target = "command-$it"), it, MarkerPhase.MAY_HAVE_SENT)
            }
        seed(listOf(prepared) + unknown)
        open { cache, coordinator ->
            assertFalse(coordinator.recoveryFailed.value)
            assertEquals(
                unknown.map { it.operationId },
                coordinator.pending.first { it.size == unknown.size }.map { it.operationId },
            )
            assertEquals(unknown, durableMarkers())
            assertTrue(cache.invalidationStore.revision(Account, listOf(Tag.diskValue())) > 0)
            val request = CompletableDeferred<Unit>()
            val last =
                coordinator.write(
                    1,
                    send = {
                        dispatch()
                        request.complete(Unit)
                        throw IOException("missing receipt")
                    },
                )
            request.await()
            assertEquals(WriteOutcome.Uncertain, last.await())
            val all = durableMarkers()
            assertEquals(512, all.size)
            val sent = AtomicInteger()
            val refused =
                coordinator.write(
                    1,
                    key = StateKey.copy(target = "overflow"),
                    send = {
                        sent.incrementAndGet()
                        it
                    },
                )
            assertEquals(
                WriteOutcome.Rejected(
                    "${MutationCoordinator.MutationNotSubmitted}: ${MutationCoordinator.MutationLimit}",
                ),
                refused.await(),
            )
            assertEquals(0, sent.get())
            assertEquals(all, durableMarkers())
            assertEquals(
                all.map { it.operationId }.toSet(),
                coordinator.pending.value.map { it.operationId }.toSet(),
            )
        }
    }

    @Test
    fun corruptRecoveryPreventsStateAndCommandSubmission() = scenario {
        seed(listOf(marker(StateKey, 1, MarkerPhase.MAY_HAVE_SENT)))
        markerStorage.encode(markerStorage.allKeys().single(), "not valid JSON")
        markerStorage.sync()
        simulateCrash()
        open { _, coordinator ->
            assertTrue(coordinator.recoveryFailed.value)
            val sent = AtomicInteger()
            assertEquals(
                WriteOutcome.Rejected(MutationCoordinator.MutationRecoveryFailed),
                coordinator
                    .write(
                        1,
                        send = {
                            sent.incrementAndGet()
                            it
                        },
                    )
                    .await(),
            )
            assertNull(
                coordinator.submitCommand(
                    CommandKey,
                    Tags,
                    send = {
                        sent.incrementAndGet()
                        "created"
                    },
                    readBack = { null },
                ),
            )
            assertEquals(WritePhase.REJECTED, coordinator.currentCommand(CommandKey).phase)
            assertEquals(0, sent.get())
        }
    }

    private fun scenario(block: suspend Fixture.() -> Unit) {
        runBlocking { withTimeout(15_000) { Fixture().block() } }
    }

    private class Fixture {
        private val json = Json
        private val snapshots = testSnapshots(json)
        var markerStorage = MarkerStorage()
            private set

        val invalidationSyncs = AtomicInteger()
        @Volatile var failNextInvalidationSync = false
        @Volatile var failNextInvalidationEncode = false
        private val stores = ConcurrentHashMap<String, MemoryStorage>()
        private val provider = MMKVProvider.inMemory { name ->
            when (name) {
                "pending-mutations-v1" -> markerStorage
                "cache-invalidation-v1" ->
                    stores.computeIfAbsent(name) {
                        object : MemoryStorage() {
                            override fun encode(key: String, value: String): Boolean {
                                if (failNextInvalidationEncode) {
                                    failNextInvalidationEncode = false
                                    return false
                                }
                                return super.encode(key, value)
                            }

                            override fun sync() {
                                if (failNextInvalidationSync) {
                                    failNextInvalidationSync = false
                                    throw IOException("Unable to sync invalidation barrier")
                                }
                                invalidationSyncs.incrementAndGet()
                            }
                        }
                    }
                else -> stores.computeIfAbsent(name) { MemoryStorage() }
            }
        }
        val tokens =
            TokenStore.forTesting(
                MemoryStorage(),
                Account to "test-token",
                OtherAccount to "other-test-token",
            )

        suspend fun open(
            snapshots: PagingSnapshotStore = this.snapshots,
            block: suspend (CachedDataRepository, MutationCoordinator) -> Unit,
        ) {
            CachedDataRepository(tokens, provider, json, snapshots).use { cache ->
                cache.sessionId(Account)
                val coordinator = cache.mutations(Account)
                coordinator.ready.first { it }
                block(cache, coordinator)
            }
        }

        suspend fun seed(markers: List<MutationMarker>) {
            // Use the real store for the account key; seed a full journal in one encode.
            PendingMutationStore(provider, json).put(Account, markers.first())
            markerStorage.encode(
                markerStorage.allKeys().single(),
                json.encodeToString(Markers, markers),
            )
            markerStorage.sync()
        }

        fun durableMarkers(): List<MutationMarker> =
            markerStorage.durable.values
                .singleOrNull()
                ?.let {
                    json.decodeFromString(Markers, it)
                }
                .orEmpty()

        fun simulateCrash() {
            markerStorage =
                MarkerStorage().also { restored ->
                    markerStorage.durable.forEach { (key, value) -> restored.encode(key, value) }
                    restored.sync()
                }
        }
    }

    private class MarkerStorage : MemoryStorage() {
        @Volatile var rejectWrites = false
        @Volatile var failNextSync = false
        @Volatile
        var durable: Map<String, String> = emptyMap()
            private set

        override fun encode(key: String, value: String) = !rejectWrites && super.encode(key, value)

        override fun sync() {
            if (failNextSync) {
                failNextSync = false
                throw IOException("Unable to sync journal")
            }
            durable = allKeys().associateWith { key -> checkNotNull(decodeString(key)) }
        }
    }

    private companion object {
        const val Account = "alice"
        const val OtherAccount = "bob"
        val StateKey = MutationKey(MutationKind.WORK_FIELD, "work-value", Int.serializer())
        val CommandKey = MutationKey(MutationKind.COMMENT, "work-comment", String.serializer())
        val Tag = CacheTag(DataDomain.Work, "work-1")
        val Tags = setOf(Tag)
        val Markers = ListSerializer(MutationMarker.serializer())

        fun dispatch() {
            checkNotNull(ConfirmedWrites.current.get()).dispatched.set(true)
        }

        fun MutationCoordinator.write(
            desired: Int,
            confirmed: Int? = 0,
            key: MutationKey<Int> = StateKey,
            send: suspend (Int) -> Int,
            readBack: suspend () -> Int = { throw IOException("read unavailable") },
        ) = submitForOutcome(key, confirmed, desired, Tags, send, readBack)

        fun marker(key: MutationKey<*>, index: Int, phase: MarkerPhase) =
            MutationMarker(
                operationId = "operation-$index",
                kind = key.kind.name,
                target = key.target,
                tags = listOf(Tag.diskValue()),
                startedAt = index.toLong(),
                phase = phase,
            )

        // Join any automatic read, or run a harmless manual read when none was launched.
        suspend fun MutationCoordinator.drainStateReadBack() =
            reconcile(StateKey) { throw IOException("no read-back result") }.join()

        suspend fun MutationCoordinator.drainCommandReadBack() =
            reconcileCommand(CommandKey) { null }.join()

        fun httpFailure(status: Int) =
            HttpException(Response.error<Unit>(status, "{}".toResponseBody()))
    }
}
