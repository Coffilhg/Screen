# Screen

Share your screen with the devices around you on the same Wi-Fi, and talk
about what is on it.

> Early development. Rooms, passwords, chat, pointing and screen sharing are
> written and tested on a computer, but have not been tried on phones yet.
> There is no release.

## What it does

- **Share a screen** with everyone in a room on the same local network. No
  internet, no account, no server in between. The screen travels as video
  (WebRTC).
- **Find rooms** on the network automatically, or join by typing the host's
  address.
- **Room IDs:** every room has an ID such as `KQWT-PMZA`, made from the
  room's own key. Check it with the host to be sure you joined the real
  room and not one pretending to be it. Only one room per name.
- **Password rooms:** a room can have a password. Without it, nobody on the
  same network can join, see the screen or read the chat. While typing a
  password, a bar shows roughly how hard it is to guess. Rooms without a
  password work too: anyone on the network can join them, but someone who
  only listens on the network still cannot read them.
- **Chat** inside a room, with quick-chat buttons.
- **Point with a message:** tap a spot on the shared screen and a marker
  with your message appears at that spot for everyone watching, and in the
  host's preview. (Markers on top of the host's real screen are not built
  yet.)

| System | Share | Watch | Tried so far |
|---|---|---|---|
| Android (Samsung phones first) | Yes | Yes | Sharing and watching with a Windows computer on one Wi-Fi work |
| Windows | Yes | Yes | Sharing and watching with an Android phone on one Wi-Fi work |
| Linux, macOS | Yes | Yes | Not built yet |
| iOS | Not yet | Join by address only | Not built yet |

## Repository layout

| Folder | What it is | Language |
|---|---|---|
| [`app/`](app) | The Screen app for Android, Windows, Linux, macOS and iOS | Dart (Flutter) |
| [`.github/workflows/`](.github/workflows) | Automated builds, started by hand | YAML |
| [`docs/decisions/`](docs/decisions) | Why things are built the way they are | Markdown |

## Building the app

Requires the [Flutter SDK](https://docs.flutter.dev/get-started/install)
(stable channel).

```bash
cd app
flutter pub get
flutter run -d windows
```

Replace `windows` with `linux`, `macos` or a connected Android device.

Builds for every platform can also be made on GitHub: Actions -> Build ->
Run workflow.

## License

Copyright © 2026 Coffilhg (Roblox UserId 517222346)

Screen is licensed under the
[GNU Affero General Public License v3.0 or later](LICENSE)
(`AGPL-3.0-or-later`).
