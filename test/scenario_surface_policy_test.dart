import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario_surface_policy.dart';

void main() {
  group('ScenarioSurfacePolicy', () {
    test('an empty closed list allows every capability', () {
      const policy = ScenarioSurfacePolicy();
      for (final capability in ScenarioSurfaceCapability.values) {
        expect(policy.allows(capability), isTrue, reason: '$capability');
      }
    });

    test('the foreground surface is full parity', () {
      const policy = ScenarioSurfacePolicy.foreground;
      expect(policy.closed, isEmpty);
      for (final capability in ScenarioSurfaceCapability.values) {
        expect(policy.allows(capability), isTrue, reason: '$capability');
      }
    });

    test('the background surface closes exactly the product list', () {
      const policy = ScenarioSurfacePolicy.background;
      expect(policy.closed, {
        ScenarioSurfaceCapability.virtualMerge,
        ScenarioSurfaceCapability.setAsActiveForeground,
        ScenarioSurfaceCapability.openInNewWindow,
        ScenarioSurfaceCapability.storagesDbTabs,
      });
      for (final capability in policy.closed) {
        expect(policy.allows(capability), isFalse, reason: '$capability');
      }
    });

    test('a policy with one closed capability allows the rest', () {
      const policy = ScenarioSurfacePolicy(
        closed: {ScenarioSurfaceCapability.virtualMerge},
      );
      expect(policy.allows(ScenarioSurfaceCapability.virtualMerge), isFalse);
      expect(policy.allows(ScenarioSurfaceCapability.openInNewWindow), isTrue);
    });

    test('policies compare by their closed set', () {
      expect(
        const ScenarioSurfacePolicy(
          closed: {ScenarioSurfaceCapability.virtualMerge},
        ),
        const ScenarioSurfacePolicy(
          closed: {ScenarioSurfaceCapability.virtualMerge},
        ),
      );
      expect(
        const ScenarioSurfacePolicy(),
        isNot(const ScenarioSurfacePolicy(
          closed: {ScenarioSurfaceCapability.virtualMerge},
        )),
      );
    });
  });
}
