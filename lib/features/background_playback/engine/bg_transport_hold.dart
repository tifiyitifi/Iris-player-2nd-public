import 'package:flutter/foundation.dart';

/// One-way latch that keeps the fg↔bg transport mirror from reading a
/// step/frame-step/open-induced 副音 pause as a USER pause.
///
/// The pair's mirror is state-driven: the control target is the master and its
/// play/pause state is copied onto the other side. A queue move (next/prev, a
/// row tap) or a frame step changes the 副音 transport for its own reasons, so
/// without this latch handing the controls to a paused 副音 paused the VIDEO.
///
/// Raised by those actions, cleared by the next explicit user transport command
/// (`setActiveTransportFlag`) or when 副音 actually starts playing again. It is
/// session-only UI coordination, never persisted.
class BgTransportHold {
  BgTransportHold._();

  static final BgTransportHold instance = BgTransportHold._();

  final ValueNotifier<bool> held = ValueNotifier<bool>(false);

  bool get isHeld => held.value;

  void raise() {
    if (!held.value) held.value = true;
  }

  void clear() {
    if (held.value) held.value = false;
  }

  /// Test isolation: a leaked hold would silence the mirror in the next case.
  @visibleForTesting
  void reset() => held.value = false;
}
