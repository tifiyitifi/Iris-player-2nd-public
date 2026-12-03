import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/scenario_playback/model/enum/queue_reveal.dart';
import 'package:iris/features/scenario_playback/store/use_playback_scenario_store.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/db/db_module.dart';

/// The viewport a `notifyQueueRefetch` reveal hint moves to (decision 0010).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('revealTargetPage', () {
    test('a head reveal lands on the first page', () {
      expect(
        revealTargetPage(
          QueueReveal.head,
          totalItems: 161,
          pageSize: 50,
          currentPage: 3,
        ),
        0,
      );
    });

    test('a tail reveal lands on the page that holds the last item', () {
      expect(
        revealTargetPage(
          QueueReveal.tail,
          totalItems: 161,
          pageSize: 50,
          currentPage: 0,
        ),
        3,
      );
      // An exact multiple: the last item opens the LAST page, not a new empty
      // one after it.
      expect(
        revealTargetPage(
          QueueReveal.tail,
          totalItems: 150,
          pageSize: 50,
          currentPage: 0,
        ),
        2,
      );
    });

    test('a reveal that is already satisfied moves nothing', () {
      expect(
        revealTargetPage(
          QueueReveal.head,
          totalItems: 161,
          pageSize: 50,
          currentPage: 0,
        ),
        isNull,
      );
      expect(
        revealTargetPage(
          QueueReveal.tail,
          totalItems: 161,
          pageSize: 50,
          currentPage: 3,
        ),
        isNull,
      );
    });

    test('no hint keeps the viewport', () {
      expect(
        revealTargetPage(
          QueueReveal.none,
          totalItems: 161,
          pageSize: 50,
          currentPage: 2,
        ),
        isNull,
      );
    });

    test('an empty queue clamps to page 0', () {
      expect(
        revealTargetPage(
          QueueReveal.tail,
          totalItems: 0,
          pageSize: 50,
          currentPage: 2,
        ),
        0,
      );
    });
  });

  group('pending reveal hint', () {
    late AppDatabase db;
    late PlaybackScenarioStore store;

    setUpAll(() async {
      db = AppDatabase(NativeDatabase.memory());
      await DbModule.init(db);
      store = usePlaybackScenarioStore();
      await store.initialized;
    });

    tearDownAll(() async {
      await db.close();
    });

    test('every mounted surface reveals the same append once', () async {
      final base = store.revealSeq;
      await store.notifyQueueRefetch(
        reveal: QueueReveal.head,
        scenarioId: 's1',
      );
      final dock = store.pendingQueueReveal('s1', sinceSeq: base);
      final full = store.pendingQueueReveal('s1', sinceSeq: base);
      expect(dock?.reveal, QueueReveal.head);
      expect(full?.reveal, QueueReveal.head);
      // Each surface records its seq, so neither reveals again for this append.
      expect(store.pendingQueueReveal('s1', sinceSeq: dock!.seq), isNull);
      expect(store.pendingQueueReveal('s1', sinceSeq: full!.seq), isNull);
    });

    test('another scenario neither receives nor consumes the hint', () async {
      final base = store.revealSeq;
      await store.notifyQueueRefetch(
        reveal: QueueReveal.tail,
        scenarioId: 'a',
      );
      expect(store.pendingQueueReveal('b', sinceSeq: base), isNull);
      expect(
        store.pendingQueueReveal('a', sinceSeq: base)?.reveal,
        QueueReveal.tail,
      );
    });

    test('an ordinary refresh does not repeat a consumed reveal', () async {
      final base = store.revealSeq;
      await store.notifyQueueRefetch(
        reveal: QueueReveal.head,
        scenarioId: 'c',
      );
      final hint = store.pendingQueueReveal('c', sinceSeq: base)!;
      await store.notifyQueueRefetch(scenarioId: 'c');
      expect(store.pendingQueueReveal('c', sinceSeq: hint.seq), isNull);
    });

    test('a surface that mounts after the drop starts caught up', () async {
      await store.notifyQueueRefetch(
        reveal: QueueReveal.tail,
        scenarioId: 'd',
      );
      // The constructor seeds its consumed seq with the store's current one.
      final mountedLate = store.revealSeq;
      expect(store.pendingQueueReveal('d', sinceSeq: mountedLate), isNull);
    });
  });
}
