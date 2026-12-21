# Tag source - recurrences

Symptoms and couplings that keep coming back.

| ID | Symptom | Coupling | Fix |
| --- | --- | --- | --- |
| R1 | Two tag sources in one scenario disappear or throw | `scenario_sources` had a table-level `UNIQUE(scenario_id, storage_id, path)` and tag rows all use `('', '')` | v56 recreates the table and installs two partial unique indexes; repository identity includes the tag |
| R2 | A removed tag member still plays from a scenario | only adds bumped the in-memory tag revision | `video_tags.membership_revision` is bumped inside the same transaction for add/remove/sweep and mixed into the definition signature |
| R3 | A tag source plays nothing after import | scenario sources referenced the local autoincrement `tag_id` | sources carry `tag_uuid`; the tag section imports before scenarios and the coder resolves by uuid |
| R4 | A tag with members in two storages falls back to the legacy walk | the provider contract is single-storage | the resolver expands the tag into one segment per storage before building the shared order |
| R5 | The tag library and the tag view disagree | `TagPlayController` intersects the current scenario | the tag library never enters the tag view; it lists active members only |
| R6 | A pinned entry hides when no libraries exist | the library list returned early on an empty list | the empty branch still renders the pinned entry and an empty hint |
| R7 | The tag library is selectable and tries to bulk-copy a non-library | the pinned tile was built with the library selection controller | the pinned tile is excluded from the selection id list |
