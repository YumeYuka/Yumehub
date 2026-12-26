package moe.yumeyuka.yumehub.feature.markdown

import java.security.MessageDigest

internal fun svgContentHash(markup: String): String =
    MessageDigest.getInstance("SHA-256").digest(markup.encodeToByteArray()).toHexString()
