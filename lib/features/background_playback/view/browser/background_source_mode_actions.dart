import 'package:flutter/material.dart';
import 'package:iris/features/background_playback/model/enum/background_source_mode.dart';
import 'package:iris/features/background_playback/model/enum/background_sync_mode.dart';
import 'package:iris/features/paginated_browser/models/generic_browser_models.dart';
import 'package:iris/features/scenario_playback/actions/scenario_playback_common.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario.dart';
import 'package:iris/features/scenario_playback/store/use_playback_scenario_store.dart';
import 'package:iris/l10n/app_localizations.dart';
import 'package:iris/utils/get_localizations.dart';

/// The source-set menu of the 副音 sources page (ADR 0033).
///
/// 副音's source rows are ordinary scenario rows; its modes decide WHO writes
/// them. This menu is the only writer of the mode, and every mode action calls
/// the explicit sync ([syncBackgroundWorkspaceSources]) on the edit event so
/// the UI and the playback path can never disagree about when it runs.
///
/// [onChanged] reloads the page after a write (the rows may have been
/// rewritten by the sync).
List<PageAction> buildBackgroundSourceModeActions(
  BuildContext context, {
  required Scenario scenario,
  required Future<void> Function() onChanged,
}) {
  final t = getLocalizations(context);
  final mode = scenario.effectiveBackgroundSourceMode;
  final sync = scenario.effectiveBackgroundSyncMode;
  return [
    PageAction(
      icon: const Icon(Icons.dynamic_feed_outlined, size: 18),
      label: t.bg_source_mode_menu,
      subActions: [
        for (final value in BackgroundSourceMode.values)
          PageAction(
            icon: Icon(_modeIcon(value), size: 16),
            label: _modeLabel(t, value),
            checked: value == mode,
            onPressed: () => _selectMode(context, scenario, value, onChanged),
          ),
        if (mode != BackgroundSourceMode.custom) ...[
          PageAction(
            icon: Icon(
              sync == BackgroundSyncMode.automatic
                  ? Icons.autorenew_rounded
                  : Icons.sync_rounded,
              size: 16,
            ),
            label: sync == BackgroundSyncMode.automatic
                ? t.bg_source_sync_auto
                : t.bg_source_sync_manual,
            onPressed: () => _toggleSyncMode(scenario, onChanged),
          ),
          PageAction(
            icon: const Icon(Icons.refresh_rounded, size: 16),
            label: t.bg_source_sync_now,
            onPressed: () => _syncNow(onChanged),
          ),
          PageAction(
            icon: const Icon(Icons.edit_outlined, size: 16),
            label: t.bg_source_switch_to_custom,
            onPressed: () => _selectMode(
              context,
              scenario,
              BackgroundSourceMode.custom,
              onChanged,
            ),
          ),
        ],
        PageAction(
          icon: const Icon(Icons.folder_open_rounded, size: 16),
          label: t.bg_source_load_scenario,
          onPressed: () => _loadScenario(context, scenario, onChanged),
        ),
      ],
    ),
  ];
}

String _modeLabel(AppLocalizations t, BackgroundSourceMode mode) =>
    switch (mode) {
      BackgroundSourceMode.tagOnly => t.bg_source_mode_tag_only,
      BackgroundSourceMode.tagAndForeground => t.bg_source_mode_tag_and_foreground,
      BackgroundSourceMode.foregroundOnly => t.bg_source_mode_foreground_only,
      BackgroundSourceMode.custom => t.bg_source_mode_custom,
    };

IconData _modeIcon(BackgroundSourceMode mode) => switch (mode) {
      BackgroundSourceMode.tagOnly => Icons.sell_outlined,
      BackgroundSourceMode.tagAndForeground => Icons.link_rounded,
      BackgroundSourceMode.foregroundOnly => Icons.movie_outlined,
      BackgroundSourceMode.custom => Icons.edit_note_rounded,
    };

/// Writes [mode] and, for a synced mode, applies the sync immediately.
///
/// Entering a synced mode is destructive (the sync rewrites the source rows),
/// so it is confirmed first; switching to `custom` keeps the current rows and
/// only stops the sync.
Future<void> _selectMode(
  BuildContext context,
  Scenario scenario,
  BackgroundSourceMode mode,
  Future<void> Function() onChanged,
) async {
  if (mode == scenario.effectiveBackgroundSourceMode) return;
  if (mode != BackgroundSourceMode.custom) {
    final t = getLocalizations(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t.bg_source_mode_confirm_title),
        content: Text(t.bg_source_mode_confirm_sync),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(t.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(t.ok),
          ),
        ],
      ),
    );
    if (ok != true) return;
  }
  await usePlaybackScenarioStore().setBackgroundSourceMode(scenario.id, mode);
  if (mode != BackgroundSourceMode.custom) {
    await syncBackgroundWorkspaceSources(forceSync: true);
  }
  await onChanged();
}

Future<void> _toggleSyncMode(
  Scenario scenario,
  Future<void> Function() onChanged,
) async {
  final next =
      scenario.effectiveBackgroundSyncMode == BackgroundSyncMode.automatic
          ? BackgroundSyncMode.manual
          : BackgroundSyncMode.automatic;
  await usePlaybackScenarioStore().setBackgroundSyncMode(scenario.id, next);
  // Auto refresh means "apply now"; manual only applies on demand.
  if (next == BackgroundSyncMode.automatic) {
    await syncBackgroundWorkspaceSources(forceSync: true);
  }
  await onChanged();
}

Future<void> _syncNow(Future<void> Function() onChanged) async {
  await syncBackgroundWorkspaceSources(forceSync: true);
  await onChanged();
}

/// Loads any scenario into the 副音 workspace.
///
/// A load is an ordinary `overrideWorkspace`, then the workspace becomes
/// `custom`: the loaded definition is the user's now, and a later sync must
/// not silently overwrite it (ADR 0033).
Future<void> _loadScenario(
  BuildContext context,
  Scenario workspace,
  Future<void> Function() onChanged,
) async {
  final store = usePlaybackScenarioStore();
  final t = getLocalizations(context);
  final choices = store.state.scenarios
      .where((s) => s.id != workspace.id)
      .toList()
    ..sort((a, b) => a.name.compareTo(b.name));
  if (choices.isEmpty) return;
  final picked = await showDialog<Scenario>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: Text(t.bg_source_load_scenario),
      children: [
        for (final s in choices)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, s),
            child: Text(s.name, overflow: TextOverflow.ellipsis),
          ),
      ],
    ),
  );
  if (picked == null || !context.mounted) return;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(t.bg_source_load_confirm_title),
      content: Text(t.bg_source_load_confirm_body(picked.name)),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(t.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(t.ok),
        ),
      ],
    ),
  );
  if (ok != true) return;
  await store.overrideWorkspace(workspace: workspace, source: picked);
  await store.setBackgroundSourceMode(
    workspace.id,
    BackgroundSourceMode.custom,
  );
  await store.notifyQueueRefetch();
  await onChanged();
}
