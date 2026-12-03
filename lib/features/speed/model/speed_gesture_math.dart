import 'dart:ui' show Offset;

import 'package:iris/features/speed/model/enum/speed_gesture_mode.dart';

/// Largest index into `speedStops` (0.1..10.0 in 0.1 steps = 100 entries).
const int kSpeedIndexMax = 99;

/// Horizontal travel per bar step. Shared by both adjustment bars so a tenths
/// step and a whole step feel identical under the thumb.
const double kSpeedBarStepPx = 64.0;

/// Deliberate vertical travel that switches the active bar. The old gesture
/// used this axis for a value change; it now only selects a bar (ADR 0003).
const double kSpeedRowSwitchDy = 48.0;

const double kSpeedDeadZone = 8.0;

/// Minimum horizontal travel before the transient speed window may appear.
/// In the dual-axis mode a vertical row switch is equally deliberate, so it
/// opens the window too; single-axis vertical travel changes nothing and must
/// not pop a two-bar window the user cannot drive.
const double kSpeedWindowOpenDx = 24.0;

bool shouldOpenTransientSpeedWindow({
  required Offset total,
  required SpeedGestureMode mode,
}) =>
    total.dx.abs() >= kSpeedWindowOpenDx ||
    (mode == SpeedGestureMode.dualAxis &&
        total.dy.abs() >= kSpeedRowSwitchDy);

/// Which of the two horizontal adjustment bars the next horizontal slide edits.
enum SpeedGestureRow { whole, tenths }

int _stepsFor(double delta, double sens) {
  if (delta.abs() < kSpeedDeadZone) return 0;
  return (delta / sens).round();
}

/// State machine for the two-bar speed gesture.
///
/// The vertical axis SELECTS a bar; horizontal travel on the active bar changes
/// the rate. Both bars adjust the same linear `speedStops` index, which is why
/// tenths carry into whole and a whole step keeps the tenths digit. Switching
/// bars re-anchors both axes so the composed rate never jumps (ADR 0003).
class SpeedGestureSession {
  SpeedGestureSession({
    required this.mode,
    required int initialIndex,
    double? initialRate,
  })  : _index = initialIndex.clamp(0, kSpeedIndexMax),
        _baseIndex = initialIndex.clamp(0, kSpeedIndexMax),
        _initialRate = initialRate,
        // A caller that does not carry the real rate keeps the legacy grid
        // behaviour: every update writes the snapped stop.
        _hasMoved = initialRate == null;

  final SpeedGestureMode mode;

  /// The real playback rate the session started from, which may be off the
  /// 0.1 `speedStops` grid (a 0.25x preset chip).
  final double? _initialRate;

  int _index;
  int _baseIndex;
  bool _hasMoved;
  SpeedGestureRow _row = SpeedGestureRow.tenths;
  double _rowDxAnchor = 0.0;
  double _rowDyAnchor = 0.0;
  double _rowOffset = 0.0;

  int get index => _index;
  SpeedGestureRow get row => _row;
  double get rowOffset => _rowOffset;

  /// The off-grid rate the gesture started from, or null when the caller did
  /// not supply one.
  double? get initialRate => _initialRate;

  /// True once a horizontal step has moved the session away from its anchor.
  ///
  /// Row switching (vertical travel) is selection, not adjustment: it must not
  /// turn an off-grid 0.25x into the snapped 0.2x before the finger steps.
  bool get hasMoved => _hasMoved;

  /// The rate this session currently represents: the real anchor until the
  /// first horizontal step, then the snapped stop at [index].
  ///
  /// [stops] is the shared 0.1 grid (`speedStops`). Keeping the lookup here
  /// lets both gesture engines use the same rule instead of one of them
  /// snapping an off-grid preset on the first frame.
  double rateAt(List<double> stops, int index) =>
      hasMoved ? stops[index] : (initialRate ?? stops[index]);

  ({int index, SpeedGestureRow row, double rowOffset}) update(Offset total) {
    if (mode == SpeedGestureMode.singleAxis) {
      final int steps = _stepsFor(total.dx, kSpeedBarStepPx);
      if (steps != 0) _hasMoved = true;
      _index = (_baseIndex + steps).clamp(0, kSpeedIndexMax);
      _row = SpeedGestureRow.tenths;
      _rowOffset = total.dx;
      return (index: _index, row: _row, rowOffset: _rowOffset);
    }

    final double dy = total.dy - _rowDyAnchor;
    if (dy <= -kSpeedRowSwitchDy) {
      _switchTo(SpeedGestureRow.whole, total);
    } else if (dy >= kSpeedRowSwitchDy) {
      _switchTo(SpeedGestureRow.tenths, total);
    }

    _rowOffset = total.dx - _rowDxAnchor;
    final int steps = _stepsFor(_rowOffset, kSpeedBarStepPx);
    if (steps != 0) _hasMoved = true;
    final int stride = _row == SpeedGestureRow.whole ? 10 : 1;
    _index = (_baseIndex + steps * stride).clamp(0, kSpeedIndexMax);
    return (index: _index, row: _row, rowOffset: _rowOffset);
  }

  void _switchTo(SpeedGestureRow next, Offset total) {
    // Re-anchor vertical travel even when the row is unchanged: a long upward
    // slide must not keep re-triggering the same switch.
    _rowDyAnchor = total.dy;
    if (next == _row) return;
    _row = next;
    _rowDxAnchor = total.dx;
    _baseIndex = _index;
  }
}

/// Splits a [speedStops] index into the two bars: coarse integer 0..10 and
/// cyclic fine digit 0..9. Index arithmetic carries fine overflow into coarse
/// (1.9 +0.1 = 2.0); the bars only visualize it.
({int coarse, int fine}) speedCoarseFine(int index) {
  final int v = index.clamp(0, kSpeedIndexMax) + 1;
  return (coarse: v ~/ 10, fine: v % 10);
}
