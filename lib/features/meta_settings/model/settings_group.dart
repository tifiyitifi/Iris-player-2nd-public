import 'package:flutter/foundation.dart';
import 'package:iris/features/meta_settings/model/enum/settings_section.dart';
import 'package:iris/features/meta_settings/model/setting_def.dart';

/// One rendered group of the settings page: the rows behind one index entry.
@immutable
class SettingsGroup {
  const SettingsGroup({
    required this.id,
    required this.labelKey,
    required this.defs,
  });

  /// Stable identity: the leader row's `groupHeaderKey`, or
  /// [ungroupedId] for the defensive fallback.
  final String id;

  /// ARB-backed label key. Null only for the fallback group, which renders
  /// the section title instead.
  final String? labelKey;

  /// Rows that are currently visible, in catalog order.
  final List<SettingDef> defs;

  /// Id of rows that appear before any group leader. The catalog test
  /// `no catalog section starts with an ungrouped row` keeps this empty in
  /// production; it exists so a new contribution degrades to a titled group
  /// instead of dropping rows.
  static const String ungroupedId = '@ungrouped';
}

/// Splits one settings section into the groups the page renders.
///
/// Membership is decided on the FULL catalog, exactly like the flat list this
/// replaces: a row belongs to the most recent leader above it. Visibility
/// filtering happens afterwards, so hiding a leader (platform gate,
/// `DefVisibility`) never moves its rows into the previous group - the
/// Android screenshot row would otherwise land under Sub Audio, whose leader
/// is the last desktop-visible one above it.
abstract final class SettingsGrouping {
  static List<SettingsGroup> groupsFor(
    SettingsSection section,
    Iterable<SettingDef> catalog, {
    bool Function(SettingDef def)? isVisible,
  }) {
    final keep = isVisible ?? (_) => true;
    final groups = <SettingsGroup>[];
    var currentId = SettingsGroup.ungroupedId;
    String? currentLabel;
    var currentDefs = <SettingDef>[];

    void flush() {
      final visible = currentDefs.where(keep).toList(growable: false);
      if (visible.isNotEmpty) {
        groups.add(SettingsGroup(
          id: currentId,
          labelKey: currentLabel,
          defs: visible,
        ));
      }
      currentDefs = <SettingDef>[];
    }

    for (final def in catalog) {
      if (def.section != section) continue;
      final leader = def.groupHeaderKey;
      if (leader != null) {
        flush();
        currentId = leader;
        currentLabel = leader;
      }
      currentDefs.add(def);
    }
    flush();
    return groups;
  }
}
