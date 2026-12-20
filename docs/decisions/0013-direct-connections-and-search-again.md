# 0013 — Direct connections between phones; searching again by hand

Status: Accepted (2026-12-20); the viewer side is built but not yet tried
on a phone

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
   - the viewer's video then uses only routes on the group's network, so
     it does not fall back to the router when both phones are on it too;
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
- The viewer side could not be tried: the owner's phone, the only other
  Android phone, was being used by another agent at the time (its app was
  reinstalled and brought to the front mid-test).

## Not verified

- A phone joining a direct room, and whether direct is faster than the
  router on the owner's network.
- The reload button on a computer (tested by a unit test; seen on both
  phones' home pages).
