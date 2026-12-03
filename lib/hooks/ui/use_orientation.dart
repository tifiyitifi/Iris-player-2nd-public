import 'dart:io';

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_zustand/flutter_zustand.dart';
import 'package:iris/features/gravity_orientation/domain/app_orientation_request.dart';
import 'package:iris/features/gravity_orientation/services/app_orientation_applier.dart';
import 'package:iris/models/store/app_state.dart';
import 'package:iris/store/use_app_store.dart';

/// Applies the window orientation on every change of the axis or the gravity
/// switch.
///
/// This is the ONLY caller of [AppOrientationApplier]: `requestedOrientation`
/// is last-one-wins, so two writers would race. `followGravityOrientation` is
/// read narrowly; it never changes the layout, only the platform request.
void useOrientation() {
  final context = useContext();
  final ScreenOrientation orientation =
      useAppStore().select(context, (state) => state.runtimeOrientation);
  final bool followGravity = useAppStore()
      .select(context, (state) => state.followGravityOrientation);

  useEffect(() {
    if (!(Platform.isAndroid || Platform.isIOS)) return;
    AppOrientationApplier.apply(resolveAppOrientation(
      runtime: orientation,
      followGravity: followGravity,
    ));
    return;
  }, [orientation, followGravity]);

  useEffect(() {
    // An explicit sensor mode must not outlive the home tree: hand the choice
    // back to the OS when it goes away.
    return () {
      if (Platform.isAndroid || Platform.isIOS) {
        // Same funnel as every other request: a cleanup must not introduce a
        // second writer (last-one-wins would resurrect a stale mode).
        AppOrientationApplier.apply(AppOrientationRequest.device);
      }
    };
  }, []);
}
