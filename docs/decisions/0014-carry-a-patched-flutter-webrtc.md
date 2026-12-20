# 0014 — Carry a patched flutter_webrtc

Status: Accepted (2026-12-20)

## Context

Record [0013](0013-direct-connections-and-search-again.md) found why the
video never used a Wi-Fi Direct link: WebRTC on Android ties every
socket to a network Android lists, and Android lists no Wi-Fi Direct
link. WebRTC can drop that tie
(`PeerConnectionFactory.Options.disableNetworkMonitor`), but flutter_webrtc
builds WebRTC's factory itself and offers no way to set it. A test with a
changed local copy carried the video over the direct link between an
Android 15 host and an Android 16 viewer at 29 fps with no losses and
about 34 Mbit/s available, against 17 fps and 1-3 Mbit/s through the
router. The owner chose to keep it ("Carry the patch", 2026-12-20) and to
test it with the Android 12 phone.

## Decision

1. flutter_webrtc 1.7.0 is carried in `app/third_party/flutter_webrtc`
   (MIT licence, its `LICENSE` and `NOTICE` kept) and used as a path
   dependency. Left out: its example app, and the libwebrtc downloads its
   Windows and Linux builds fetch themselves (git-ignored).
2. One change, marked `SCREEN PATCH` in `MethodCallHandlerImpl.java` and
   kept as `SCREEN_PATCH.diff`: a `WebRTC.initialize` option,
   `androidDisableNetworkMonitor`, that sets `disableNetworkMonitor`.
   Without the option the plugin behaves as before.
3. Screen turns the option on (`lib/main.dart`), so on Android WebRTC no
   longer ties sockets to Android's networks.
4. Updating flutter_webrtc means replacing the folder and applying the
   change again (`third_party/flutter_webrtc/SCREEN_PATCH.md`), and
   checking `SoundCapture.kt` (record
   [0011](0011-quality-and-sound.md)).

Cost: WebRTC no longer follows Android's network changes (for example
Wi-Fi to mobile data in the middle of a share), and the plugin must be
updated by hand.

## What we tried

- 2026-12-20, with the carried copy, the Android 12 phone as host with
  direct on and the owner's phone (Android 16) as viewer:
  - the video went over the direct link (byte counters: about 1.1 MB in
    10 seconds on the viewer's direct interface, nothing on its Wi-Fi);
  - but the Android 12 phone's own estimate stayed at Screen's floor of
    1 Mbit/s, so Auto sent 432x960; the viewer averaged 19 fps (8 of 36
    readings under 15);
  - the same pair through the router, right after: 27 fps on average
    (none under 15) at about 1 Mbit/s. So with this low-end phone (on
    the router's 2.4 GHz band) the direct link brings no gain; its radio
    seems to be the limit.
- The normal path through the router works with the change (above, and
  on Android 15 and 16 earlier in record 0013).
- The Windows screen-sharing test (`integration_test/screen_share_test.dart`)
  passes with the carried copy.
- The Android 12 phone as viewer of the owner's phone could not join the
  direct network at all: Android's Wi-Fi Direct reported "4-Way Handshake
  failed - pre-shared key may be incorrect", twice, also after searching
  again. The same pair joined earlier the same day (record 0013), so this
  is not caused by this change (it fails before WebRTC is involved); not
  explained yet. The failed join also returned to the home page without
  saying anything: a bug.

## Not verified

- Why the Android 12 phone's direct join failed, and the silent failure.
- Linux and macOS builds with the carried copy (not built here).
- Behaviour when a phone switches networks during a share.
