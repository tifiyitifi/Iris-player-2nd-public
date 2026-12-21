import 'package:iris/features/background_playback/model/enum/background_source_mode.dart';
import 'package:iris/features/background_playback/services/background_tag_pool.dart';
import 'package:iris/features/scenario_playback/model/db/repositories/scenario_repository.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario_source.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_placement.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_source_kind.dart';
import 'package:iris/features/tag_play/model/domain/tag_play_tag.dart';
import 'package:iris/models/db/db_module.dart';

/// One source row the 副音 workspace should own, in queue order.
typedef _WantedSource = ({
  String storageId,
  String path,
  bool recursive,
  ScenarioSourceKind kind,
  int? tagId,
  String? tagUuid,
  ScenarioPlacement? placement,
});

String _identityOf(ScenarioSource s) => ScenarioRepository.sourceIdentityKey(
      storageId: s.storageId,
      path: s.path,
      tagUuid: s.tagUuid,
      tagId: s.tagId,
    );

String _identityOfWanted(_WantedSource w) => ScenarioRepository.sourceIdentityKey(
      storageId: w.storageId,
      path: w.path,
      tagUuid: w.tagUuid,
      tagId: w.tagId,
    );

/// Identity + the dimensions a rebuild must preserve: recursion is a scope and
/// placement only matters in custom order, but both are part of the mirrored
/// definition, so a change in either re-syncs.
String _signatureOf(ScenarioSource s) =>
    '${_identityOf(s)}|${s.recursive}|${s.placement?.name ?? ''}';

String _signatureOfWanted(_WantedSource w) =>
    '${_identityOfWanted(w)}|${w.recursive}|${w.placement?.name ?? ''}';

/// Keeps the 副音 workspace's source set at the shape its [mode] asks for
/// (ADR 0025/0033):
///
/// - [BackgroundSourceMode.tagOnly]: the reserved 「副音备选」 tag.
/// - [BackgroundSourceMode.tagAndForeground] (default): the tag plus a
///   SOURCE-LEVEL mirror of the paired foreground workspace.
/// - [BackgroundSourceMode.foregroundOnly]: the foreground mirror alone.
/// - [BackgroundSourceMode.custom]: never called; the user owns the rows.
///
/// 副音 is a second scenario instance, so its queue resolves from ITS OWN
/// source rows. The mirror copies rows (storage/path/recursion/kind, tag
/// identity, placement) and lets the 副音 resolver expand them; it never reads
/// the foreground's resolved items or its tag view.
///
/// - [foregroundScenarioId] null means the foreground workspace is not resolved
///   (legacy install, first boot): the tag row is ensured (when the mode wants
///   it) and the existing mirror is left alone. An EMPTY foreground is
///   different: its zero rows clear the mirror.
/// - [reservedTag] is the lookup seam (defaults to the reserved tag in the DB),
///   so a test can stage the missing-tag case without a process-wide DB.
/// - Writes only when the ordered row identities differ; returns whether
///   anything changed so the caller can signal one queue refetch.
Future<bool> syncBackgroundScenarioSources({
  required String backgroundScenarioId,
  String? foregroundScenarioId,
  BackgroundSourceMode mode = BackgroundSourceMode.tagAndForeground,
  ScenarioRepository? repo,
  Future<TagPlayTag?> Function()? reservedTag,
}) async {
  if (mode == BackgroundSourceMode.custom) return false;
  final r = repo ?? DbModule.scenarioRepo;
  final reserved = await (reservedTag ?? reservedBackgroundTag)();
  final current = await r.getSources(backgroundScenarioId);
  final wantsTag = mode != BackgroundSourceMode.foregroundOnly;

  if (foregroundScenarioId == null) {
    // Nothing to mirror yet: only the tag row can be managed. The existing
    // mirror is left untouched - deleting it would lose the last known one.
    final tag = reserved;
    if (!wantsTag) {
      // foregroundOnly: the tag is not part of this mode, so a row a previous
      // sync created must go. The mirror rows stay (an unresolved foreground
      // is not an empty one).
      if (tag == null) return false;
      final tagKey = _tagIdentity(tag.id, tag.uuid);
      final stale = current.where((s) => _identityOf(s) == tagKey).toList();
      if (stale.isEmpty) return false;
      // ONE transaction: a failure between removals must not leave the
      // workspace on a half-dropped tag set.
      await r.inTransaction(() async {
        for (final s in stale) {
          await r.removeSource(s.id);
        }
      });
      return true;
    }
    if (tag == null) return false;
    final tagKey = _tagIdentity(tag.id, tag.uuid);
    if (current.any((s) => _identityOf(s) == tagKey)) return false;
    await r.addSource(
      scenarioId: backgroundScenarioId,
      storageId: '',
      path: '',
      recursive: true,
      kind: ScenarioSourceKind.tagMembers,
      tagId: tag.id,
      tagUuid: tag.uuid,
    );
    return true;
  }

  final foreground = await r.getSources(foregroundScenarioId);
  final wanted = _wantedRows(foreground, reserved, mode);

  final same = current.length == wanted.length &&
      List.generate(
        current.length,
        (i) => _signatureOf(current[i]) == _signatureOfWanted(wanted[i]),
      ).every((ok) => ok);
  if (same) return false;

  await r.inTransaction(() async {
    // Keep the reserved tag row (its id is stable across syncs), rebuild the
    // rest from the foreground mirror.
    // The tag row is preserved across rebuilds only while the mode wants it;
    // `foregroundOnly` must drop it like any other row that left the set.
    final tagKey = (reserved == null || !wantsTag)
        ? null
        : _tagIdentity(reserved.id, reserved.uuid);
    ScenarioSource? kept;
    if (tagKey != null) {
      for (final s in current) {
        if (_identityOf(s) == tagKey) {
          kept = s;
          break;
        }
      }
    }
    for (final s in current) {
      if (kept != null && s.id == kept.id) continue;
      await r.removeSource(s.id);
    }
    for (final w in wanted) {
      if (kept != null && _identityOfWanted(w) == tagKey) continue;
      await r.addSource(
        scenarioId: backgroundScenarioId,
        storageId: w.storageId,
        path: w.path,
        recursive: w.recursive,
        kind: w.kind,
        tagId: w.tagId,
        tagUuid: w.tagUuid,
        placement: w.placement,
      );
    }
  });
  return true;
}

String _tagIdentity(int tagId, String? tagUuid) => ScenarioRepository
    .sourceIdentityKey(storageId: '', path: '', tagUuid: tagUuid, tagId: tagId);

/// The rows [mode] asks for, in order: the tag first (when the mode wants it),
/// then the foreground mirror. A foreground row that repeats the reserved tag
/// is skipped so the same tag never contributes twice.
List<_WantedSource> _wantedRows(
  List<ScenarioSource> foreground,
  TagPlayTag? reserved,
  BackgroundSourceMode mode,
) {
  final wanted = <_WantedSource>[];
  final seen = <String>{};
  if (reserved != null && mode != BackgroundSourceMode.foregroundOnly) {
    seen.add(_tagIdentity(reserved.id, reserved.uuid));
    wanted.add((
      storageId: '',
      path: '',
      recursive: true,
      kind: ScenarioSourceKind.tagMembers,
      tagId: reserved.id,
      tagUuid: reserved.uuid,
      placement: null,
    ));
  }
  if (mode == BackgroundSourceMode.tagOnly) return wanted;
  for (final s in foreground) {
    if (!seen.add(_identityOf(s))) continue;
    wanted.add((
      storageId: s.storageId,
      path: s.path,
      recursive: s.recursive,
      kind: s.sourceKind,
      tagId: s.tagId,
      tagUuid: s.tagUuid,
      placement: s.placement,
    ));
  }
  return wanted;
}
