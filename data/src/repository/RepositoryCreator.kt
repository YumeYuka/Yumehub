package moe.yumeyuka.yumehub.data.repository

import kotlinx.serialization.json.*
import moe.yumeyuka.yumehub.data.api.GitHubApi
import moe.yumeyuka.yumehub.data.api.dto.RepositoryDto
import moe.yumeyuka.yumehub.data.cache.*
import moe.yumeyuka.yumehub.data.storage.mmkv.TokenStore

private val repositoryName = Regex("[a-zA-Z0-9_.-]{1,100}")

private fun validName(value: String) =
    value.matches(repositoryName) && value != "." && value != ".." && !value.endsWith(".git", true)

data class NewRepository(
    val name: String,
    val description: String,
    val privateRepo: Boolean,
    val template: String,
    val includeBranches: Boolean,
    val readme: Boolean,
    val ignore: String,
    val license: String,
) {
    val valid: Boolean
        get() =
            validName(name) &&
                description.length <= 350 &&
                (template.isEmpty() ||
                    (template.count { it == '/' } == 1 && template.split('/').all(::validName)))

    internal fun payload(account: String): JsonObject {
        require(valid)
        return buildJsonObject {
            put("name", name)
            put("private", privateRepo)
            if (description.isNotBlank()) put("description", description)
            if (template.isNotEmpty()) {
                put("owner", account)
                put("include_all_branches", includeBranches)
            } else {
                put("auto_init", readme)
                if (ignore.isNotEmpty()) put("gitignore_template", ignore)
                if (license.isNotEmpty()) put("license_template", license)
            }
        }
    }
}

class RepositoryCreator(
    private val api: GitHubApi,
    private val tokens: TokenStore,
    private val cache: CachedDataRepository,
) {
    suspend fun options(account: String, licenses: Boolean): List<Pair<String, String>> {
        val generation = tokens.sessionGeneration.value
        val auth = tokens.authorization(account, generation).getValue("Authorization")
        val result =
            if (licenses)
                api.licenses(auth).map {
                    it.graphRequiredText("key") to it.graphRequiredText("name")
                }
            else api.ignoreTemplates(auth).map { it to it }
        tokens.requireSession(account, generation)
        return result
    }

    suspend fun create(account: String, form: NewRepository): CommandState<RepositoryDto> {
        val generation = tokens.sessionGeneration.value
        val input = form.payload(account)
        tokens.requireSession(account, generation)
        val coord = cache.mutations(account)
        val key =
            MutationKey(
                MutationKind.REPOSITORY_CREATE,
                "$account/${form.name}".lowercase(),
                RepositoryDto.serializer(),
            )
        val receipt =
            coord.submitCommand(
                key,
                setOf(CacheTag(DataDomain.Repositories, null), CacheTag(DataDomain.Profile, null)),
                send = {
                    val auth = tokens.authorization(account, generation).getValue("Authorization")
                    val result =
                        if (form.template.isEmpty()) api.createRepository(auth, input)
                        else
                            api.fromTemplate(
                                form.template.substringBefore('/'),
                                form.template.substringAfter('/'),
                                auth,
                                input,
                            )
                    check(
                        result.owner?.login.equals(account, true) &&
                            result.name.equals(form.name, true),
                    )
                    result
                },
                readBack = { null },
            )
        val outcome =
            receipt?.await()
                ?: coord.currentCommand(key).takeIf { it.phase == WritePhase.UNCERTAIN }
                ?: CommandState(phase = WritePhase.REJECTED)
        tokens.requireSession(account, generation)
        return outcome
    }
}
