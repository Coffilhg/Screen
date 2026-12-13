# 0010 — "Show points live": points drawn over everything on the host's screen

Status: Accepted (2026-12-13)

## Context

Points ("point with a message") showed only inside Screen: on the viewers'
streams, in the host's preview and in the chat. But a host shares their
screen to show other apps, so they would not see the points where they
matter. The owner asked for an option "Show points live" that uses the
permissions needed to draw the points while the host is outside the app.

## Decision

- A switch in the host's in-feed menu, off by default.
- **Android:** a window of type "application overlay" covering the whole
  physical screen (status and navigation bars included, so a point lands
  where it was made on the captured picture). It cannot be touched or
  focused: every touch goes through to the apps below. It needs the
  "Display over other apps" permission, which only the user can grant, on
  Android's own settings page; Screen explains why and opens that page,
  and switches the overlay on when the user comes back with it allowed.
- **Windows:** a borderless, always-on-top, click-through layered window
  over the shared screen, drawn with GDI+. No permission is needed. With
  several screens, the shared screen's place in the list is taken to be
  its place in Windows' list of monitors (not checked with two monitors).
- **Linux, macOS:** not built yet; the switch is greyed out and says so.
- Checked on Windows (2026-12-14): a point made on a phone appeared over
  the computer's screen, outside Screen's window, at the spot tapped on
  the phone's picture of it. Not yet checked on Android (needs the
  permission, which only the phone's owner can grant).
- Markers look the same as in the app (an amber ring and the person's name
  and message) and fade after 8 seconds.

## Consequences

- The overlay is drawn on the host's screen, so it is captured too:
  viewers see each point twice in the same place (their own marker and the
  captured one), which looks like one.
- With the overlay permission, Android also lets Screen bring itself
  forward to ask for the screen again after a lock (record
  [0009](0009-screen-off-and-lock.md)).
