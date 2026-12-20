# 0012 — The host chooses the picture; Auto fits it to the bandwidth

Status: Accepted (2026-12-19); changes part of
[0011](0011-quality-and-sound.md) (the fixed 1920 cap and 8 Mbit/s ceiling)

## Context

The owner (2026-12-19) asked for:

- the host to pick the picture's size and frame rate: recommended presets
  and any typed value;
- an Auto option that stays at about 75-95% of the bandwidth, with the
  host choosing whether frame rate, sharpness, or a balance of both comes
  first;
- viewers to see in the menu what the host chose;
- the host to see the bandwidth: "X / Y Mbit/s (using Z% of the estimated
  bandwidth) STATUS" as a bar, with a choice of units (MB/s and so on) and
  a coloured status such as a green "Good" or a red "Too much".

## Decision

1. **Settings** (`app/lib/stream/stream_settings.dart`), in the host's menu
   (`app/lib/ui/picture_settings.dart`), applied to every viewer at once,
   remembered on the device for the next share, and sent to viewers over
   the room channel (message `picture`, also in the welcome):
   - size: Auto, 480p, 720p, 1080p, 1440p, full size, or a typed value
     (144-4320). "p" is the shorter side, as in video; never larger than
     the screen;
   - frame rate: Auto, 15, 24, 30, 60, or a typed value (1-120). A computer
     captures again at the new rate; a phone delivers frames as its screen
     changes, so only the video's limit changes;
   - with both on Auto, what to keep when the network cannot carry
     everything: Balanced (plans for 30 fps), Smooth (plans for the full
     frame rate, 60 in Auto) or Sharp (plans for 15 fps and lets frames
     drop).
2. **Auto picks the size per viewer from the bandwidth.** Each viewer has
   its own connection and WebRTC estimates each one's bandwidth. Screen
   picks the largest longer side from 1920, 1600, 1280, 960, 720, 540, 360
   whose picture fits in 85% of that estimate (the middle of the asked-for
   75-95%) at the planned frame rate, at about 0.06 bits per pixel per
   frame. It shrinks after two readings in a row (4 s) and grows one step
   at a time after three (6 s). If WebRTC still drops frames for the
   bandwidth (and sharpness does not come first), it steps down once more.
   A viewer on a slow link gets a smaller picture without changing it for
   the others.
3. **Only Screen resizes, in multiples of 8.** WebRTC is told to keep the
   size and drop frames instead (`maintain-resolution`; with both size and
   frame rate chosen, neither changes). Every size Screen sends has the
   screen's exact shape and sides in multiples of 8.
4. **Bit rates:** start at 4 Mbit/s (0011), never below 1 Mbit/s
   (`x-google-min-bitrate`), at most 20 Mbit/s. There is no cap tied to
   the estimate (see "What we tried").
5. **The host's bandwidth bar** (`BandwidthBars`), in the menu and on the
   sharing page: one bar per viewer, "name: X / Y unit (using Z% of the
   estimated bandwidth) Good". X is what goes to that viewer (video and
   sound); Y is WebRTC's estimate ("available outgoing bitrate"), the
   upper bound the network allows right now. Status: green Good (up to
   95%), orange At the limit (95-100%), red Too much (over 100%, or WebRTC
   had to slow the picture down for the bandwidth). Units: Mbit/s, kbit/s,
   MB/s, kB/s, remembered.
6. **Viewers' menu** shows the host's choice ("Size Auto · Frame rate Auto
   · smooth motion first") and what arrives ("432 × 960 at 30 fps, 1.1
   Mbit/s").
7. **Diagnostics:** builds made with `--dart-define=SCREEN_STATS=true` log
   each connection every two seconds and show a busy moving test pattern
   behind the host's room details, so bandwidth can be measured without
   another app.

## Questions the owner asked (2026-12-19)

- *"Send a full frame only every 1/6 s and differences in between?"* The
  video already works that way, only with full frames much rarer: H.264
  and VP8 send a full picture ("key frame") at the start and when a viewer
  loses data and asks for one; every other frame carries only what
  changed. Measured: 5 full frames out of 3,315. A full frame costs many
  times a difference frame, so one every 1/6 s would multiply the data for
  the same picture and make it worse on a busy network. Not done; the
  count is in the diagnostic figures (`full N of M`).
- *"Run a server on the host so it is not limited like local Wi-Fi?"* The
  host already is the server: its own room server and the video start on
  the host and go straight to each viewer. Local traffic is not throttled;
  the limit is the Wi-Fi radio itself, which every packet crosses (twice
  when both devices are on Wi-Fi: device to router, router to device). An
  internet server would add the trip out and back. What would help is a
  shorter path: Wi-Fi Direct or the host's hotspot (one radio hop, no
  router), 5 GHz instead of 2.4 GHz, or a cable for a computer viewer.
  Not built at first; the owner then asked for it (2026-12-20): Wi-Fi
  Direct between phones, record
  [0013](0013-direct-connections-and-search-again.md).

## What we tried

- 2026-12-19, first Auto: cap each viewer's video at 90% of WebRTC's
  estimate. With two viewers the estimate fell from 3 Mbit/s to 0.2 Mbit/s
  and stayed there; WebRTC learns there is more room only by sending more,
  so a cap under its own estimate let it only fall. Dropped. Measured
  before that, WebRTC's own aim was 79-89% of its estimate anyway.
- The same run was disturbed by the video app on the host phone being
  reinstalled and used by someone else meanwhile; later tests used the
  diagnostic test pattern on the second phone instead.
- 2026-12-19, measured on a busy home Wi-Fi (pings 25-500 ms, packets
  lost), test pattern from the second phone, the computer as viewer:
  - without a floor, WebRTC took the delays for congestion and fell to 0.2
    Mbit/s, one frame a second. With the 1 Mbit/s floor it held about 1
    Mbit/s;
  - WebRTC kept 864x1920 and dropped to 3 fps (balanced). With Auto's size
    steps: 432x960;
  - WebRTC's own resizing made 243x540 and then 192x427: the phone's
    hardware H.264 encoder refused the odd size, the build has no software
    H.264, and WebRTC switched to software VP8, which the phone could not
    keep up with. With only Screen resizing, in multiples of 8: hardware
    H.264 throughout, no encoder failures;
  - result on that network: Smooth 40-50 fps at 288x640-432x960; Balanced
    21-30 fps at 432x960 (it was 3-7 fps).
- The earlier fixed cap (longer side 1920, 0011) is now Auto's top step.

## Not verified

- The owner's phone hosting with these settings (it was busy with another
  app's work during the test); phone to phone with the second phone as
  viewer of this build; a computer host's recapture at a new frame rate.
- 60 fps from the owner's phone (the second phone reached 55).
