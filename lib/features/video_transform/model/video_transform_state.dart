import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:iris/features/video_transform/model/enum/video_rotation.dart';
import 'package:iris/features/video_transform/model/enum/video_transform_scope.dart';

part 'video_transform_state.freezed.dart';

/// Picture-adjustment state for the current run.
///
/// Deliberately RUNTIME-ONLY: these values are never persisted, so an app
/// restart always starts neutral. Within a run the [scope] decides whether a
/// media change keeps the adjustment ([VideoTransformScope.always], the
/// default) or returns the picture to neutral ([VideoTransformScope.once]).
///
/// Color fields use a symmetric -1..1 range with 0 = neutral so the same number
/// maps cleanly onto both backend scales (mpv's -100..100 VO properties and
/// fvp's -1..1 controller API).
@freezed
abstract class VideoTransformState with _$VideoTransformState {
  const VideoTransformState._();

  const factory VideoTransformState({
    @Default(false) bool flipHorizontal,
    @Default(false) bool flipVertical,
    @Default(VideoRotation.none) VideoRotation rotation,
    @Default(0.0) double brightness,
    @Default(0.0) double contrast,
    @Default(0.0) double saturation,
    // Default "always": once the user changes the picture, the next videos in
    // the run keep it. Runtime-only, so a restart still starts neutral.
    @Default(VideoTransformScope.always) VideoTransformScope scope,
  }) = _VideoTransformState;

  /// True when any geometric (flip/rotation) transform is active.
  bool get hasOrientation =>
      flipHorizontal || flipVertical || rotation != VideoRotation.none;

  /// True when any color adjustment is active.
  bool get hasColor => brightness != 0 || contrast != 0 || saturation != 0;

  /// True when the picture is untouched (default state).
  bool get isNeutral => !hasOrientation && !hasColor;
}
