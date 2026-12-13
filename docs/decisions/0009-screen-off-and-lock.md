# 0009 — When the host's phone screen turns off or locks

Status: Accepted (2026-12-13)

## Context

The owner found that turning a hosting phone's screen off and on again left
every viewer frozen on the last picture, for good, and asked for Screen to
survive it ("some kind of wakelock is needed").

Measured on the owner's phone (Android 16) with a diagnostic viewer
(`integration_test/watch_room_test.dart`) on a computer: about 60 frames a
second arrived; the moment the screen went off they dropped to none, and
none came after it was turned on again. The room channel stayed connected
the whole time. The phone's system log named the cause:

> Stopping MediaProjection due to reason: STOP_REASON_KEYGUARD

Newer Android versions end every screen capture when the lock screen
appears. That is a privacy rule of the system; no wake lock or permission
available to an ordinary app overrides it, and a new capture needs the
user's consent again (Android's "Share your screen?" dialog).

## Decision

1. **Keep the screen on while sharing.** The capture service holds a
   screen wake lock, so the phone does not time out into the lock screen
   while its owner shows something. It also holds a processor wake lock
   and a Wi-Fi lock, so the room and its connections stay up if the screen
   is turned off by hand. The sharing notification says the screen stays
   on.
2. **Tell viewers.** When the screen turns off, viewers see "The host's
   screen turned off …" over the stream; when the phone is unlocked and the
   capture has ended, "Paused: the host's phone locked …". The notice is a
   new room message (`Msg.status`); viewers who join meanwhile get it in
   their welcome.
3. **Share again in one tap, in the same room.** After unlocking, Screen
   asks for the screen again: it comes forward by itself if "Display over
   other apps" is allowed (record [0010](0010-show-points-live.md)),
   otherwise a notification "Sharing stopped when the screen locked" opens
   it. The host page also shows "Share again". The new capture replaces
   the old one inside every viewer's existing connection
   (`RTCRtpSender.replaceTrack`), so nobody joins again.
4. Whether the capture ended: on Android 15 and later it always does on the
   lock screen (assumed from the log above; seen on Android 16 only); on
   older versions the frames sent to a viewer tell (no new frames in 1.5 s
   after unlocking, while the screen changes).

## Why

- The freeze was the capture ending, not the network or the processor
  sleeping, so a wake lock alone could not have fixed it; but it prevents
  the most common way of getting there (the screen timing out).
- Replacing the track keeps every viewer's connection, password check and
  chat untouched.

## Consequences

- A sharing phone keeps its screen on and uses more battery.
- Turning the screen off by hand still ends the capture; one tap (and
  Android's consent) brings it back.
- Viewers see the last picture with the notice until sharing resumes.

## What we tried

- 2026-12-13: reproduced as described above, before any change.
- 2026-12-13: replacing the capture mid-stream checked on Windows in
  `integration_test/screen_share_test.dart`: the viewer kept receiving
  frames on the same connection.
- 2026-12-14: on the phone, turning the screen off showed viewers the
  notice at once. But Android's "user present" broadcast (sent when the
  lock screen goes) never reached the app: Android's own history showed
  it delivered to other apps, not to Screen's receiver, which did get
  "screen off". Screen now notices "screen on" instead and checks twice a
  second, for up to ten minutes, whether the lock screen is still up.
- 2026-12-14: the screen wake lock also kept a phone lit at its lock
  screen for as long as nobody unlocked it. It is now let go when the
  screen is turned off on purpose and taken again when sharing starts
  again; the processor and Wi-Fi locks stay for the whole room.
- 2026-12-14, not verified yet: the rest of the phone flow (after
  unlocking: viewers told "Paused", the "share again" notification, the
  new capture replacing the old in the same room). The test phone's lock
  screen needed its owner's unlock, which was not available then. The
  same replacement is verified on Windows.
