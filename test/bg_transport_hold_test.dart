import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/background_playback/engine/bg_transport_hold.dart';

/// The fg↔bg transport mirror is state-driven: without this latch, handing the
/// controls to a paused 副音 (or stepping its queue) copied that pause onto the
/// video.
void main() {
  setUp(() => BgTransportHold.instance.reset());
  tearDown(() => BgTransportHold.instance.reset());

  test('raise holds until an explicit clear', () {
    final hold = BgTransportHold.instance;
    expect(hold.isHeld, isFalse);
    hold.raise();
    expect(hold.isHeld, isTrue);
    hold.clear();
    expect(hold.isHeld, isFalse);
  });

  test('raise is idempotent and clear is safe when idle', () {
    final hold = BgTransportHold.instance;
    hold.clear();
    expect(hold.isHeld, isFalse);
    hold.raise();
    hold.raise();
    expect(hold.isHeld, isTrue);
    hold.clear();
    hold.clear();
    expect(hold.isHeld, isFalse);
  });
}
