# 0002 - Arm the guard on the confirmed double tap

- Status: accepted
- Date: 2026-12-06
- Supersedes: none

## Context

The region engine dispatches the double-tap action from `onDoubleTapDown`, on
the second press-down, before Flutter has confirmed the gesture. That is a
documented accepted limitation for the action itself: a second press that is
later cancelled still performs the action once.

Arming the ten-minute single-tap lock at the same moment would amplify that
limitation: a cancelled second press would lock a whole region for ten minutes
without any double tap having happened.

## Decision

Keep action dispatch on `onDoubleTapDown` (do not change the existing known
limitation), but arm the guard on `onDoubleTap`, which Flutter only calls after
the double tap is confirmed. `onDoubleTapCancel` clears the pending region.

## Consequences

- A cancelled double tap can still perform its action once, but never starts the
  lock.
- The first tap that Flutter delivered as a single tap (the misfire that
  motivated the feature) is not retroactively undone; it arms the guard for the
  next attempts, which is what the user asked for.
- Two callbacks now exist in the shared `Gesture` object; the classic engine
  leaves them null.

## Rejected

- **Arm on `onDoubleTapDown`**: immediately consistent with action dispatch, but
  a preempted second press would lock the region for the full window.
- **Move action dispatch to `onDoubleTap`**: would change the existing action
  timing (and remove the known limitation) far beyond this feature's scope.
