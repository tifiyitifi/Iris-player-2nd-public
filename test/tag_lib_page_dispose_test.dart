import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_zustand/flutter_zustand.dart';
import 'package:iris/features/media_library/view/tag_lib/data_source/tag_lib_data_source.dart';
import 'package:iris/features/media_library/view/tag_lib/pages/tag_lib_page.dart';
import 'package:iris/l10n/app_localizations.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/db/db_module.dart';
import 'package:iris/store/kv/secure_kv.dart';
import 'package:iris/store/kv/use_kv_store.dart';

import 'helpers/sqlite3_loader.dart';

/// The generic paginated browser never disposes the data source it is given:
/// the page that created it owns its store subscription, or every visit leaks
/// one listener for the process lifetime.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ensureSqlite3Loaded();

  late AppDatabase db;

  setUpAll(() async {
    db = AppDatabase(NativeDatabase.memory());
    await DbModule.init(db);
  });

  tearDownAll(() => db.close());

  setUp(() {
    setKvStoreForTest(MemoryKvStore());
    TagLibDataSource.debugLiveCount = 0;
  });

  tearDown(resetKvStoreForTest);

  testWidgets('the tag lib page disposes its data source on unmount',
      (tester) async {
    await tester.pumpWidget(StoreScope(
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: TagLibPage(onBack: () {})),
      ),
    ));
    // Deferred l10n plus the post-frame store load; a loading spinner would
    // make pumpAndSettle hang, so drive a bounded number of frames.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(TagLibDataSource.debugLiveCount, 1);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();

    expect(TagLibDataSource.debugLiveCount, 0,
        reason: 'the page owns the data source and must dispose it');
  });
}
