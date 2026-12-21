# Metadata settings page - requirements

One EARS sentence per requirement.

- MS-R1: The settings page SHALL open each settings section on a group index
  that lists one entry per non-empty group.
- MS-R2: WHEN the user opens a group, THE SYSTEM SHALL render only that
  group's visible rows behind a back affordance.
- MS-R3: The group index SHALL show, per entry, the number of rows currently
  visible in that group.
- MS-R4: WHEN a row declares a platform set that does not contain the current
  platform, THE SYSTEM SHALL NOT render it at any level.
- MS-R5: WHEN a feature's `DefVisibility` rule reports it unavailable, THE
  SYSTEM SHALL NOT render its rows at any level, search included.
- MS-R6: WHEN no row of a group is visible, THE SYSTEM SHALL NOT render the
  group.
- MS-R7: Row membership SHALL be decided on the full catalog order before
  platform and availability filtering.
- MS-R8: WHEN a group's leader is not visible but a member is, THE SYSTEM
  SHALL render the group under the leader's label.
- MS-R9: WHEN the user types a search query, THE SYSTEM SHALL match rows from
  every settings section.
- MS-R10: WHILE a group is open, WHEN the user invokes back (system back or
  Escape), THE SYSTEM SHALL return to the index before the popup closes.
- MS-R11: WHEN a gate change leaves the open group empty, THE SYSTEM SHALL
  return to the index.
- MS-R12: The group index and the group detail SHALL build their lists
  lazily.
- MS-R13: The page SHALL keep one open group per settings section across tab
  switches.
- MS-R14: WHERE the bottom inset is non-zero, THE SYSTEM SHALL keep the page
  overflow-free and the detail list scrollable.
