// `[modules.clipboard]`, as a typed object.
//
// Its own file rather than in `modules/clipboard.dart` because the bar button is
// not its reader: the history store is.

import 'package:moonswing_host/config_reader.dart';

class ClipboardConfig {
  const ClipboardConfig({
    this.maxEntries = 100,
    this.persist = true,
    this.maxItemMb = 32,
  });

  /// How many entries the history keeps. Pinned entries are kept on top of
  /// this, never trimmed.
  final int maxEntries;

  /// Whether the history survives a restart. Off, it is wiped every time the
  /// shell starts, and nothing copied is left on disk afterwards.
  final bool persist;

  /// The largest single thing the history records, in megabytes. Anything
  /// bigger is left on the clipboard and simply not remembered — a copied
  /// video file is a path, not its contents, so this is about images and raw
  /// media data put on the clipboard directly.
  final int maxItemMb;

  int get maxItemBytes => maxItemMb * 1024 * 1024;

  factory ClipboardConfig.fromMap(Map<String, dynamic>? map) {
    if (map == null) return const ClipboardConfig();
    return ClipboardConfig(
      maxEntries: map.intOr('max_entries', 100, min: 1, max: 1000),
      persist: map.boolOr('persist', true),
      maxItemMb: map.intOr('max_item_mb', 32, min: 1, max: 1024),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ClipboardConfig &&
          other.maxEntries == maxEntries &&
          other.persist == persist &&
          other.maxItemMb == maxItemMb;

  @override
  int get hashCode => Object.hash(maxEntries, persist, maxItemMb);
}
