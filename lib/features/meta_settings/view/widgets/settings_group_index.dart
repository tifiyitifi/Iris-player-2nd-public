import 'package:flutter/material.dart';
import 'package:iris/features/meta_settings/model/enum/settings_section.dart';
import 'package:iris/features/meta_settings/model/settings_group.dart';
import 'package:iris/features/meta_settings/view/setting_icons.dart';
import 'package:iris/features/meta_settings/view/setting_texts.dart';
import 'package:iris/features/meta_settings/view/widgets/setting_row.dart';
import 'package:iris/l10n/app_localizations.dart';
import 'package:iris/utils/get_localizations.dart';

/// Localized group title. The fallback group (rows before any leader) renders
/// the section's own tab title instead of inventing a key.
String settingsGroupLabel(
    SettingsGroup group, SettingsSection section, AppLocalizations t) {
  final key = group.labelKey;
  if (key != null) {
    final label = SettingTexts.groupLabel(key, t);
    if (label.isNotEmpty) return label;
  }
  return section == SettingsSection.play ? t.play : t.general;
}

/// First level of the settings page: one row per semantic group.
///
/// Lazy on purpose - the phone viewport never constructs the groups below the
/// fold (and never constructs any setting row at all).
class SettingsGroupIndex extends StatelessWidget {
  const SettingsGroupIndex({
    super.key,
    required this.section,
    required this.groups,
    required this.onOpen,
  });

  final SettingsSection section;
  final List<SettingsGroup> groups;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final t = getLocalizations(context);
    final theme = Theme.of(context);
    return ListView.builder(
      itemCount: groups.length,
      itemBuilder: (context, index) {
        final group = groups[index];
        return ListTile(
          key: ValueKey('settings-group-${group.id}'),
          leading: Icon(SettingIcons.groupIcon(group.id)),
          title: Text(settingsGroupLabel(group, section, t)),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                t.settings_group_items(group.defs.length),
                style: theme.textTheme.labelMedium
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(width: 4),
              const Icon(Icons.chevron_right_rounded),
            ],
          ),
          onTap: () => onOpen(group.id),
        );
      },
    );
  }
}

/// Second level: one group's rows, with a back affordance to the index.
class SettingsGroupDetail extends StatelessWidget {
  const SettingsGroupDetail({
    super.key,
    required this.section,
    required this.group,
    required this.onBack,
  });

  final SettingsSection section;
  final SettingsGroup group;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final t = getLocalizations(context);
    final theme = Theme.of(context);
    return Column(
      children: [
        InkWell(
          onTap: onBack,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              children: [
                IconButton(
                  tooltip: t.back,
                  icon: const Icon(Icons.arrow_back_rounded),
                  onPressed: onBack,
                ),
                Icon(SettingIcons.groupIcon(group.id)),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    settingsGroupLabel(group, section, t),
                    style: theme.textTheme.titleSmall,
                  ),
                ),
              ],
            ),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView.builder(
            itemCount: group.defs.length,
            itemBuilder: (context, index) {
              final def = group.defs[index];
              return SettingRow(key: ValueKey(def.key), def: def);
            },
          ),
        ),
      ],
    );
  }
}
