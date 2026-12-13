# 0011 — Stream quality on a local network, and the host's sound

Status: Proposed (2026-12-14), partly built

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

## Decision so far (built 2026-12-14, not yet measured on devices)

- Each viewer's video sender: degradation "balanced" (frames and sharpness
  traded evenly), up to 8 Mbit/s, 30 frames per second, full size.
- Windows hosts send the computer's sound.

## Planned

1. Measure first: `integration_test/watch_room_test.dart` logs frames;
   extend it with resolution, bit rate and the host's
   "qualityLimitationReason", on both phones and the computer.
2. Android sound: record the phone's sound with playback capture from the
   plugin's own capture session, and put it in place of the microphone's
   through the buffer hook; Opus in stereo at a music bit rate, with echo
   cancelling, noise suppression and gain control off. Both hooks are
   private to the plugin and its engine, so reaching them ties Screen to
   this exact plugin version (to be pinned), and the microphone is opened
   (Android shows its indicator) although its sound is replaced. Whether
   sound is captured with the host's volume at 0, and which apps refuse
   capture, to be checked on the phone.
3. Viewers: mute and volume in the menu.
