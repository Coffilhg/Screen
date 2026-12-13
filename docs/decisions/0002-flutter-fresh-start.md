# 0002 — Flutter for every platform; a fresh start after the Android prototype

Status: Accepted (2026-12-13)

## Context

The first version was an Android-only app (Kotlin, Jetpack Compose) built in
one session: screen sharing over Wi-Fi with chat, quick chat, "point with a
message" markers and password rooms. Its protocol tests passed and CI built
signed APKs, but it never ran on a phone. The owner then asked for the app
to run on several platforms, like Coffer, under the same policies.

## Decision

- The app is written in Flutter (Dart), in `app/`, with Android, Windows,
  Linux, macOS and iOS targets. Samsung phones stay the main target.
- `main` starts from scratch (an orphan branch). The prototype stays on its
  own branch, untouched, as a reference to port from.

## Why

- One code base for every platform, as in Coffer, so the owner works with
  one language and one set of tools across both projects.
- Starting over instead of converting keeps the new history clean of the
  prototype's choices that do not carry over (Compose UI, Gradle-only CI, a
  committed public signing key).

## What carries over

- The design of the room protocol: a key derived from the room password
  with PBKDF2, a join proof by HMAC so the password never crosses the
  network, AES-GCM for everything after joining, lockout after repeated
  wrong passwords, and rejection of tampered or replayed messages.
- Discovery by UDP broadcast on the local network.
- The features listed in the README.

## Open

- How the screen itself travels (a video stream such as WebRTC, or our own
  stream of pictures) is not decided yet. It gets its own record.
- Which platforms can share their screen, and which only view.
