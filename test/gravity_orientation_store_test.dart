import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/db/db_module.dart';
import 'package:iris/store/use_app_store.dart';

import 'helpers/sqlite3_loader.dart';

/// The switch is an app setting, not picture-adjustment session state: the
/// typed write must flip exactly one field.
void main() {
  ensureSqlite3Loaded();
  TestWidgetsFlutterBinding.ensureInitialized();

  const secureStorageChannel =
      MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(secureStorageChannel, (call) async => null);

  late AppDatabase db;

  setUpAll(() async {
    db = AppDatabase(NativeDatabase.memory());
    await DbModule.init(db);
  });

  tearDownAll(() => db.close());

  test('the store write flips only the gravity flag', () async {
    final app = useAppStore();
    await app.initialized;

    final bool before = app.state.followGravityOrientation;
    final Map<String, dynamic> otherBefore = app.state.toJson()
      ..remove('followGravityOrientation');

    await app.updateFollowGravityOrientation(!before);

    expect(app.state.followGravityOrientation, !before);
    expect(
      app.state.toJson()..remove('followGravityOrientation'),
      otherBefore,
      reason: 'only the gravity field may move',
    );
  });
}
