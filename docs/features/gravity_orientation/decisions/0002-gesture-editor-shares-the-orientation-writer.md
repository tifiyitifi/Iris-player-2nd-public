# 0002 - The gesture-region editor shares the single orientation writer

- Status: accepted
- Date: 2026-11-28

## Context

The gesture-region editor temporarily forces landscape for the left/right-side
profiles. It used to do that with a direct `SystemChrome.setPreferredOrientations`
call and restored with `DeviceOrientation.values`.

`Activity.requestedOrientation` is last-one-wins. With the gravity switch ON the
funnel had installed `SENSOR_*`; the editor's write replaced it with
`USER_LANDSCAPE`, and the restore replaced that with `FULL_USER`. Neither write
changed `runtimeOrientation` or `followGravityOrientation`, so the `useOrientation`
effect never re-ran and the sensor mode stayed lost until the next setting change.

The same restore also downgraded a `portrait`/`landscape` preference to
`FULL_USER` when the switch was OFF, so the editor could break the axis lock
without gravity being involved at all.

## Decision

- Both the temporary force and the restore go through `AppOrientationApplier`.
- The force resolves the `landscape` axis, keeping the current gravity source;
  the restore re-resolves the live `runtimeOrientation` and
  `followGravityOrientation`.
- The sensor request is Android-only: no other platform has the
  `iris/orientation` channel, so they keep the legacy `SystemChrome` request.
- The `useOrientation` cleanup uses the same funnel for the same reason.

## Consequences

- The "exactly one orientation writer" invariant holds for the editor too.
- Opening and closing a side-profile editor no longer changes the effective
  orientation source.
- Desktop and iOS behaviour is unchanged (legacy requests only).

## Rejected

- **Keep the direct `SystemChrome` calls and re-apply afterwards**: still two
  writers, and a race between the restore and the re-apply decides the result.
- **Store a temporary override that `useOrientation` observes**: more state to
  reset on every exit path (pop, swipe-back, crash) than the write is worth.
