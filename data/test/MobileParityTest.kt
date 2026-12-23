package moe.yumeyuka.yumehub.data.repository

import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.*
import moe.yumeyuka.yumehub.core.model.GithubLinkTarget
import moe.yumeyuka.yumehub.core.model.notificationCommentAnchor
import moe.yumeyuka.yumehub.core.model.parseGithubLink
import okio.Buffer
import org.junit.Assert.*
import org.junit.Test

class MobileParityTest {
    private fun json(raw: String) = Json.parseToJsonElement(raw).jsonObject

    @Test
    fun repositoryTemplateAndInitializationAreMutuallyExclusive() {
        val form = NewRepository("demo", "a repo", true, "", true, true, "Kotlin", "mit")
        val init = form.payload("octo")
        assertEquals(
            setOf(
                "name",
                "description",
                "private",
                "auto_init",
                "gitignore_template",
                "license_template",
            ),
            init.keys,
        )
        assertTrue(init.getValue("private").jsonPrimitive.boolean)
        val copy = form.copy(template = "user/source").payload("octo")
        assertEquals(
            setOf("name", "description", "private", "owner", "include_all_branches"),
            copy.keys,
        )
        assertEquals("octo", copy.graphText("owner"))
        for (bad in
            listOf("/demo", "some/other/path", "../demo", "not a template", "x/..")) assertFalse(
            form.copy(template = bad).valid,
        )
        for (bad in listOf("", "..", "a/b", "end.git", "x".repeat(101))) assertFalse(
            form.copy(name = bad).valid,
        )
    }

    @Test
    fun newPathsStayInCurrentDirectoryAndOnlyCreateText() {
        assertEquals("docs/案例.md", newWorkspacePath("docs", "案例.md"))
        assertEquals(".gitignore", newWorkspacePath("", ".gitignore"))
        for (bad in
            listOf(
                "",
                ".",
                "..",
                "a/b",
                "a\\b",
                ".GiT",
                "name\n",
                " bad",
                "file.PDF",
                "pic.JPEG",
                "字".repeat(86),
            )) assertNull(newWorkspacePath("docs", bad))
        assertNull(newWorkspacePath("docs/..", "foo"))
        assertNull(newWorkspacePath(".git/refs", "main"))
        assertTrue(hasBinaryPreview("photo.AVIF"))
        assertFalse(hasBinaryPreview("photo.png.txt"))
    }

    @Test
    fun creationPinsTheCheckedBranchAndHead() = runBlocking {
        var writes = 0
        val submit =
            prepareWorkspaceFileCommit(
                "octo",
                "demo",
                "refs/heads/dev",
                "docs/a.txt",
                null,
                "hello",
                "new file",
                "",
            ) { _, vars, write ->
                if (!write) {
                    assertEquals("refs/heads/dev", vars.graphText("ref"))
                    assertEquals("docs/a.txt", vars.graphText("path"))
                    json("""{"repository":{"ref":{"target":{"oid":"base","file":null}}}}""")
                } else {
                    writes++
                    val input = vars.graphObject("input")
                    assertEquals("base", input.graphText("expectedHeadOid"))
                    assertEquals("dev", input.graphObject("branch").graphText("branchName"))
                    assertEquals(
                        "aGVsbG8=",
                        input
                            .graphObject("fileChanges")
                            .getValue("additions")
                            .jsonArray
                            .single()
                            .jsonObject
                            .graphText("contents"),
                    )
                    json("""{"createCommitOnBranch":{"commit":{"file":{"oid":"created"}}}}""")
                }
            }
        assertEquals(0, writes)
        assertEquals("created", submit())
        assertEquals(1, writes)
    }

    @Test
    fun missingOrExistingFilesNeverOverwrite() {
        val present = """, "file":{"oid":"newer","type":"blob"}"""
        for ((original, entry) in
            listOf(
                null to present,
                null to "",
                "older" to present,
                "older" to """, "file":null""",
            )) {
            assertThrows(WorkspaceFileConflict::class.java) {
                runBlocking {
                    prepareWorkspaceFileCommit(
                        "octo",
                        "demo",
                        "refs/heads/dev",
                        "a",
                        original,
                        "text",
                        "new",
                        "",
                    ) { _, _, write ->
                        assertFalse(write)
                        json("""{"repository":{"ref":{"target":{"oid":"head"$entry}}}}""")
                    }
                }
            }
        }
    }

    @Test
    fun notificationLinksAreBoundToTheSubject() {
        val subject = "https://github.com/octo/demo/issues/7"
        val thread = "$subject?source=notification#issuecomment-9000000000"
        val payload =
            json(
                """{"pageInfo":{"hasNextPage":false},"nodes":[{"id":"node","isUnread":true,"title":"Title","lastUpdatedAt":"2026-12-23","url":"$thread","subject":{"__typename":"Issue","url":"$subject"}}]}""",
            )
        val observed = parseNotificationPage(payload, null).items.single().subject!!
        assertEquals(subject, observed.url)
        assertEquals("$subject#issuecomment-9000000000", observed.threadUrl)
        assertEquals(
            "issuecomment-9000000000",
            notificationCommentAnchor(thread, "Octo", "DEMO", "issues", 7),
        )
        for (bad in
            listOf(
                thread.replace("demo", "elsewhere"),
                thread.replace("github.com", "github.com.example.org"),
                thread.replace("/7", "/70"),
                thread.replace("issues", "pull"),
                thread.replace("https:", "http:"),
                subject,
            )) assertNull(notificationCommentAnchor(bad, "octo", "demo", "issues", 7))
    }

    @Test
    fun onlySupportedAnchorsRouteNatively() {
        val base = "https://github.com/octo/demo"
        assertEquals(
            "discussion_r123",
            (parseGithubLink("$base/pull/9/files#r123") as GithubLinkTarget.Work).anchor,
        )
        assertEquals(
            "pullrequestreview-123",
            (parseGithubLink("$base/pull/9#pullrequestreview-123") as GithubLinkTarget.Work).anchor,
        )
        assertEquals(
            "discussioncomment-2",
            (parseGithubLink("$base/discussions/1#discussioncomment-2")
                    as GithubLinkTarget.Discussion)
                .anchor,
        )
        for (bad in
            listOf(
                "issues/1#pullrequestreview-1",
                "issues/1#issuecomment-0",
                "issues/1#issuecomment--2",
                "issues/1#issuecomment-9999999999999999999999",
                "pull/1#other",
                "issues#issuecomment-5",
                "pull/1/files",
                "discussions/1#issuecomment-2",
            )) assertNull(bad, parseGithubLink("$base/$bad"))
    }

    @Test
    fun jobsAreBoundToTheRunWithoutMatchingNamesAlone() {
        val check = RepositoryActivityEntry("node", "compile")
        val url = "https://github.com/octo/demo/actions/runs/9000000000/job/12000000000"
        val run = 9000000000L
        assertEquals(12000000000L, workflowJobId(url, "octo", "demo", run))
        assertNull(workflowJobId(url, "octo", "demo", 2))
        assertNull(workflowJobId(url, "octo", "other", run))
        val data =
            json(
                """{"id":12000000000,"node_id":"node","name":"compile","run_id":9000000000,"steps":[{"name":"Build","status":"completed","conclusion":"success"}]}""",
            )
        val job = parseWorkflowJob(data, run, check, null)!!
        assertEquals(12000000000L, job.id)
        assertEquals(WorkflowStep("Build", "SUCCESS"), job.steps.single())
        assertNull(parseWorkflowJob(data, run, check.copy(id = "other"), null))
        assertNull(parseWorkflowJob(data, run, check, 1L))
        assertNull(parseWorkflowJob(data, 1, check, null))
    }

    @Test
    fun logRedirectsAndOutputAreBounded() {
        val host = "logs.blob.core.windows.net"
        assertNotNull(logDownloadUrl("https://$host/file"))
        for (url in
            listOf(
                "http://$host/file",
                "https://$host.example.org/file",
                "https://user@$host/file",
                "https://$host:8080/file",
                "https://example.org",
            )) assertNull(logDownloadUrl(url))
        val normal = decodeJobLogs(Buffer().writeUtf8("\uFEFF\u001b[31merror\u001b[0m\r\nfoo"))
        assertEquals(listOf("error", "foo"), normal.lines)
        assertFalse(normal.truncated)
        val many = decodeJobLogs(Buffer().writeUtf8("line\n".repeat(20001)))
        assertEquals(20000, many.lines.size)
        assertTrue(many.truncated)
        val huge = decodeJobLogs(Buffer().writeUtf8("x".repeat(2100000)))
        assertEquals(4096, huge.lines.single().length)
        assertTrue(huge.truncated)
    }

    @Test
    fun onlyReviewableEnvironmentsAreOffered() {
        val node =
            json(
                """{"environment":{"id":8000000000,"name":"staging"},"current_user_can_approve":true}""",
            )
        assertEquals(PendingEnvironment(8000000000L, "staging"), pendingEnvironment(node))
        assertNull(
            pendingEnvironment(
                JsonObject(node + ("current_user_can_approve" to JsonPrimitive(false))),
            ),
        )
        assertNull(pendingEnvironment(JsonObject(emptyMap())))
    }
}
