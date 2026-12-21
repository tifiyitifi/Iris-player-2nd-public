# 0047 - An explicit release drops the resident engine

- Date: 2026-12-18
- Status: accepted
- Private history: working tree (2026-12-18)
- Superseded by: none

## Context

E made the secondary engine resident for the session: once built it is never
released, because rebuilding the native player is the black flash. The
residency latch only reads `enabled || keepWarm || resident`.

The 副音 menu still offers 「彻底关闭后台 (释放资源)」, whose action
(`releaseResources`) disables the run and turns the warm preference off, and
whose ARB text and doc comments promise released native resources. With the
latch, both flags off is not enough: the engine stays, and the menu then offers
「重新开启副音支持」 for an engine that was never closed. The promise and the
behaviour disagreed.

## Decision

- `BackgroundPlaybackState.engineReleaseSeq` (session-only, never persisted)
  is the release signal; `BackgroundPlaybackStore.releaseEngine` bumps it.
- `releaseResources` keeps its order (disable, warm off) and then bumps the
  signal.
- The runtime memoizes its `BgEngineResidency` on that sequence, so a release
  starts a fresh latch: with both flags off nothing is wanted, the engine is
  disposed by the scope's own cleanup, and the next enable builds a fresh one.
- The menu keeps toggling on the warm preference: after a real release the
  preference is the honest state, and re-enabling rebuilds the engine.

## Consequences

- The menu's release entry now performs the release it names; the next enable
  pays the construction once.
- Ordinary disable still keeps the engine (no flash on re-enable); only the
  explicit entry drops it.
- A backend switch still recreates the engine as before.

## Rejected alternatives

- Changing the menu text to match the latch: the user asked for the release to
  be real, and a menu that cannot release is the worse contract.
- Releasing on every disable: it reintroduces the black flash the residency
  exists to remove.
- Reusing `bgRunSeq`: it is bumped by restarts and new foreground media, which
  must not drop the engine.
