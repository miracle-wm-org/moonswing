// `[modules.media_player]`.

import 'package:moonswing_host/config_reader.dart';

class MediaPlayerConfig {
  final double maxTextWidth;

  const MediaPlayerConfig({this.maxTextWidth = 200.0});

  factory MediaPlayerConfig.fromMap(Map<String, dynamic>? map) {
    if (map == null) return const MediaPlayerConfig();
    return MediaPlayerConfig(
      maxTextWidth: map.doubleOr('max_text_width', 200.0),
    );
  }
}
