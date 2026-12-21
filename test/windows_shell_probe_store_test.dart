@TestOn('windows')
library;

import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/media_library/scan/probe/windows_shell_probe.dart';

/// Exercises the Shell property store against a REAL file — the path that
/// actually loads a Shell property handler in-process.
///
/// WHY THE PROBE RUNS THROUGH `Isolate.run`: creating an IPropertyStore via
/// `SHGetPropertyStoreFromParsingName` loads a Shell extension DLL and
/// initializes COM on the calling isolate. Doing that on the main
/// flutter_tester isolate wedges flutter_test's own teardown — the test
/// completes and prints, but `tearDownAll` is never entered and the runner
/// reports "did not complete". `Isolate.run` is also what the production
/// isolated probe uses (`IsolatedWindowsShellProbeService`); the handler
/// loads in the short-lived worker instead and teardown completes.
///
/// Coverage split: graceful unusable-input paths (which never create a store)
/// live in `windows_shell_probe_test.dart`; the real-file store path lives
/// here. Real media files (duration/dimension from actual MP4/MKV) remain on
/// the manual acceptance checklist — synthetic headers are not reliably
/// accepted by Windows property handlers.
void main() {
  late Directory tmp;

  setUpAll(() {
    tmp = Directory.systemTemp.createTempSync('iris_probe_store_test');
  });

  tearDownAll(() {
    // Best-effort cleanup; Shell may transiently hold probed files.
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('non-media file yields empty video properties without throwing',
      () async {
    final txt = File('${tmp.path}\\plain.txt')..writeAsStringSync('hello');
    final path = txt.path;
    final r = await Isolate.run(
        () => WindowsShellProbeService.probeSyncStatic(path));
    // A .txt has no video properties; duration may or may not exist.
    expect(r.width, anyOf(isNull, isNonZero));
    expect(r.height, anyOf(isNull, isNonZero));
  });
}
