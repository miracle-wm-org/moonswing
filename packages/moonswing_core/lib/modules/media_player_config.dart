// `[modules.media_player]`.

import 'package:moonswing_host/config_reader.dart';

class MediaPlayerConfig {
  final double maxTextWidth;

  /// Whether a title longer than [maxTextWidth] scrolls. Off, it is cut short
  /// with an ellipsis; the hover label has the whole of it either way.
  final bool scroll;

  const MediaPlayerConfig({this.maxTextWidth = 200.0, this.scroll = true});

  factory MediaPlayerConfig.fromMap(Map<String, dynamic>? map) {
    if (map == null) return const MediaPlayerConfig();
    return MediaPlayerConfig(
      maxTextWidth: map.doubleOr('max_text_width', 200.0),
      scroll: map.boolOr('scroll', true),
    );
  }
}
