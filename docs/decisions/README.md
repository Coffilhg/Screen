# Architecture decisions

Why Screen is built the way it is. Each file records one decision: what the
problem was, what was tried, what was chosen, and what that costs. The point
is that nobody (including us, later) has to rediscover a dead end.

| # | Decision | Status |
|---|---|---|
| [0001](0001-licence-agpl.md) | AGPL-3.0-or-later | Accepted |
| [0002](0002-flutter-fresh-start.md) | Flutter for every platform; a fresh start after the Android prototype | Accepted |
| [0003](0003-ci-manual-builds.md) | CI: builds start by hand, one job per platform, cloned with plain git | Accepted |
| [0004](0004-conflicting-instructions.md) | Instructions that conflict with what was decided are asked about | Accepted |
| [0005](0005-webrtc-screen-and-room-channel.md) | The screen travels as WebRTC video; the room channel carries everything else | Accepted; handshake extended by 0006 |
| [0006](0006-room-identity-and-open-rooms.md) | Every room has a key and an ID; open rooms stay, with a nudge towards a password | Accepted |
| [0007](0007-finding-rooms-ask-and-answer.md) | Finding rooms: broadcasts plus ask-and-answer | Accepted |
| [0008](0008-stream-fills-the-screen.md) | The stream fills the screen; everything else is in the in-feed menu | Accepted |
| [0009](0009-screen-off-and-lock.md) | When the host's phone screen turns off or locks | Accepted |
| [0010](0010-show-points-live.md) | "Show points live": points drawn over everything on the host's screen | Accepted |
| [0011](0011-quality-and-sound.md) | Stream quality on a local network, and the host's sound | Accepted; sizes and bit rates changed by 0012 |
| [0012](0012-picture-settings-and-bandwidth.md) | The host chooses the picture; Auto fits it to the bandwidth | Accepted |
| [0013](0013-direct-connections-and-search-again.md) | Direct connections between phones (Wi-Fi Direct); searching again by hand | Accepted; video over it needs record 0014 |
| [0014](0014-carry-a-patched-flutter-webrtc.md) | Carry a patched flutter_webrtc so the video can use a direct link | Accepted |
| [0015](0015-android-release-signing.md) | Android release builds are signed with our own key from CI | Accepted |

## Adding or changing a decision

- New decision: copy the shape of an existing file, take the next number,
  add a row above.
- A decision that is replaced is not deleted. Set its status to
  "Superseded by 00NN" and write the new one; the old reasoning stays
  readable.
- Refer to another record as a link, as in this table:
  `[0001](0001-licence-agpl.md)`.
- An instruction that conflicts with a recorded decision is asked about
  before anything is changed, and the answer is recorded; see
  [0004](0004-conflicting-instructions.md).
- When a decision is refined, add to its "What we tried" history instead of
  rewriting it. The failed attempts are the most valuable part.
- Write measurements with the device type and build type they came from. A
  number from a debug build on one phone is not a general truth.
- No personal data: no paths containing a user name, no keys or tokens, no
  UUIDs, no device serial numbers or models, no network names or addresses
  of a real network. Use paths relative to the repository or placeholders
  such as `<room>`.
