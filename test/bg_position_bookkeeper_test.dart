import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/background_playback/store/use_background_playback_store.dart';
import 'package:iris/models/file.dart';

/// ADR 0027: at runtime the 副音 playback provider is the single writer of the
/// bg scenario's current occurrence; the store delegates instead of writing it
/// itself. The store's own write remains only as the store-free fallback.
void main() {
  test('the store books the position through the attached provider', () async {
    final bg = useBackgroundPlaybackStore();
    addTearDown(() => bg.attachPositionBookkeeper(null));
    final file = FileItem(
      storageId: 'st1',
      name: 'a.mp4',
      uri: 'A/a.mp4',
      path: const ['A', 'a.mp4'],
    );
    final other = FileItem(
      storageId: 'st1',
      name: 'b.mp4',
      uri: 'A/b.mp4',
      path: const ['A', 'b.mp4'],
    );
    bg.set(bg.state.copyWith(
      queue: [other, other, file],
      queueWindowStart: 10,
      currentIndex: 2,
    ));

    final booked = <(String, int)>[];
    bg.attachPositionBookkeeper((entry, {required int index}) async {
      booked.add((entry.path, index));
    });

    await bg.debugPersistCurrentOccurrence();

    expect(booked.single, ('A/a.mp4', 12),
        reason: 'the global scenario index, not the page-local row');
  });
}
