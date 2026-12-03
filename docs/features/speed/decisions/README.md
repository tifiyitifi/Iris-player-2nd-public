# Decisions - Speed

Append-only. A reversed decision keeps its text and gains a `Superseded by`
line. Decision numbers are never reused.

| ID | Decision | Status |
| --- | --- | --- |
| [0001](0001-dial-corner-target-and-transient-fallback.md) | The ring dial corner follows Z semantics with a transient fallback | accepted |
| [0002](0002-transient-never-rewrites-regular-memory.md) | Transient speed is live but never touches the regular restore memory | accepted |
| [0003](0003-two-horizontal-bars.md) | The dual-axis speed gesture becomes two horizontal bars | accepted |
| [0004](0004-keep-the-real-anchor-and-the-acting-axis.md) | A speed session keeps its real rate and its acting axis | accepted |
| [0005](0005-a-speed-session-drives-its-own-action.md) | A speed session drives only its own action | accepted |
