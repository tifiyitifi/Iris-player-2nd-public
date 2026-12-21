import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:iris/features/media_library/view/tag_lib/data_source/tag_lib_data_source.dart';
import 'package:iris/features/media_library/view/tag_lib/model/tag_lib_item.dart';
import 'package:iris/features/media_library/view/tag_lib/store/use_tag_lib_store.dart';
import 'package:iris/features/paginated_browser/paginated_browser_controller.dart';
import 'package:iris/features/paginated_browser/paginated_browser_page.dart';
import 'package:iris/utils/get_localizations.dart';

/// Full-page two-level tag browser shown inside the storages popup.
///
/// It reuses the generic paginated browser, so it behaves exactly like the
/// library folder browser: sort, page, back/home and tap-to-play.
class TagLibPage extends HookWidget {
  const TagLibPage({super.key, required this.onBack, this.onClose});

  final VoidCallback onBack;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final t = getLocalizations(context);
    final store = useTagLibStore();
    final dataSource = useMemoized(
      () => TagLibDataSource(store, rootLabel: t.tag_lib_title),
      [store, t.tag_lib_title],
    );
    final controller = useMemoized(
      () => PaginatedBrowserController<TagLibItem>(),
    );

    useEffect(() {
      // The generic browser never disposes its data source - the page that
      // created it owns it, or its store subscription leaks on every unmount.
      return dataSource.dispose;
    }, [dataSource]);

    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) => store.load());
      return null;
    }, [store]);

    return PaginatedBrowserPage<TagLibItem>(
      dataSource: dataSource,
      controller: controller,
      onClose: onClose,
      onHomePage: onBack,
    );
  }
}
