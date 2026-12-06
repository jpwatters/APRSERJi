// SPDX-License-Identifier: AGPL-3.0-only
package org.aprserji

import kotlinx.coroutines.runBlocking
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class ServerAddressesTest {
    @Test
    fun literalsResolveToThemselves() {
        assertEquals(listOf("192.168.1.52"), ServerAddresses.ipv4(" 192.168.1.52 "))
        assertEquals(emptyList(), ServerAddresses.ipv4("2001:db8::1"))
        assertEquals(listOf("2001:db8::1"), ServerAddresses.ipv6("[2001:db8::1]"))
        assertEquals(emptyList(), ServerAddresses.ipv6("fe80::1%en0"))
        assertEquals(emptyList(), ServerAddresses.ipv6("192.0.2.1"))                // not as ::ffff:192.0.2.1
        assertEquals("2001:db8::1", ServerAddresses.pickIpv4("2001:db8::1"))
    }

    @Test
    fun localhostResolvesInNetworkOrder() {
        assertTrue("127.0.0.1" in ServerAddresses.ipv4("localhost"))
    }

    @Test
    fun closedOrSilentServersDoNotAnswer() {
        assertFalse(ServerAddresses.answers("127.0.0.1", 9, 1_000))       // refused at once
        assertFalse(ServerAddresses.answers("::1", 9, 1_000))             // refused at once, over IPv6
        assertFalse(ServerAddresses.answers("192.0.2.1", 14580, 500))     // documentation address: never answers
        assertFalse(ServerAddresses.answers("not-an-address", 14580, 500))
    }

    @Test
    fun nothingAnsweringKeepsEveryAddressIpv4First() = runBlocking {
        val result = ServerAddresses.answering(listOf("192.0.2.1" to 14580, "2001:db8::1" to 14580))
        assertEquals(listOf("192.0.2.1" to 14580, "2001:db8::1" to 14580), result)
    }
}
