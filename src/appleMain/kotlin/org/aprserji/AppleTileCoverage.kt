// SPDX-License-Identifier: AGPL-3.0-only
package org.aprserji

import org.aprsfoundation.core.Tile
import org.aprsfoundation.core.TileBand
import org.aprsfoundation.core.radiusTiles
import org.aprsfoundation.core.spiralTiles

object AppleTileCoverage {
    fun radius(latitude: Double, longitude: Double, miles: Double, low: Int, high: Int): List<TileBand> {
        // Keep the circle center inside the Web Mercator domain used by the base map.
        return radiusTiles(latitude.coerceIn(-85.05113, 85.05113), longitude, miles, low, high)
    }

    fun centerOut(bands: List<TileBand>, latitude: Double, longitude: Double): List<Tile> =
        spiralTiles(bands, latitude, longitude).toList()
}
