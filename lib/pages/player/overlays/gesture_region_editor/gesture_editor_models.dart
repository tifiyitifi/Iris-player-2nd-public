import 'dart:ui';

import 'package:iris/models/store/gesture/gesture_rects.dart.dart';
import 'package:iris/models/store/gesture/gesture_region_layout.dart';
import 'package:iris/models/store/gesture_region.dart';

/// Axis of a draggable split line
enum LineAxis { vertical, horizontal }

/// A line that splits the screen into regions.
/// `value` is normalized (0.0 – 1.0).
class EditableLine {
  EditableLine({
    required this.axis,
    required this.value,
    this.minGap = 0.1,
    this.edgeGap = 0.1,
  });

  final LineAxis axis;
  double value;
  final double minGap;
  final double edgeGap;
}

class LayoutTopology {
  LayoutTopology({
    required this.lines,
  });

  final List<EditableLine> lines;

  /// Derives the minimal set of interior split lines from a layout's regions
  /// (deduped by axis:value at 3-decimal precision). Shared by the full-screen
  /// editor entry and the in-guide edit mode so both edit the same geometry.
  static List<EditableLine> computeEditableLines(GestureLayout layout) {
    final lines = <EditableLine>[];
    for (final r in layout.regions) {
      final rect = r.normalizedRect;
      if (rect.left > 0 && rect.left < 1) {
        lines.add(EditableLine(axis: LineAxis.vertical, value: rect.left));
      }
      if (rect.right > 0 && rect.right < 1) {
        lines.add(EditableLine(axis: LineAxis.vertical, value: rect.right));
      }
      if (rect.top > 0 && rect.top < 1) {
        lines.add(EditableLine(axis: LineAxis.horizontal, value: rect.top));
      }
      if (rect.bottom > 0 && rect.bottom < 1) {
        lines.add(EditableLine(axis: LineAxis.horizontal, value: rect.bottom));
      }
    }
    return {
      for (final l in lines) '${l.axis}:${l.value.toStringAsFixed(3)}': l,
    }.values.toList();
  }

  List<Rect> computeRegions() {
    final v = lines.where((l) => l.axis == LineAxis.vertical).toList()..sort((a, b) => a.value.compareTo(b.value));
    final h = lines.where((l) => l.axis == LineAxis.horizontal).toList()..sort((a, b) => a.value.compareTo(b.value));

    final xs = [0.0, ...v.map((e) => e.value), 1.0];
    final ys = [0.0, ...h.map((e) => e.value), 1.0];

    final regions = <Rect>[];
    for (var y = 0; y < ys.length - 1; y++) {
      for (var x = 0; x < xs.length - 1; x++) {
        regions.add(Rect.fromLTWH(
          xs[x],
          ys[y],
          xs[x + 1] - xs[x],
          ys[y + 1] - ys[y],
        ));
      }
    }
    return regions;
  }

  GestureLayout rebuildLayoutFrom(GestureLayout oldLayout, GestureIntent intent) {
    final newRects = computeRegions();

    final rebuilt = newRects.map((r) {
      return _matchRegion(r, oldLayout.regions);
    }).toList();

    return GestureLayout(intent: intent, regions: rebuilt);
  }

  GestureRegion _matchRegion(Rect newRect, List<GestureRegion> oldRegions) {
    double best = 0;
    GestureRegion? bestRegion;

    for (final old in oldRegions) {
      final overlap = _intersectionArea(newRect, old.normalizedRect);
      if (overlap > best) {
        best = overlap;
        bestRegion = old;
      }
    }

    if (bestRegion == null) {
      return GestureRegion(
        normalizedRect: newRect,
        action: const GestureAction(type: GestureActionType.none),
      );
    }

    // Carry the WHOLE matched region, not just its action: the double-tap
    // single-tap guard is configuration, and a line drag must not silently
    // erase it from the cell that inherited the old region.
    return GestureRegion(
      normalizedRect: newRect,
      action: bestRegion.action,
      suppressSingleTapAfterDoubleTap:
          bestRegion.suppressSingleTapAfterDoubleTap,
      suppressSingleTapSeconds: bestRegion.suppressSingleTapSeconds,
    );
  }

  double _intersectionArea(Rect a, Rect b) {
    final double dx = (a.right < b.left || b.right < a.left)
        ? 0
        : (a.right < b.right ? a.right : b.right) - (a.left > b.left ? a.left : b.left);

    final double dy = (a.bottom < b.top || b.bottom < a.top)
        ? 0
        : (a.bottom < b.bottom ? a.bottom : b.bottom) - (a.top > b.top ? a.top : b.top);

    return (dx > 0.0 && dy > 0.0) ? dx * dy : 0.0;
  }
}

/// Grid invariant of the region system: a layout's regions must be EXACTLY
/// the cells carved by its interior split lines ((n+1)×(m+1) cells for n
/// vertical + m horizontal lines) — no straddling rects, no overlap, no gap.
///
/// Every editor round-trip rebuilds through [LayoutTopology.computeRegions]
/// so user-edited layouts conform by construction; LEGACY blobs (e.g. the old
/// default doubleTap whose tag strip halves straddled the column lines) do
/// not and must be reset to defaults on load (see [dropNonGridLayouts]).
bool isGridConformantLayout(GestureLayout layout) {
  if (layout.regions.isEmpty) return true;
  final lines = LayoutTopology.computeEditableLines(layout);
  final cells = LayoutTopology(lines: lines).computeRegions();
  if (cells.length != layout.regions.length) return false;
  bool sameRect(Rect a, Rect b) =>
      (a.left - b.left).abs() < _kGridEpsilon &&
      (a.top - b.top).abs() < _kGridEpsilon &&
      (a.right - b.right).abs() < _kGridEpsilon &&
      (a.bottom - b.bottom).abs() < _kGridEpsilon;
  return cells.every(
    (cell) => layout.regions.any((r) => sameRect(r.normalizedRect, cell)),
  );
}

const double _kGridEpsilon = 1e-6;

/// A tap layout is only operable when at least one region keeps
/// `toggleControls` — a tap layout with zero toggles would leave the
/// control bar unreachable (the reason `none` was once removed from tap).
/// Called from the editor save path (Dialog interception) and the store
/// write guard; pure so it stays unit-testable.
bool tapLayoutHasToggle(GestureLayout layout) {
  return layout.regions.any(
    (r) => r.action.type == GestureActionType.toggleControls,
  );
}

/// Classification of a single tap point against a tap layout. Pure; the
/// runtime (`onTap`) maps each state to behavior.
enum TapHitKind {
  /// Landed on a region bound to a real action (e.g. `toggleControls`).
  action,

  /// Landed on an explicit `none` region — a single-hand dead zone meant to
  /// stay quiet while the control panel is hidden (rapid double-tap seeking
  /// must not flash the controls).
  none,

  /// Landed outside every configured region, or no layout is present.
  outside,
}

TapHitKind resolveTapHit(GestureLayout? layout, Offset normalizedPos) {
  if (layout == null) return TapHitKind.outside;
  for (final region in layout.regions) {
    if (region.normalizedRect.contains(normalizedPos)) {
      return region.action.type == GestureActionType.none
          ? TapHitKind.none
          : TapHitKind.action;
    }
  }
  return TapHitKind.outside;
}

/// One-time migrations of stored layouts onto the seek guard defaults.
///
/// Old blobs have no guard fields, so "never configured" and "explicitly off"
/// are indistinguishable after parsing. [alreadyMigrated] makes the decision
/// once: the first load arms every stored seek cell and flips the persisted
/// marker, so a user who turns the guard off afterwards is never re-armed.
///
/// [windowMigrated] is the second step, for installs that already ran the
/// first one: the window shipped as ten minutes and is now ten seconds, so a
/// seek cell still holding the old default is corrected exactly once. A
/// separate marker keeps the correction from overriding a later user choice.
/// Pure; called from AppStore._normalizeLoaded on BOTH persistence paths.
({
  Map<String, Map<GestureIntent, GestureLayout>> profiles,
  bool migrated,
  bool windowMigrated,
}) migrateTapGuardDefaults({
  required Map<String, Map<GestureIntent, GestureLayout>> profiles,
  required bool alreadyMigrated,
  required bool windowMigrated,
}) {
  if (!alreadyMigrated) {
    return (
      profiles: _mapDoubleTapRegions(profiles, migrateSeekTapGuard),
      migrated: true,
      windowMigrated: true,
    );
  }
  if (!windowMigrated) {
    return (
      profiles: _mapDoubleTapRegions(profiles, correctSeekTapGuardWindow),
      migrated: true,
      windowMigrated: true,
    );
  }
  return (profiles: profiles, migrated: true, windowMigrated: true);
}

Map<String, Map<GestureIntent, GestureLayout>> _mapDoubleTapRegions(
  Map<String, Map<GestureIntent, GestureLayout>> profiles,
  GestureRegion Function(GestureRegion) transform,
) {
  final out = <String, Map<GestureIntent, GestureLayout>>{};
  for (final entry in profiles.entries) {
    final doubleTap = entry.value[GestureIntent.doubleTap];
    if (doubleTap == null) {
      out[entry.key] = entry.value;
      continue;
    }
    out[entry.key] = {
      ...entry.value,
      GestureIntent.doubleTap: GestureLayout(
        intent: doubleTap.intent,
        regions: [
          for (final region in doubleTap.regions) transform(region),
        ],
      ),
    };
  }
  return out;
}

/// One-time migration of the side profiles' vertical-pan partition.
///
/// The first side-layout default reserved a 40% `none` strip on the edge
/// nearest the screen centre. The current default gives that strip to the
/// nearest function (brightness on the right profile, volume on the left).
/// Stored layouts win over defaults on load, so the change would never reach
/// an existing install without this step:
///
/// - while [alreadyMigrated] is false, a stored `panVertical` that is EXACTLY
///   the old default (same rects, same actions, any order) is replaced by the
///   current default from [defaultGestureLayoutProfiles];
/// - any other stored layout is a user edit and stays untouched;
/// - the caller persists the marker, so a layout the user re-creates with a
///   dead zone later is not rewritten again.
///
/// Pure; called from AppStore._normalizeLoaded on BOTH persistence paths.
({Map<String, Map<GestureIntent, GestureLayout>> profiles, bool migrated})
    migrateSidePanPartitions({
  required Map<String, Map<GestureIntent, GestureLayout>> profiles,
  required bool alreadyMigrated,
}) {
  if (alreadyMigrated) return (profiles: profiles, migrated: true);

  final out = <String, Map<GestureIntent, GestureLayout>>{...profiles};
  for (final entry in _legacySidePanDefaults.entries) {
    final stored = out[entry.key]?[GestureIntent.panVertical];
    final current =
        defaultGestureLayoutProfiles[entry.key]?[GestureIntent.panVertical];
    if (stored == null || current == null) continue;
    if (!_samePanPartition(stored, entry.value)) continue;
    out[entry.key] = {...out[entry.key]!, GestureIntent.panVertical: current};
  }
  return (profiles: out, migrated: true);
}

/// The vertical-pan layouts the side profiles shipped before the dead-zone
/// merge. A historical snapshot: never derive it from the live defaults, or
/// the comparison would follow the very change it exists to detect.
final Map<String, GestureLayout> _legacySidePanDefaults = {
  kLayoutRegionRightSide: _panLayout([
    (kRS_40_0_40, GestureActionType.none),
    (kRS_40_40_20, GestureActionType.adjustBrightness),
    (kRS_60_20_20, GestureActionType.adjustSeekStep),
    (kRS_80_20_20, GestureActionType.adjustVolume),
  ]),
  kLayoutRegionLeftSide: _panLayout([
    (kLS_0_20_20, GestureActionType.adjustBrightness),
    (kLS_20_20_20, GestureActionType.adjustSeekStep),
    (kLS_40_20_20, GestureActionType.adjustVolume),
    (kLS_60_40_40, GestureActionType.none),
  ]),
};

GestureLayout _panLayout(List<(Rect, GestureActionType)> regions) =>
    GestureLayout(
      intent: GestureIntent.panVertical,
      regions: [
        for (final (rect, action) in regions)
          GestureRegion(
            normalizedRect: rect,
            action: GestureAction(type: action),
          ),
      ],
    );

/// Compares a stored layout with the historical default by rect and action
/// only: the guard fields are double-tap configuration and never meaningful on
/// a pan layout.
bool _samePanPartition(GestureLayout a, GestureLayout b) {
  if (a.regions.length != b.regions.length) return false;
  final sortedA = [...a.regions]
    ..sort((x, y) => x.normalizedRect.left.compareTo(y.normalizedRect.left));
  final sortedB = [...b.regions]
    ..sort((x, y) => x.normalizedRect.left.compareTo(y.normalizedRect.left));
  for (var i = 0; i < sortedA.length; i++) {
    final ra = sortedA[i];
    final rb = sortedB[i];
    if (ra.action.type != rb.action.type) return false;
    final raRect = ra.normalizedRect;
    final rbRect = rb.normalizedRect;
    if ((raRect.left - rbRect.left).abs() > _kGridEpsilon ||
        (raRect.top - rbRect.top).abs() > _kGridEpsilon ||
        (raRect.right - rbRect.right).abs() > _kGridEpsilon ||
        (raRect.bottom - rbRect.bottom).abs() > _kGridEpsilon) {
      return false;
    }
  }
  return true;
}

/// Loads a stored profile map against the defaults, resetting any layout
/// that violates the grid invariant to its default (legacy blobs), while
/// keeping conformant user edits untouched. Pure; called from
/// AppStore._normalizeLoaded on BOTH persistence paths.
Map<String, Map<GestureIntent, GestureLayout>> dropNonGridLayouts({
  required Map<String, Map<GestureIntent, GestureLayout>> profiles,
  required Map<String, Map<GestureIntent, GestureLayout>> defaults,
}) {
  final cleaned = <String, Map<GestureIntent, GestureLayout>>{};
  for (final entry in profiles.entries) {
    final defaultsForProfile = defaults[entry.key];
    if (defaultsForProfile == null) continue;
    final layouts = <GestureIntent, GestureLayout>{};
    entry.value.forEach((intent, layout) {
      final fallback = defaultsForProfile[intent];
      if (fallback == null) return;
      layouts[intent] =
          isGridConformantLayout(layout) ? layout : fallback;
    });
    cleaned[entry.key] = layouts;
  }
  return cleaned;
}
