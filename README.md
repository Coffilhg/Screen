# Screen

Share your screen with the devices around you on the same Wi-Fi, and talk
about what is on it.

> Early development. Rooms, passwords, chat, pointing and screen sharing are
> written and tested on a computer, but have not been tried on phones yet.
> There is no release.

## What it does

- **Share a screen** with everyone in a room on the same local network. No
  internet, no account, no server in between. The screen travels as video
  (WebRTC, over UDP).
- **Picture settings:** the host picks the size (480p to full size, or any
  value) and frame rate (15 to 60 fps, or any value), or Auto, which picks
  each viewer's size from their bandwidth and keeps a balance, smooth
  motion or a sharp picture first. Viewers see the host's choice and what
  arrives in their menu.
- **Bandwidth bar:** the host sees, per viewer, what is sent against the
  estimated bandwidth ("4.3 / 5.0 Mbit/s, using 86%", Good / At the limit
  / Too much), in Mbit/s, kbit/s, MB/s or kB/s.
- **Sound:** viewers hear what the host's device plays, at full strength
  even with the host's own volume down (Android 10+ and Windows). On
  Android this needs the microphone permission, although the microphone
  is never opened. Viewers can switch the sound off in the menu.
- **Just the stream:** a room shows the shared screen as large as it fits,
  in its own shape. Hold the screen (or press M, or right-click, on a
  computer) for the menu: chat, quick chat, turning the stream, the small
  window, leaving.
- **Turn the stream** with two fingers or the menu's buttons, on your own
  device only, for example to fill an upright phone with a wide screen.
- **Point with a message:** tap a spot on the shared screen and a marker
  with your message appears there for everyone. With **"Show points live"**
  the host sees the markers over everything on their screen, outside
  Screen too (Android asks for permission to display over other apps).
- **Small window** (picture-in-picture): viewers keep watching, turned as
  they like; hosts keep the chat in view. Also from the notification. On
  Windows the window shrinks into a corner, on top of the others.
- **Direct connections** (Android 10+, being tried out): a host can let
  phones nearby join without the router (Wi-Fi Direct). They appear in
  the list marked Direct; the room's password still applies. So far the
  room and chat run over it, while the video from an Android 12 host
  still goes through the router.
- **Find rooms** on the network automatically (the reload button searches
  again at once), or join by typing the host's
  address.
- **Room IDs:** every room has an ID such as `KQWT-PMZA`, made from the
  room's own key. Check it with the host to be sure you joined the real
  room and not one pretending to be it. Only one room per name.
- **Password rooms:** a room can have a password. Without it, nobody on the
  same network can join, see the screen or read the chat. While typing a
  password, a bar shows roughly how hard it is to guess. Rooms without a
  password work too: anyone on the network can join them, but someone who
  only listens on the network still cannot read them.
- **Phones that lock:** a sharing phone keeps its screen on. If it is
  locked anyway, Android ends the sharing; viewers are told, and one tap
  after unlocking shares again in the same room.

| System | Share | Watch | Tried so far |
|---|---|---|---|
| Android (Samsung phones first) | Yes | Yes | Two phones (Android 16 and 12) with a Windows computer on one Wi-Fi |
| Windows | Yes | Yes | With those phones |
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
