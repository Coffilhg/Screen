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

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.net.wifi.WifiManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// The Android side of the app. Flutter draws everything inside this one
// activity; the few Android-only jobs are done here and called from Dart
// through a "method channel" (lib/platform/android_bridge.dart).
class MainActivity : FlutterActivity() {
    // Wi-Fi drivers often drop broadcast packets to save battery. Holding a
    // multicast lock asks them to deliver them, so rooms can be found.
    private var multicastLock: WifiManager.MulticastLock? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "screen/android")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startCaptureService" -> {
                        askForNotifications()
                        // Answers Dart only once the service is running.
                        ScreenCaptureService.start(this) { result.success(null) }
                    }
                    "stopCaptureService" -> {
                        ScreenCaptureService.stop(this)
                        result.success(null)
                    }
                    "setMulticastLock" -> {
                        setMulticastLock(call.arguments == true)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    // From Android 13 an app must ask before showing notifications. Without
    // it, sharing still works; the notification is just hidden.
    private fun askForNotifications() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1)
        }
    }

    private fun setMulticastLock(on: Boolean) {
        if (on) {
            if (multicastLock == null) {
                val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
                multicastLock = wifi.createMulticastLock("screen-discovery").apply {
                    setReferenceCounted(false)
                    acquire()
                }
            }
        } else {
            multicastLock?.release()
            multicastLock = null
        }
    }

    override fun onDestroy() {
        setMulticastLock(false)
        ScreenCaptureService.stop(this)
        super.onDestroy()
    }
}
