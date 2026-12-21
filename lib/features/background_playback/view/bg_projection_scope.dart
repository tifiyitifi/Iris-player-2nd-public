import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:iris/features/background_playback/services/bg_projection.dart';

/// Publishes the 副音-target projection to the shared controls.
///
/// A dedicated InheritedWidget instead of a
/// `Provider<ValueListenable<BgProjection?>>`: the consuming
/// [BackgroundTargetMediaScope] may build while the runtime scope that
/// provides it is absent (widget tests, or the preload-off idle state), and a
/// conditional provider lookup would break hook order.
class BgProjectionScope extends InheritedWidget {
  const BgProjectionScope({
    super.key,
    required this.projection,
    required super.child,
  });

  final ValueListenable<BgProjection?> projection;

  static ValueListenable<BgProjection?>? maybeOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<BgProjectionScope>()
          ?.projection;

  @override
  bool updateShouldNotify(BgProjectionScope oldWidget) =>
      projection != oldWidget.projection;
}
