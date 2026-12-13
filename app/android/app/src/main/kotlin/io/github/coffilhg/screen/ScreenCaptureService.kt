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

import android.annotation.SuppressLint
import android.app.KeyguardManager
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager

// Android only lets an app capture the screen while a "foreground service"
// of type mediaProjection is running: a background task the user can see,
// as a notification ("Sharing your screen"). From Android 14 the service
// must be running before the capture starts, which is why the Dart side
// starts it right after the user agreed and before it asks flutter_webrtc
// for the screen (record 0005).
//
// While sharing it also keeps things awake (record 0009):
// - the screen, so it does not time out and lock: newer Android versions
//   end any screen capture the moment the lock screen appears;
// - the processor and the Wi-Fi, so the room stays connected even if the
//   screen is turned off by hand.
// And it reports the screen turning off and, after it turns on again, the
// lock screen being gone, so the app can tell viewers and offer to share
// again.
class ScreenCaptureService : Service() {
    companion object {
        // Called once the service is in the foreground. The capture must not
        // start earlier, or Android 14 and later refuse it.
        private var whenStarted: (() -> Unit)? = null

        /** Where screen events go ("screenOff", "unlocked"); set by MainActivity. */
        var events: ((String) -> Unit)? = null

        fun start(context: Context, onStarted: () -> Unit) {
            whenStarted = onStarted
            val intent = Intent(context, ScreenCaptureService::class.java)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun stop(context: Context) {
            whenStarted = null
            context.stopService(Intent(context, ScreenCaptureService::class.java))
        }
    }

    private var screenLock: PowerManager.WakeLock? = null
    private var cpuLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null
    private var receiver: BroadcastReceiver? = null
    private val handler = Handler(Looper.getMainLooper())
    private var watchingLock = false

    // Nothing binds to this service; it only has to exist while sharing.
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val notification = Notifications.sharing(this)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                Notifications.SHARING_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION,
            )
        } else {
            startForeground(Notifications.SHARING_ID, notification)
        }
        stayAwake()
        listenToScreen()
        whenStarted?.invoke()
        whenStarted = null
        // If Android kills the app, do not restart sharing on its own.
        return START_NOT_STICKY
    }

    @SuppressLint("WakelockTimeout")
    private fun stayAwake() {
        keepScreenOn()
        if (cpuLock != null) return
        val power = getSystemService(Context.POWER_SERVICE) as PowerManager
        cpuLock = power.newWakeLock(
            PowerManager.PARTIAL_WAKE_LOCK,
            "screen:sharing-cpu",
        ).apply { acquire() }
        val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            WifiManager.WIFI_MODE_FULL_LOW_LATENCY
        } else {
            WifiManager.WIFI_MODE_FULL_HIGH_PERF
        }
        wifiLock = wifi.createWifiLock(mode, "screen:sharing").apply {
            setReferenceCounted(false)
            acquire()
        }
    }

    // "Deprecated" screen locks still work and are the only way for a
    // service to keep the screen on while other apps are in front. Taken
    // whenever sharing (re)starts; let go when the screen is turned off on
    // purpose, so a phone left at its lock screen does not stay lit
    // (seen on a phone, 2026-12-14).
    @SuppressLint("WakelockTimeout")
    @Suppress("DEPRECATION")
    private fun keepScreenOn() {
        if (screenLock?.isHeld == true) return
        val power = getSystemService(Context.POWER_SERVICE) as PowerManager
        screenLock = power.newWakeLock(
            PowerManager.SCREEN_BRIGHT_WAKE_LOCK,
            "screen:sharing-screen",
        ).apply { acquire() }
    }

    private fun letScreenSleep() {
        if (screenLock?.isHeld == true) screenLock?.release()
        screenLock = null
    }

    private fun listenToScreen() {
        if (receiver != null) return
        receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                when (intent?.action) {
                    Intent.ACTION_SCREEN_OFF -> {
                        watchingLock = false
                        letScreenSleep()
                        events?.invoke("screenOff")
                    }
                    Intent.ACTION_SCREEN_ON -> watchForUnlock()
                }
            }
        }
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_SCREEN_OFF)
            addAction(Intent.ACTION_SCREEN_ON)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            // System broadcasts; "not exported" means other apps cannot fake them.
            registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            registerReceiver(receiver, filter)
        }
    }

    // Android's "user present" broadcast did not reach the app on a phone
    // (Android 16, 2026-12-13; its history showed it delivered to others),
    // so after the screen turns on the lock screen is checked twice a
    // second until it is gone, for up to ten minutes.
    private fun watchForUnlock() {
        if (watchingLock) return
        watchingLock = true
        val keyguard = getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
        var checks = 0
        val check = object : Runnable {
            override fun run() {
                if (!watchingLock) return
                if (!keyguard.isKeyguardLocked) {
                    watchingLock = false
                    events?.invoke("unlocked")
                } else if (++checks < 1200) {
                    handler.postDelayed(this, 500)
                } else {
                    watchingLock = false
                }
            }
        }
        handler.post(check)
    }

    override fun onDestroy() {
        watchingLock = false
        handler.removeCallbacksAndMessages(null)
        receiver?.let { unregisterReceiver(it) }
        receiver = null
        letScreenSleep()
        cpuLock?.release()
        wifiLock?.release()
        screenLock = null
        cpuLock = null
        wifiLock = null
        super.onDestroy()
    }
}
