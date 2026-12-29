# 0015 — Android release builds are signed with our own key from CI

Status: Accepted (2026-12-28). Replaces the signing part of
[0003](0003-ci-manual-builds.md).

## Context

Until now every APK was signed with Flutter's public debug key, so anyone
could build an "update" that a phone would accept. The owner made a
release key (PKCS12, alias `screen`), keeps it on an offline drive, and
added it to GitHub as environment secrets of an environment named
`AndroidKeystore`: `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`,
`ANDROID_KEY_ALIAS` and `ANDROID_KEY_PASSWORD`. Environment secrets are
readable only by jobs that name the environment, and the environment can
be limited to protected branches.

## Decision

- The Android CI job names the `AndroidKeystore` environment. It writes the
  key to the runner's temporary folder (outside the clone), builds with
  its path and passwords in `SCREEN_KEYSTORE_PATH`,
  `SCREEN_KEYSTORE_PASSWORD`, `SCREEN_KEY_ALIAS` and `SCREEN_KEY_PASSWORD`,
  and deletes the file in a step that always runs.
- A missing secret stops the job. CI never falls back to the debug key, and
  a step checks with `apksigner` that no APK is debug-signed and prints the
  key's public fingerprint.
- `app/android/app/build.gradle.kts` uses the release key only when all
  four variables are set; without them (a local build) it signs with the
  debug key and says so in the build output.
- The key and its passwords never enter the repository; `.jks` and
  `.keystore` files are git-ignored.

## Consequences

- A phone with a debug-signed Screen must uninstall it (losing its saved
  name and settings) before installing a CI build, and the other way round.
- If the environment is limited to protected branches, the Android job
  only runs from those branches.
- Losing the key means no more updates for installed copies: the offline
  copy is the only backup.

## What we tried

- 2026-12-28: a local build with a throwaway key in the four variables was
  signed with that key; without them it was signed with the debug key and
  printed the warning. The CI steps have not run on GitHub yet.
- 2026-12-29, the first run on GitHub: the signing key was written and
  the APKs built (about 5 minutes), then "Check the signatures" failed
  within a second without printing anything. It had shown only two
  filtered lines of apksigner's answer, so its error was hidden; it also
  took whichever build-tools sorted last on the runner. Locally, APKs
  signed with a throwaway key verified with build-tools 36.0.0. The step
  now uses 36.0.0 (the newest installed only if it is missing), prints
  apksigner's whole answer on any failure, and was run locally the way
  the runner does on three cases: own key (passes, prints the
  fingerprint), a damaged APK (fails with apksigner's reason), the debug
  key (fails). Why the first run failed is not known yet; the next run
  will say.
