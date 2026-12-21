import 'package:flutter/cupertino.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'gesture_region.freezed.dart';
part 'gesture_region.g.dart';

const String kLayoutDefault = 'region';
const String kLayoutRegion = 'region';
const String kLayoutRegionPortrait = 'regionPortrait';
const String kLayoutRegionRightSide = 'regionRightSide';
const String kLayoutRegionLeftSide = 'regionLeftSide';

/// Deprecated aliases — kept for legacy blob migration.
@Deprecated('Use kLayoutRegionRightSide')
const String kLayoutRightHand = 'rightHand';
@Deprecated('Use kLayoutRegionLeftSide')
const String kLayoutLeftHand = 'leftHand';

/// Tag-play profile: cloned from the default layout with an added top-strip
/// double-tap zone that opens the tag play sheet. Old profiles are untouched.
/// Deprecated: meta now uses unified tag-play分区 for all region profiles.
@Deprecated('Use kLayoutRegion* with tag strip')
const String kLayoutTagPlay = 'tagPlay';
@Deprecated('Use kLayoutRegionRightSide')
const String kLayoutTagPlayRightSide = 'tagPlayRightSide';
@Deprecated('Use kLayoutRegionLeftSide')
const String kLayoutTagPlayLeftSide = 'tagPlayLeftSide';

enum GestureIntent {
  tap,
  doubleTap,

  longPress,
  longPressPanHorizontal,
  longPressPanVertical,

  panHorizontal,
  panVertical,

  hover,
}

enum GestureActionType {
  none,

  // Playback
  playPause,
  play,
  pause,
  toggleControls,

  // Seeking
  adjustSeekStep,
  seekForward,
  seekBackward,
  seekTo,

  // Rate
  // Speed (IMPORTANT SPLIT)
  activateTransientSpeed, // long press → apply immediately
  updateTransientSpeed, // long press + pan
  deactivateTransientSpeed, // release → restore

  showPlaybackRateSelector, // long press (mode B)
  updatePlaybackRateFromSelector, // pan

  // UI
  showProgress,
  toggleFullscreen,

  // Tag play
  openTagPlaySheet,

  // System
  adjustVolume,
  adjustBrightness,
}

@freezed
abstract class GestureAction with _$GestureAction {
  const factory GestureAction({
    required GestureActionType type,

    // Optional parameters (executor interprets them)
    double? value,
    Duration? duration,
  }) = _GestureAction;

  factory GestureAction.fromJson(Map<String, dynamic> json) => _$GestureActionFromJson(json);
}

class RectConverter implements JsonConverter<Rect, Map<String, dynamic>> {
  const RectConverter();

  @override
  Rect fromJson(Map<String, dynamic> json) {
    return Rect.fromLTWH(
      (json['left'] as num).toDouble(),
      (json['top'] as num).toDouble(),
      (json['width'] as num).toDouble(),
      (json['height'] as num).toDouble(),
    );
  }

  @override
  Map<String, dynamic> toJson(Rect rect) {
    return {
      'left': rect.left,
      'top': rect.top,
      'width': rect.width,
      'height': rect.height,
    };
  }
}

/// Default window for the per-region "double tap disables single tap" guard.
/// Ten seconds swallows a late second tap without making the region feel dead
/// for long; the window stays user-configurable.
const int kDefaultTapGuardSeconds = 10;

/// The window shipped by the first guard release. Only the one-time window
/// correction reads it: a stored value equal to it is the old default, not a
/// user choice.
const int kLegacyTapGuardSeconds = 600;

/// Upper bound of the guard window: 23 h 59 min 59 s, matching the three-wheel
/// `CupertinoTimerPicker` used by the editor.
const int kMaxTapGuardSeconds = 86399;

@freezed
abstract class GestureRegion with _$GestureRegion {
  const factory GestureRegion({
    @RectConverter() required Rect normalizedRect, // normalized 0..1
    required GestureAction action,

    /// When true, a CONFIRMED double tap whose hit lands in this region arms a
    /// single-tap lock scoped to this same rect. Runtime-only state: nothing
    /// about the armed window is persisted.
    @Default(false) bool suppressSingleTapAfterDoubleTap,

    /// The armed window, in seconds. Only meaningful when
    /// [suppressSingleTapAfterDoubleTap] is true; 0 means "not configured"
    /// (the runtime never arms and the guide never advertises it).
    @Default(kDefaultTapGuardSeconds) int suppressSingleTapSeconds,
  }) = _GestureRegion;

  factory GestureRegion.fromJson(Map<String, dynamic> json) => _$GestureRegionFromJson(json);
}

/// True only when the region can actually arm the guard: a real double-tap
/// action, the checkbox on, and a non-zero window. Kept pure so the editor,
/// the runtime and the guide all agree on what "configured" means.
bool hasActiveTapGuard(GestureRegion region) {
  return region.action.type != GestureActionType.none &&
      region.suppressSingleTapAfterDoubleTap &&
      region.suppressSingleTapSeconds > 0;
}

/// One-time default migration for a stored region: seek cells inherit the
/// single-tap guard. Non-seek cells and a zero window are left/normalized
/// deliberately so the armed window is always meaningful.
GestureRegion migrateSeekTapGuard(GestureRegion region) {
  final bool isSeek = region.action.type == GestureActionType.seekForward ||
      region.action.type == GestureActionType.seekBackward;
  if (!isSeek) return region;
  return region.copyWith(
    suppressSingleTapAfterDoubleTap: true,
    suppressSingleTapSeconds: region.suppressSingleTapSeconds > 0
        ? region.suppressSingleTapSeconds
        : kDefaultTapGuardSeconds,
  );
}

/// Second one-time default: the first guard release shipped a ten-minute
/// window. A seek cell still carrying exactly that value is moved to the
/// current default; any other value is treated as a user choice and kept.
GestureRegion correctSeekTapGuardWindow(GestureRegion region) {
  final bool isSeek = region.action.type == GestureActionType.seekForward ||
      region.action.type == GestureActionType.seekBackward;
  if (!isSeek || !region.suppressSingleTapAfterDoubleTap) return region;
  if (region.suppressSingleTapSeconds != kLegacyTapGuardSeconds) return region;
  return region.copyWith(suppressSingleTapSeconds: kDefaultTapGuardSeconds);
}

/// Resolves the region under a normalized position, or null when the intent
/// has no layout / the point is outside every region.
GestureRegion? resolveRegion({
  required GestureIntent intent,
  required Offset normalizedPos,
  required Map<GestureIntent, GestureLayout> layouts,
}) {
  final layout = layouts[intent];
  if (layout == null) return null;
  for (final region in layout.regions) {
    if (region.normalizedRect.contains(normalizedPos)) {
      return region;
    }
  }
  return null;
}

@freezed
abstract class GestureLayout with _$GestureLayout {
  const factory GestureLayout({
    required GestureIntent intent,
    required List<GestureRegion> regions,
  }) = _GestureLayout;

  factory GestureLayout.fromJson(Map<String, dynamic> json) => _$GestureLayoutFromJson(json);
}

GestureAction resolveAction({
  required GestureIntent intent,
  required Offset normalizedPos,
  required Map<GestureIntent, GestureLayout> layouts,
}) {
  return resolveRegion(
        intent: intent,
        normalizedPos: normalizedPos,
        layouts: layouts,
      )?.action ??
      const GestureAction(type: GestureActionType.none);
}
