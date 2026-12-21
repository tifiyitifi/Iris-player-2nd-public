# Metadata settings page - design

## Data flow

`SettingsCatalog.defs` (merged, validated, ordered by section + sortOrder) is
the single authority. `SettingsGrouping.groupsFor(section, catalog,
isVisible:)` turns one section into the groups the UI renders:

1. Walk the section's defs in catalog order. A def carrying
   `groupHeaderKey` closes the current group and opens a new one; every row
   joins the group of the most recent leader above it.
2. Filter each group's members with the supplied predicate. The page passes
   platform support AND `DefVisibility.isVisible`.
3. Drop groups with no visible member.

The grouping is pure (no Flutter widgets, no stores) and unit-tested against
the real catalog.

## Page structure

`MetaSettingsPage` owns:

- the tab controller (Play, General, About, Dependencies);
- the search controller and query state;
- one open group per section (`Map<SettingsSection, String>`), so the
  TabBarView can dispose and rebuild a tab page without losing its level.

`SettingsSectionList` is the section host. It subscribes to the gate inputs
`DefVisibility` rules consult and renders either `SettingsGroupIndex` or
`SettingsGroupDetail`. If the open group disappears from the recomputed list
(a gate/layout change emptied it), a post-frame callback closes it.

Search is a page-level mode: while the query is non-empty the tab view is
replaced by `SettingsSearchResults`, a grouped flat list over Play and
General. Matching is a case-insensitive substring over the localized title,
subtitle, group label and def key. Tapping a bottom tab clears the query.

## Navigation and back

The page sits inside a `PopupRoute` (a `ModalRoute`), so a `PopScope` at the
page root can intercept the route pop:

- `canPop` is true only when no search is active and no group is open.
- System back is routed by the framework: `PopScope` first, route second.
- Escape is handled by the popup's `KeyboardListener`; it calls
  `Navigator.maybePop()` so the same `PopScope` runs. Barrier taps and the
  dismissible swipe keep calling `Navigator.pop()` directly and always close
  the whole popup.
- When the search is active, back clears the query first.

## Layout and keyboard

Single column at every width (decision 0001). The whole page is wrapped in
`KeyboardInsetPadder`, the one widget allowed to read the bottom inset, so the
search field's IME shrinks the page instead of overflowing it. Both levels use
`ListView.builder`.

## Invariants

- Every catalog row belongs to exactly one group of its section.
- A section's first row follows a leader (fallback group is defensive only).
- The visible member count on the index equals the number of rows the detail
  renders.
- Group order is the leader's catalog order; no separate ordering rule.
- The group icon map covers every group key.
