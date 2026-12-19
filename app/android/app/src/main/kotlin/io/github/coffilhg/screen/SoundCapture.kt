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
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioPlaybackCaptureConfiguration
import android.media.AudioRecord
import android.media.projection.MediaProjection
import android.os.Build
import android.os.Process
import com.cloudwebrtc.webrtc.FlutterWebRTCPlugin
import org.webrtc.audio.JavaAudioDeviceModule
import java.nio.ByteBuffer

// The phone's own sound, for viewers (record 0011).
//
// Android can hand an app what other apps are playing ("playback capture",
// Android 10 and later), using the same screen-sharing permission the
// picture uses. It is taken before the volume is applied, so viewers hear
// it at full strength even with the phone turned down to nothing, as a
// screen recording does.
//
// flutter_webrtc only knows how to send the microphone, so this goes in
// sideways:
// - WebRTC's recorder is told not to open the microphone at all
//   (`setAudioRecordEnabled(false)`, a switch the WebRTC build has for
//   exactly this). It then hands out 10 ms of silence at a time.
// - Before each 10 ms goes out, WebRTC calls a "buffer callback", which
//   we fill with the playback capture instead. The callback can only be
//   set when the recorder is built, inside flutter_webrtc, so it is set
//   here by reflection (reaching into a private field).
// - The screen-sharing session (MediaProjection) is also private to
//   flutter_webrtc and is found the same way.
// Reflection depends on flutter_webrtc's insides, which is why its version
// is pinned exactly in pubspec.yaml. If a name changes, `prepare` returns
// false and sharing goes on without sound.
//
// Android still requires the microphone permission for playback capture,
// even though the microphone itself is never opened.
object SoundCapture {
    // The screen-sharing session to take the sound from; null when not
    // sharing. Written by the main thread, read by WebRTC's audio thread.
    @Volatile
    private var projection: MediaProjection? = null

    // Everything below is guarded by `lock`: the audio thread reads, the
    // main thread may stop.
    private val lock = Any()
    private var record: AudioRecord? = null
    private var recordFor: MediaProjection? = null
    private var recordRate = 0
    private var recordChannels = 0

    // A session whose capture could not be opened (it may have ended);
    // not retried every 10 ms.
    private var failedFor: MediaProjection? = null
    private var hooked = false

    // "Nothing was read", kept apart from AudioRecord's own error codes.
    private const val NOTHING = Int.MIN_VALUE

    /**
     * Points WebRTC's sound at the playback capture of the current screen
     * share. Call after each screen capture starts and before the sound
     * track is made. Returns whether sound can be sent.
     */
    fun prepare(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return false
        val module = FlutterWebRTCPlugin.sharedSingleton?.audioDeviceModule ?: return false
        return try {
            if (!hooked) {
                // `audioInput` is public, but its class is not, so Kotlin
                // cannot name it; reflection reads it as a plain object.
                val recorder = JavaAudioDeviceModule::class.java
                    .getField("audioInput").get(module) ?: return false
                val callback = JavaAudioDeviceModule.AudioBufferCallback {
                        buffer, format, channels, rate, _, time ->
                    fill(buffer, format, channels, rate)
                    time
                }
                recorder.javaClass.getDeclaredField("audioBufferCallback").apply {
                    isAccessible = true
                    set(recorder, callback)
                }
                module.setAudioRecordEnabled(false) // never the microphone
                hooked = true
            }
            val found = newestProjection()
            projection = found
            found != null
        } catch (error: ReflectiveOperationException) {
            false
        } catch (error: RuntimeException) {
            false
        }
    }

    /** Sharing stopped: no more sound, and the capture is closed. */
    fun stop() {
        projection = null
        synchronized(lock) { release() }
    }

    // Runs on WebRTC's audio thread every 10 ms. `buffer` holds 10 ms of
    // 16-bit samples, already silent; this overwrites it with the phone's
    // sound. It must also take about 10 ms, because nothing else paces
    // the thread once the microphone is off.
    private fun fill(buffer: ByteBuffer, format: Int, channels: Int, rate: Int) {
        val current = projection
        val read = synchronized(lock) {
            if (current == null || format != AudioFormat.ENCODING_PCM_16BIT) {
                release()
                NOTHING
            } else {
                // READ_BLOCKING waits until the whole 10 ms has arrived.
                recordFor(current, rate, channels)
                    ?.read(buffer, buffer.capacity(), AudioRecord.READ_BLOCKING)
                    ?: NOTHING
            }
        }
        if (read < 0) {
            // An error means the session has most likely ended: close the
            // capture and do not reopen it for this session.
            if (read != NOTHING) {
                synchronized(lock) {
                    failedFor = recordFor
                    release()
                }
            }
            // Nothing captured: the silence goes out instead, on time.
            Thread.sleep(10)
        }
    }

    // The open capture for this session and format, opening it if needed.
    @SuppressLint("MissingPermission") // granted through flutter_webrtc's prompt
    private fun recordFor(current: MediaProjection, rate: Int, channels: Int): AudioRecord? {
        val existing = record
        if (existing != null && recordFor === current &&
            recordRate == rate && recordChannels == channels
        ) {
            return existing
        }
        release()
        if (failedFor === current || Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return null
        val mask = if (channels == 2) AudioFormat.CHANNEL_IN_STEREO else AudioFormat.CHANNEL_IN_MONO
        return try {
            // What can be captured: media, games and unlabeled sound.
            // Calls, alarms and notifications are kept out by Android, and
            // apps can opt out of being captured at all.
            val config = AudioPlaybackCaptureConfiguration.Builder(current)
                .addMatchingUsage(AudioAttributes.USAGE_MEDIA)
                .addMatchingUsage(AudioAttributes.USAGE_GAME)
                .addMatchingUsage(AudioAttributes.USAGE_UNKNOWN)
                .excludeUid(Process.myUid()) // never Screen's own sound
                .build()
            val audioFormat = AudioFormat.Builder()
                .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                .setSampleRate(rate)
                .setChannelMask(mask)
                .build()
            val tenMs = rate / 100 * channels * 2
            val size = maxOf(AudioRecord.getMinBufferSize(rate, mask, AudioFormat.ENCODING_PCM_16BIT), tenMs * 8)
            val opened = AudioRecord.Builder()
                .setAudioFormat(audioFormat)
                .setAudioPlaybackCaptureConfig(config)
                .setBufferSizeInBytes(size)
                .build()
            if (opened.state != AudioRecord.STATE_INITIALIZED) {
                opened.release()
                failedFor = current
                return null
            }
            opened.startRecording()
            record = opened
            recordFor = current
            recordRate = rate
            recordChannels = channels
            opened
        } catch (error: RuntimeException) {
            // Refused (no permission) or the session already ended.
            failedFor = current
            null
        }
    }

    private fun release() {
        record?.let {
            try {
                it.stop()
            } catch (error: IllegalStateException) {
                // Already stopped; releasing is all that is left.
            }
            it.release()
        }
        record = null
        recordFor = null
    }

    // flutter_webrtc keeps each screen capture's session in a private
    // field, four objects deep. After the lock screen ended a capture, a
    // new one is started before the old one is stopped, so for a moment
    // there are two: the one not used yet is the new one.
    private fun newestProjection(): MediaProjection? {
        val plugin = FlutterWebRTCPlugin.sharedSingleton ?: return null
        val handler = field(plugin, "methodCallHandler") ?: return null
        val media = field(handler, "getUserMediaImpl") ?: return null
        val capturers = field(media, "mVideoCapturers") as? Map<*, *> ?: return null
        val sessions = capturers.values.mapNotNull { info ->
            val capturer = info?.let { field(it, "capturer") } ?: return@mapNotNull null
            field(capturer, "mediaProjection") as? MediaProjection
        }
        return sessions.firstOrNull { it !== projection } ?: sessions.firstOrNull()
    }

    // Reads a field by name, also from parent classes; null if missing.
    private fun field(owner: Any, name: String): Any? {
        var type: Class<*>? = owner.javaClass
        while (type != null) {
            try {
                return type.getDeclaredField(name).apply { isAccessible = true }.get(owner)
            } catch (error: NoSuchFieldException) {
                type = type.superclass
            }
        }
        return null
    }
}
