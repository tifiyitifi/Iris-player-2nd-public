import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_zustand/flutter_zustand.dart';
import 'package:iris/features/background_playback/store/use_background_playback_store.dart';
import 'package:iris/features/meta_settings/contributions/settings_catalog.dart';
import 'package:iris/features/meta_settings/engine/def_visibility.dart';
import 'package:iris/features/meta_settings/model/enum/settings_section.dart';
import 'package:iris/features/meta_settings/model/setting_def.dart';
import 'package:iris/features/meta_settings/model/settings_group.dart';
import 'package:iris/features/meta_settings/view/setting_texts.dart';
import 'package:iris/features/meta_settings/view/widgets/setting_row.dart';
import 'package:iris/features/meta_settings/view/widgets/settings_group_index.dart';
import 'package:iris/store/use_app_store.dart';
import 'package:iris/utils/get_localizations.dart';
import 'package:iris/utils/platform.dart';
import 'package:iris/widgets/adaptive/keyboard_inset_padder.dart';
import 'package:iris/widgets/popups/settings/about.dart';
import 'package:iris/widgets/popups/settings/dependencies.dart';

/// Metadata-driven settings page - the "written once" renderer.
///
/// Play/General render from contribution defs as a two-level master/detail:
/// the index lists one entry per semantic group, the detail lists that group's
/// rows. About/Dependencies reuse the legacy widgets verbatim (static content,
/// no value semantics).
///
/// PERFORMANCE (phone-relevant):
///  - the page subscribes only to the gate flags `DefVisibility` rules
///    consult, NOT the whole [AppState];
///  - both levels are lazy `ListView.builder`s, so off-screen rows are never
///    constructed;
///  - generic rows resolve their OWN field via a per-state cached JSON view
///    (SettingRow), so one toggle does not serialize/rebuild the whole page.
class MetaSettingsPage extends HookWidget {
  const MetaSettingsPage({super.key});

  /// All defs merged + validated once; contributions are const data.
  static final List<SettingDef> _defs = SettingsCatalog.defs;

  static String _platformName(TargetPlatform p) => switch (p) {
        TargetPlatform.android => 'android',
        TargetPlatform.iOS => 'ios',
        TargetPlatform.windows => 'windows',
        TargetPlatform.linux => 'linux',
        TargetPlatform.macOS => 'macos',
        _ => '',
      };

  static bool visibleOnCurrentPlatform(SettingDef def) {
    if (def.platforms.isEmpty) return true;
    final name = _platformName(defaultTargetPlatform);
    return def.platforms.contains(name);
  }

  /// A row is rendered only when the platform supports it AND its feature is
  /// currently available. Grouping filters members with this same predicate.
  static bool isRowVisible(SettingDef def) =>
      visibleOnCurrentPlatform(def) && DefVisibility.isVisible(def.key);

  @override
  Widget build(BuildContext context) {
    final t = getLocalizations(context);
    // Rebuild only when a flag a DefVisibility rule reads changes.
    useAppStore().select(
        context,
        (s) => (
              s.useMetadataSettings,
              s.useLegacyStoragePersistence,
              s.useScenarioDrivenPlayback,
              s.desktopCenterZonePhoneMode,
            ));
    // The pip/split sub-rows are gated on the chosen layout (DefVisibility), so
    // a layout change made in a dialog must re-evaluate the gate on this page.
    useBackgroundPlaybackStore().select(context, (s) => s.bgVideoLayout);

    final tabController = useTabController(initialLength: 4);
    // The active tab is state of its own: PopScope's canPop must follow the
    // visible tab, not "some tab has a group open" (back on About would
    // otherwise be swallowed by a group left open in Play).
    final activeIndex = useState(tabController.index);
    useEffect(() {
      void onTabChanged() => activeIndex.value = tabController.index;
      tabController.addListener(onTabChanged);
      return () => tabController.removeListener(onTabChanged);
    }, [tabController]);
    final search = useTextEditingController();
    final query = useState('');
    // One open group per section: the map survives tab switches because it
    // lives here, above the lazily built TabBarView pages.
    final selected = useState<Map<SettingsSection, String>>(
        const <SettingsSection, String>{});

    void clearSearch() {
      search.clear();
      query.value = '';
    }

    void openGroup(SettingsSection section, String id) {
      selected.value = {...selected.value, section: id};
    }

    void closeGroup(SettingsSection section) {
      if (!selected.value.containsKey(section)) return;
      selected.value = Map<SettingsSection, String>.of(selected.value)
        ..remove(section);
    }

    SettingsSection? sectionOfTab(int index) => switch (index) {
          0 => SettingsSection.play,
          1 => SettingsSection.general,
          _ => null,
        };

    final activeSection = sectionOfTab(activeIndex.value);

    Widget sectionHost(SettingsSection section) => SettingsSectionList(
          section: section,
          selectedGroupId: selected.value[section],
          onOpenGroup: (id) => openGroup(section, id),
          onCloseGroup: () => closeGroup(section),
        );

    final tabs = <ITab>[
      ITab(title: t.play, child: sectionHost(SettingsSection.play)),
      ITab(title: t.general, child: sectionHost(SettingsSection.general)),
      ITab(title: t.about, child: const About()),
      ITab(title: t.dependencies, child: const Dependencies()),
    ];

    return KeyboardInsetPadder(
      child: PopScope(
        // One back step per level: search first, then the open group, then the
        // popup itself. The popup route's own dismiss paths (barrier tap,
        // swipe) bypass this on purpose and always close the whole popup.
        canPop: query.value.isEmpty &&
            (activeSection == null ||
                !selected.value.containsKey(activeSection)),
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (query.value.isNotEmpty) {
            clearSearch();
            return;
          }
          final section = activeSection;
          if (section != null) closeGroup(section);
        },
        child: Column(
          children: [
            _SettingsSearchField(
              controller: search,
              hasQuery: query.value.isNotEmpty,
              onChanged: (value) => query.value = value,
              onClear: clearSearch,
            ),
            Expanded(
              child: query.value.isEmpty
                  ? TabBarView(
                      controller: tabController,
                      children: [
                        for (final tab in tabs)
                          Card(
                            color: Colors.transparent,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: tab.child,
                          ),
                      ],
                    )
                  : SettingsSearchResults(query: query.value),
            ),
            Divider(
              color:
                  Theme.of(context).colorScheme.primary.withValues(alpha: 0.25),
              height: 0,
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(0, 0, 4, 0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.start,
                children: [
                  // Flexible so four scrollable tabs + close button fit
                  // constrained panels (phone landscape) without overflow.
                  Flexible(
                    child: TabBar(
                        controller: tabController,
                        isScrollable: true,
                        tabAlignment: TabAlignment.start,
                        dividerColor: Colors.transparent,
                        // A tab tap is a navigation request: leave search mode
                        // instead of filtering an unrelated tab.
                        onTap: (_) => clearSearch(),
                        tabs: tabs.map((e) => Tab(text: e.title)).toList()),
                  ),
                  IconButton(
                    tooltip: '${t.close} ( Escape )',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ITab {
  final String title;
  final Widget child;

  const ITab({
    required this.title,
    required this.child,
  });
}

/// Inline search field: filters BOTH Play and General at once.
class _SettingsSearchField extends StatelessWidget {
  const _SettingsSearchField({
    required this.controller,
    required this.hasQuery,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final bool hasQuery;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final t = getLocalizations(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: TextField(
        controller: controller,
        // IME contract: autofocus is desktop-only.
        autofocus: isDesktop,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: t.settings_search_hint,
          prefixIcon: const Icon(Icons.search_rounded),
          suffixIcon: hasQuery
              ? IconButton(
                  tooltip: t.close,
                  icon: const Icon(Icons.clear_rounded),
                  onPressed: onClear,
                )
              : null,
          isDense: true,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        onChanged: onChanged,
      ),
    );
  }
}

/// Flat, grouped search results across every settings section.
class SettingsSearchResults extends HookWidget {
  const SettingsSearchResults({super.key, required this.query});

  final String query;

  @override
  Widget build(BuildContext context) {
    // Same gate inputs as the section list: rows gated by DefVisibility must
    // not become searchable while their feature is unavailable.
    useAppStore().select(
        context,
        (s) => (
              s.useMetadataSettings,
              s.useLegacyStoragePersistence,
              s.useScenarioDrivenPlayback,
              s.desktopCenterZonePhoneMode,
            ));
    useBackgroundPlaybackStore().select(context, (s) => s.bgVideoLayout);

    final t = getLocalizations(context);
    final needle = query.trim().toLowerCase();
    final entries = <_SearchEntry>[];
    for (final section in SettingsSection.values) {
      final groups = SettingsGrouping.groupsFor(
        section,
        MetaSettingsPage._defs,
        isVisible: MetaSettingsPage.isRowVisible,
      );
      for (final group in groups) {
        final groupLabel = settingsGroupLabel(group, section, t);
        final matched = group.defs.where((def) {
          final subtitle = def.subtitleKey == null
              ? ''
              : SettingTexts.subtitle(def.subtitleKey!, t);
          return [
            SettingTexts.title(def.titleKey, t),
            subtitle,
            groupLabel,
            def.key,
          ].any((text) => text.toLowerCase().contains(needle));
        }).toList(growable: false);
        if (matched.isEmpty) continue;
        entries.add(_SearchHeader(groupLabel));
        entries.addAll(matched.map(_SearchRow.new));
      }
    }
    if (entries.isEmpty) {
      return Center(child: Text(t.settings_search_empty));
    }
    return ListView.builder(
      itemCount: entries.length,
      itemBuilder: (context, index) {
        final entry = entries[index];
        return switch (entry) {
          _SearchHeader(:final text) => Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Text(
                text,
                style: Theme.of(context)
                    .textTheme
                    .labelLarge
                    ?.copyWith(color: Theme.of(context).colorScheme.primary),
              ),
            ),
          _SearchRow(:final def) =>
            SettingRow(key: ValueKey(def.key), def: def),
        };
      },
    );
  }
}

sealed class _SearchEntry {
  const _SearchEntry();
}

class _SearchHeader extends _SearchEntry {
  const _SearchHeader(this.text);

  final String text;
}

class _SearchRow extends _SearchEntry {
  const _SearchRow(this.def);

  final SettingDef def;
}

/// Section host: renders the group index, or one open group's detail.
///
/// The gate inputs live HERE, next to the `DefVisibility` call that reads
/// them: a rule added by a contribution must rebuild the list on its own,
/// without the page having to know about a new store.
class SettingsSectionList extends HookWidget {
  const SettingsSectionList({
    super.key,
    required this.section,
    this.selectedGroupId,
    required this.onOpenGroup,
    required this.onCloseGroup,
  });

  final SettingsSection section;
  final String? selectedGroupId;
  final ValueChanged<String> onOpenGroup;
  final VoidCallback onCloseGroup;

  @override
  Widget build(BuildContext context) {
    useAppStore().select(
        context,
        (s) => (
              s.useMetadataSettings,
              s.useLegacyStoragePersistence,
              s.useScenarioDrivenPlayback,
              s.desktopCenterZonePhoneMode,
            ));
    useBackgroundPlaybackStore().select(context, (s) => s.bgVideoLayout);

    final groups = SettingsGrouping.groupsFor(
      section,
      MetaSettingsPage._defs,
      isVisible: MetaSettingsPage.isRowVisible,
    );

    final id = selectedGroupId;
    if (id == null) {
      return SettingsGroupIndex(
        section: section,
        groups: groups,
        onOpen: onOpenGroup,
      );
    }
    SettingsGroup? group;
    for (final g in groups) {
      if (g.id == id) {
        group = g;
        break;
      }
    }
    if (group == null) {
      // A gate/layout change emptied the open group: return to the index
      // instead of leaving the user on a blank page.
      WidgetsBinding.instance.addPostFrameCallback((_) => onCloseGroup());
      return const SizedBox.shrink();
    }
    return SettingsGroupDetail(
      section: section,
      group: group,
      onBack: onCloseGroup,
    );
  }
}
