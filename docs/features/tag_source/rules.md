# Tag source - rule register

The normative cases. `spec.md` owns the requirement; this file owns the case
that holds it. `design.md` holds the mechanism.

Columns:

- **Case** - the situation, in one line.
- **Evidence** - what the row has to show.
- **Behaviour** - what the feature must do. Normative.
- **Why** - the reason this is a rule.
- **Coverage** - `;`-separated tokens:
  - `F:<file>#<test name>` - a literal test in `test/<file>.dart`.
  - `F:<file>` - file-level fallback for generated/parameterised tests.
  - `D:<nnnn>` - the governing decision record.
  - `-:<reason>` - deliberately not held by an executable test.

A rule that stops being true is superseded, not deleted.

## LIB - the pinned browser

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| TAGS-1 | Pinned entry | It opens the tag lib | THE SYSTEM SHALL show a pinned Tags tile with the tag count and open the tag library from it | the entry must be discoverable without becoming a library row | `F:tag_lib_entry_tile_test#the pinned tag entry shows the tag count and opens the tag lib`; `D:0001` |
| TAGS-2 | Level 1 order and counts | Pinned tags lead | THE SYSTEM SHALL list tags in the tag sheet order and show each active count | the browser must agree with the rest of tag_play | `F:tag_lib_loader_test#level 1 lists pinned tags first and exposes active counts`; `D:0001` |
| TAGS-3 | Default member order | Newest membership first | THE SYSTEM SHALL default the member list to tag-added descending | a tag is a collection ordered by when files joined it | `F:tag_lib_loader_test#level 2 defaults to tag-added time newest first` |
| TAGS-4 | Direction and media sorts | Ascending and ordinary fields work | THE SYSTEM SHALL allow ascending/descending and name/size/duration/modified sorting | the level-2 list must behave like a folder | `F:tag_lib_loader_test#level 2 honours ascending direction and ordinary media sorts` |
| TAGS-5 | Paging and vanished files | Missing nodes are skipped | THE SYSTEM SHALL page the ordered members and omit members whose media node no longer exists | a tag can outlive a moved file | `F:tag_lib_loader_test#level 2 paginates the ordered members and skips vanished nodes`; `F:tag_lib_store_test#the store follows the shared browser 0-based page index` |
| TAGS-6 | Tap-to-play order | The tapped file leads | WHEN a member file is tapped, THE SYSTEM SHALL queue the whole tag in the visible order with the tapped file first | the explicit-item API starts the first item | `F:tag_lib_loader_test#tapping a file places it first and keeps the visible order` |
| TAGS-7 | No tag-view jump | It stays a folder browser | THE SYSTEM SHALL NOT invoke the player's tag view, bind a scenario, or read the ignore-scenario preference from the tag library | the library is browsing, not the tag view feature | `-:asserted by the data source's absence of TagPlayController; a widget test would only restate the design` |

## SOURCE - the scenario source

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| TAGS-8 | Two tag sources coexist | Both rows survive | THE SYSTEM SHALL allow multiple tag sources in one scenario | the legacy table unique key cannot express tag identity | `F:tag_source_repository_test#two tag sources coexist in one scenario and delete with the tag`; `D:0002` |
| TAGS-9 | Delete cascade | No dangling source | WHEN a tag is deleted, THE SYSTEM SHALL delete scenario sources that reference it | a source pointing at a deleted tag resolves to nothing forever | `F:tag_source_repository_test#two tag sources coexist in one scenario and delete with the tag`; `D:0002` |
| TAGS-10 | Revision bump | Add/remove both move it | THE SYSTEM SHALL bump the tag membership revision on every membership write | removals must invalidate a persisted generation too | `F:tag_source_repository_test#adding a member bumps the monotic membership revision`; `D:0002` |
| TAGS-11 | Per-storage expansion | Members span storages | WHEN resolving a tag source, THE SYSTEM SHALL expand it into one segment per member storage and resolve every active member | the provider contract is single-storage | `F:tag_members_source_test#a tag source expands per storage and resolves every member`; `D:0002` |
| TAGS-12 | Signature invalidation | Membership edits rebuild | WHEN the membership revision changes, THE SYSTEM SHALL change the scenario definition signature and include the member storages | a cached generation must not serve the old member set | `F:tag_members_source_test#membership revision changes the definition signature`; `D:0002` |
| TAGS-13 | Portable identity | uuid wins over id | THE SYSTEM SHALL export/import a tag source by its portable uuid | local autoincrement ids differ across databases | `F:scenario_source_transfer_roundtrip_test#a tagMembers source round-trips by its portable uuid`; `D:0002` |
| TAGS-14 | Legacy rows stay retired | Pre-v49 tag rows are dropped | THE SYSTEM SHALL keep dropping pre-v49 `tag` sources on import | the old sentinel identity must not be resurrected | `F:scenario_source_transfer_roundtrip_test#a pre-v49 tag source is dropped, never resurrected as a folder`; `D:0002` |
| TAGS-17 | Unknown uuid on import | The source is dropped, not remapped | WHEN an imported tag source names a uuid that does not exist locally, THE SYSTEM SHALL drop it instead of binding a same-numbered local tag | autoincrement ids are per database, so a foreign id can name an unrelated tag | `F:scenario_source_transfer_roundtrip_test#an unknown tag uuid is dropped, never bound to a same-id tag`; `D:0003` |
| TAGS-18 | Same-database restore without a uuid | The local id resolves | WHEN an imported tag source has no uuid, THE SYSTEM SHALL resolve it by its local id | a pre-uuid export of this very database is the only case where the id is meaningful | `F:scenario_source_transfer_roundtrip_test#a tag source without a portable uuid may still resolve by local id`; `D:0003` |
| TAGS-19 | Cache follows media and scope | A rescan or scope change is visible | THE SYSTEM SHALL invalidate the tag-source cache when the media epoch or the scoped media types change, not only when membership changes | a rescan changes member nodes without a membership write | `F:tag_members_source_test#a media epoch or scope change invalidates the member cache`; `D:0004` |

## GAP - accepted gaps

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| TAGS-15 | Scenario search | Tag sources are skipped | THE SYSTEM SHALL keep tag sources out of the scenario search bridge until a tag-aware search exists | the bridge requires a concrete storage path | `-:skipped in the three search-source builders; no search UI is claimed` |
| TAGS-16 | Multi-select in tag lib | Selection is off | THE SYSTEM SHALL keep the tag library single-tap for this version | bulk actions need a tag-aware action set | `-:supportsSelection is false by design` |
| TAGS-20 | The cache epoch is per storage | A scoped rescan | WHEN a storage's media revision changes, THE SYSTEM SHALL invalidate the tag-member cache for the sources in that storage | the global epoch never moved for a scoped rescan | `F:tag_members_source_test#a media epoch or scope change invalidates the member cache`; `D:0005` |
| TAGS-21 | Every read path expands a tag source | The tag view / preview collect path | WHEN a scenario containing a tag source is read through the generic collect path, THE SYSTEM SHALL expand the tag per contributing storage exactly like the queue path | the raw tag row has no storage, so the provider resolved zero members | `F:tag_members_source_test#a tag source expands per storage and resolves every member`; `D:0002` |
| TAGS-22 | Append keeps one identity | Importing an export whose tag already exists locally | WHEN an appended import finds an existing tag with the imported uuid, THE SYSTEM SHALL reuse that row and merge the members instead of creating a second row with the same uuid | the uuid lookup in the scenario coder would be ambiguous and two rows would share one identity | `F:tag_play_transfer_identity_test#an appended import never duplicates a tag uuid`; `D:0006` |
| TAGS-23 | Overwrite follows the identity | Importing over an existing uuid whose name belongs to another row | WHEN an overwrite import carries a uuid that already exists locally, THE SYSTEM SHALL update that uuid row (not the one holding the name), and WHEN it carries no uuid THE SYSTEM SHALL match by name and keep the local identity | matching by name first could write one uuid onto two rows and make the scenario tag lookup ambiguous | `F:tag_play_transfer_identity_test#an overwrite import follows the uuid identity, not the name`; `F:tag_play_transfer_identity_test#an overwrite import without a uuid keeps the local identity`; `D:0007` |
| TAGS-24 | An update never rolls back | Saving a tag dialog opened before a membership write | WHEN a tag definition is saved from a stale snapshot, THE SYSTEM SHALL keep the stored membership revision and uuid, the uuid changing only on an explicit adopt | the persisted queue generation keyed on the old revision would look current again | `F:tag_play_repository_test#a stale update never rolls back the membership revision or uuid`; `F:tag_play_repository_test#only an explicit adopt may change the uuid`; `D:0008` |
| TAGS-25 | An import's indexes stay current | One payload renames a uuid row, then a pre-uuid entry carries the old name | WHEN an entry changes a tag's name or identity, THE SYSTEM SHALL refresh the import's name/uuid indexes from the stored row before the next entry | a stale name entry would overwrite the row the previous entry just renamed | `F:tag_play_transfer_identity_test#a rename inside one payload refreshes the name index`; `D:0009` |
| TAGS-26 | The tag lib page owns its source | Leaving the tag lib browser | WHEN the tag lib page unmounts (or its data source is recreated), THE SYSTEM SHALL dispose the data source it created | the generic browser never disposes it, so every visit leaked one store listener | `F:tag_lib_page_dispose_test#the tag lib page disposes its data source on unmount`; `D:0010` |
| TAGS-27 | A tag row is explained, not browsed | Tapping or selecting a tag source row in the scenario sources manager | WHEN a row is a tag collection, THE SYSTEM SHALL explain where its members live instead of opening a browse, and SHALL disable the play-selected action for it | its empty storage/path opened an empty page and built an empty queue source | `F:scenario_manage_play_selected_test#F-007 a tag source row is explained, never played as an empty folder`; `D:0011` |
| TAGS-28 | A tag row's origin comes from membership | A queue row reconstructed from the derived index | WHEN the row's source is a tag collection, THE SYSTEM SHALL attribute the origin through the tag's active member node ids, not through storage/path | the tag parent row has neither, so the origin was lost | `-:the indexed reconstruction needs a persisted queue build`; `D:0012` |
| TAGS-29 | Expiry is bounded by a bucket | A member expires while the app is idle | WHEN a tag-derived cache or queue generation is keyed, THE SYSTEM SHALL include a one-minute wall-clock bucket so the next read after it rolls re-resolves | a revision-only key served the expired member until restart | `F:tag_members_source_test#a rolled retention bucket invalidates the member cache`; `F:tag_members_source_test#a rolled retention bucket changes the definition signature`; `D:0013` |
