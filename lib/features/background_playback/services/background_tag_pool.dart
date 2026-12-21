import 'package:iris/features/tag_play/model/domain/tag_play_tag.dart';
import 'package:iris/features/tag_play/model/enum/tag_system_kind.dart';
import 'package:iris/models/db/db_module.dart';

/// The reserved 「副音备选」 tag, or null when it does not exist yet.
Future<TagPlayTag?> reservedBackgroundTag() async {
  try {
    final tags = await DbModule.tagPlayRepo.tags();
    for (final t in tags) {
      if (t.systemKind == TagSystemKind.backgroundVoiceCandidate) return t;
    }
  } catch (_) {
    // No tag DB (store-free test): 副音 has no candidates.
  }
  return null;
}

/// The reserved 「副音备选」tag id, or null when it does not exist yet.
Future<int?> reservedBackgroundTagId() async =>
    (await reservedBackgroundTag())?.id;
