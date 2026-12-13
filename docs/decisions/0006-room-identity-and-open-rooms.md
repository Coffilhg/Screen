# 0006 — Every room has a key and an ID; open rooms stay, with a nudge towards a password

Status: Accepted (2026-12-13)

## Context

[0005](0005-webrtc-screen-and-room-channel.md) left two known limits:

1. Open rooms were plain text on the network.
2. A fake room could collect a viewer's join proof and test password
   guesses against it offline. Worse, someone in the middle could pass the
   real room's messages through and collect the proof the same way.

The owner's answers (2026-12-13):

- Open rooms are fine. The app says plainly that a password is always
  better than none, and shows a bar that fills as the typed password gets
  stronger: red (weak), orange, green (good), blue (strong). Well-known
  passwords such as `admin` or `password123` count as weak.
- Each room gets a unique ID of a few random letters, shown in the room
  list next to its name, and only one room per name. Whoever checks the ID
  with the host cannot be fooled by a fake room.

## Decision

1. **A room's ID comes from its key.** Each room makes a fresh X25519 key
   pair when it opens. The ID is 8 letters (shown as `ABCD-EFGH`) taken
   from a deliberately slow hash (PBKDF2, 50,000 rounds) of the public key.
   The room list computes the ID itself from the announced key; it never
   trusts an ID a room claims.
2. **Every connection is encrypted to that key**, open rooms included. The
   viewer makes a one-time key pair and combines it with the room's public
   key (X25519). Only the real holder of the room's key can read what the
   viewer sends next, so the password proof never reaches a fake room or a
   go-between. Before sending anything, the viewer checks that the key in
   the handshake is the one it picked from the list (or matches an ID the
   user typed).
3. **Password rooms add the password on top:** the join proof travels
   inside that encrypted channel, and after it the key changes to one that
   also depends on the password, so the host proves it knows the password
   too.
4. **One room per name:** the app refuses to open a room under a name it
   sees in use on the network, and the room list warns when two rooms
   share a name ("check the ID with the host").
5. **Open rooms are allowed.** Choosing no password shows the warning that
   anyone on the network can then watch and chat.
6. **Password strength** is estimated on the device: a list of well-known
   passwords and words (also with letters swapped for look-alike digits
   and symbols), runs like `aaaa`, `1234` or `qwerty`, years, and the size
   of the character set. No password is sent anywhere to be checked.

## Why

- An announced ID on its own could simply be copied by a fake room. Tying
  the ID to a key, and the handshake to that key, makes copying useless.
- The ID is 8 letters rather than the 6 first suggested because a fake room
  could try to make a key whose ID happens to match. Estimate, not
  measured: with 6 letters and this slow hash, one high-end graphics card
  might find a match in under an hour, which is about as long as a room
  lives; with 8 letters it would take weeks. The length is one constant
  (`RoomCrypto.idLength`) if that trade-off should change.
- Encrypting open rooms costs almost nothing once every room has a key.

## Consequences and known limits

- **Only those who check the ID are protected from a fake room.** A viewer
  who joins a fake room with a different ID and types the password gives
  that room a proof to guess against. The list's same-name warning and the
  ID next to every name are there to make the check easy.
- An open room still lets in anyone on the network; that is what open
  means. It is now unreadable to someone who only listens.
- A modified app can ignore the one-room-per-name rule. The warning in the
  list and the ID cover that case.
- Computing an ID takes a fraction of a second per room, once, when a room
  first appears in the list.
- The strength bar is an estimate. A password can score well and still be
  guessable by someone who knows its owner.

## What we tried

- 2026-12-13: the owner first suggested IDs of about 6 letters. 8 were
  chosen for the reason above; the owner agreed to keep 8.
