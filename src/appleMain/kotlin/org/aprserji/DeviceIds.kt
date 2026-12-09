package org.aprserji

import org.aprsfoundation.core.DeviceRegistry

internal object DeviceIds {
    val count get() = DeviceRegistry.catalog.count
    fun identify(destination:String,payload:String):String? =
        DeviceRegistry.catalog.identify(destination,payload) ?: when(payload.firstOrNull()) {
            '`' -> "Mic-E"
            '\'' -> "Mic-E (old)"
            else -> null
        }
}
