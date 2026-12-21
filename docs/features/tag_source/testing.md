# Tag source - testing gate

| Gate | Command | Device |
| --- | --- | --- |
| Codegen | `flutter pub get; dart run build_runner build --delete-conflicting-outputs` | host |
| L10n | `flutter gen-l10n` | host |
| Static | `flutter analyze` | host |
| Feature tests | `flutter test test/tag_lib_loader_test.dart test/tag_lib_entry_tile_test.dart test/tag_source_repository_test.dart test/tag_members_source_test.dart test/scenario_source_transfer_roundtrip_test.dart` | host |
| Register | `pwsh -NoProfile -File scripts/check-tag-source-rules.ps1` | host |
| Scenario register | `pwsh -NoProfile -File scripts/check-scenario-playback-rules.ps1` | host |
| Migration | `flutter test test/v56_tag_source_migration_test.dart` (a real on-disk database downgraded to the v55 shape, then reopened) | host |
| Migration (device) | Launch an existing v55 database; confirm the tag uuid backfill and both partial indexes (`PRAGMA index_list('scenario_sources')`) | device |
| Manual (M1) | MediaDb -> Tags pinned tile -> tag -> file | device |
| Manual (M2) | Scenario browse -> Add tag as source -> play; edit the tag, replay | device |

The host migration test builds the v55 shape itself (drop the v56 columns and
indexes, restore the legacy table-level unique), so no fixture file is needed.
