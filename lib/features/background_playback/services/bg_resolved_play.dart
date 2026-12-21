import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:iris/features/background_playback/engine/background_queue_logic.dart';
import 'package:iris/features/background_playback/services/background_file_builder.dart';
import 'package:iris/features/background_playback/services/background_scenario_pool.dart';
import 'package:iris/features/background_playback/store/use_background_playback_store.dart';
import 'package:iris/features/media_library/model/media_lib/media_node.dart';
import 'package:iris/features/scenario_playback/model/domain/effective_playback_item.dart';
import 'package:iris/models/file.dart';
import 'package:iris/utils/get_localizations.dart';
import 'package:iris/widgets/dialogs/show_message_dialog.dart';

/// What a 副音 row tap did.
enum BgResolvedPlayOutcome {
  /// The runtime landed on the row (the queue may have slid its window).
  played,

  /// The row merges several files: 副音 plays real single files only, so there
  /// is no queue entry to land on.
  virtualRow,

  /// The file is not part of the 副音 source set right now.
  notInQueue,

  /// The file is the foreground's live media and the same-file guard is on.
  refusedForegroundFile,

  /// The scenario stream moved under the row; the caller should re-resolve.
  ignored,
}

/// Plays one RESOLVED row on the 副音 runtime (ADR 0034).
///
/// Deliberately not `ScenarioResolvedActions.playResolvedItem`: that path
/// overrides the FOREGROUND workspace and starts foreground playback, so a
/// 副音 surface that used it replaced the video the user was watching.
///
/// The landing is located by FILE IDENTITY through [BackgroundScenarioPool],
/// never by the row's `virtualIndex`: a preview resolves its page with its OWN
/// sort view, so that index is a position in a different order and the
/// runtime's identity check would refuse the jump (or, worse, land elsewhere).
Future<BgResolvedPlayOutcome> playBgResolvedItem(
  BuildContext context,
  EffectivePlaybackItem item,
) async {
  final bg = useBackgroundPlaybackStore();
  final MediaNode media = item.media;
  final t = getLocalizations(context);
  // Captured before the awaits below: the data source may be disposed while a
  // queue resolve is in flight, and the dialog must not follow a dead context.
  final navigator = Navigator.of(context, rootNavigator: true);

  if (item.virtualMerged || media is! MediaFile) {
    // A virtual-merged row stands for several files; 副音 has no merged entry.
    // (Its representative media IS a MediaFile, so the type alone never
    // detects it.)
    await _explain(
      navigator,
      title: t.bg_preview_virtual_row_title,
      body: t.bg_preview_virtual_row_body,
    );
    return BgResolvedPlayOutcome.virtualRow;
  }

  final FileItem file = backgroundFileItemFromMediaFile(media);
  final int? index = await BackgroundScenarioPool.shared.indexOf(file);
  if (index == null) {
    await _explain(
      navigator,
      title: t.bg_preview_not_in_queue_title,
      body: t.bg_preview_not_in_queue_body,
    );
    return BgResolvedPlayOutcome.notInQueue;
  }

  final outcome = await bg.jumpToOccurrence(
    virtualIndex: index,
    mediaKey: backgroundMediaKey(file),
    userInitiated: true,
  );
  switch (outcome) {
    case BgJumpOutcome.jumped:
      return BgResolvedPlayOutcome.played;
    case BgJumpOutcome.refusedForegroundFile:
      await _explain(
        navigator,
        title: t.bg_queue_same_file_title,
        body: t.bg_queue_same_file_body,
      );
      return BgResolvedPlayOutcome.refusedForegroundFile;
    case BgJumpOutcome.ignored:
      return BgResolvedPlayOutcome.ignored;
  }
}

Future<void> _explain(
  NavigatorState navigator, {
  required String title,
  required String body,
}) async {
  if (!navigator.mounted) return;
  await showMessageDialog(
    navigator,
    title: title,
    message: body,
    type: MessageDialogType.info,
  );
}
