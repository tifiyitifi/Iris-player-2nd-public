# Metadata settings page

The settings popup of the metadata-driven era: a two-level browser over the
merged settings catalog. The first level lists the semantic groups of a
settings tab (Play or General); the second level lists one group's rows. A
search field filters both sections at once.

- Status: shipped (v2.1.4)
- Scope: the page rendered when the metadata gate is ON
  (`MetaSettingsPage`). The frozen legacy panel (gate OFF) is out of scope.
- Out of scope: per-row layering/tiering, a desktop two-pane layout, and the
  About/Dependencies tabs (static legacy widgets).

## What the reader sees

- Bottom tabs: Play, General, About, Dependencies.
- Play/General open on a group index: icon, group name, visible row count.
- Tapping a group opens its rows with a back affordance.
- Back (system back / Escape) steps one level: detail -> index -> popup.
- Typing in the search field replaces the tab view with grouped results from
  Play and General; clearing it restores the index.
- Rows that do not belong to the current platform, or whose feature is
  unavailable, are absent from the index, the counts, the detail and the
  search.

## Code map

| Path | Owns |
| --- | --- |
| `lib/features/meta_settings/view/meta_settings_page.dart` | the page, search field, search results, section host |
| `lib/features/meta_settings/view/widgets/settings_group_index.dart` | group index and group detail widgets, group label resolution |
| `lib/features/meta_settings/model/settings_group.dart` | pure grouping of a section into `SettingsGroup`s |
| `lib/features/meta_settings/view/setting_icons.dart` | row and group icon resolution |
| `lib/features/meta_settings/view/setting_texts.dart` | ARB-backed row/group text |
| `lib/features/meta_settings/contributions/` | the `SettingDef` catalog (one file per feature) |
| `lib/features/meta_settings/engine/def_visibility.dart` | runtime availability rules |
| `lib/widgets/popup.dart` | the popup route (Escape path) |

## Gates

`flutter test test/settings_grouping_test.dart test/meta_settings_page_test.dart
test/meta_settings_responsive_test.dart` and
`pwsh -NoProfile -File scripts/check-meta-settings-rules.ps1`. See
`testing.md`.
