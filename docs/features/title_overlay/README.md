# Title overlay - controls and minimal titles

## What the user sees

The player title line exists twice:

- the full **control bar** title (「控制栏覆盖标题」), configured by
  `app.controlsTitleConfig`;
- the **brief progress hover** that appears when the control bar is hidden and
  the user taps fast-forward / backward (or presses the arrow keys),
  configured by 「极简覆盖标题」 (`app.minimalTitleConfig`).

Each config selects which fields the line renders: app icon, battery, time,
queue index, media name - plus the font size.

The brief hover now hides the **media name** by default: it is a transient
progress readout over the video the user is already watching, so the name is
noise. Battery, time and queue index stay. A user who wants the name back
turns it on in the dialog.

An install from an older build is migrated once: if the stored minimal config
still carries the old default's visibility flags, the media name is hidden
and the stored font size is kept. A config the user changed in any way is
never touched, and saving the dialog marks the config as user-owned for good.

## Scope

In scope:

- the default value of `app.minimalTitleConfig`;
- the one-time migration of a stored minimal config;
- the marker that makes that migration final;
- the brief hover's rendering path through `TitleOverlayView`.

Out of scope:

- the control bar title (`controlsTitleConfig`) - its default is unchanged;
- the classic title bar (`useClassicTitleBar`), which draws a plain text
  title and ignores both configs (see `tasks.md`);
- the 副音 suffix, queue label and tag suffix, which are appended
  independently of the config;
- any new user-facing string - the dialog and its field labels already exist.

## Status

Status: **shipped** (v2.1.4).

## Code map

| Concern | Path |
| --- | --- |
| Config model + defaults + migration | `lib/models/store/title_overlay_config.dart` |
| AppState default and marker | `lib/models/store/app_state.dart` |
| Load-time normalization | `lib/store/use_app_store.dart` (`_normalizeLoaded`) |
| Explicit save | `lib/store/use_app_store.dart` (`updateMinimalTitleConfig`) |
| Brief hover | `lib/pages/player/overlays/minimal_progress_overlay.dart` |
| Field rendering | `lib/pages/player/overlays/overlay_part/title_overlay.dart` |
| Settings entries | `lib/features/meta_settings/contributions/app_settings_contribution.dart`, `lib/features/meta_settings/view/widgets/editor_bindings.dart` |
| Register gate | `scripts/check-title-overlay-rules.ps1` |
