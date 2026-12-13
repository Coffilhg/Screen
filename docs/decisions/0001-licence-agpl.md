# 0001 — Licence: AGPL-3.0-or-later

Status: Accepted (2026-12-13)

## Context

Screen follows the same policies as the owner's other app, Coffer: free and
open source, with the same licence and the same notice in every source file.

## Decision

AGPL-3.0-or-later. Every source file we write carries the standard AGPL
notice and an `SPDX-License-Identifier: AGPL-3.0-or-later` line (a short form
in tests). Files that Flutter generates for each platform (runners, plugin
registrants, project files) are left as generated.

## Why

- The AGPL keeps every modified copy open, including one run as a network
  service. Screen is a network program (rooms other devices join), so the
  "network" clause of the AGPL actually applies to it.
- Flutter and the usual Flutter packages are permissive (MIT, BSD, Apache),
  which can be combined into an AGPL work. Each new dependency's licence is
  checked when it is added.

## Consequences

- Anyone who distributes a modified Screen, or runs one for others to use
  over a network, must publish their source.
- Headers say "or any later version"; a bare "v3.0" would be ambiguous.
