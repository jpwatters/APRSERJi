// SPDX-License-Identifier: AGPL-3.0-only
package org.aprserji

import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.IntVar
import kotlinx.cinterop.sizeOf
import kotlinx.cinterop.alloc
import kotlinx.cinterop.convert
import kotlinx.cinterop.allocPointerTo
import kotlinx.cinterop.memScoped
import kotlinx.cinterop.pointed
import kotlinx.cinterop.ptr
import kotlinx.cinterop.reinterpret
import kotlinx.cinterop.value
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.IO
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import platform.posix.AF_INET
import platform.posix.EINPROGRESS
import platform.posix.F_GETFL
import platform.posix.F_SETFL
import platform.posix.O_NONBLOCK
import platform.posix.POLLOUT
import platform.posix.SOL_SOCKET
import platform.posix.SO_ERROR
import platform.posix.close
import platform.posix.connect
import platform.posix.errno
import platform.posix.fcntl
import platform.posix.getsockopt
import platform.posix.poll
import platform.posix.pollfd
import platform.posix.socket
import platform.posix.socklen_tVar
import platform.posix.SOCK_STREAM
import platform.posix.addrinfo
import platform.posix.freeaddrinfo
import platform.posix.getaddrinfo
import platform.posix.sockaddr_in

/**
 * IPv4 for internet servers (APRS-IS and CWOP). Many home networks hand out IPv6 addresses (or DNS answers
 * with AAAA records) without a working IPv6 route to the internet, and connecting to an IPv6 address then
 * hangs until it times out. Connections on the local network (TNCs, GPS feeds, the Virtual Radio for CAT
 * programs) keep using whatever address the user gives, IPv6 included.
 */
@OptIn(ExperimentalForeignApi::class)
internal object Ipv4 {
    /** The host's IPv4 addresses, in a random order; empty if it has none or can't be resolved. */
    fun addresses(host: String): List<String> {
        val name = host.trim().removePrefix("[").removeSuffix("]")
        if (name.isEmpty() || ':' in name) return emptyList()
        if (isLiteral(name)) return listOf(name)
        return memScoped {
            val hints = alloc<addrinfo>()
            hints.ai_family = AF_INET
            hints.ai_socktype = SOCK_STREAM
            val result = allocPointerTo<addrinfo>()
            if (getaddrinfo(name, null, hints.ptr, result.ptr) != 0) return@memScoped emptyList()
            val found = mutableListOf<String>()
            try {
                var entry = result.value
                while (entry != null) {
                    val address = entry.pointed.ai_addr
                    if (entry.pointed.ai_family == AF_INET && address != null) {
                        val v4 = address.reinterpret<sockaddr_in>().pointed
                        // s_addr holds the four bytes in network order, so the first octet is the lowest byte here.
                        val raw = v4.sin_addr.s_addr.toLong()
                        found += (0 until 4).joinToString(".") { ((raw shr (8 * it)) and 0xFF).toString() }
                    }
                    entry = entry.pointed.ai_next
                }
            } finally {
                freeaddrinfo(result.value)
            }
            found.distinct().shuffled()
        }
    }

    /** One IPv4 address to connect to, or the host itself when it has none (an IPv6-only host). */
    fun pick(host: String): String = addresses(host).firstOrNull() ?: host.trim()

    /**
     * Whether a TCP connection to [ip]:[port] opens within [timeoutMs]. Some networks silently drop
     * connections to some servers (a firewall's geofence, for one), and a connection that never gets an
     * answer would otherwise wait for minutes.
     */
    fun answers(ip: String, port: Int, timeoutMs: Int = 4_000): Boolean {
        val octets = ip.split('.').mapNotNull { it.toIntOrNull() }
        if (octets.size != 4 || port !in 1..65535) return false
        val fd = socket(AF_INET, SOCK_STREAM, 0)
        if (fd < 0) return false
        try {
            return memScoped {
                fcntl(fd, F_SETFL, fcntl(fd, F_GETFL, 0) or O_NONBLOCK)
                val address = alloc<sockaddr_in>()
                address.sin_len = sizeOf<sockaddr_in>().convert()
                address.sin_family = AF_INET.convert()
                // Network byte order on a little-endian Mac or iPhone.
                address.sin_port = (((port and 0xFF) shl 8) or (port shr 8)).convert()
                address.sin_addr.s_addr = (octets[0].toUInt() or (octets[1].toUInt() shl 8) or
                    (octets[2].toUInt() shl 16) or (octets[3].toUInt() shl 24))
                val started = connect(fd, address.ptr.reinterpret(), sizeOf<sockaddr_in>().convert())
                if (started == 0) return@memScoped true
                if (errno != EINPROGRESS) return@memScoped false
                val wait = alloc<pollfd>()
                wait.fd = fd
                wait.events = POLLOUT.convert()
                if (poll(wait.ptr, 1u, timeoutMs) <= 0) return@memScoped false
                val error = alloc<IntVar>()
                val length = alloc<socklen_tVar>()
                length.value = sizeOf<IntVar>().convert()
                getsockopt(fd, SOL_SOCKET, SO_ERROR, error.ptr, length.ptr) == 0 && error.value == 0
            }
        } finally {
            close(fd)
        }
    }

    /**
     * The IPv4 endpoints of [hosts] that answer, tested together; if none answer (no network yet), all of
     * them, so the client still keeps trying.
     */
    suspend fun answering(hosts: List<Pair<String, Int>>): List<Pair<String, Int>> = coroutineScope {
        val all = hosts.flatMap { (host, port) -> addresses(host).map { it to port }.ifEmpty { listOf(host.trim() to port) } }
            .distinct()
        val open = all.map { endpoint -> async(Dispatchers.IO) { endpoint to answers(endpoint.first, endpoint.second) } }
            .awaitAll().filter { it.second }.map { it.first }
        open.ifEmpty { all }
    }

    private fun isLiteral(name: String): Boolean {
        val parts = name.split('.')
        return parts.size == 4 && parts.all { part -> part.toIntOrNull()?.let { it in 0..255 } == true }
    }
}
