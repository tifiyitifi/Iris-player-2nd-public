import 'dart:typed_data';

import 'package:iris/features/scenario_playback/resolver/bit_vector.dart';
import 'package:iris/features/scenario_playback/resolver/merged_order_codec.dart';

/// The READ side of a scenario's base order.
///
/// Two representations implement it and both are looked up the same way by the
/// overlay and the row source, so a page read cannot tell (and cannot behave
/// differently) which one served it:
///
///  - [SharedBaseOrder] — one storage's shared order plus a membership bitmap
///    (the `kind 0` case: a single source with no explicit item or placeholder);
///  - `MergedBaseOrder` — a globally sorted base order over several streams,
///    stored as a [MergedOrder] (the `kind 1` case).
abstract class BaseOrderView {
  /// Length of the VIRTUAL space: every element the scenario's segments
  /// produced, including the ones exclusion/dedup filtered out and the
  /// placeholder tail.
  int get virtualSize;

  /// Number of ACCEPTED elements — the queue's rank space.
  int get count;

  /// Node id at [acceptedRank], or null when that rank is a placeholder row or
  /// out of range.
  int? nodeIdAt(int acceptedRank);

  /// Every accepted rank whose node id is [nodeId], in ascending base order.
  ///
  /// More than one rank can match: overlapping sources (and `allowDuplicate`)
  /// put the same node at two ranks, which is exactly what occurrence recovery
  /// needs to tell apart (`occurrenceIndex` 0 vs 1). Absorbed ranks ARE included
  /// — the caller owns the absorbed/occurrence filtering, so the view stays a
  /// pure order.
  Iterable<int> acceptedRanksOfNode(int nodeId);
}

/// A base order over multiple ORDERED STREAMS, merged globally.
/// [order] is the persisted interleaving: entry `i` of the accepted virtual
/// space is `(stream, rank)`, and the node id is `orders[stream][rank]`. The
/// last [placeholderCount] virtual slots are placeholder rows with no node.
class MergedBaseOrder implements BaseOrderView {
  MergedBaseOrder({
    required this.order,
    required this.orders,
    required this.accepted,
    required this.placeholderCount,
  })  : assert(orders.length == order.streamCount),
        assert(accepted.length >= order.length),
        assert(placeholderCount == accepted.length - order.length);

  final MergedOrder order;

  /// The streams' shared orders, in `order.streams` order.
  final List<Int32List> orders;

  /// Membership over the virtual space (stream entries, then placeholders).
  final BitVector accepted;

  /// Placeholder rows appended after the merged segment.
  final int placeholderCount;

  @override
  int get virtualSize => accepted.length;

  @override
  int get count => accepted.count;

  @override
  int? nodeIdAt(int acceptedRank) {
    if (acceptedRank < 0 || acceptedRank >= count) return null;
    final virtual = accepted.select(acceptedRank);
    if (virtual < 0 || virtual >= order.length) return null; // placeholder row
    final entry = order.at(virtual);
    // Defensive: a rank outside its order cannot be served, and throwing here
    // would fail a whole page instead of the row (decode already bounds it).
    if (entry.stream < 0 || entry.stream >= orders.length) return null;
    final ids = orders[entry.stream];
    if (entry.rank < 0 || entry.rank >= ids.length) return null;
    return ids[entry.rank];
  }

  @override
  Iterable<int> acceptedRanksOfNode(int nodeId) {
    // A full sequential pass: occurrence recovery is a locate, not a page read,
    // and the merged blob decodes stream-wise, so one pass beats `at` per entry.
    final hits = <int>[];
    order.forEach((index, stream, rank) {
      if (orders[stream][rank] != nodeId) return;
      if (!accepted[index]) return;
      hits.add(index);
    });
    // `forEach` visits ascending indices, so `accepted.rank` is non-decreasing.
    return [for (final virtual in hits) accepted.rank(virtual)];
  }
}

/// A custom-order queue stored as a sequence of append blocks (decision 0011).
///
/// The head/middle/tail blocks are concatenated in order, so a rank seek is: find
/// the block whose cumulative window holds the virtual index, then ask that block
/// for its local entry. This is what makes a custom queue O(pageSize) to page
/// once its generation exists — the block boundaries are the whole point.
class BlockSequenceBaseOrder implements BaseOrderView {
  BlockSequenceBaseOrder({
    required this.blocks,
    required this.accepted,
    required this.placeholderCount,
  }) {
    var offset = 0;
    for (final block in blocks) {
      _offsets.add(offset);
      offset += block.count;
    }
    _entryCount = offset;
    assert(
      placeholderCount == accepted.length - _entryCount,
      'the placeholder tail must be exactly the slots after the blocks',
    );
  }

  final List<BaseOrderBlock> blocks;

  /// Membership over the virtual space: the blocks' entries, then placeholders.
  final BitVector accepted;

  final int placeholderCount;

  final List<int> _offsets = [];
  late final int _entryCount;

  /// Virtual slots contributed by the blocks (the placeholder tail excluded).
  int get entryCount => _entryCount;

  @override
  int get virtualSize => accepted.length;

  @override
  int get count => accepted.count;

  @override
  int? nodeIdAt(int acceptedRank) {
    if (acceptedRank < 0 || acceptedRank >= count) return null;
    final virtual = accepted.select(acceptedRank);
    if (virtual < 0 || virtual >= _entryCount) return null; // placeholder row
    if (blocks.isEmpty) return null;
    // Largest block whose offset is <= virtual.
    var lo = 0;
    var hi = blocks.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (_offsets[mid] <= virtual) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return blocks[lo].nodeIdAt(virtual - _offsets[lo]);
  }

  @override
  Iterable<int> acceptedRanksOfNode(int nodeId) sync* {
    for (var b = 0; b < blocks.length; b++) {
      final block = blocks[b];
      final base = _offsets[b];
      final localHits = block.localIndexesOf(nodeId);
      for (final local in localHits) {
        final virtual = base + local;
        if (virtual >= accepted.length || !accepted[virtual]) continue;
        yield accepted.rank(virtual);
      }
    }
  }
}

/// One block's read side.
sealed class BaseOrderBlock {
  int get count;

  int nodeIdAt(int localIndex);

  /// Local indexes inside this block that hold [nodeId] (occurrence recovery).
  Iterable<int> localIndexesOf(int nodeId);
}

/// A source block: membership over one storage's shared order.
class SliceOrderBlock implements BaseOrderBlock {
  const SliceOrderBlock({required this.order, required this.bits});

  final Int32List order;
  final BitVector bits;

  @override
  int get count => bits.count;

  @override
  int nodeIdAt(int localIndex) => order[bits.select(localIndex)];

  @override
  Iterable<int> localIndexesOf(int nodeId) sync* {
    for (var position = 0; position < order.length; position++) {
      if (order[position] != nodeId) continue;
      if (!bits[position]) continue;
      yield bits.rank(position);
    }
  }
}

/// An explicit batch block: the node ids in block order.
class InlineOrderBlock implements BaseOrderBlock {
  const InlineOrderBlock(this.nodeIds);

  final Int32List nodeIds;

  @override
  int get count => nodeIds.length;

  @override
  int nodeIdAt(int localIndex) => nodeIds[localIndex];

  @override
  Iterable<int> localIndexesOf(int nodeId) sync* {
    for (var i = 0; i < nodeIds.length; i++) {
      if (nodeIds[i] == nodeId) yield i;
    }
  }
}

/// A merged block (the ordinary middle): a global interleave of several streams.
class MergedOrderBlock implements BaseOrderBlock {
  const MergedOrderBlock({required this.order, required this.orders});

  final MergedOrder order;
  final List<Int32List> orders;

  @override
  int get count => order.length;

  @override
  int nodeIdAt(int localIndex) {
    final entry = order.at(localIndex);
    if (entry.stream < 0 || entry.stream >= orders.length) return -1;
    final ids = orders[entry.stream];
    if (entry.rank < 0 || entry.rank >= ids.length) return -1;
    return ids[entry.rank];
  }

  @override
  Iterable<int> localIndexesOf(int nodeId) sync* {
    for (var i = 0; i < order.length; i++) {
      final entry = order.at(i);
      if (entry.stream < 0 || entry.stream >= orders.length) continue;
      final ids = orders[entry.stream];
      if (entry.rank < 0 || entry.rank >= ids.length) continue;
      if (ids[entry.rank] == nodeId) yield i;
    }
  }
}
