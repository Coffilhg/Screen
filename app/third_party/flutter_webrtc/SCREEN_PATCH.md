# flutter_webrtc 1.7.0, as carried by Screen

This folder is flutter_webrtc 1.7.0 from pub.dev (MIT licence, see
`LICENSE` and `NOTICE`), unchanged except for the one change below. Left
out of the copy: its example app, and `third_party/downloads` and
`third_party/libwebrtc`, which its Windows and Linux builds download
themselves.

## The change

One option for `WebRTC.initialize` on Android:
`androidDisableNetworkMonitor: true` turns WebRTC's network monitor off
(`PeerConnectionFactory.Options.disableNetworkMonitor`). The plugin builds
WebRTC's factory itself and had no way to set it.

Why: with the monitor on, WebRTC ties every socket to a network Android
lists. Android lists no Wi-Fi Direct link, so the video could never use
one, and the link's interface name (`p2p-wlan0-0`) was even matched to the
Wi-Fi's. With it off, the video between two phones went over the direct
link at the full frame rate. Record
[0014](../../../docs/decisions/0014-carry-a-patched-flutter-webrtc.md)
has the measurements and what it costs.

The exact change is in `SCREEN_PATCH.diff`; every changed line in
`MethodCallHandlerImpl.java` is marked `SCREEN PATCH`.

## Updating flutter_webrtc

1. Replace this folder with the new version, leaving out the same parts.
2. Apply `SCREEN_PATCH.diff` again (or the same few lines by hand).
3. Check `SoundCapture.kt`, which reaches into the plugin (record 0011).
4. Test direct joins on phones, as record 0014 describes.
