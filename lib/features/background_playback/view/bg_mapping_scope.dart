import 'package:flutter/widgets.dart';
import 'package:iris/features/background_playback/model/domain/background_mapping.dart';

/// Publishes the saved-timeline segments of the CURRENT foreground file to the
/// 副音 runtime below [MappingScope].
///
/// The mapping driver already loads exactly this timeline; the projection (and
/// any track decoration) needs the same segments, and re-reading them from the
/// database inside the runtime would be a second read of one authority.
class BgMappingScope extends InheritedWidget {
  const BgMappingScope({
    super.key,
    required this.segments,
    required super.child,
  });

  /// Empty when no timeline is loaded (no saved mapping, driver standing down).
  final List<MappingSegment> segments;

  static List<MappingSegment>? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<BgMappingScope>()
      ?.segments;

  @override
  bool updateShouldNotify(BgMappingScope oldWidget) =>
      segments != oldWidget.segments;
}
