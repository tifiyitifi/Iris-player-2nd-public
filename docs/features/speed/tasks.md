# Speed - open work

## Accepted gaps

- **Dial fallback to transient speed**: with no remembered custom regular rate,
  the ring dial corner toggles 1.0x against the top-region transient speed. This
  is a deliberate tradeoff to keep a one-tap return to 1.0x on a device with no
  X/C keys. Disclosed in the in-app known-issues dialog (SPD-5).

## Follow-ups

- Consider a separate persistent "favourite speed" for phones so the fallback
  does not depend on the transient value at all.
- Consider a haptic pattern that distinguishes a row switch from a rate step.
