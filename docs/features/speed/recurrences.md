# Speed - recurrences

Symptoms and couplings that keep coming back. Keep each entry short and link
the rule it touches.

## "The dial toggles to my long-press speed"

The corner used to read `transientRate` directly, and the top long press used
`updateRate`, which also wrote `rateBeforeReset`. Both paths led to the
temporary speed being served as the dial's target. Fix the resolver AND the
memory writer; fixing either alone still leaks (SPD-1, SPD-2, SPD-3, SPD-4).

## "The temporary speed changed my Z memory"

Anything that calls `updateRate` with a temporary value rewrites
`rateBeforeReset`, so the desktop Z key (and now the dial corner) starts
restoring a speed the user never chose as a regular speed. Temporary paths must
use the no-memory setters (SPD-4, SPD-10).

## "The speed window does not follow my finger"

`transientRate` is only a remembered value; the backends read `rate`. A drag
that updates only `transientRate` moves the label but not the playback. Update
both in memory, flush once on release (SPD-8).

## "Vertical was a second value axis"

With dominant-axis locking, an upward flick changed the rate by 1.0 and a
sideways flick by 0.1. Users expected two rows they could choose between. The
vertical axis now selects a row; it must never carry a value change (SPD-12,
SPD-13).

## "Switching rows jumped the speed"

Reusing the gesture-start index after a row switch applies the old horizontal
delta to the new row and teleports the value. Re-anchor both axes on switch
(SPD-13).

## "A fresh install has a dead speed corner"

When no custom regular speed exists, Z semantics alone have nothing to restore.
The phone fallback uses `transientRate`; this is a deliberate, documented
tradeoff rather than a bug to remove (SPD-3, SPD-5).
