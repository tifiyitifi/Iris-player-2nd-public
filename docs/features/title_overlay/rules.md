# Title overlay - rule register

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

## DEFAULT - what the brief hover shows

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| TO-1 | Minimal default | Fresh install | THE SYSTEM SHALL hide the media name in the brief hover and keep the other indicators | the user is already watching the media; the name is noise | `F:minimal_title_overlay_migration_test#the minimal default hides the media name`; `F:minimal_title_overlay_migration_test#the media name is not rendered under the minimal default`; `D:0001` |
| TO-2 | Explicit choice | Media name switched back on | THE SYSTEM SHALL render the media name again | a default is not a lock | `F:minimal_title_overlay_migration_test#an explicit media-name choice still renders it` |

## MIGRATE - the one-time update

| ID | Case | Evidence | Behaviour | Why | Coverage |
| --- | --- | --- | --- | --- | --- |
| TO-3 | Old default | Upgraded install, marker unset | WHEN the stored visibility flags equal the old default, THE SYSTEM SHALL hide the media name once and preserve the font size | the font size is not part of "what is displayed" | `F:minimal_title_overlay_migration_test#a stored old default hides the media name and keeps its font size`; `D:0001` |
| TO-4 | Customized config | Any visibility flag changed | THE SYSTEM SHALL preserve the stored config | the user owns it | `F:minimal_title_overlay_migration_test#a customized config is preserved`; `F:minimal_title_overlay_migration_test#a customized row survives the load untouched` |
| TO-5 | Marker set | Already migrated | THE SYSTEM SHALL never migrate again | a later deliberate old default must survive | `F:minimal_title_overlay_migration_test#an already-migrated config is never touched` |
| TO-6 | Explicit save | Dialog saved | WHEN the config is saved, THE SYSTEM SHALL set the marker | saving is a choice, even when it stores the old default | `F:minimal_title_overlay_migration_test#saving the dialog counts as a modification` |
| TO-7 | Persistence | First write after a migrated load | THE SYSTEM SHALL persist the migrated config and the marker into the metadata rows | the rows are the authority in metadata mode | `F:minimal_title_overlay_migration_test#metadata rows receive the migrated value on the next write` |
| TO-8 | Legacy blob | Metadata gate off | THE SYSTEM SHALL migrate the legacy blob the same way | both stores feed the same load | `F:minimal_title_overlay_migration_test#a legacy blob migrates once and flips the marker` |
