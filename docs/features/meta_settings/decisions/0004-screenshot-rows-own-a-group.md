# 0004 - The screenshot rows own a Screenshots group

- Status: accepted
- Date: 2026-12-21

## Context

The two screenshot save-directory rows are platform-exclusive:
`screenshot.mobileDir` (Android/iOS, sortOrder 103) and
`screenshot.desktopDir` (desktop, 104). They used to trail the desktop-tools
block. With a group index, Android users would see that block's label on a
screenshot row even though every desktop-tools leader is hidden there (see
0002), and desktop users would see screenshots buried at the end of a
keyboard section.

## Decision

The screenshot rows form their own `group_screenshots` ("Screenshots" /
"截图") group. The leader is `screenshot.mobileDir` (the earlier sortOrder);
`screenshot.desktopDir` inherits the group. On desktop the leader is
platform-hidden and the group renders through its one visible member.

## Consequences

- Each platform shows exactly one screenshot row under a correctly named
  group.
- The group order test pins `group_screenshots` between desktop tools and the
  hover group.

## Rejected

- Leaving the rows in the desktop-tools group - wrong label on Android.
- One leader per platform row - the one-leader-per-group invariant forbids a
  repeated group key.
