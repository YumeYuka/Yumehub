package moe.yumeyuka.yumehub.data.repository

import kotlinx.serialization.json.*
import moe.yumeyuka.yumehub.data.api.dto.GraphQlError
import org.junit.Assert.*
import org.junit.Test

class AccountVisibilityTest {
    @Test
    fun onlyAnExplicitNullEvictsRepositoryData() {
        val gone = buildJsonObject { put("object", JsonNull) }
        val denied =
            assertThrows(RepositoryAccessLost::class.java) { gone.repositoryResource("object") }
        assertTrue(denied.invalidatesCachedContent())
        for (malformed in listOf(buildJsonObject {}, buildJsonObject { put("object", false) })) {
            val failure =
                assertThrows(GithubPageException::class.java) {
                    malformed.repositoryResource("object")
                }
            assertFalse(failure.invalidatesCachedContent())
        }
    }

    @Test
    fun classifiedPermissionErrorsInvalidateTheCacheButRateLimitsDoNot() {
        fun failure(kind: String) =
            GithubPageException(
                errors =
                    listOf(
                        GraphQlError(
                            "Failed",
                            extensions = buildJsonObject { put("classification", kind) },
                        ),
                    ),
            )
        assertTrue(failure("FORBIDDEN").invalidatesCachedContent())
        assertFalse(failure("RATE_LIMITED").invalidatesCachedContent())
    }
}
