# 0013 — Direct connections between phones; searching again by hand

Status: Accepted (2026-12-20); the video uses the direct link since
record [0014](0014-carry-a-patched-flutter-webrtc.md) (a patched
flutter_webrtc); before that it went through the router

## Context

Measured on a busy home Wi-Fi (record
[0012](0012-picture-settings-and-bandwidth.md)): pings of 25-500 ms and
lost packets limited the picture. The owner asked whether a server on the
host would help. The host already is the server; the limit is the Wi-Fi
radio, which every packet crosses twice when both devices use the router
(device to router, router to device). A shorter path helps: devices that
talk to each other directly. The owner chose to build that ("Build it",
2026-12-20), and asked for a button on the home page that searches for
rooms again, to speed the search up or at least to feel in control.

## Decision

1. **Search again** (the home page's reload button): forgets the list,
   looks at the device's networks again (it may have joined another one),
   asks every room at once (broadcast and each neighbour directly, record
   [0007](0007-finding-rooms-ask-and-answer.md)), and restarts the search
   for phones nearby. A thin bar shows the search for three seconds, long
   enough for rooms to answer (they announce every second).
2. **Direct connections over Wi-Fi Direct**, Android 10 and newer:
   - the host turns on "Direct connection for phones nearby" in the
     sharing menu (remembered for the next share). Its phone makes a Wi-Fi
     Direct group (its own small network, named `DIRECT-xy-Screen`) and
     advertises the room on it with Wi-Fi Direct's service discovery: the
     room's name, host, key, port, whether it has a password, and the
     group's name and passphrase;
   - a viewer taps "Find phones nearby" (Android asks for the "nearby
     devices" permission; Android 12 and older call it location and need
     location turned on). Rooms found appear in the list marked Direct.
     Joining one joins the group with that name and passphrase, without a
     prompt on the host, then joins the room at the host's address on the
     group as for any room;
   - the host's announcement on the network (record
     [0007](0007-finding-rooms-ask-and-answer.md)) also carries the
     group's name and passphrase while direct is on, so a phone on the
     same Wi-Fi offers the Direct room even when Wi-Fi Direct's own advert
     does not reach it (it did not, in the test);
   - the viewer's video first tries only routes on the group's network;
     if that does not connect within 8 seconds, it tries the router's too
     and says so ("The video goes through the router … The chat stays on
     the direct connection");
   - leaving the room leaves the group; stopping the share ends it.
3. **Security is unchanged.** Anyone nearby can read the advert and join
   the group, as anyone on a home network can reach a room. The room's key
   is still checked against the advert's (record
   [0006](0006-room-identity-and-open-rooms.md)), so a fake advert gets
   nothing, and a password room still needs the password.
4. Computers and iPhones keep using the network: Wi-Fi Direct is built
   only for Android here.

## What we tried

- 2026-12-20, on the second test phone (Android 12) as host: with
  location off, Android refused to start the group ("Wi-Fi refused");
  with location on, the group started at 192.168.49.1 and the room was
  advertised. Hosting on Android 12 and older therefore also requires
  location on, and the app says so.
- When Android closes Screen by force, its group stays up. Screen now
  removes its own leftover group (only names ending in `-Screen`) when it
  starts. Measured: with location on, the leftover was removed at once;
  with location off on Android 12, Android hides the group from apps and
  it stays until location is turned on or Wi-Fi restarts.
- First try at the viewer side failed for an outside reason: the owner's
  phone, the only other Android phone, was being used by another agent
  at the time (its app was reinstalled and brought to the front
  mid-test).
- 2026-12-20, with the owner's phone (Android 16) as viewer and the
  second phone (Android 12) as host, both also on the home Wi-Fi:
  - Wi-Fi Direct's advert did not reach the viewer within 20 seconds.
    The room's details in the network announcement made the Direct room
    appear at once;
  - the host looking for devices (to stay findable) made joining fail:
    while it searched, its radio missed the viewer's request ("no
    response"). Dropped; joining then worked in about 4 seconds, and the
    room (password, chat) ran over the direct link;
  - the video did not: WebRTC on the Android 12 host offered no route on
    its group owner's interface, which Android does not list as a
    network. Two WebRTC switches were tried
    (`WebRTC-AndroidNetworkMonitor-IsAdapterAvailable/Disabled/`, then
    also `WebRTC-BindUsingInterfaceName/Enabled/`): the route then
    appeared, but WebRTC could not open a socket on it ("UDP socket
    creation failed"). Both switches were dropped again (they also widen
    WebRTC to other interfaces, such as mobile data). The viewer side
    (Android 16) had no such trouble with its own interface;
  - hence the fallback to the router after 8 seconds, checked on a
    computer (`integration_test/direct_fallback_test.dart`: a "direct
    network" that does not exist; the video arrived after the wait).
  - The second phone uses the router's 2.4 GHz band, which explains its
    low figures in record 0012; the direct group used the same channel.
- 2026-12-20, the other way round: the owner's phone (Android 16) as host
  with direct on, the second phone (Android 12) as viewer. Both shared the
  host's test pattern at a fixed 720p and 30 fps (diagnostic build,
  record 0012):
  - the Direct room appeared at once (from the network announcement);
    joining took about 6 seconds, and the room ran over the direct link;
  - the video again did not use it. The byte counters showed the video on
    both phones' router link and only the room's few kilobytes on the
    direct one. The video arrived after the 8-second wait, so the
    fallback works on phones too. So an Android 12 phone fails on the
    direct link both as host and as viewer; the Android 16 phone had no
    trouble as viewer, and was not tried with another newer phone as
    host (only one was available);
  - with the direct link up and the video through the router, the viewer
    averaged 13 fps (40 of 53 two-second readings under 15). Through the
    router alone, right after, it averaged 22 fps (7 of 26 under 15).
    Wi-Fi varies from minute to minute, but the gap suggests that keeping
    a direct link up costs the radio time the video needs;
  - found and fixed: after a failed direct start (location off on
    Android 12), "Search again" did not check again, so the location
    warning stayed after location was turned on. It now checks again;
    seen on the second phone.
- 2026-12-20, two phones on Android 13 or newer: a third phone (Android
  15) as host with direct on, the owner's phone (Android 16) as viewer,
  same test pattern at 720p and 30 fps:
  - the Direct room appeared and joining worked, as before; the video
    again went through the router (byte counters as above);
  - WebRTC's own log showed why, on both phones. It listed the direct
    link's network (`p2p-wlan0-0`), but the route it gathered there
    carried the Wi-Fi's address. WebRTC on Android ties each socket to a
    network Android knows, looks that network up by interface name, and
    accepts a name that merely contains another one: `p2p-wlan0-0`
    contains `wlan0`, so the direct link's sockets were tied to the
    Wi-Fi. (The Android 12 phone's interface, `p2p0`, matched nothing,
    hence no route at all there.)
  - tried: `WebRTC-BindUsingInterfaceName/Disabled/` with
    `WebRTC-AndroidNetworkMonitor-IsAdapterAvailable/Disabled/`, set
    through `PeerConnectionFactory.initializeFieldTrials` right after
    flutter_webrtc's own start. WebRTC then found no Android network for
    the direct link and refused to open sockets on it ("UDP socket
    creation failed"); on the host the Wi-Fi's sockets failed at first
    too. Removed again, never kept;
  - so WebRTC on Android uses only networks Android lists, and Android
    listed no Wi-Fi Direct link on any phone tried (Android 12, 15, 16).
    WebRTC has an option that drops this tie
    (`PeerConnectionFactory.Options.disableNetworkMonitor`), but
    flutter_webrtc 1.7.0 builds WebRTC's factory itself and offers no
    way to set it: using it needs a changed copy of the plugin;
  - frame rates at the viewer: direct joined with the video through the
    router, 17 fps on average over 171 two-second readings (87 under
    15); with the switches above (video still through the router), 29
    fps over 35 readings (none under 15). Wi-Fi varies and the second
    run was much shorter, so this only hints that the extra, broken
    routes cost something;
  - this pair used VP8 decoded in software, where the earlier pairs used
    H.264 in hardware; not looked into yet.
- 2026-12-20, the same pair with a changed flutter_webrtc (a local copy,
  for this test only, with `options.disableNetworkMonitor = true` where
  the plugin builds WebRTC's factory):
  - the video went over the direct link: about 16 MB in 10 seconds on
    the viewer's direct interface, a few kilobytes on its Wi-Fi. It
    started without the 8-second wait;
  - over a minute: 29 fps on average (1 of 45 readings under 15), no
    packets lost; the host's bandwidth estimate rose to about 34 Mbit/s,
    so it sent at Screen's ceiling of 20 Mbit/s. Through the router the
    same phones managed 17 fps and 1-3 Mbit/s;
  - the host encoded VP8 in hardware; the viewer decoded it in software
    (the VP8 question above);
  - not checked with the change: the normal path through the router
    (the owner's phone was needed by another agent), computers, and
    what turning WebRTC's network monitor off costs elsewhere (it no
    longer follows Android's network changes, such as Wi-Fi to mobile
    data). The change was removed again; keeping it means carrying a
    changed copy of the plugin.

## Not verified

- Video over Wi-Fi Direct with the released app: no pairing carried it
  (Android 12, 15 and 16 tried). With a changed flutter_webrtc it did,
  much faster than the router, on one pair (Android 15 host, Android 16
  viewer); the router path, the Android 12 phone and computers were not
  checked with that change.
- The reload button on a computer (tested by a unit test; seen on both
  phones' home pages).
- The video over the direct link with the released app: now carried by
  record [0014](0014-carry-a-patched-flutter-webrtc.md).
