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
import android.app.PictureInPictureParams
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Build
import android.provider.Settings
import android.util.Rational
import android.view.WindowManager
import com.cloudwebrtc.webrtc.audio.AudioSwitchManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// The Android side of the app. Flutter draws everything inside this one
// activity; the Android-only jobs are done here and called from Dart
// through a "method channel" (lib/platform/android_bridge.dart):
// - the capture service and its screen events (records 0005, 0009);
// - the multicast lock, so room announcements arrive (record 0007);
// - picture-in-picture and the notifications that open it (record 0008);
// - the points drawn over other apps (record 0010);
// - the phone's own sound for viewers (record 0011);
// - direct connections between phones, Wi-Fi Direct (record 0013).
class MainActivity : FlutterActivity() {
    // Wi-Fi drivers often drop broadcast packets to save battery. Holding a
    // multicast lock asks them to deliver them, so rooms can be found.
    private var multicastLock: WifiManager.MulticastLock? = null
    private var channel: MethodChannel? = null

    // A notification's request, held until the activity is fully in front:
    // Android refuses picture-in-picture before that (seen on a phone, the
    // request arrived first and was refused).
    private var pendingAction: String? = null
    private val overlay by lazy { PointsOverlay(applicationContext) }
    private val direct by lazy { DirectLink(applicationContext) }

    // The answer to a permission request, sent when Android replies.
    private var permissionAnswer: ((Boolean) -> Unit)? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // flutter_webrtc otherwise treats any sound as a phone call: it
        // takes the audio focus (pausing the video the host is sharing)
        // and switches the phone into call mode (viewers' sound from the
        // earpiece, at call volume). Screen's sound is media, so Android
        // keeps its normal media handling (record 0011).
        AudioSwitchManager.setAudioSessionManagementEnabled(false)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "screen/android")
        this.channel = channel
        ScreenCaptureService.events = { name -> channel.invokeMethod("screenEvent", name) }
        direct.events = { name, data -> channel.invokeMethod(name, data) }
        direct.removeLeftover()
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "startCaptureService" -> {
                    askForNotifications()
                    // Answers Dart only once the service is running.
                    ScreenCaptureService.start(this) { result.success(null) }
                }
                "stopCaptureService" -> {
                    SoundCapture.stop()
                    ScreenCaptureService.stop(this)
                    Notifications.cancel(this, Notifications.RESUME_ID)
                    result.success(null)
                }
                "prepareSound" -> result.success(SoundCapture.prepare())
                "directSupported" -> result.success(direct.supported())
                "directAllowed" -> result.success(direct.allowed())
                "directAsk" -> askFor(direct.permission()) { result.success(it) }
                "directLocationOff" -> result.success(direct.locationNeededButOff())
                "directHost" -> {
                    @Suppress("UNCHECKED_CAST")
                    val room = (call.arguments as Map<String, Any?>)
                        .mapValues { it.value.toString() }
                    direct.host(room) { result.success(it) }
                }
                "directStopHosting" -> direct.stopHosting { result.success(null) }
                "directDiscover" -> direct.discover { result.success(it) }
                "directJoin" -> direct.join(
                    call.argument<String>("network") ?: "",
                    call.argument<String>("passphrase") ?: "",
                ) { result.success(it) }
                "directLeave" -> {
                    direct.leave()
                    result.success(null)
                }
                "setMulticastLock" -> {
                    setMulticastLock(call.arguments == true)
                    result.success(null)
                }
                "askToResume" -> {
                    askToResume()
                    result.success(null)
                }
                "showWatching" -> {
                    askForNotifications()
                    Notifications.showWatching(this, call.arguments as String)
                    result.success(null)
                }
                "hideWatching" -> {
                    Notifications.cancel(this, Notifications.WATCHING_ID)
                    result.success(null)
                }
                "keepScreenOn" -> {
                    if (call.arguments == true) {
                        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    } else {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    }
                    result.success(null)
                }
                "sdkInt" -> result.success(Build.VERSION.SDK_INT)
                "pipSupported" -> result.success(pipSupported())
                "enterPip" -> {
                    val width = call.argument<Int>("width") ?: 16
                    val height = call.argument<Int>("height") ?: 9
                    result.success(enterPip(width, height))
                }
                "overlayAllowed" -> result.success(overlay.allowed())
                "requestOverlay" -> {
                    // Only the user can allow it, on Android's own page.
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        startActivity(
                            Intent(
                                Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                                Uri.parse("package:$packageName"),
                            ),
                        )
                    }
                    result.success(null)
                }
                "overlayShow" -> {
                    overlay.show()
                    result.success(overlay.allowed())
                }
                "overlayHide" -> {
                    overlay.hide()
                    result.success(null)
                }
                "overlayPoint" -> {
                    overlay.point(
                        call.argument<Double>("x") ?: 0.0,
                        call.argument<Double>("y") ?: 0.0,
                        call.argument<String>("label") ?: "",
                    )
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        handle(intent)
    }

    // A notification's button opened (or re-opened) the app.
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handle(intent)
    }

    private fun handle(intent: Intent?) {
        val action = when (intent?.action) {
            Notifications.ACTION_PIP -> "pip"
            Notifications.ACTION_RESUME -> "resume"
            else -> return
        }
        if (action == "resume") Notifications.cancel(this, Notifications.RESUME_ID)
        pendingAction = action
    }

    override fun onResume() {
        super.onResume()
        pendingAction?.let { channel?.invokeMethod("notificationAction", it) }
        pendingAction = null
    }

    private fun pipSupported(): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)

    private fun enterPip(width: Int, height: Int): Boolean {
        if (!pipSupported()) return false
        // Android only accepts shapes from 1:2.39 to 2.39:1.
        val ratio = (width.toDouble() / height).coerceIn(1 / 2.39, 2.39)
        val params = PictureInPictureParams.Builder()
            .setAspectRatio(Rational((ratio * 1000).toInt(), 1000))
            .build()
        return try {
            enterPictureInPictureMode(params)
        } catch (error: IllegalStateException) {
            false // not in front right now
        }
    }

    override fun onPictureInPictureModeChanged(active: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(active, newConfig)
        channel?.invokeMethod("pipChanged", active)
    }

    // After the lock screen ended the capture (record 0009): with "Display
    // over other apps" allowed, Android lets Screen come forward by itself to
    // ask again; otherwise a notification asks the user to tap.
    private fun askToResume() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M || Settings.canDrawOverlays(this)) {
            startActivity(
                Intent(this, MainActivity::class.java)
                    .setAction(Notifications.ACTION_RESUME)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            )
        } else {
            Notifications.showResume(this)
        }
    }

    // Asks for one permission; [answer] gets whether it is granted.
    private fun askFor(permission: String, answer: (Boolean) -> Unit) {
        if (checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED) {
            return answer(true)
        }
        permissionAnswer?.invoke(false) // an earlier request left unanswered
        permissionAnswer = answer
        requestPermissions(arrayOf(permission), PERMISSION_REQUEST)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != PERMISSION_REQUEST) return
        val granted = grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED
        permissionAnswer?.invoke(granted)
        permissionAnswer = null
    }

    // From Android 13 an app must ask before showing notifications. Without
    // it, everything still works; the notifications are just hidden.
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
        overlay.hide()
        ScreenCaptureService.events = null
        SoundCapture.stop()
        direct.stopHosting()
        direct.leave()
        ScreenCaptureService.stop(this)
        Notifications.cancel(this, Notifications.WATCHING_ID)
        super.onDestroy()
    }

    companion object {
        private const val PERMISSION_REQUEST = 7
    }
}
