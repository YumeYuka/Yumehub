package moe.yumeyuka.yumehub

import android.app.Application
import android.content.res.Configuration
import com.tencent.mmkv.MMKV
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import moe.yumeyuka.yumehub.data.markdown.GithubMarkdownRepository
import moe.yumeyuka.yumehub.data.storage.mmkv.SettingsStore
import moe.yumeyuka.yumehub.di.appModule
import moe.yumeyuka.yumehub.feature.markdown.NativeMarkdownResources
import moe.yumeyuka.yumehub.ui.component.initializeImageLoader
import moe.yumeyuka.yumehub.ui.platform.AppLanguageManager
import okhttp3.OkHttpClient
import org.koin.android.ext.koin.androidContext
import org.koin.core.component.KoinComponent
import org.koin.core.component.get
import org.koin.core.context.startKoin

class App : Application(), KoinComponent {
    private lateinit var storageStartup: Deferred<Unit>
    internal var storageReady = false
        private set

    internal suspend fun awaitStorage() = storageStartup.await()

    override fun onCreate() {
        super.onCreate()
        startKoin {
            androidContext(this@App)
            modules(appModule)
        }
        AppLanguageManager.sync(this)
        storageStartup =
            CoroutineScope(Dispatchers.Main.immediate).async {
                withContext(Dispatchers.IO) {
                    MMKV.initialize(this@App)
                    get<SettingsStore>().loadUiPreferences()
                    val client = get<OkHttpClient>()
                    initializeImageLoader(this@App, client)
                }
                storageReady = true
            }
        CoroutineScope(Dispatchers.Main).launch {
            awaitStorage()
            val repository = withContext(Dispatchers.IO) { get<GithubMarkdownRepository>() }
            repository.sessionRevision.drop(1).collect { NativeMarkdownResources.clear() }
        }
    }

    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        NativeMarkdownResources.trimMemory(level)
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        AppLanguageManager.sync(this)
    }
}
