# Metadata settings page - testing

Every gate is a command in this file, not a habit.

## Automated gates

| Gate | Command | Holds |
| --- | --- | --- |
| Grouping | `flutter test test/settings_grouping_test.dart` | membership, filtering, labels, icons |
| Page behaviour | `flutter test test/meta_settings_page_test.dart` | index/detail, back, search, gates, lazy lists, writes |
| Phone layout | `flutter test test/meta_settings_responsive_test.dart` | 360x640 + 1.3x font, keyboard inset |
| Group order | `flutter test test/settings_section_order_test.dart` | leader order and block contiguity |
| Text coverage | `flutter test test/settings_text_coverage_test.dart` | every def key has ARB text |
| Register | `pwsh -NoProfile -File scripts/check-meta-settings-rules.ps1` | every `F:`/`D:` token resolves |

Run the register checker after editing `rules.md` or renaming a test: a rule
row that points at a renamed test fails instead of silently rotting.

## Fixtures

- Widget tests use an in-memory Drift database (`NativeDatabase.memory()`),
  a mocked package-info channel and a mocked secure-storage channel.
- The platform defaults to Android in widget tests; `debugDefaultTargetPlatformOverride`
  pins Windows when a test needs the desktop row set.
- Gate inputs are real stores (Sub Audio store, App store); a test registers
  its own `DefVisibility` key and unregisters it in teardown.

## Device steps (M)

- Android: open settings, type in search until the IME is up, open a group,
  press the system back once (returns to index) twice (closes the popup).
- Windows: open settings with Ctrl+P, open a group, press Escape once
  (returns to index) twice (closes the popup); click outside a group page and
  confirm the whole popup closes.
