import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:iris/features/speed/model/speed_gesture_math.dart'
    show SpeedGestureRow, kSpeedBarStepPx, speedCoarseFine;
import 'package:iris/globals.dart' show speedStops;
import 'package:iris/utils/get_localizations.dart';

/// Two stacked HORIZONTAL adjustment bars for the dual-axis speed gesture.
///
/// The old selector used the dominant gesture axis as a value axis (V = whole,
/// H = tenths). ADR 0003 makes vertical movement select a bar instead, so both
/// bars are side-to-side controls. The active bar follows [rowOffset]; the
/// inactive one stays put and dims.
class DualAxisSpeedSelector extends HookWidget {
  const DualAxisSpeedSelector({
    super.key,
    required this.selectedSpeed,
    required this.initialSpeed,
    required this.row,
    required this.rowOffset,
  });

  final double selectedSpeed;
  final double initialSpeed;
  final SpeedGestureRow row;
  final double rowOffset;

  @override
  Widget build(BuildContext context) {
    final t = getLocalizations(context);
    final screenSize = MediaQuery.sizeOf(context);
    final centerX = screenSize.width / 2;
    final centerY = screenSize.height / 2;

    final selectedIndex = speedStops.indexOf(selectedSpeed);
    final initialIndex = speedStops.indexOf(initialSpeed);
    final int idx =
        selectedIndex == -1 ? speedStops.indexOf(1.0) : selectedIndex;
    final ({int coarse, int fine}) wheels = speedCoarseFine(idx);
    final double steps = rowOffset / kSpeedBarStepPx;
    final bool wholeActive = row == SpeedGestureRow.whole;
    final bool tenthsActive = row == SpeedGestureRow.tenths;

    return IgnorePointer(
      child: Stack(
        children: [
          Positioned.fill(
            child: Container(color: Colors.black.withValues(alpha: 0.18)),
          ),
          Positioned(
            left: centerX - 170 > 0 ? centerX - 170 : 12,
            top: centerY - 150,
            child: Container(
              width: 340,
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
              decoration: BoxDecoration(
                color: Colors.black87,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: Colors.white12),
                boxShadow: const [
                  BoxShadow(
                      color: Colors.black45, blurRadius: 18, spreadRadius: 2),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.speed_rounded,
                          color: Colors.white, size: 18),
                      const SizedBox(width: 8),
                      Text(t.speed_title,
                          style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700)),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '${selectedSpeed.toStringAsFixed(1)}×',
                          style: const TextStyle(
                              color: Colors.black,
                              fontWeight: FontWeight.w800),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _SpeedBar(
                    key: const ValueKey('dual-speed-row-whole'),
                    which: 'whole',
                    label: t.speed_bar_whole,
                    values: _coarseWindow(wheels.coarse),
                    offsetSteps: wholeActive ? steps : 0,
                    active: wholeActive,
                    coarse: wheels.coarse,
                  ),
                  const SizedBox(height: 8),
                  _SpeedBar(
                    key: const ValueKey('dual-speed-row-tenths'),
                    which: 'tenths',
                    label: t.speed_bar_tenths,
                    values: _fineWindow(wheels.fine),
                    offsetSteps: tenthsActive ? steps : 0,
                    active: tenthsActive,
                    coarse: wheels.coarse,
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      _HintChip(
                          icon: Icons.swap_vert_rounded,
                          text: t.speed_chip_switch),
                      _HintChip(
                          icon: Icons.swap_horiz_rounded,
                          text: t.speed_chip_slide),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    t.speed_footer_hint,
                    style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.7),
                        fontSize: 11),
                  ),
                ],
              ),
            ),
          ),
          if (selectedIndex != -1 && initialIndex != -1)
            Positioned(
              left: 0,
              right: 0,
              top: 56,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: Text(
                      '${initialSpeed.toStringAsFixed(1)} → '
                      '${selectedSpeed.toStringAsFixed(1)}  '
                      '(${_deltaLabel(initialSpeed, selectedSpeed)})',
                      style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.9),
                          fontSize: 13,
                          fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

List<int?> _coarseWindow(int coarse) {
  int c(int v) => v < 0 || v > 10 ? -1 : v;
  return <int?>[c(coarse - 2), c(coarse - 1), coarse, c(coarse + 1), c(coarse + 2)];
}

List<int?> _fineWindow(int fine) =>
    List<int?>.generate(5, (i) => (fine + i - 2) % 10);

String _deltaLabel(double a, double b) {
  final d = b - a;
  final sign = d >= 0 ? '+' : '';
  return '$sign${d.toStringAsFixed(1)}';
}

/// One horizontal bar: a label row above a 5-value strip with a selection
/// band. Only the active bar animates with the finger.
class _SpeedBar extends StatelessWidget {
  const _SpeedBar({
    super.key,
    required this.which,
    required this.label,
    required this.values,
    required this.offsetSteps,
    required this.active,
    required this.coarse,
  });

  final String which;
  final String label;
  final List<int?> values;
  final double offsetSteps;
  final bool active;
  final int coarse;

  static const double cellWidth = 30.0;

  bool isValid(int? value) {
    if (value == null || value < 0) return false;
    if (which == 'whole') return true;
    if (coarse == 0) return value != 0; // no 0.0
    if (coarse == 10) return value == 0; // no 10.x
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final double frac = offsetSteps - offsetSteps.truncate();
    const double cellHeight = 34.0;
    return Opacity(
      opacity: active ? 1.0 : 0.55,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: active ? 0.09 : 0.03),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color: Colors.white.withValues(alpha: active ? 0.42 : 0.08)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: active ? Colors.white : Colors.white24,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: active ? Colors.black87 : Colors.white54,
                    ),
                  ),
                ),
                if (active)
                  Container(
                    key: ValueKey('dual-speed-active-$which'),
                    width: 6,
                    height: 6,
                    margin: const EdgeInsets.only(left: 6),
                    decoration: const BoxDecoration(
                        color: Colors.white, shape: BoxShape.circle),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Center(
              child: SizedBox(
                height: cellHeight,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Container(
                      height: cellHeight,
                      width: cellWidth * 5,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    Transform.translate(
                      offset: Offset(-frac * cellWidth, 0),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (int i = 0; i < values.length; i++)
                            _SpeedCell(
                              value: values[i],
                              selected: i == 2 && active,
                              hidden: !isValid(values[i]),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SpeedCell extends StatelessWidget {
  const _SpeedCell({
    required this.value,
    required this.selected,
    required this.hidden,
  });

  final int? value;
  final bool selected;
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    if (hidden || value == null) {
      return const SizedBox(width: _SpeedBar.cellWidth);
    }
    return SizedBox(
      width: _SpeedBar.cellWidth,
      child: Center(
        child: Text(
          '$value',
          style: TextStyle(
            fontSize: selected ? 20 : 14,
            fontWeight: selected ? FontWeight.w900 : FontWeight.w600,
            color: selected ? Colors.white : Colors.white54,
            height: 1.0,
          ),
        ),
      ),
    );
  }
}

class _HintChip extends StatelessWidget {
  const _HintChip({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white70),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: Colors.white),
          const SizedBox(width: 4),
          Text(text,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}
