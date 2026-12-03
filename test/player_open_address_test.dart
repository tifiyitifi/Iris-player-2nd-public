import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/media_library/services/media_uri.dart';
import 'package:iris/models/storages/storage.dart';
import 'package:iris/utils/path_conv.dart';
import 'package:media_kit/media_kit.dart';
import 'package:safe_local_storage/safe_local_storage.dart';

/// The exact string media_kit hands to libmpv.
///
/// `Player.open` routes every `URIType.file` URI through
/// `safe_local_storage.addPrefix`, which on Windows prepends `\\?\` for long
/// path support. That prefix is only legal for a drive path (`\\?\C:\...`);
/// the extended UNC form is `\\?\UNC\server\...`, so a share path must reach
/// mpv untouched as the plain `\\server\share\...` form.
String mpvOpenAddress(String uri) => addPrefix(Media(uri).uri);

void main() {
  final share = Storage.local(
    id: 'sid',
    type: StorageType.network,
    name: 'share',
    basePath: const [r'\\server\share'],
  );

  group('the address libmpv receives for a UNC share row', () {
    test('stays a real UNC path without the extended-path head', () {
      final address = mediaNodePlayableUri(
        share,
        const ['server', 'share', 'movies', 'a.mp4'],
      );
      // The player-facing builder already hands over a forward-slash UNC path.
      expect(address, '//server/share/movies/a.mp4');
      expect(sanitizePlayableUri(address), '//server/share/movies/a.mp4');

      final opened = mpvOpenAddress(sanitizePlayableUri(address));
      expect(
        opened,
        r'\\server\share\movies\a.mp4',
        skip: Platform.isWindows
            ? null
            : 'safe_local_storage prefixes paths on Windows only',
      );
      if (Platform.isWindows) {
        // A `\\?\` head in front of a UNC path is exactly what libmpv rejects
        // with "Invalid argument" (it is not `\\?\UNC\`).
        expect(opened.startsWith(r'\\?\'), isFalse);
      }
    });

    test('a storage-relative row gains the share head once', () {
      final address = mediaNodePlayableUri(
        share,
        const ['movies', 'a.mp4'],
      );
      expect(address, '//server/share/movies/a.mp4');
      expect(
        mpvOpenAddress(sanitizePlayableUri(address)),
        r'\\server\share\movies\a.mp4',
        skip: Platform.isWindows
            ? null
            : 'safe_local_storage prefixes paths on Windows only',
      );
    });

    test('a base split across segments still yields one share head', () {
      // What a Windows network shortcut is actually stored as: the `\\` head
      // lives on the first segment only, the share name is the next one.
      final split = Storage.local(
        id: 'split',
        type: StorageType.network,
        name: 'share',
        basePath: const [r'\\server', 'share'],
      );
      final address = mediaNodePlayableUri(
        split,
        const ['server', 'share', 'a.mp4'],
      );
      expect(address, '//server/share/a.mp4');
    });
  });

  group('the address libmpv receives for a drive path', () {
    final drive = Storage.local(
      id: 'eid',
      type: StorageType.internal,
      name: 'E:',
      basePath: const ['E:'],
    );

    test('keeps the long-path prefix the sanitizer exists for', () {
      final address = mediaNodePlayableUri(
        drive,
        const ['E:', 'vault', 'a.mp4'],
      );
      expect(address, 'E:/vault/a.mp4');
      expect(
        mpvOpenAddress(sanitizePlayableUri(address)),
        r'\\?\E:\vault\a.mp4',
        skip: Platform.isWindows
            ? null
            : 'safe_local_storage prefixes paths on Windows only',
      );
    });
  });
}
