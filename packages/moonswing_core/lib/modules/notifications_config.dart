// `[modules.notifications]`.

import 'package:flutter/foundation.dart';
import 'package:moonswing_host/config_reader.dart';
import 'package:moonswing_core/docked_panel_config.dart';
import 'package:moonswing_core/notification_voice.dart';

/// The side the panel docks against when `[modules.notifications]` names none:
/// the right, where it has always been, and opposite the clipboard history's
/// default, so the two open side by side on separate edges.
const DockSide kDefaultNotificationPanelSide = DockSide.right;

/// Its width when none is named: room for a two-word summary on one line and
/// a row of action buttons.
const int kDefaultNotificationPanelWidth = 400;

/// `[modules.notifications]`.
///
/// Two keys are about the chime, two about where the panel docks and the
/// `animation*` set about how it gets there. The panel
/// itself is the root's, the daemon is the shell's, and the silence switch is a
/// `[notifications]` key because it is a decision about the machine rather than
/// about a bar module.
@immutable
class NotificationsConfig {
  const NotificationsConfig({
    this.sound = kDefaultNotificationSound,
    this.soundVolume = kDefaultNotificationSoundVolume,
    this.side = kDefaultNotificationPanelSide,
    this.width = kDefaultNotificationPanelWidth,
    this.animation = const DockedPanelAnimation(),
  });

  /// A shipped voice's slug, a sound-theme name, a path, or `none`.
  /// See `lib/notification_sound.dart`.
  final String sound;

  /// 0 to 1. Clamped rather than trusted: this key is hand-edited, and a
  /// volume of 40 handed to mpv is a different kind of surprise.
  final double soundVolume;

  /// The edge of the output the panel docks against. Right by default.
  final DockSide side;

  /// How wide the panel is, in logical pixels — and so how much of the windows
  /// beneath it the panel covers, since it floats over them.
  final int width;

  /// The `animation*` keys: how the panel flies out of its edge and back.
  final DockedPanelAnimation animation;

  factory NotificationsConfig.fromMap(Map<String, dynamic>? map) {
    const defaults = NotificationsConfig();
    if (map == null) return defaults;
    return NotificationsConfig(
      sound: map.stringOrNull('sound') ?? defaults.sound,
      soundVolume: map.doubleOr('sound_volume', defaults.soundVolume,
          min: 0.0, max: 1.0),
      side: DockSide.parse(
        map.stringOrNull('side'),
        fallback: defaults.side,
      ),
      width: map.intOr(
        'width',
        defaults.width,
        min: kDockedPanelMinWidth,
        max: kDockedPanelMaxWidth,
      ),
      animation: DockedPanelAnimation.fromMap(map),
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
          other.soundVolume == soundVolume &&
          other.side == side &&
          other.width == width &&
          other.animation == animation;

  @override
  int get hashCode => Object.hash(sound, soundVolume, side, width, animation);
}
