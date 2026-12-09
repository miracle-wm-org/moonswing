// `[modules.clock]`.

import 'package:moonswing_host/config_reader.dart';
import 'package:moonswing_core/timers/timer_sound.dart';

/// How the bar spells the hour: `14:05` or `2:05 PM`.
enum ClockHourFormat {
  h24('24'),
  h12('12');

  const ClockHourFormat(this.slug);

  /// The `hour_format` spelling.
  final String slug;

  /// [slug]'s value, or null for anything else — an unknown spelling costs the
  /// key, never the table. An integer `12`, or `"12h"`, is taken as what a
  /// hand-edited file almost certainly meant.
  static ClockHourFormat? parse(Object? raw) {
    final spelling = switch (raw) {
      String s => s.trim().toLowerCase().replaceAll('h', ''),
      int i => '$i',
      _ => null,
    };
    for (final format in values) {
      if (format.slug == spelling) return format;
    }
    return null;
  }
}

class ClockConfig {
  const ClockConfig({
    this.showWeekday = false,
    this.showDate = true,
    this.showYear = false,
    this.showWeekNumber = false,
    this.showTime = true,
    this.showSeconds = false,
    this.hourFormat = ClockHourFormat.h24,
    this.timerSound = kDefaultTimerSound,
    this.timerVolume = kDefaultTimerVolume,
  });

  /// The day's name, `Mon`.
  final bool showWeekday;

  /// The month and the day of the month, `Nov 2`.
  final bool showDate;

  /// `2026`. A part of its own rather than a longer date, so it can be shown
  /// with the date switched off.
  final bool showYear;

  /// The ISO 8601 week of the year, `W45`.
  final bool showWeekNumber;

  /// The hour and minute.
  final bool showTime;

  /// Seconds on the time. Means nothing while [showTime] is off.
  final bool showSeconds;

  final ClockHourFormat hourFormat;

  /// Whether the readout changes every second rather than every minute.
  bool get showsSeconds => showTime && showSeconds;

  /// Whether every part is switched off — the bar then draws a clock glyph in
  /// their place, because this button is how the clock's popup is opened and
  /// an empty one would be a dead strip nobody could find to click.
  bool get showsNothing =>
      !showWeekday && !showDate && !showYear && !showWeekNumber && !showTime;

  /// What a finished countdown rings: a shipped alarm's slug, a path, a
  /// sound-theme name, or `none`. See `lib/timers/timer_sound.dart`.
  ///
  /// A `[modules.clock]` key because the clock is where the shell's timers
  /// live — the bar readout hangs off this module and the composer that starts
  /// a timer is in the calendar page behind it. It is read off the *config*
  /// rather than off the module being in a panel, for `[modules.screenshot]`'s
  /// reason: a countdown started from the calendar page finishes whether or not
  /// the monitor it finishes on is carrying a clock.
  final String timerSound;

  /// 0 to 1. Clamped rather than trusted: this key is hand-edited, and a volume
  /// of 40 handed to mpv is a different kind of surprise.
  final double timerVolume;

  /// What the sound layer reads off this.
  TimerSoundConfig get timerSoundConfig =>
      TimerSoundConfig(sound: timerSound, volume: timerVolume);

  factory ClockConfig.fromMap(Map<String, dynamic>? map) {
    if (map == null) return const ClockConfig();
    const defaults = ClockConfig();
    return ClockConfig(
      showWeekday: map.boolOr('show_weekday', defaults.showWeekday),
      showDate: map.boolOr('show_date', defaults.showDate),
      showYear: map.boolOr('show_year', defaults.showYear),
      showWeekNumber: map.boolOr('show_week_number', defaults.showWeekNumber),
      showTime: map.boolOr('show_time', defaults.showTime),
      showSeconds: map.boolOr('show_seconds', defaults.showSeconds),
      hourFormat:
          ClockHourFormat.parse(map['hour_format']) ?? defaults.hourFormat,
      timerSound: map.stringOr('timer_sound', defaults.timerSound),
      timerVolume: map.doubleOr('timer_volume', defaults.timerVolume,
          min: 0.0, max: 1.0),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ClockConfig &&
          other.showWeekday == showWeekday &&
          other.showDate == showDate &&
          other.showYear == showYear &&
          other.showWeekNumber == showWeekNumber &&
          other.showTime == showTime &&
          other.showSeconds == showSeconds &&
          other.hourFormat == hourFormat &&
          other.timerSound == timerSound &&
          other.timerVolume == timerVolume;

  @override
  int get hashCode => Object.hash(
        showWeekday,
        showDate,
        showYear,
        showWeekNumber,
        showTime,
        showSeconds,
        hourFormat,
        timerSound,
        timerVolume,
      );
}
