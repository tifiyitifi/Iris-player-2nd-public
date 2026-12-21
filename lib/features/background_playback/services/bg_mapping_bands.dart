import 'package:iris/features/background_playback/model/domain/background_mapping.dart';
import 'package:iris/utils/path_conv.dart';

/// Saved-mapping spans that fall on ONE 副音 file, as fractions of its local
/// duration - the projected slider's decoration.
///
/// A playMedia segment already carries its absolute 副音 window
/// ([MappingSegment.bgStartMs]..[MappingSegment.bgEndMs]) on the mapped file,
/// so a band needs no offset math: it is that window intersected with the file,
/// drawn only when the segment names the file the slider is showing (storage id
/// AND path - one storage holds many files).
List<({double start, double end})> computeBgMappingBands({
  required List<MappingSegment> mappings,
  required String fileStorageId,
  required String filePath,
  required int fileDurationMs,
}) {
  if (fileDurationMs <= 0 || mappings.isEmpty) {
    return const <({double start, double end})>[];
  }
  final String canonicalFile = canonicalDbPath(filePath);
  final double total = fileDurationMs.toDouble();
  final bands = <({double start, double end})>[];
  for (final m in mappings) {
    if (!m.isActive || !m.isPlayMedia) continue;
    final int? start = m.bgStartMs;
    final int? end = m.bgEndMs;
    if (start == null || end == null) continue;
    if (m.bgStorageId != fileStorageId) continue;
    if (canonicalDbPath(m.bgPath ?? '') != canonicalFile) continue;
    final int lo = start.clamp(0, fileDurationMs);
    final int hi = end.clamp(0, fileDurationMs);
    if (hi <= lo) continue;
    bands.add((start: lo / total, end: hi / total));
  }
  return bands;
}
