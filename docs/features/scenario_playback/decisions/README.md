# Playback Scenario queue order - decision records

| ID | Title | Status |
| --- | --- | --- |
| 0001 | Keep the queue order across override playback | accepted |
| 0002 | Custom order is a PlaybackOrder plus a per-row placement | accepted |
| 0003 | Drop zones: 35% vertical append strip, 35/30/35 horizontal bands | accepted |
| 0004 | The custom order refuses the persisted derived index | accepted |
| 0005 | Switching to the custom order drops the old generation | accepted |
| 0006 | A share row opens with its UNC head restored | accepted |
| 0007 | The player address must stay a real UNC path | accepted |
| 0008 | An append must report how the queue changed | accepted |
| 0009 | A head/tail append stacks the newest batch first (supersedes 0002's block sort) | accepted |
| 0010 | An append reveals the end it landed on | accepted |
| 0011 | A custom queue is a block sequence the index can store (supersedes 0004/0005) | accepted |
| 0012 | A generation is published whole, or not at all | accepted |
| 0013 | The VM element permutation is confined to an append block | accepted |
| 0014 | A re-pin is a new append action | accepted |
| 0015 | An append batch is explicit and transferable | accepted |
| 0016 | A tag is a scenario source resolved per storage | accepted |
| 0017 | A scenario surface addresses a target, not the active scenario | accepted |
| 0018 | Following a playing row scrolls only when the row is off screen | accepted |
| 0019 | The addressed scenario decides its order, play rows and preview highlight | accepted |
| 0020 | A shared queue-override slot lives until the last holder leaves | accepted |
| [0021](0021-a-disposed-queue-source-never-notifies.md) | A disposed queue source never notifies | accepted |
| [0022](0022-a-source-row-heals-its-tag-identity-pair.md) | A source row heals its tag identity pair | accepted |
