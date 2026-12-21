import 'package:flutter/widgets.dart';
import 'package:iris/features/background_playback/model/enum/bg_pip_anchor.dart';
import 'package:iris/features/background_playback/model/enum/bg_split_axis.dart';
import 'package:iris/features/background_playback/model/enum/bg_video_layout.dart';

/// Smallest gap between the two split panes, in logical pixels.
const double kBgSurfaceGap = 2;

/// Below this shortest side a split / pip would only produce slivers, so the
/// layout degrades to one picture.
const double kMinBgSurfaceExtent = 120;

/// Bounds of the pip window (percent of the player area, per axis).
const int kMinBgPipSizePercent = 15;
const int kMaxBgPipSizePercent = 50;

/// Bounds of the split primary pane (percent of the usable axis).
const int kMinBgSplitPrimaryPercent = 30;
const int kMaxBgSplitPrimaryPercent = 80;

/// Resolved rectangles of the 副音 video surface.
///
/// [foreground] is where the foreground video paints (its fit is
/// [foregroundFit]); [background] is the 副音 rectangle, or null when the
/// layout shows no second picture.
@immutable
class BgSurfaceLayout {
  const BgSurfaceLayout({
    required this.foreground,
    required this.foregroundFit,
    this.background,
  });

  final Rect foreground;
  final BoxFit foregroundFit;
  final Rect? background;

  @override
  bool operator ==(Object other) =>
      other is BgSurfaceLayout &&
      other.foreground == foreground &&
      other.foregroundFit == foregroundFit &&
      other.background == background;

  @override
  int get hashCode => Object.hash(foreground, foregroundFit, background);

  @override
  String toString() =>
      'BgSurfaceLayout(fg: $foreground/$foregroundFit, bg: $background)';
}

/// Pure geometry of the two-picture player surface.
///
/// [naturalForeground] is the foreground rectangle the existing fit math
/// produced; [naturalFit] its BoxFit. The fullscreen branch returns BOTH
/// unchanged - the historical behaviour is the baseline every new layout is
/// compared against.
///
/// [secondPane] is the caller's visibility decision (it owns the
/// display-target / pair / `showBgVideo` rules). pip and split additionally
/// degrade to one picture: no 副音 picture means no black window, no
/// foreground picture (audio cover) or a tiny area means the 副音 picture
/// takes the whole area.
BgSurfaceLayout resolveBgSurfaceLayout({
  required Size area,
  required Rect naturalForeground,
  required BoxFit naturalFit,
  required BgVideoLayout layout,
  required bool secondPane,
  required bool foregroundHasPicture,
  required bool backgroundHasPicture,
  BgPipAnchor pipAnchor = BgPipAnchor.bottomRight,
  int pipSizePercent = 30,
  BgSplitAxis splitAxis = BgSplitAxis.horizontal,
  int splitPrimaryPercent = 70,
}) {
  final Rect fullArea = Offset.zero & area;
  final BgSurfaceLayout baseline = BgSurfaceLayout(
    foreground: naturalForeground,
    foregroundFit: naturalFit,
    background: secondPane ? fullArea : null,
  );
  if (layout == BgVideoLayout.fullscreen || !secondPane) return baseline;

  // pip / split need two real pictures. The 副音 picture is the one the user
  // asked for: when the foreground has none (an audio cover) or the area is
  // too small, keep it full-area instead of drawing a sliver.
  if (!backgroundHasPicture) {
    return BgSurfaceLayout(
      foreground: naturalForeground,
      foregroundFit: naturalFit,
    );
  }
  if (!foregroundHasPicture ||
      area.shortestSide < kMinBgSurfaceExtent ||
      area.width <= 0 ||
      area.height <= 0) {
    return BgSurfaceLayout(
      foreground: naturalForeground,
      foregroundFit: naturalFit,
      background: fullArea,
    );
  }

  if (layout == BgVideoLayout.pip) {
    final double fraction =
        pipSizePercent.clamp(kMinBgPipSizePercent, kMaxBgPipSizePercent) / 100;
    final double w = area.width * fraction;
    final double h = area.height * fraction;
    final double inset = (area.shortestSide * 0.02).clamp(8.0, 24.0);
    final double x = switch (_pipColumn(pipAnchor)) {
      _PipColumn.left => inset,
      _PipColumn.center => (area.width - w) / 2,
      _PipColumn.right => area.width - w - inset,
    };
    final double y = switch (_pipRow(pipAnchor)) {
      _PipRow.top => inset,
      _PipRow.center => (area.height - h) / 2,
      _PipRow.bottom => area.height - h - inset,
    };
    return BgSurfaceLayout(
      foreground: naturalForeground,
      foregroundFit: naturalFit,
      background: Rect.fromLTWH(x, y, w, h),
    );
  }

  final double fraction = splitPrimaryPercent.clamp(
          kMinBgSplitPrimaryPercent, kMaxBgSplitPrimaryPercent) /
      100;
  if (splitAxis == BgSplitAxis.horizontal) {
    final double usable = area.width - kBgSurfaceGap;
    if (usable <= 0) return baseline;
    final double primary = usable * fraction;
    return BgSurfaceLayout(
      foreground: Rect.fromLTWH(0, 0, primary, area.height),
      foregroundFit: BoxFit.contain,
      background: Rect.fromLTWH(
        primary + kBgSurfaceGap,
        0,
        usable - primary,
        area.height,
      ),
    );
  }
  final double usable = area.height - kBgSurfaceGap;
  if (usable <= 0) return baseline;
  final double primary = usable * fraction;
  return BgSurfaceLayout(
    foreground: Rect.fromLTWH(0, 0, area.width, primary),
    foregroundFit: BoxFit.contain,
    background: Rect.fromLTWH(
      0,
      primary + kBgSurfaceGap,
      area.width,
      usable - primary,
    ),
  );
}

enum _PipColumn { left, center, right }

enum _PipRow { top, center, bottom }

_PipColumn _pipColumn(BgPipAnchor anchor) => switch (anchor) {
      BgPipAnchor.topLeft ||
      BgPipAnchor.centerLeft ||
      BgPipAnchor.bottomLeft =>
        _PipColumn.left,
      BgPipAnchor.topCenter ||
      BgPipAnchor.center ||
      BgPipAnchor.bottomCenter =>
        _PipColumn.center,
      _ => _PipColumn.right,
    };

_PipRow _pipRow(BgPipAnchor anchor) => switch (anchor) {
      BgPipAnchor.topLeft ||
      BgPipAnchor.topCenter ||
      BgPipAnchor.topRight =>
        _PipRow.top,
      BgPipAnchor.centerLeft ||
      BgPipAnchor.center ||
      BgPipAnchor.centerRight =>
        _PipRow.center,
      _ => _PipRow.bottom,
    };
