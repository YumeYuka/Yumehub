package moe.yumeyuka.yumehub.data.storage.mmkv

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class GlassSettingsTest {
    @Test
    fun defaultsUseTheDemoGlassAndScrollEdgeBlur() {
        val settings = SettingsStore.forTesting(MemoryStorage())
        assertTrue(settings.topBarBlurEnabled.state.value)
        assertFalse(settings.reduceTransparency.state.value)
        assertTrue(settings.liquidGlassEnabled.state.value)
    }

    @Test
    fun savedAppearanceChoicesOverrideTheDefaults() {
        val storage = MemoryStorage()
        storage.encode("topBarBlurEnabled", false)
        storage.encode("reduceTransparency", true)
        storage.encode("liquidGlassEnabled", false)
        val settings = SettingsStore.forTesting(storage)
        assertFalse(settings.topBarBlurEnabled.state.value)
        assertTrue(settings.reduceTransparency.state.value)
        assertFalse(settings.liquidGlassEnabled.state.value)
    }
}
