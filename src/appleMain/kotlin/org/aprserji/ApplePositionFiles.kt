// SPDX-License-Identifier: AGPL-3.0-only
package org.aprserji

import org.aprsfoundation.core.AprsPosContent
import org.aprsfoundation.core.AprsPosFiles

object ApplePositionFiles {
    @Throws(IllegalArgumentException::class)
    fun read(text: String): AprsPosContent = AprsPosFiles.parseReport(text)
}
