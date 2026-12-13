# 0008 — The stream fills the screen; everything else is in the in-feed menu

Status: Accepted (2026-12-13)

## Context

The first screens put the shared screen and the chat side by side (or one
above the other on a phone), with the room's details above the video. The
owner's direction (2026-12-13), inspired by Coffer's feed
(its record 0018):

- The stream takes up the whole screen at all times, keeping its shape:
  scaled until it touches two opposite edges ("contain"), black elsewhere.
- Hold the screen (or press M on a computer) to open an in-feed menu with
  the chat, quick chat, turning the stream, and leaving the room.
- Two fingers turn the stream, and menu buttons turn it, as in Coffer; the
  turn is the viewer's own and changes nothing for others.
- One room at a time. Inside a room there is no list of other rooms;
  leaving is done through the menu.
- A setting for the host, "Show points live", draws the points people make
  on top of whatever is on the host's screen, outside the app, with the
  permissions that needs.
- Picture-in-picture: a viewer's window shows the stream turned as they
  chose; a host's window shows the room's chat. It can also be opened from
  the notification.

## Decision

- **Viewer page:** only the stream, drawn with "contain" in a
  `TurnedFit` (the same as Coffer's), black around it. Tapping the stream
  still points at a spot (with an optional message). Points appear on the
  stream for a few seconds, turned with it.
- **Host page:** the room's name, ID and who is watching, with the latest
  chat lines over it, and the same ways to open the menu. Not the host's
  own screen: see "What we tried".
- **In-feed menu:** a modal bottom sheet, opened by holding the screen, by
  the M key or the right mouse button on a computer, and by Back on
  Android (Back never leaves a room). It opens over half the screen and
  can be pulled to 85%. Contents: the room's name, ID and lock; who is in
  it; the chat with its quick phrases and the message box; turning
  (a quarter left, a quarter right, back as it comes); picture-in-picture
  where the system has it; for hosts the address and port, "Show points
  live" and Stop sharing; for viewers Leave the room.
- **Turning:** two fingers turn the stream freely and it settles on the
  nearest quarter when they let go (Coffer's `TwistDetector` and spring);
  the menu buttons and R / Shift+R swing it the same way. A tap on a
  turned stream points at the right spot of the original picture, and
  markers are drawn turned with the stream.
- **One room at a time:** inside a room there is no way back to the list
  except leaving (Back opens the menu instead).
- **Picture-in-picture:** a button in the menu and one in the
  notification ("In the room …" for viewers, "Sharing your screen" for
  hosts). Android: the system's own window (shapes from 1:2.39 to
  2.39:1). A viewer's window shows the stream as turned on that device; a
  host's shows the chat, upright, since their own screen is right there.
  Windows has no such window for apps: the app's window shrinks into the
  bottom right corner, on top of other windows, with a button and Esc to
  grow back. Linux and macOS: not built yet (no button).
- **Viewers' phones keep their screen on** while in a room.

## Why

- A shared screen is the point of the app; on a phone the side-by-side
  layout left it small.
- Holding and M are what Coffer uses, so both apps behave alike.

## Consequences

- The chat is out of sight until the menu is opened. New lines show for a
  few seconds over the stream (bottom left, the last three) so they are
  not missed. A hint "Hold the screen for the menu" (or "Press M or
  right-click") shows for five seconds when a room opens.
- Back on Android opens the menu instead of leaving, so leaving a room
  always takes two steps.

## What we tried

- 2026-12-14, first build on the devices (an Android 16 phone, an Android
  12 phone, a Windows computer):
  - The host page first showed the host's own captured screen, full size.
    On the phone being shared that is a picture of the screen containing
    itself, endlessly; it looked frozen (the hint stayed "on screen" long
    after it was gone, kept alive by the capture of itself). The host page
    now shows the room's details instead.
  - Worked on the phones and the computer: the stream filling the screen
    in its own shape; holding the screen, the right mouse button and M
    opening the menu; Back opening the menu instead of leaving; Leave the
    room; turning a quarter from the menu (a wide computer screen then
    filled the upright phone); the viewer's small window on Android,
    turned as chosen; the host's chat window on Windows, and growing back.
  - The notification's "Small window" button brought Screen forward but
    did not open the small window: the request reached the app a moment
    before Android counted it as in front, and Android refused. The
    request now waits until the app is fully resumed; after that the
    button opened the small window on the Android 12 phone.
  - The hint and the chat lines started again when the window shrank and
    grew back (the stream view was rebuilt); the view is now kept.
