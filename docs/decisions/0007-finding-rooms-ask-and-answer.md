# 0007 — Finding rooms: broadcasts plus ask-and-answer

Status: Accepted (2026-12-13)

## Context

[0005](0005-webrtc-screen-and-room-channel.md) and
[0006](0006-room-identity-and-open-rooms.md) had hosts announce their room
once a second by UDP broadcast, and the room list listen for those
announcements.

The first test with two real devices on one home Wi-Fi (an Android phone
and a Windows computer) found that the computer never listed a room hosted
on the phone, while the phone listed the computer's rooms. Measured on
that network:

- Ping, TCP to the room port, and a test announcement sent *directly* from
  the phone to the computer all worked; the computer's app listed that
  test room at once. So the firewall, the app and the path were fine.
- Broadcasts from the computer reached the phone. Broadcasts from the
  phone never reached the computer.

Some routers treat broadcasts like this, so the app cannot rely on them in
one direction only.

## Decision

Rooms are found in two ways at once:

1. Hosts keep broadcasting their announcement once a second (port 47820).
2. The room list broadcasts a short question every two seconds (to port
   47822), from a socket of its own. Every host answers it with its
   announcement, sent directly to the device that asked.

The answer is the same announcement as before and is checked the same way:
the ID is computed from the key, nothing in it is trusted.

## Why

- On the tested network one broadcast direction and direct packets both
  ways worked. Question-and-answer needs only that: the viewer's question
  is a broadcast in the direction that worked, the answer is direct.
- Keeping the announcements means rooms still appear on networks where
  only the host's broadcasts get through.
- The question goes out from its own socket, not the shared listening port,
  so the answer always reaches the list, even on a device that hosts a room
  and shows the list at the same time.

## Consequences

- One more port (47822, UDP) that hosts listen on. Windows' firewall rule
  for the app covers it, as it is per program.
- On Android the host needs the multicast lock to hear questions; the home
  page holds it while the app is open.
- If a network blocks broadcasts in both directions, rooms can still only
  be joined by address.

## What we tried

- 2026-12-13: broadcasts only (records 0005, 0006). Failed one way on the
  owner's home network, as described above.
- 2026-12-13: broadcasts plus ask-and-answer. On the same devices and
  network the computer listed the phone's room within seconds, joined it
  with the password and showed its video; the reverse direction also
  worked.
- 2026-12-14: a second, low-end phone on the same network listed a
  computer's room only after about a minute (its Wi-Fi let the
  computer's broadcasts through only now and then, though Screen held the
  multicast lock), and its own broadcast questions never reached the
  computer. A direct test announcement from the computer appeared at
  once. Added: every four seconds the room list also asks each address of
  its local network directly (assumed /24, private ranges only; 253
  small packets), since direct packets work both ways.
- 2026-12-14: with the direct questions, the same low-end phone listed the
  computer's room about 4 seconds after Screen started (about a minute
  before).
