// SPDX-License-Identifier: AGPL-3.0-only
package org.aprserji

import kotlinx.cinterop.ByteVar
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.IntVar
import kotlinx.cinterop.alloc
import kotlinx.cinterop.allocArray
import kotlinx.cinterop.allocPointerTo
import kotlinx.cinterop.convert
import kotlinx.cinterop.memScoped
import kotlinx.cinterop.pointed
import kotlinx.cinterop.ptr
import kotlinx.cinterop.sizeOf
import kotlinx.cinterop.toKString
import kotlinx.cinterop.value
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.IO
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import platform.posix.AF_INET
import platform.posix.AF_INET6
import platform.posix.AI_NUMERICHOST
import platform.posix.AI_NUMERICSERV
import platform.posix.EINPROGRESS
import platform.posix.F_GETFL
import platform.posix.F_SETFL
import platform.posix.NI_NUMERICHOST
import platform.posix.O_NONBLOCK
import platform.posix.POLLOUT
import platform.posix.SOCK_STREAM
import platform.posix.SOL_SOCKET
import platform.posix.SO_ERROR
import platform.posix.addrinfo
import platform.posix.close
import platform.posix.connect
import platform.posix.errno
import platform.posix.fcntl
import platform.posix.freeaddrinfo
import platform.posix.getaddrinfo
import platform.posix.getnameinfo
import platform.posix.getsockopt
import platform.posix.poll
import platform.posix.pollfd
import platform.posix.socket
import platform.posix.socklen_tVar

/**
 * Addresses of internet servers (APRS-IS and CWOP), tested before use. Some networks hand out IPv6 without a
 * working route to the internet, some are IPv4 only, and some silently drop connections to some servers (a
 * firewall's geofence, for one); a connection that never gets an answer would otherwise wait for minutes.
 * APRS-IS servers are looked up for both IPv4 and IPv6, every address is tested at once, and only those that
 * answer are used, IPv4 first. Connections on the local network (TNCs, GPS feeds, the Virtual Radio for CAT
 * programs) keep using whatever address the user gives.
 */
@OptIn(ExperimentalForeignApi::class)
internal object ServerAddresses {
    /** The host's IPv4 addresses in a random order; empty if it has none or can't be resolved. */
    fun ipv4(host: String): List<String> = lookup(host, AF_INET)

    /** The host's IPv6 addresses (not link-local) in a random order; empty if it has none. */
    fun ipv6(host: String): List<String> = lookup(host, AF_INET6)

    /** One IPv4 address to connect to, or the host itself when it has none (CWOP). */
    fun pickIpv4(host: String): String = ipv4(host).firstOrNull() ?: host.trim()

    private fun lookup(host: String, family: Int): List<String> {
        val name = host.trim().removePrefix("[").removeSuffix("]")
        if (name.isEmpty() || '%' in name) return emptyList()
        return memScoped {
            val hints = alloc<addrinfo>()
            hints.ai_family = family
            hints.ai_socktype = SOCK_STREAM
            val result = allocPointerTo<addrinfo>()
            if (getaddrinfo(name, null, hints.ptr, result.ptr) != 0) return@memScoped emptyList()
            val found = mutableListOf<String>()
            try {
                val text = allocArray<ByteVar>(1025)
                var entry = result.value
                while (entry != null) {
                    val info = entry.pointed
                    val address = info.ai_addr
                    if (info.ai_family == family && address != null &&
                        getnameinfo(address, info.ai_addrlen, text, 1025u, null, 0u, NI_NUMERICHOST) == 0) {
                        val numeric = text.toKString()
                        // Link-local IPv6 needs an interface and never reaches an internet server, and an
                        // IPv4-mapped address (::ffff:a.b.c.d) is only an IPv4 address written as IPv6.
                        val lower = numeric.lowercase()
                        if ('%' !in lower && !lower.startsWith("fe80:") && !lower.startsWith("::ffff:")) found += numeric
                    }
                    entry = info.ai_next
                }
            } finally {
                freeaddrinfo(result.value)
            }
            found.distinct().shuffled()
        }
    }

    /** Whether a TCP connection to the numeric address [ip] (IPv4 or IPv6) and [port] opens within [timeoutMs]. */
    fun answers(ip: String, port: Int, timeoutMs: Int = 4_000): Boolean {
        val name = ip.trim().removePrefix("[").removeSuffix("]")
        if (name.isEmpty() || port !in 1..65535) return false
        return memScoped {
            val hints = alloc<addrinfo>()
            hints.ai_socktype = SOCK_STREAM
            hints.ai_flags = AI_NUMERICHOST or AI_NUMERICSERV
            val result = allocPointerTo<addrinfo>()
            if (getaddrinfo(name, port.toString(), hints.ptr, result.ptr) != 0) return@memScoped false
            try {
                val info = result.value?.pointed ?: return@memScoped false
                val fd = socket(info.ai_family, SOCK_STREAM, 0)
                if (fd < 0) return@memScoped false
                try {
                    fcntl(fd, F_SETFL, fcntl(fd, F_GETFL, 0) or O_NONBLOCK)
                    if (connect(fd, info.ai_addr, info.ai_addrlen) == 0) return@memScoped true
                    if (errno != EINPROGRESS) return@memScoped false   // e.g. no IPv6 route: fails at once
                    val wait = alloc<pollfd>()
                    wait.fd = fd
                    wait.events = POLLOUT.convert()
                    if (poll(wait.ptr, 1u, timeoutMs) <= 0) return@memScoped false
                    val error = alloc<IntVar>()
                    val length = alloc<socklen_tVar>()
                    length.value = sizeOf<IntVar>().convert()
                    getsockopt(fd, SOL_SOCKET, SO_ERROR, error.ptr, length.ptr) == 0 && error.value == 0
                } finally {
                    close(fd)
                }
            } finally {
                freeaddrinfo(result.value)
            }
        }
    }

    /**
     * The endpoints of [hosts] that answer, every IPv4 and IPv6 address tested at once: those reached over IPv4
     * first, then IPv6, each in a random order. If none answer (no network yet), all of them, IPv4 first, so
     * the client still keeps trying.
     */
    suspend fun answering(hosts: List<Pair<String, Int>>): List<Pair<String, Int>> = coroutineScope {
        val v4 = hosts.flatMap { (host, port) -> ipv4(host).map { it to port } }.distinct()
        val v6 = hosts.flatMap { (host, port) -> ipv6(host).map { it to port } }.distinct()
        // A name that doesn't resolve at all stays as it is, last.
        val unresolved = hosts.filter { (host, _) -> ipv4(host).isEmpty() && ipv6(host).isEmpty() }
            .map { (host, port) -> host.trim() to port }
        val all = v4 + v6
        val open = all.map { endpoint -> async(Dispatchers.IO) { endpoint to answers(endpoint.first, endpoint.second) } }
            .awaitAll().filter { it.second }.map { it.first }.toSet()
        val reached = v4.filter { it in open } + v6.filter { it in open }
        reached.ifEmpty { all + unresolved }.ifEmpty { hosts }
    }
}
