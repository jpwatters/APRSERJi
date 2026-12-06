// SPDX-License-Identifier: AGPL-3.0-only
package org.aprserji

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class Ipv4Test {
    @Test
    fun literalsPassThrough() {
        assertEquals(listOf("192.168.1.52"), Ipv4.addresses(" 192.168.1.52 "))
        assertEquals(emptyList(), Ipv4.addresses("2001:db8::1"))
        assertEquals("2001:db8::1", Ipv4.pick("2001:db8::1"))
    }

    @Test
    fun localhostResolvesInNetworkOrder() {
        assertTrue("127.0.0.1" in Ipv4.addresses("localhost"))
    }

    @Test
    fun closedOrSilentServersDoNotAnswer() {
        assertFalse(Ipv4.answers("127.0.0.1", 9, 1_000))       // refused at once
        assertFalse(Ipv4.answers("192.0.2.1", 14580, 500))     // documentation address: never answers
        assertFalse(Ipv4.answers("not-an-address", 14580, 500))
    }
}
