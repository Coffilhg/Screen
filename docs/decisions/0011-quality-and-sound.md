# 0011 — Stream quality on a local network, and the host's sound

Status: Accepted (2026-12-19); the fixed size cap and 8 Mbit/s ceiling are
changed by [0012](0012-picture-settings-and-bandwidth.md)

## Context

The owner (2026-12-14): viewers get poor quality and frame rate although
the host is a high-end phone; and the host's sound must reach viewers too,
even with the host's own volume at 0.

Found in flutter_webrtc 1.7.0 (the plugin's source):

- Android screen capture is fixed at 30 frames per second at the full
  screen size, as a "screencast" source, which WebRTC by default keeps
  sharp by dropping frames, with a bit rate capped for the internet.
- Android screen capture returns no sound at all. The phone's sound can
  only be recorded with the same screen-capture session ("playback
  capture", Android 10+, needs the microphone permission), and the plugin
  keeps that session private. Its audio engine records only the
  microphone; the engine has a hook to replace recorded sound
  (`JavaAudioDeviceModule.AudioBufferCallback`), but the plugin does not
  set it.
- Windows: the plugin captures the computer's sound ("loopback") when the
  screen is captured with `audio: true`.

## Decision

Measured with `integration_test/watch_room_test.dart` (a viewer on the
computer that logs the route, codec, size, frame rate, bit rate and sound
level every second) and a host built with `--dart-define=SCREEN_STATS=true`
(the same figures from the sending side in the system log). The host was
the owner's phone (Android 16) on home Wi-Fi, sharing the entire screen
while a video app played full screen; the viewer was the Windows computer.

1. **Sound and video go over UDP only.** They already did; WebRTC's TCP
   fallback routes are now turned off (`tcpCandidatePolicy`, understood on
   Android) and dropped from the signalling on every platform
   (`isTcpCandidate` in `app/lib/stream/sdp.dart`). The room channel stays
   TCP: chat and points must arrive whole and in order.
2. **Video settings for a local network** (`host_streaming.dart`):
   - degradation "balanced": frames and sharpness traded evenly;
   - up to 8 Mbit/s and 30 frames per second;
   - start at 4 Mbit/s (`x-google-start-bitrate` in the viewer's answer)
     instead of WebRTC's 0.3 Mbit/s, which gave about ten blurry seconds;
   - the picture's longer side at most 1920 pixels (`maxSide`). Wi-Fi
     carried 3-6 Mbit/s (WebRTC's own estimate), thin for the phone's
     1080x2340: frames dropped at every scene change. At 886x1920 the same
     content ran at a steady 30 frames per second at 4-5 Mbit/s, and 1920
     is also where cheaper phones' hardware decoders often stop. The size
     is read from WebRTC's figures for the capture, so a computer's 4K
     screen is scaled the same way.
   The phone encodes H.264 in hardware; the computer decodes it with
   FFmpeg. Neither side reported a processor or bandwidth limit.
3. **Android hosts send what the phone plays** (`SoundCapture.kt`):
   - Android's playback capture (Android 10+) from the screen-sharing
     session flutter_webrtc already holds, found by reflection;
   - fed to WebRTC through its recorder's buffer hook, also set by
     reflection, with the WebRTC build's own switch that keeps the
     microphone closed (`setAudioRecordEnabled(false)`): the microphone is
     never opened. Android still asks for the microphone permission,
     which playback capture requires (as for other screen-sharing apps).
     Refused, sharing goes on without sound and the host menu says why;
   - the capture is taken before the volume: measured, the level viewers
     received stayed the same after the phone's media volume went to 0.
     It also kept working with Screen in the background;
   - Android lets media, games and unlabeled sound be captured; calls,
     alarms and notifications are not, and apps can opt out;
   - the reflection ties Screen to flutter_webrtc 1.7.0, so the version is
     pinned exactly, and the app compiles against the same WebRTC library
     (`compileOnly`, `android/app/build.gradle.kts`).
4. **Windows hosts send the computer's sound** (flutter_webrtc's process
   loopback, everything except Screen itself). Verified only on one
   computer, by the integration test: a sound track reaches the viewer.
   Whether it stays at full strength with the computer's volume at 0 is
   not measured.
5. **Sound as media, not a call.** flutter_webrtc's call handling is
   switched off on Android (it took the audio focus, which would pause the
   very video being shared, and would play viewers' sound through the
   earpiece): sound plays as media, on the media volume. Opus is asked for
   in stereo at 128 kbit/s, and the voice-call processing (echo and noise
   cancelling, gain control) is off, so music keeps its loudness.
6. **Viewers can switch the sound off** in the menu.
7. **Android hosts offer HEVC (H.265) first** (`_preferHevc` in
   `host_streaming.dart`). It needs about half the data of H.264 for the
   same picture. Only the order of the offered formats changes: a viewer
   that cannot take HEVC answers with H.264, as the Windows viewer does.
   Computers keep WebRTC's own order, because only phones were measured.

## What we tried

- 2026-12-14: first tuning (balanced, 8 Mbit/s, 30 fps) and Windows sound,
  built but not measured.
- 2026-12-19, measured on the devices:
  - before the start bit rate: 0.35 Mbit/s for about nine seconds, then
    2.5-3 Mbit/s;
  - full size (1080x2340) with a video playing: 30 fps most of the time,
    3-4 Mbit/s, but down to 2-13 fps at scene changes;
  - capped at 886x1920: a steady 30 fps at 4-5 Mbit/s;
  - sound: about 128 kbit/s, real levels throughout, unchanged at media
    volume 0, also with Screen in the background.
- 2026-12-19, later: the host can now choose the size and frame rate, and
  Auto picks each viewer's size from their bandwidth (1920 is its top
  step), with a 1 Mbit/s floor and a 20 Mbit/s ceiling; see
  [0012](0012-picture-settings-and-bandwidth.md).
- 2026-12-28/29, codecs and two WebRTC switches, measured phone to phone
  (the owner's Android 16 phone hosting a moving test pattern, the
  Android 12 phone watching, both on a busy 2.4 GHz Wi-Fi with 8-12
  devices; rounds of 110 s, frames counted as the viewer showed them):
  - H.264: 3-11 frames shown per second over seven rounds, with the
    network swinging more between rounds than any switch changed;
  - HEVC: 27 and 14.5 frames per second in two rounds, encoded and
    decoded in hardware on both phones. Kept (item 7);
  - AV1 and VP9: the low-end phone decodes both in software (dav1d,
    libvpx), and the one round of each, on a network that had got much
    worse, showed under 1 frame per second. Not used;
  - `zeroPlayoutDelay` (show frames as soon as decoded, as TailRemote
    does): the viewer held frames 70-90 ms instead of 300-1000 ms while
    they flowed, but its rounds stalled more. `enableWARP` (faster
    connecting, video marked high priority on Wi-Fi): no clear change.
    Neither is turned on;
  - a Windows viewer of an Android host offering HEVC first got H.264
    and played at 30 frames per second.
- 2026-12-29, paired: H.264 and HEVC rounds taking turns, on the same
  phones and Wi-Fi with only 6 quiet devices on it. Frames shown per
  second over each 110 s round: H.264 10.1, 2.4, 6.7, 12.5, 6.2 (mean
  7.6); HEVC 9.2, 22.3, 0, 10.6, 23.6 (mean 13.1). While frames flowed,
  HEVC ran at 17-24 frames per second against H.264's 10-13. One HEVC
  round never showed a picture: the connection came up, then its route
  dropped within seconds and no video arrived; no H.264 round did that.
  With one such round, it is not known whether HEVC caused it.
- 2026-12-29, paired again with a mid-range Android 15 phone watching
  (hardware H.264 and HEVC decoders), the same host and quiet network,
  rounds in the order H.264, HEVC, HEVC, H.264, H.264, HEVC: H.264 14.9,
  12.4, 16.0 frames shown per second (mean 14.4); HEVC 27.5, 27.4, 27.7
  (mean 27.5), never under 15 in any second. Both used about 1 Mbit/s and
  lost almost nothing, so the difference is the format, not the network.
  All six rounds showed a picture. This supports item 7; the low-end
  phone's weaker figures (and its one round without a picture) look like
  that phone and its Wi-Fi, not HEVC.
- Planned and dropped: replacing the microphone's sound while it records
  (the indicator would show, and the microphone would really be open).
  The WebRTC build's switch to keep it closed made that unnecessary.

## Not verified

- HEVC from a phone to iOS and macOS viewers (they may take it), and
  phones whose hardware HEVC encoder misbehaves; why one HEVC round to the
  low-end phone never showed a picture (none did with the mid-range one).

- The second (low-end) phone as a viewer of this build; phone to phone.
- Windows sound at volume 0; sound from Linux and macOS hosts (not built).
- Resuming after the lock screen with sound (the code swaps the sound
  track along with the picture).
