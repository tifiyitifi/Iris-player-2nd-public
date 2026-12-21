import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/background_playback/model/domain/background_mapping.dart';
import 'package:iris/features/background_playback/model/enum/mapping_action.dart';
import 'package:iris/features/background_playback/services/bg_mapping_bands.dart';

void main() {
  MappingSegment segment({
    MappingAction action = MappingAction.playMedia,
    String? storageId = 's1',
    String? path = 'Anime/x.mp4',
    int? bgStartMs = 10000,
    int? bgEndMs = 20000,
    bool isActive = true,
  }) =>
      MappingSegment(
        action: action,
        fgStartMs: 0,
        fgEndMs: 5000,
        bgStorageId: storageId,
        bgPath: path,
        bgStartMs: bgStartMs,
        bgEndMs: bgEndMs,
        isActive: isActive,
      );

  const int duration = 40000;

  test('a band is the segment window as a fraction of the file', () {
    final bands = computeBgMappingBands(
      mappings: [segment()],
      fileStorageId: 's1',
      filePath: 'Anime/x.mp4',
      fileDurationMs: duration,
    );
    expect(bands, hasLength(1));
    expect(bands.single.start, closeTo(0.25, 1e-9));
    expect(bands.single.end, closeTo(0.5, 1e-9));
  });

  test('a window past the file end is clipped to it', () {
    final bands = computeBgMappingBands(
      mappings: [segment(bgStartMs: 30000, bgEndMs: 60000)],
      fileStorageId: 's1',
      filePath: 'Anime/x.mp4',
      fileDurationMs: duration,
    );
    expect(bands.single.start, closeTo(0.75, 1e-9));
    expect(bands.single.end, 1.0);
  });

  test('another file of the same storage draws nothing', () {
    final bands = computeBgMappingBands(
      mappings: [segment()],
      fileStorageId: 's1',
      filePath: 'Anime/y.mp4',
      fileDurationMs: duration,
    );
    expect(bands, isEmpty,
        reason: 'the storage id alone cannot name a file');
  });

  test('another storage draws nothing', () {
    final bands = computeBgMappingBands(
      mappings: [segment()],
      fileStorageId: 's2',
      filePath: 'Anime/x.mp4',
      fileDurationMs: duration,
    );
    expect(bands, isEmpty);
  });

  test('a silence span, an inactive segment and an unknown duration draw nothing',
      () {
    expect(
      computeBgMappingBands(
        mappings: [segment(action: MappingAction.silence)],
        fileStorageId: 's1',
        filePath: 'Anime/x.mp4',
        fileDurationMs: duration,
      ),
      isEmpty,
    );
    expect(
      computeBgMappingBands(
        mappings: [segment(isActive: false)],
        fileStorageId: 's1',
        filePath: 'Anime/x.mp4',
        fileDurationMs: duration,
      ),
      isEmpty,
    );
    expect(
      computeBgMappingBands(
        mappings: [segment()],
        fileStorageId: 's1',
        filePath: 'Anime/x.mp4',
        fileDurationMs: 0,
      ),
      isEmpty,
    );
  });
}
