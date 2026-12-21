# Tag source - README

Status: **shipped** (v2.1.4).

Tags are already a browsing and playback concept. This feature gives them two
more surfaces without creating a second membership store:

1. **A pinned tag library in the MediaDb tab.** The first row of the library
   list opens a two-level browser: tag tiles, then the tag's member files. The
   second level behaves like an ordinary folder (sort, page, tap to play); it
   never jumps into the player's tag view.
2. **A `tagMembers` scenario source.** A scenario can reference a whole tag.
   The resolver expands it into one segment per contributing storage and
   resolves the tag's active members exactly like a folder source.

## User-visible behaviour

- The MediaDb tab shows a pinned "Tags" tile above the storage libraries. It is
  not a `media_libs` row, cannot be selected, renamed or deleted, and is hidden
  when tag_play is unavailable.
- The tag library lists tags in the tag sheet's order (pinned first), with the
  active member count.
- Opening a tag shows every active member (retention applied). The default
  order is tag-added newest first; the direction and the ordinary media sorts
  (name, size, duration, modified) are available.
- Tapping a file plays the whole tag, starting with the tapped file.
- In a scenario's browse page, "Add tag as source" adds the whole tag. The
  source row stores only the tag identity; membership stays in `tag_play`.

## Scope

In scope: the pinned tag library, its two-level browser, tag sources in scenario
resolution, tag-source import/export, tag uuid + membership revision, and the
v56 schema migration.

Out of scope for this version: tag search inside the scenario search bridge,
multi-select actions in the tag library, and a tag-order scenario source (the
scenario's own sort still orders the queue).

## Code map

- `lib/features/media_library/view/tag_lib/` - models, loader, store, data
  source and page for the two-level browser.
- `lib/features/media_library/view/tab/widget/tag_lib_entry_tile.dart` - the
  pinned entry.
- `lib/features/media_library/view/tab/widget/media_lib_list_page.dart` - the
  pinned entry plus the real library rows.
- `lib/features/scenario_playback/model/enum/scenario_source_kind.dart` -
  `tagMembers`.
- `lib/features/scenario_playback/resolver/scenario_source_provider.dart` -
  `TagMembersSourceProvider`.
- `lib/features/scenario_playback/resolver/scenario_resolver.dart` - per-storage
  expansion, tag-aware placeholder, signature invalidation.
- `lib/models/db/migration/v56_migration.dart` - tag uuid/revision + source
  table recreation and partial unique indexes.
- `lib/features/settings_transfer/engine/scenario_coder.dart` - uuid-based
  round trip; legacy `tag` rows stay dropped.
