# Title overlay - requirements

One EARS sentence per requirement.

- TO-R1: WHEN the control bar is hidden and the player shows the brief progress
  hover, THE SYSTEM SHALL render the title fields selected by
  `minimalTitleConfig`.
- TO-R2: The default `minimalTitleConfig` SHALL hide the media name and keep
  the other fields.
- TO-R3: WHEN a stored `minimalTitleConfig`'s visibility flags equal the old
  default AND the migration marker is unset, THE SYSTEM SHALL hide the media
  name once and preserve the stored font size.
- TO-R4: WHEN any visibility flag of the stored config differs from the old
  default, THE SYSTEM SHALL preserve the stored config unchanged.
- TO-R5: WHEN the migration marker is set, THE SYSTEM SHALL NOT modify the
  stored config.
- TO-R6: WHEN the user saves the title dialog, THE SYSTEM SHALL set the
  migration marker.
- TO-R7: WHEN the app state is written after a migrated load, THE SYSTEM SHALL
  persist the migrated config and the marker into the metadata rows.
- TO-R8: WHILE the legacy blob is the source of truth, THE SYSTEM SHALL apply
  the same migration on load.
