import 'package:flutter/material.dart';
import 'package:iris/utils/get_localizations.dart';

/// PotPlayer-style drag-and-drop split indicator.
///
/// Painted full-screen while a filesystem drag hovers the player: the top
/// [appendPercent] strip announces the three append bands (head / current order
/// / tail, horizontally 35/30/35); the remainder announces "play" (override).
/// Purely decorative — it never intercepts the pointer, so the drop still
/// reaches the player's [DropTarget].
class DropZoneOverlay extends StatelessWidget {
  const DropZoneOverlay({super.key, required this.appendPercent});

  /// Top share of the height (0–100) that appends instead of overriding.
  final double appendPercent;

  @override
  Widget build(BuildContext context) {
    final t = getLocalizations(context);
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final height = constraints.maxHeight;
          final split =
              height * (appendPercent.clamp(0.0, 100.0) / 100.0);
          return Column(
            children: [
              SizedBox(
                height: split,
                width: double.infinity,
                child: Row(
                  children: [
                    _appendBand(
                      flex: 35,
                      label: t.drop_zone_head_label,
                      emphasized: false,
                    ),
                    _appendBand(
                      flex: 30,
                      label: t.drop_zone_middle_label,
                      emphasized: true,
                    ),
                    _appendBand(
                      flex: 35,
                      label: t.drop_zone_tail_label,
                      emphasized: false,
                    ),
                  ],
                ),
              ),
              Container(height: 1, color: const Color(0xFFFFFFFF)),
              Expanded(
                child: Container(
                  width: double.infinity,
                  color: const Color(0xFFFFFFFF),
                  alignment: Alignment.center,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.play_arrow_rounded,
                        size: 96,
                        color: Color(0xFFBDBDBD),
                      ),
                      Text(
                        t.drop_zone_play_label,
                        style: const TextStyle(
                          color: Color(0xFFBDBDBD),
                          fontWeight: FontWeight.w700,
                          fontSize: 40,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// One horizontal band of the append strip. The middle band (the ordinary
  /// "merge into the current order" action) is slightly brighter so the three
  /// choices read at a glance.
  Widget _appendBand({
    required int flex,
    required String label,
    required bool emphasized,
  }) {
    return Expanded(
      flex: flex,
      child: Container(
        height: double.infinity,
        decoration: BoxDecoration(
          color: emphasized ? const Color(0xFF9A9A9A) : const Color(0xFF808080),
          border: const Border(right: BorderSide(color: Color(0x33FFFFFF))),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Color(0xFFF2F2F2),
            fontWeight: FontWeight.w700,
            fontSize: 40,
          ),
        ),
      ),
    );
  }
}
