# 0005 — The screen travels as WebRTC video; the room channel carries everything else

Status: Accepted (2026-12-13); the handshake is extended by
[0006](0006-room-identity-and-open-rooms.md)

## Context

A shared screen has to reach every viewer in a room quickly, on every
platform, without the internet, and without anyone outside a password room
being able to see it. The Android prototype sent the screen as a stream of
JPEG pictures over its own TCP connection: simple, but heavy on Wi-Fi, and
every platform would need its own capture code.

Packages looked up on 2026-12-13 (pub.dev):

- `flutter_webrtc` 1.7.0 (published 2026-11-27), MIT licence. Video and data
  channels on Android, iOS, macOS, Windows and Linux. Screen capture on
  Android, macOS (ScreenCaptureKit), Windows and Linux; on iOS whole-screen
  capture needs a Broadcast Upload Extension and an App Group.
- `cryptography` 2.9.0, Apache-2.0 licence, pure Dart on every platform:
  PBKDF2, HMAC-SHA256, AES-GCM, X25519, Ed25519.

## Decision

1. **The screen is sent as WebRTC video** (`flutter_webrtc`): one peer
   connection from the host to each viewer, host offers, no STUN or TURN
   servers (the devices share a network).
2. **The room channel** is our own TCP connection to the host, as in the
   prototype. It carries the join handshake, chat, quick chat, "point with
   a message", the list of people, and the WebRTC signalling (offer,
   answer, network candidates).
3. **Password rooms** keep the prototype's handshake: a key derived from the
   password with PBKDF2 (random salt per room), a join proof by HMAC over
   fresh nonces from both sides (the password never crosses the network),
   then AES-256-GCM on every message with counter nonces, so a message
   cannot be read, changed, replayed, reordered or dropped unnoticed.
   Repeated wrong passwords from one address are locked out for a while.
4. **The video is bound to the password** because the WebRTC offer and
   answer travel only inside that encrypted channel. They contain the
   fingerprints of the encryption keys WebRTC uses for the video (DTLS),
   so a stranger on the network cannot put their own in and receive or
   inject the stream.
5. Crypto comes from the `cryptography` package; no algorithm is written
   by hand.

## Why

- WebRTC gives a real video codec (far less Wi-Fi than pictures), one
  capture API on Android and desktop, and encrypted media out of the box.
- Keeping chat and signalling on our own channel means one place where the
  password is checked, which tests can cover without devices.
- Data channels could carry chat too, but that would split the security
  between two mechanisms.

## Consequences and known limits

- **Open rooms are open.** Without a password nothing is authenticated: the
  room channel is plain text on the network, and an active attacker on the
  same network could sit in the middle. The video is still DTLS-encrypted
  against passive listening. This matches what an open room promises;
  encrypting open rooms against passive listeners (X25519) can be added
  later.
- **A fake host can test password guesses offline.** Someone who imitates
  a room and gets a viewer to join it receives a join proof and can try
  passwords against it on their own machine. PBKDF2 slows each guess; a
  long password is the real protection. A PAKE (a handshake that leaks
  nothing to guess against) would close this; no Dart package for one has
  been looked for yet.
- The host encodes the screen once per viewer. That is fine for a handful
  of viewers; many viewers would need a different layout.
- iOS starts as a viewer only. Sharing an iPhone's screen needs the
  broadcast extension and is a later step.
- Android 14 and later demand that screen capture runs in a foreground
  service of type `mediaProjection`. The package README does not describe
  this; it is to be checked when capture is built.
- That WebRTC connects with no ICE servers at all on a local network is
  expected but not yet tried on devices.

## What we tried

- 2026-12-13 (prototype, Android only): JPEG pictures over the room's TCP
  connection, with the same password handshake. The handshake and its six
  tests carry over; the picture stream does not. Never run on a phone.
- 2026-12-13: the owner accepted open rooms and asked for room IDs. Both
  known limits above are answered in
  [0006](0006-room-identity-and-open-rooms.md): every connection is now
  encrypted to the room's own key, and the ID shown in the list comes
  from that key.
- 2026-12-13: first end-to-end run, on a Windows computer: the screen
  captured with `flutter_webrtc`, sent through a password room to a viewer
  in the same process with no ICE servers, arrived as decoded video within
  a few seconds (`integration_test/screen_share_test.dart`). Same machine
  only; two devices on a real network are still untried.
- 2026-12-13: first run between two devices on a home Wi-Fi (an Android
  phone and a Windows computer), both directions: the video connected with
  no ICE servers. It showed a bug first: the viewer page subscribed to the
  signalling only after its video renderer was ready, so an offer sent
  right after joining was dropped and the video never started. The
  client now keeps signalling until its one listener arrives.
- 2026-12-19: the owner asked why TCP was used and asked for UDP for
  sound and video, TCP for chat and points. That was already the split:
  only the room channel is TCP; WebRTC's media went over UDP, measured on
  the devices (the route in use was "udp host"). WebRTC can also fall back
  to TCP routes, so those are now turned off and dropped from the
  signalling: sound and video are UDP only. See
  [0011](0011-quality-and-sound.md).
