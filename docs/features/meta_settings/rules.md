# Metadata settings page - rule register

The normative cases. `spec.md` owns the requirement; this file owns the case
that holds it. `design.md` holds the mechanism behind a rule.

Columns:

- **Case** - the situation, in one line.
- **Evidence** - what the row has to show for the behaviour to be allowed.
- **Behaviour** - what the feature must do. Normative.
- **Why** - the reason this is a rule.
- **Coverage** - `;`-separated tokens:
  `F:<file>#<test name>`, `D:<nnnn>`, `M:<step>` or `-:<reason>`.

A rule that stops being true is **superseded**, not deleted.

## INDEX - the first level

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| MS-1 | Fresh open | Opening the settings popup | THE SYSTEM SHALL list one entry per non-empty group and no setting row | the first level is a directory, not the catalog | `F:meta_settings_page_test#the index opens a group and back returns to it`; `D:0001` |
| MS-2 | Group count | A group entry on the index | THE SYSTEM SHALL show the number of rows currently visible in that group | counts follow platform and feature gates | `F:meta_settings_page_test#a group entry counts its currently visible rows` |
| MS-3 | Open a group | Tapping a group entry | THE SYSTEM SHALL render only that group's rows behind a back affordance | 86 flat rows become one scannable group | `F:meta_settings_page_test#the index opens a group and back returns to it` |
| MS-4 | Per-tab memory | A group open in two tabs | THE SYSTEM SHALL keep each tab's open group across tab switches | switching tabs is not a reset | `F:meta_settings_page_test#each tab keeps its open group across tab switches` |

## BACK - leaving a level

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| MS-5 | System back | A group open | WHEN the user invokes back, THE SYSTEM SHALL return to the index and leave the popup open | one level per back | `F:meta_settings_page_test#system back steps out of a group before closing the popup` |
| MS-6 | Escape | A group open on desktop | WHEN the user presses Escape, THE SYSTEM SHALL return to the index first | the popup route must not bypass the page's PopScope | `F:meta_settings_page_test#escape steps out of a group before dismissing the popup`; `D:0001` |
| MS-7 | Emptied group | A gate change removes the open group's last row | THE SYSTEM SHALL return to the index | never strand the user on a blank page | `F:meta_settings_page_test#a group that becomes empty returns to the index` |
| MS-23 | Back on a static tab | A group left open in another tab, About active | THE SYSTEM SHALL let back close the popup | an invisible level must not swallow back | `F:meta_settings_page_test#escape dismisses the popup when the active tab has no open group` |

## GROUP - membership and naming

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| MS-8 | One group per row | The full catalog | THE SYSTEM SHALL assign every row to exactly one group in catalog order | the index must partition the catalog | `F:settings_grouping_test#every row belongs to exactly one group, in catalog order`; `D:0002` |
| MS-9 | Hidden leader | A leader filtered out | THE SYSTEM SHALL keep the group label for its visible members | platform-hidden leaders must not relabel rows | `F:settings_grouping_test#a hidden leader keeps its group label for visible members`; `D:0002` |
| MS-10 | Empty group | Every member filtered out | THE SYSTEM SHALL NOT render the group | no empty entries | `F:settings_grouping_test#a group disappears when all its rows are filtered out` |
| MS-11 | Fallback guard | Any section | THE SYSTEM SHALL place the first catalog row of a section after a group leader | the fallback group is defensive only | `F:settings_grouping_test#no catalog section starts with an ungrouped row` |
| MS-12 | Group icon | Every group | THE SYSTEM SHALL resolve an icon for each group key | a new group must not ship as a generic gear | `F:settings_grouping_test#every group key resolves an index icon` |
| MS-13 | Screenshot rows | Android or desktop | THE SYSTEM SHALL render the screenshot save path under Screenshots | the label must match the row | `F:settings_grouping_test#screenshot rows share their own group on every platform`; `D:0004` |

## ROW - what is rendered

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| MS-14 | Platform filter | A row for another platform | THE SYSTEM SHALL NOT render it | unavailable platform functionality is never displayed | `F:meta_settings_page_test#android-only defs stay hidden on non-android platforms` |
| MS-15 | Gate change | A DefVisibility input changes | THE SYSTEM SHALL re-evaluate the gate without reopening the page | stale rows were a past regression | `F:meta_settings_page_test#a gated row appears as soon as its gate input changes` |
| MS-16 | Interactive rows | Every visible row | THE SYSTEM SHALL render a tile with an editor or an action | inert placeholders mean a broken binding | `F:meta_settings_page_test` |
| MS-17 | Value writes | A row edited | THE SYSTEM SHALL persist the value through the engine | the restructure must not break mutation | `F:meta_settings_page_test#toggling a boolean row mirrors the change into a DB row` |

## SEARCH

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| MS-18 | Cross-section | A query typed while Play is active | THE SYSTEM SHALL match rows from every settings section | the query is about the setting, not the tab | `F:meta_settings_page_test#search matches rows across play and general`; `D:0003` |
| MS-19 | Availability | A query matching a gated row | THE SYSTEM SHALL NOT reveal it | search is a display surface too | `F:meta_settings_page_test#search never reveals a row whose feature is gated`; `D:0003` |

## LAYOUT

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| MS-20 | Phone layout | 360x640, 1.3x font | THE SYSTEM SHALL render the index and the detail without overflow | the phone is the primary target | `F:meta_settings_responsive_test#360x640 with large font renders index and detail without overflow` |
| MS-21 | Keyboard | A non-zero bottom inset | THE SYSTEM SHALL keep the page overflow-free and the detail scrollable | the search field opens the IME | `F:meta_settings_responsive_test#the keyboard inset shrinks the page without overflow` |
| MS-22 | Lazy lists | A phone viewport | THE SYSTEM SHALL build only on-screen entries and rows | a settings popup must not build the catalog | `F:meta_settings_page_test#off-screen rows are lazily built (phone perf guard)` |
