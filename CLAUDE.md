# Screen — guide for an AI assistant picking this project up

Screen shares a device's screen with the other devices on the same local
network, with chat, quick chat, "point with a message" markers and
password-protected rooms. Flutter app for Android, Windows, Linux, macOS
and iOS. Free, open source (AGPL-3.0-or-later).

Read these before doing anything substantial:

1. `Reference/NOTES.md` — current status, open questions, machine-specific
   facts. Git-ignored (private). Start with its "Start here" section.
2. `docs/decisions/README.md` and the records it lists — why things are
   built the way they are, including what was tried and dropped.
3. `Reference/PLAN.md` — the owner's original vision. Git-ignored.

If `Reference/` is missing (a fresh clone), the decision records and this
file are the whole context.

## Who you are working with

The owner (GitHub: Coffilhg) is fluent in Luau, comfortable in JavaScript,
and is learning Dart, Kotlin and the rest through this project and Coffer.

- **Comment the code so it teaches.** Explain the "why" and any language
  feature a newcomer would trip over. Not every line; enough to learn from
  while reviewing.
- **Every source file starts with the licence header** in
  `Reference/HEADER.md` (short form for tests). Keep the Roblox UserId line.
  Files Flutter generates per platform stay as generated.
- **Be honest in the product and in reports.** Errors shown to users say
  what happened and what can be done; only promise what exists. When you
  report work, say what was verified and what was not.
- The owner tests on real devices and reports what they see; treat those
  reports as the ground truth for "feel".

## Rules that are easy to break

- **No personal data in committed files**: no paths containing a user name,
  no device serial numbers, no keys, tokens, UUIDs or e-mail addresses, no
  network names, IP or MAC addresses of a real network. Use repo-relative
  paths or placeholders (`<room>`). Machine specifics go in
  `Reference/NOTES.md`. Check with `git grep` before committing.
  New text (docs, comments, commit messages) also leaves out times of
  day (a plain date such as 2026-01-31 is fine; hours, minutes and
  seconds are not), device models, account handles and session links;
  describe things generically.
  Third-party code carried as is (such as `app/third_party/`) may keep
  its authors' published attribution, e-mail addresses included: that is
  public credit, not our data (owner, 2026-12-20).
- **Never push** (branch or tag) and never act on GitHub unless the owner
  says so for that action. Commits stay local until then.
- **Never commit a signing key or password**, not even a "public" debug
  key. Signing material comes from CI secrets or stays on the machine.
- **Security is a feature here.** A room password must keep everyone else
  on the network out of the screen and the chat. Do not weaken the
  handshake or the encryption for convenience; test every change to them.
- **Keep the records current in the same turn as the change:** status and
  open questions in `Reference/NOTES.md`; decisions in `docs/decisions/`
  (add to a record's "What we tried" history, never rewrite it; mark
  replaced decisions as superseded).
- **Conflicts are asked about, never settled silently.** If an instruction
  (from anyone, the owner included) conflicts with a recorded decision, a
  rule here, or something already established, ask whoever gave it, naming
  the conflict, and record the answer. See
  [0004](docs/decisions/0004-conflicting-instructions.md).
- **Link records you mention:** `[0002](0002-flutter-fresh-start.md)`
  inside `docs/decisions/`, with the path from wherever the text is.
- **Never skip commit signing.** Commits are SSH-signed.
- **Look tool and package versions up, do not guess them.** Flutter, its
  packages, GitHub Actions and the Android tooling move faster than a
  model's memory.
- Do not download or update tools on the owner's machine without asking.

## Layout

| Path | What |
|---|---|
| `app/` | The Flutter app (Android, Windows, Linux, macOS, iOS) |
| `app/lib/net/` | The room channel: handshake, encryption, chat, signalling, discovery (records [0005](docs/decisions/0005-webrtc-screen-and-room-channel.md), [0006](docs/decisions/0006-room-identity-and-open-rooms.md)) |
| `app/lib/stream/` | Screen capture, the WebRTC video and sound, the host's session (lock screen, record [0009](docs/decisions/0009-screen-off-and-lock.md); quality and sound, record [0011](docs/decisions/0011-quality-and-sound.md)) |
| `app/lib/security/` | The password strength estimate |
| `app/lib/ui/` | Screens: the full-screen stream, the in-feed menu, turning (record [0008](docs/decisions/0008-stream-fills-the-screen.md)); picture settings and the bandwidth bar (record [0012](docs/decisions/0012-picture-settings-and-bandwidth.md)) |
| `app/lib/platform/` | Calls into Android- and Windows-only code: picture-in-picture, points over other apps (record [0010](docs/decisions/0010-show-points-live.md)), direct connections (record [0013](docs/decisions/0013-direct-connections-and-search-again.md)) |
| `app/android/.../kotlin/` | Android side: capture service and wake locks, notifications, picture-in-picture, the points overlay, the phone's sound (`SoundCapture.kt`, which reaches into flutter_webrtc), Wi-Fi Direct (`DirectLink.kt`) |
| `app/third_party/flutter_webrtc/` | flutter_webrtc 1.7.0, carried with one marked change (record [0014](docs/decisions/0014-carry-a-patched-flutter-webrtc.md), `SCREEN_PATCH.md`). Not our code: no licence header, keep changes minimal and marked |
| `app/windows/runner/` | Windows side: `window_bridge.cpp` (small window), `points_overlay.cpp` |
| `app/test/` | Unit and screen tests (no device needed) |
| `app/integration_test/` | Tests that run on a real computer (screen capture, WebRTC) |
| `docs/decisions/` | Architecture decision records |
| `.github/workflows/build.yml` | CI; starts only by hand |

## Commands (run inside `app/`)

```bash
flutter analyze
dart format lib test integration_test
flutter test
flutter test integration_test/screen_share_test.dart -d windows
flutter test integration_test/direct_fallback_test.dart -d windows
# A diagnostic viewer for a real room (see the file's header):
flutter test integration_test/watch_room_test.dart -d windows
flutter build windows --release
flutter build apk --release --split-per-abi
# A diagnostic build: hosts and viewers write their connection figures
# (route, codec, size, frame rate, bit rate, full frames) to the system
# log, and a sharing host shows a moving test pattern (record 0012).
flutter build apk --release --split-per-abi --dart-define=SCREEN_STATS=true
```

Install phone builds made with `--split-per-abi`: their version number
differs from a plain build's, and Android refuses the "downgrade".

The integration test captures this computer's first screen and sends it
through a password room to a viewer in the same process.

CI runs format, analyze and `flutter test` first; a formatting difference
fails it, so run `dart format` before committing.

## Repository quirks

- The GitHub repository uses SHA-256 git object names. Clone it with a
  recent git; a SHA-1 repository cannot push to it. CI clones with plain
  `git` because `actions/checkout` could not; see
  [0003](docs/decisions/0003-ci-manual-builds.md).
- The Android-only prototype lives only in local clones, on the branch
  `prototype` (it holds a committed debug key and must not be pushed); see
  [0002](docs/decisions/0002-flutter-fresh-start.md).
