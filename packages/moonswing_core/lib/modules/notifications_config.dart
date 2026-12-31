// `[modules.notifications]`.

import 'package:flutter/foundation.dart';
import 'package:moonswing_host/config_reader.dart';
import 'package:moonswing_core/notification_voice.dart';

/// `[modules.notifications]`: the chime.
///
/// The list itself is the root's, the daemon is the shell's, and the silence
/// switch is a `[notifications]` key because it is a decision about the machine
/// rather than about a bar module.
@immutable
class NotificationsConfig {
  const NotificationsConfig({
    this.sound = kDefaultNotificationSound,
    this.soundVolume = kDefaultNotificationSoundVolume,
  });

  /// A shipped voice's slug, a sound-theme name, a path, or `none`.
  /// See `lib/notification_sound.dart`.
  final String sound;

  /// 0 to 1. Clamped rather than trusted: this key is hand-edited, and a
  /// volume of 40 handed to mpv is a different kind of surprise.
  final double soundVolume;

  factory NotificationsConfig.fromMap(Map<String, dynamic>? map) {
    const defaults = NotificationsConfig();
    if (map == null) return defaults;
    return NotificationsConfig(
      sound: map.stringOrNull('sound') ?? defaults.sound,
      soundVolume: map.doubleOr('sound_volume', defaults.soundVolume,
          min: 0.0, max: 1.0),
    );
  }

  /// What the sound layer reads off this.
  NotificationSoundConfig get soundConfig =>
      NotificationSoundConfig(sound: sound, volume: soundVolume);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NotificationsConfig &&
          other.sound == sound &&
          other.soundVolume == soundVolume;

  @override
  int get hashCode => Object.hash(sound, soundVolume);
}
