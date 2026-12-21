# 0005 - Durations in prose carry units

- Status: accepted
- Date: 2026-12-07
- Supersedes: none

## Context

The guard window was rendered with `formatDurationHms`, the media-timeline
helper. Ten minutes became `10:00`, and the sheet read "after a double tap,
single taps are ignored for 10:00". In prose a colon duration is a clock time:
"10:00" is read as ten o'clock, not as a length. The guide label and the editor
cell badge had the same shape.

## Decision

- Prose and badges render a duration through `formatDurationHuman`, which
  always carries a unit (`10 分钟`, `10 min`, `1 小时 5 分`).
- Zero-valued units are omitted; the largest meaningful units are kept in
  order. Units come from ARB messages (`duration_*`), never from concatenating
  translated fragments.
- `formatDurationHms` stays for media positions and segment readouts, where a
  timeline shape is correct and expected.

## Consequences

- "after 10:00" can no longer be misread as a time of day.
- A new duration shape needs an ARB entry in both languages.
- The wheels still show their own h/m/s unit labels; only the surrounding copy
  changed.

## Rejected

- **Keeping `mm:ss` and adding "minutes" in parentheses**: redundant and still
  clock-shaped.
- **Rounding to the nearest unit**: the hint must describe the window that was
  actually saved.
