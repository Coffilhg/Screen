# Screen

Share your screen with the devices around you on the same Wi-Fi, and talk
about what is on it.

> Early development. This branch is a fresh start: the app is an empty
> Flutter project so far. None of the features below exist yet.

## What it is meant to do

- **Share a screen** with everyone in a room on the same local network. No
  internet, no account, no server in between.
- **Find rooms** on the network automatically.
- **Password rooms:** a room can have a password. Without it, nobody on the
  same network can join, see the screen or read the chat.
- **Chat** inside a room, with quick-chat phrases.
- **Point with a message:** tap a spot on the shared screen and a marker with
  your message appears at that spot for everyone.
- Runs on Android, Windows, Linux, macOS and iOS. Samsung phones come first.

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
