# 0004 — Instructions that conflict with what was decided are asked about

Status: Accepted (2026-12-13)

## Context

Decisions pile up in these records, in `CLAUDE.md` and in the owner's notes.
A new instruction (from the owner, a contributor, or an AI assistant's own
idea) can contradict one of them without anyone noticing: the newer wish is
followed, the older decision silently stops being true, and the records no
longer describe the app. Coffer learned this the hard way; Screen adopts its
rule from the start.

## Decision

Whoever works on Screen (person or AI assistant) and receives an instruction
that conflicts with a recorded decision, a rule in `CLAUDE.md`, or something
else already established:

1. Does not pick one side silently.
2. Asks the person who gave the instruction, naming the conflict: what was
   decided, where it is written, and how the new instruction differs.
3. Records the answer: the record concerned gets an entry in its history (or
   a new record supersedes it), so the next contributor sees what changed
   and why.

The same holds when the conflict is noticed only while working, and for
conflicts between two instructions of the same person.
