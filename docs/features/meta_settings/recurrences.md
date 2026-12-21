# Metadata settings page - recurrences

Symptoms and couplings that keep coming back. A recurrence is not a bug list;
it is the shape of a failure that a future change can reintroduce.

## A row lands under the wrong group label

- Symptom: a screenshot/desktop row appears under "Sub Audio Playback" (or any
  neighbouring group) on one platform.
- Coupling: membership used to follow the nearest *visible* leader. Any change
  that filters rows before grouping brings it back.
- Guard: MS-8/MS-9 (`D:0002`).

## A new contribution forgets its leader

- Symptom: rows silently join the previous feature's group, and the index count
  of that feature grows.
- Coupling: `groupHeaderKey` is optional on `SettingDef`.
- Guard: MS-11 and the section order test (one leader per group, contiguous
  blocks).

## A gated row only appears after reopening the page

- Symptom: toggling a layout/scope option does not refresh the settings list.
- Coupling: `DefVisibility` rules are evaluated during build, and a section
  list built as a `const` child is not rebuilt. The section host must
  subscribe to every store a rule reads.
- Guard: MS-15.

## A group header without text

- Symptom: an empty header line, or an untranslated key.
- Coupling: `groupHeaderKey` is a string; the ARB mapping is hand-written in
  `SettingTexts.groupLabel`.
- Guard: text-coverage test plus MS-12 for the icon side.

## Escape closes the whole popup from a detail page

- Symptom: pressing Escape in a group closes settings instead of returning.
- Coupling: `Popup`'s keyboard listener used to call `Navigator.pop` directly,
  bypassing `PopScope`.
- Guard: MS-6.

## The search field pushes the page under the keyboard

- Symptom: overflow stripes / an unscrollable list once the IME opens.
- Coupling: reading the bottom inset outside `KeyboardInsetPadder`, or a page
  that is not wrapped in it.
- Guard: MS-21.
