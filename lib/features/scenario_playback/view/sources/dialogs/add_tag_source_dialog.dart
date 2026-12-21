import 'package:flutter/material.dart';
import 'package:iris/features/tag_play/model/domain/tag_play_tag.dart';
import 'package:iris/features/tag_play/playback/tag_play_controller.dart';
import 'package:iris/models/db/db_module.dart';
import 'package:iris/utils/get_localizations.dart';
import 'package:iris/widgets/dialogs/show_message_dialog.dart';

/// Lets the user pick a tag to add as a scenario source.
///
/// Returns the picked tag, or null when cancelled / unavailable. The caller
/// owns the "add + signal definition changed" step.
Future<TagPlayTag?> showTagSourcePickerDialog(BuildContext context) async {
  if (!TagPlayGate.enabled) return null;
  final tags = await DbModule.tagPlayRepo.tags();
  if (!context.mounted) return null;
  final t = getLocalizations(context);
  if (tags.isEmpty) {
    await showMessageDialog(
      Navigator.of(context, rootNavigator: true),
      message: t.tag_lib_empty,
    );
    return null;
  }

  return showDialog<TagPlayTag>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(t.tag_lib_add_as_source),
      content: SizedBox(
        width: 360,
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final tag in tags)
              ListTile(
                leading: Icon(
                  Icons.sell_rounded,
                  color: Theme.of(dialogContext).colorScheme.primary,
                ),
                title: Text(tag.name, maxLines: 1,
                    overflow: TextOverflow.ellipsis),
                subtitle: tag.description.isEmpty ? null : Text(
                  tag.description,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => Navigator.pop(dialogContext, tag),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: Text(t.cancel),
        ),
      ],
    ),
  );
}
