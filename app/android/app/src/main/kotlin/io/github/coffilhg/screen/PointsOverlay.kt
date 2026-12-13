/*
    Screen V0.1.0
    Copyright © 2026 Coffilhg (Roblox UserId 517222346)

    This program is free software: you can redistribute it and/or modify it
    under the terms of the GNU Affero General Public License as published by
    the Free Software Foundation, either version 3 of the License, or (at
    your option) any later version.

    This program is distributed in the hope that it will be useful, but
    WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the GNU Affero
    General Public License for more details.

    You should have received a copy of the GNU Affero General Public License
    along with this program. If not, see https://www.gnu.org/licenses/.

    SPDX-License-Identifier: AGPL-3.0-or-later

    GitHub Repository/Branch with latest version, documentation, etc:
    https://github.com/Coffilhg/Screen
    Stars are appreciated!
*/

package io.github.coffilhg.screen

import android.content.Context
import android.content.res.Configuration
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.PixelFormat
import android.graphics.RectF
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import android.util.DisplayMetrics
import android.view.Gravity
import android.view.View
import android.view.WindowManager

// "Show points live" (record 0010): the points people make, drawn on top of
// whatever is on the host's screen, even outside Screen. That needs the
// "Display over other apps" permission, which only the user can give, in
// Android's settings. The window lets every touch through to the apps
// below; it only draws.
class PointsOverlay(private val context: Context) {
    private val windows = context.getSystemService(Context.WINDOW_SERVICE) as WindowManager
    private var view: MarkerView? = null

    fun allowed(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.M || Settings.canDrawOverlays(context)

    fun show() {
        if (view != null || !allowed()) return
        val markers = MarkerView(context) { place(it) }
        windows.addView(markers, params())
        view = markers
    }

    fun hide() {
        view?.let { windows.removeView(it) }
        view = null
    }

    /** A point at ([x], [y]) as fractions of the whole screen. */
    fun point(x: Double, y: Double, label: String) {
        view?.add(x.toFloat(), y.toFloat(), label)
    }

    private fun place(markers: View) {
        if (markers.isAttachedToWindow) windows.updateViewLayout(markers, params())
    }

    // The whole physical screen, status and navigation bars included, so a
    // point lands where it was made on the captured picture.
    private fun params(): WindowManager.LayoutParams {
        val (width, height) = screenSize()
        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            @Suppress("DEPRECATION")
            WindowManager.LayoutParams.TYPE_PHONE
        }
        return WindowManager.LayoutParams(
            width,
            height,
            type,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
                WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            x = 0
            y = 0
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                layoutInDisplayCutoutMode =
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            }
        }
    }

    private fun screenSize(): Pair<Int, Int> {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val bounds = windows.maximumWindowMetrics.bounds
            return bounds.width() to bounds.height()
        }
        val metrics = DisplayMetrics()
        @Suppress("DEPRECATION")
        windows.defaultDisplay.getRealMetrics(metrics)
        return metrics.widthPixels to metrics.heightPixels
    }

    /** Draws the markers; each fades after a few seconds. */
    private class MarkerView(
        context: Context,
        private val onTurned: (View) -> Unit,
    ) : View(context) {
        private data class Marker(val x: Float, val y: Float, val label: String, val at: Long)

        private val markers = mutableListOf<Marker>()
        private val handler = Handler(Looper.getMainLooper())
        private val density = resources.displayMetrics.density
        private val ring = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 3 * density
            color = Color.rgb(255, 193, 7) // amber, as in the app
        }
        private val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(90, 255, 193, 7)
        }
        private val text = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            textSize = 14 * density
        }
        private val backing = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(200, 0, 0, 0)
        }

        fun add(x: Float, y: Float, label: String) {
            val marker = Marker(x, y, label, SystemClock.uptimeMillis())
            markers += marker
            invalidate()
            handler.postDelayed({
                markers.remove(marker)
                invalidate()
            }, SHOW_FOR_MS)
        }

        override fun onConfigurationChanged(newConfig: Configuration?) {
            super.onConfigurationChanged(newConfig)
            onTurned(this) // the screen turned: cover it again
        }

        override fun onDraw(canvas: Canvas) {
            val radius = 14 * density
            for (marker in markers) {
                val cx = marker.x * width
                val cy = marker.y * height
                canvas.drawCircle(cx, cy, radius, fill)
                canvas.drawCircle(cx, cy, radius, ring)
                if (marker.label.isEmpty()) continue
                val pad = 6 * density
                val left = cx + radius + 4 * density
                val top = cy - radius
                val box = RectF(
                    left,
                    top,
                    left + text.measureText(marker.label) + 2 * pad,
                    top + text.textSize + 2 * pad,
                )
                canvas.drawRoundRect(box, 4 * density, 4 * density, backing)
                canvas.drawText(marker.label, left + pad, top + pad + text.textSize * 0.85f, text)
            }
        }

        companion object {
            private const val SHOW_FOR_MS = 8000L
        }
    }
}
