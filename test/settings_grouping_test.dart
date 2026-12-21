import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/meta_settings/contributions/settings_catalog.dart';
import 'package:iris/features/meta_settings/model/enum/setting_value_type.dart';
import 'package:iris/features/meta_settings/model/enum/setting_widget_kind.dart';
import 'package:iris/features/meta_settings/model/enum/settings_section.dart';
import 'package:iris/features/meta_settings/model/setting_def.dart';
import 'package:iris/features/meta_settings/model/settings_group.dart';
import 'package:iris/features/meta_settings/view/setting_icons.dart';

SettingDef _def(
  String key,
  int order, {
  SettingsSection section = SettingsSection.play,
  String? group,
  List<String> platforms = const [],
}) =>
    SettingDef(
      key: key,
      section: section,
      valueType: SettingValueType.bool,
      widgetKind: SettingWidgetKind.toggle,
      titleKey: key,
      groupHeaderKey: group,
      platforms: platforms,
      sortOrder: order,
    );

void main() {
  group('SettingsGrouping', () {
    test('every row belongs to exactly one group, in catalog order', () {
      for (final section in SettingsSection.values) {
        final groups =
            SettingsGrouping.groupsFor(section, SettingsCatalog.defs);
        final flattened = [
          for (final g in groups) ...g.defs.map((d) => d.key),
        ];
        final expected = SettingsCatalog.defs
            .where((d) => d.section == section)
            .map((d) => d.key)
            .toList();
        expect(flattened, expected,
            reason: '$section rows must keep catalog order exactly once');
      }
    });

    test('rows before the first leader fall into the section fallback group',
        () {
      final groups = SettingsGrouping.groupsFor(SettingsSection.play, [
        _def('a.one', 1),
        _def('a.two', 2),
        _def('b.one', 3, group: 'group_b'),
        _def('b.two', 4),
      ]);
      expect(groups.map((g) => g.id), [SettingsGroup.ungroupedId, 'group_b']);
      expect(groups.first.labelKey, isNull);
      expect(groups.last.defs.map((d) => d.key), ['b.one', 'b.two']);
    });

    test('a group disappears when all its rows are filtered out', () {
      final groups = SettingsGrouping.groupsFor(
        SettingsSection.play,
        [
          _def('a.one', 1, group: 'group_a'),
          _def('a.two', 2),
          _def('b.one', 3, group: 'group_b'),
        ],
        isVisible: (d) => !d.key.startsWith('a.'),
      );
      expect(groups.map((g) => g.id), ['group_b']);
    });

    test('a hidden leader keeps its group label for visible members', () {
      final groups = SettingsGrouping.groupsFor(
        SettingsSection.play,
        [
          _def('a.leader', 1, group: 'group_a'),
          _def('a.member', 2),
          _def('b.leader', 3, group: 'group_b'),
        ],
        isVisible: (d) => d.key != 'a.leader',
      );
      final a = groups.firstWhere((g) => g.id == 'group_a');
      expect(a.labelKey, 'group_a');
      expect(a.defs.map((d) => d.key), ['a.member']);
    });

    test('no catalog section starts with an ungrouped row', () {
      for (final section in SettingsSection.values) {
        final first =
            SettingsCatalog.defs.firstWhere((d) => d.section == section);
        expect(first.groupHeaderKey, isNotNull,
            reason: '$section starts before any group leader');
      }
    });

    test('every group key resolves an index icon', () {
      for (final section in SettingsSection.values) {
        for (final group
            in SettingsGrouping.groupsFor(section, SettingsCatalog.defs)) {
          expect(SettingIcons.groupKeys, contains(group.id),
              reason: '${group.id} would render the generic gear');
        }
      }
    });

    test('screenshot rows share their own group on every platform', () {
      final all = [
        for (final s in SettingsSection.values)
          ...SettingsGrouping.groupsFor(s, SettingsCatalog.defs),
      ];
      final mobile = all.firstWhere(
          (g) => g.defs.any((d) => d.key == 'screenshot.mobileDir'));
      final desktop = all.firstWhere(
          (g) => g.defs.any((d) => d.key == 'screenshot.desktopDir'));
      expect(mobile.id, 'group_screenshots');
      expect(desktop.id, 'group_screenshots');
    });
  });
}
