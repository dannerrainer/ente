package io.ente.cast

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import java.net.InetAddress

/** Sends the found Cast devices each time the list changes. Uses the system mDNS service, as the Android cast menu does. */
class NsdCastDiscovery(private val context: Context, messenger: BinaryMessenger) : EventChannel.StreamHandler {
    private val nsdManager = context.getSystemService(Context.NSD_SERVICE) as NsdManager
    private val channel = EventChannel(messenger, CHANNEL)
    private var watch: Watch? = null

    init {
        channel.setStreamHandler(this)
    }

    fun dispose() {
        channel.setStreamHandler(null)
        watch?.stop()
        watch = null
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        watch?.stop()
        watch = Watch(events).also { it.start() }
    }

    override fun onCancel(arguments: Any?) {
        watch?.stop()
        watch = null
    }

    private inner class Watch(private val events: EventChannel.EventSink) : NsdManager.DiscoveryListener {
        private val handler = Handler(Looper.getMainLooper())
        private val devices = LinkedHashMap<String, Map<String, Any>>()
        private val infoCallbacks = HashMap<String, NsdManager.ServiceInfoCallback>()
        private val waitingServices = ArrayDeque<NsdServiceInfo>()
        private var isResolving = false
        private var isStopped = false

        fun start() {
            nsdManager.discoverServices(SERVICE_TYPE, NsdManager.PROTOCOL_DNS_SD, this)
        }

        fun stop() {
            if (isStopped) return
            isStopped = true
            handler.removeCallbacksAndMessages(null)
            runCatching { nsdManager.stopServiceDiscovery(this) }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                for (callback in infoCallbacks.values) {
                    runCatching { nsdManager.unregisterServiceInfoCallback(callback) }
                }
            }
            infoCallbacks.clear()
        }

        override fun onDiscoveryStarted(serviceType: String) {}

        override fun onDiscoveryStopped(serviceType: String) {}

        override fun onStartDiscoveryFailed(serviceType: String, errorCode: Int) {
            handler.post {
                if (isStopped) return@post
                events.error("CAST_DISCOVERY_FAILED", "Unable to search for Cast devices ($errorCode)", null)
            }
        }

        override fun onStopDiscoveryFailed(serviceType: String, errorCode: Int) {}

        override fun onServiceFound(serviceInfo: NsdServiceInfo) {
            handler.post {
                if (isStopped) return@post
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                    watchService(serviceInfo)
                } else {
                    waitingServices.addLast(serviceInfo)
                    resolveNext()
                }
            }
        }

        override fun onServiceLost(serviceInfo: NsdServiceInfo) {
            handler.post {
                if (isStopped) return@post
                val key = serviceKey(serviceInfo)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                    infoCallbacks.remove(key)?.let { runCatching { nsdManager.unregisterServiceInfoCallback(it) } }
                }
                if (devices.remove(key) != null) sendDevices()
            }
        }

        // The callback also reports later address changes of the service.
        private fun watchService(serviceInfo: NsdServiceInfo) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE) return
            val key = serviceKey(serviceInfo)
            if (infoCallbacks.containsKey(key)) return
            val callback = object : NsdManager.ServiceInfoCallback {
                override fun onServiceInfoCallbackRegistrationFailed(errorCode: Int) {}

                override fun onServiceUpdated(updated: NsdServiceInfo) {
                    if (!isStopped) updateDevice(updated)
                }

                override fun onServiceLost() {
                    if (!isStopped && devices.remove(key) != null) sendDevices()
                }

                override fun onServiceInfoCallbackUnregistered() {}
            }
            infoCallbacks[key] = callback
            nsdManager.registerServiceInfoCallback(serviceInfo, context.mainExecutor, callback)
        }

        // Older Android versions resolve one service at a time.
        @Suppress("DEPRECATION")
        private fun resolveNext() {
            if (isStopped || isResolving) return
            val serviceInfo = waitingServices.removeFirstOrNull() ?: return
            isResolving = true
            nsdManager.resolveService(serviceInfo, object : NsdManager.ResolveListener {
                override fun onServiceResolved(resolved: NsdServiceInfo) {
                    handler.post {
                        isResolving = false
                        if (!isStopped) updateDevice(resolved)
                        resolveNext()
                    }
                }

                override fun onResolveFailed(failed: NsdServiceInfo, errorCode: Int) {
                    handler.post {
                        isResolving = false
                        resolveNext()
                    }
                }
            })
        }

        // A TV can announce addresses that do not answer, so keep all of them for the connect.
        private fun updateDevice(serviceInfo: NsdServiceInfo) {
            val key = serviceKey(serviceInfo)
            @Suppress("UNCHECKED_CAST")
            val knownAddresses = devices[key]?.get("addresses") as? List<String> ?: emptyList()
            val addresses = (hostAddresses(serviceInfo).mapNotNull { it.hostAddress } + knownAddresses)
                .distinct()
                .sortedBy { if (it.contains(':')) 1 else 0 }
            if (addresses.isEmpty() || serviceInfo.port <= 0) return
            val device = mapOf(
                "serviceName" to key,
                "name" to deviceName(serviceInfo),
                "addresses" to addresses,
                "port" to serviceInfo.port,
            )
            if (devices[key] == device) return
            devices[key] = device
            sendDevices()
        }

        private fun sendDevices() {
            events.success(devices.values.sortedBy { it["name"] as String })
        }
    }

    @Suppress("DEPRECATION")
    private fun hostAddresses(serviceInfo: NsdServiceInfo): List<InetAddress> {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            return serviceInfo.hostAddresses
        }
        return listOfNotNull(serviceInfo.host)
    }

    private fun serviceKey(serviceInfo: NsdServiceInfo) = "${serviceInfo.serviceName}.$SERVICE_TYPE.local"

    private fun deviceName(serviceInfo: NsdServiceInfo): String {
        val attributes = serviceInfo.attributes
        for (key in listOf("fn", "md")) {
            val value = attributes[key]?.toString(Charsets.UTF_8)
            if (!value.isNullOrEmpty()) return value
        }
        return serviceInfo.serviceName.replace("-", " ").trim()
    }

    private companion object {
        const val CHANNEL = "io.ente.cast/discovery_events"
        const val SERVICE_TYPE = "_googlecast._tcp"
    }
}
