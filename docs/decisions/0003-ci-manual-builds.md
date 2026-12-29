# 0003 — CI: builds start by hand, one job per platform, cloned with plain git

Status: Accepted (2026-12-13)

## Context

GitHub Actions builds the app. The repository is private, so build minutes
are limited, and Windows machines cost more minutes than Linux ones. The
repository on GitHub uses SHA-256 git object names.

## Decision

- The workflow runs only when started by hand (Actions -> Build -> Run
  workflow), never on a push. Same shape as Coffer's.
- A cheap "check" job (format, analysis, tests) runs first and gates the
  builds. Each platform is its own job with its own tick box.
- A "Make a release" tick box (off by default) builds every platform and,
  only once all succeeded, creates the tag and one GitHub pre-release. The
  form takes a version (empty means the one in `app/pubspec.yaml`, without
  the build number; a typed one must match it) and an optional alias that
  names the release. The tag is `v` plus the version. Before anything is
  built, the run stops if that tag, a release of that name, or the alias
  is already taken.
- Every job clones the repository with plain `git`, not with
  `actions/checkout`.

## Why

- Building on every push spends minutes on commits nobody needs a build of.
- With separate jobs, "Re-run failed jobs" rebuilds only the failed one.
- `actions/checkout` failed to fetch this SHA-256 repository in the
  prototype's CI; plain `git` of the runner handles it.

## Consequences

- A broken workflow is only found when someone runs it.
- Action versions go stale; look the current major versions up, do not
  guess them.
- macOS and iOS jobs are left out while the repository is private: macOS
  machines cost far more build minutes than Linux ones.
- Superseded by [0015](0015-android-release-signing.md) (2026-12-28):
  Android builds were signed with Flutter's debug key until the project had
  its own key. Installing a build signed with another key requires
  uninstalling first.

## What we tried

- 2026-12-13 (prototype): `actions/checkout` could not clone the SHA-256
  repository; a step with plain `git clone` worked.
- 2026-12-28: signing moved to the project's own key from environment
  secrets; see [0015](0015-android-release-signing.md).
- 2026-12-29, for the first public beta: asked whether builds should now
  run on every push, the owner kept them by hand; releases start with the
  workflow's release tag. The Flutter version is pinned
  (`flutter-version`) to the one every local test used, so a release
  builds what was tested. macOS and iOS stay out even though public
  repositories build for free: nothing can be tried on Apple devices yet.
- 2026-12-29, the same day: the owner named that first release an alpha,
  not a beta: version 0.1.0-alpha.1, release tag `v0.1.0-alpha.1`.
- 2026-12-29: the owner asked for the release to be a tick box of its own.
  Before, typing a tag was the only switch, and a run with the field left
  empty built everything but quietly skipped the release. Now "Make a
  release" turns it on, and the tag comes from the app's version unless
  one is typed.
- 2026-12-29, the same day: the owner asked for the form to take the
  version and an optional alias, and for the run to check first that
  neither is taken. A typed version must match `app/pubspec.yaml`, since
  the builds show that one. Tested locally with a stand-in for `gh`, not
  yet on GitHub.
