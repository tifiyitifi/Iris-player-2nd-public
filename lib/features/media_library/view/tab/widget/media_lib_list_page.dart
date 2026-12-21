import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_zustand/flutter_zustand.dart';
import 'package:iris/features/media_library/store/use_media_lib_browser_store.dart';
import 'package:iris/features/media_library/view/tab/store/libs/enum/load_state.dart';
import 'package:iris/features/media_library/view/tab/store/libs/use_media_libs_page_store.dart';
import 'package:iris/features/media_library/view/tab/store/selection/use_media_lib_selection.dart';
import 'package:iris/features/media_library/view/tab/widget/media_lib_tile.dart';
import 'package:iris/features/media_library/view/tab/widget/tag_lib_entry_tile.dart';
import 'package:iris/features/tag_play/playback/tag_play_controller.dart';
import 'package:iris/models/db/db_module.dart';
import 'package:iris/utils/get_localizations.dart';

class MediaLibListPage extends HookWidget {
  const MediaLibListPage({
    super.key,
    this.onTapOpen,
  });

  final void Function(String libraryId)? onTapOpen;

  @override
  Widget build(BuildContext context) {
    final t = getLocalizations(context);
    final store = useMediaLibsStore();
    final libraries = store.select(
      context,
      (s) => s.runtime.libraries,
    );
    final runtime = store.select(context, (s) => s.runtime);

    // The tag lib is a pinned, synthetic entry: it is not a media_libs row,
    // never participates in selection, and is hidden when tag_play is
    // unavailable (legacy persistence / metadata gate OFF).
    final showTagLib = TagPlayGate.enabled;
    final tagCount = useFuture(
      useMemoized(
        () => showTagLib ? DbModule.tagPlayRepo.tags() : Future.value(const []),
        [showTagLib],
      ),
    ).data?.length;

    Widget tagTile() => TagLibEntryTile(
          tagCount: tagCount,
          onTap: () => useMediaLibBrowserStore().openTagLibContent(),
        );

    switch (runtime.state) {
      case LoadState.initial:
      case LoadState.loading:
        return const Center(
          child: CircularProgressIndicator(),
        );

      case LoadState.error:
        return Center(
          child: Text(t.lib_load_error),
        );

      case LoadState.ready:
        if (libraries.isEmpty) {
          return ListView(
            padding: const EdgeInsets.only(bottom: 100),
            children: [
              if (showTagLib) tagTile(),
              Padding(
                padding: const EdgeInsets.all(24),
                child: Center(child: Text(t.lib_no_libraries)),
              ),
            ],
          );
        }

        final selectionStore = useMediaLibSelectionStore();
        final selection = selectionStore.controller;
        // Extract list of IDs for the controller to perform range calculations
        final ids = libraries.map((e) => e.id).toList();
        final offset = showTagLib ? 1 : 0;
        return ListView.builder(
          padding: const EdgeInsets.only(bottom: 100),
          itemCount: libraries.length + offset,
          itemBuilder: (_, i) {
            if (showTagLib && i == 0) return tagTile();
            final lib = libraries[i - offset];
            return MediaLibTile(
              onLongPress: () =>
                  selectionStore.controller.longPressAt(lib.id, ids),
              library: lib,
              selection: selection,
              onTileTap: onTapOpen,
            );
          },
        );
    }
  }
}
