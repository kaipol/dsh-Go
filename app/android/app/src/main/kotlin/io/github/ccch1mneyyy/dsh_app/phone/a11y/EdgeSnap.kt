package io.github.ccch1mneyyy.dsh_app.phone.a11y

import kotlin.math.abs
import kotlin.math.roundToInt

/** Screen bounds and system-bar insets in px. */
data class SafeArea(
    val screenW: Int,
    val screenH: Int,
    val left: Int,
    val top: Int,
    val right: Int,
    val bottom: Int,
)

enum class Side { LEFT, RIGHT }

data class Dock(val side: Side, val yFraction: Float)

data class WindowPos(val x: Int, val y: Int)

/** Shared by the phone-control ball and capsule. */
object EdgeSnap {
    const val FLING_PX_PER_S = 1200f

    fun minY(area: SafeArea, margin: Int) = area.top + margin
    fun maxY(area: SafeArea, h: Int, margin: Int) = maxOf(minY(area, margin), area.screenH - area.bottom - margin - h)

    private fun minX(area: SafeArea, margin: Int) = area.left + margin
    private fun maxX(area: SafeArea, w: Int, margin: Int) = maxOf(minX(area, margin), area.screenW - area.right - margin - w)

    fun sideFor(x: Int, w: Int, area: SafeArea, velocityX: Float): Side {
        if (abs(velocityX) >= FLING_PX_PER_S) return if (velocityX < 0) Side.LEFT else Side.RIGHT
        return if (x + w / 2f < area.screenW / 2f) Side.LEFT else Side.RIGHT
    }

    fun dockFor(x: Int, y: Int, w: Int, h: Int, area: SafeArea, margin: Int, velocityX: Float = 0f): Dock {
        val lo = minY(area, margin)
        val hi = maxY(area, h, margin)
        val fraction = if (hi <= lo) 0f else ((y - lo).toFloat() / (hi - lo)).coerceIn(0f, 1f)
        return Dock(sideFor(x, w, area, velocityX), fraction)
    }

    fun position(dock: Dock, w: Int, h: Int, area: SafeArea, margin: Int): WindowPos {
        val x = if (dock.side == Side.LEFT) minX(area, margin) else maxX(area, w, margin)
        val lo = minY(area, margin)
        val hi = maxY(area, h, margin)
        val y = lo + ((hi - lo) * dock.yFraction.coerceIn(0f, 1f)).roundToInt()
        return WindowPos(x, y)
    }

    fun clampDrag(x: Int, y: Int, w: Int, h: Int, area: SafeArea): WindowPos = WindowPos(
        x.coerceIn(0, maxOf(0, area.screenW - w)),
        y.coerceIn(area.top, maxOf(area.top, area.screenH - area.bottom - h)),
    )
}
