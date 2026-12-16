package moe.yumeyuka.yumehub

import android.content.Context
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Mirror the default network's HTTP proxy, including a VPN's per-network proxy. */
internal class SystemProxy(context: Context, messenger: BinaryMessenger) {
    private val manager = context.getSystemService(ConnectivityManager::class.java)
    private val channel = MethodChannel(messenger, "yumehub/network")
    private val main = Handler(Looper.getMainLooper())
    private val publish = Runnable { channel.invokeMethod("changed", snapshot()) }
    private val callback = object : ConnectivityManager.NetworkCallback() {
        override fun onAvailable(network: Network) { main.post(publish) }
        override fun onLost(network: Network) { main.post(publish) }
        override fun onLinkPropertiesChanged(network: Network, properties: LinkProperties) {
            main.post(publish)
        }
    }

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method == "current") result.success(snapshot()) else result.notImplemented()
        }
        runCatching { manager.registerDefaultNetworkCallback(callback) }
    }

    private fun snapshot(): Map<String, Any>? {
        val proxy = runCatching { manager.defaultProxy }.getOrNull() ?: return null
        val host = proxy.host?.takeIf { it.isNotBlank() } ?: return null
        return mapOf("host" to host, "port" to proxy.port, "exclude" to proxy.exclusionList.orEmpty().toList())
    }

    fun close() {
        runCatching { manager.unregisterNetworkCallback(callback) }
        main.removeCallbacks(publish)
        channel.setMethodCallHandler(null)
    }
}
