# 0057 - A projected scrub never drives the foreground transport

- Status: accepted
- Date: 2026-12-19
- Extends: 0051, 0056

## Context

While the parked projection is displayed, a scrub surface's SEEK belongs to
副音 (0051) but its pause/resume still went to the surrounding `MediaPlayer` -
the foreground. A drag therefore stopped the video the user was watching for
a seek it never received, and the release could resume it against the
user's own pause.

## Decision

A scrub surface that displays the parked projection does not touch the
foreground transport at all: no pause on start, no resume on release or
cancel. The ring dial, the linear slider and the circle slider share the
rule.

## Consequences

- Adjusting 副音 from a projected dial leaves the video playing.
- The projected commit still lands through the lock target.
