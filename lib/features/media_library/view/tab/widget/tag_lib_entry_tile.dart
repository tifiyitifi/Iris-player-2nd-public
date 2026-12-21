import 'package:flutter/material.dart';
import 'package:iris/utils/get_localizations.dart';

/// Pinned entry at the top of the MediaDb tab.
///
/// It is intentionally NOT a `media_libs` row and never participates in
/// selection/sorting; it is a pure entry point to the tag lib browser.
class TagLibEntryTile extends StatelessWidget {
  const TagLibEntryTile({
    super.key,
    required this.tagCount,
    required this.onTap,
  });

  /// Null while the count is still loading (or unavailable).
  final int? tagCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = getLocalizations(context);
    return ListTile(
      leading: Icon(
        Icons.sell_rounded,
        color: Theme.of(context).colorScheme.primary,
      ),
      title: Text(
        t.tag_lib_title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: tagCount == null
          ? null
          : Text(t.tag_lib_entry_subtitle(tagCount!)),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}
