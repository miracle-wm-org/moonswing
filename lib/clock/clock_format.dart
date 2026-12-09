// How the shell writes a time of day: the bar's clock and the clock's popup
// both read `[modules.clock] hour_format` through here, so the two cannot
// disagree about what "2:05 PM" is.

import 'package:moonswing_core/modules/clock_config.dart';

String _two(int n) => n.toString().padLeft(2, '0');

/// `14:05`, `2:05 PM`, or either with `:09` when [seconds] is set.
String formatWallClock(
  DateTime time,
  ClockHourFormat format, {
  bool seconds = false,
}) {
  final tail = seconds ? ':${_two(time.second)}' : '';
  switch (format) {
    case ClockHourFormat.h24:
      return '${_two(time.hour)}:${_two(time.minute)}$tail';
    case ClockHourFormat.h12:
      final hour = time.hour % 12 == 0 ? 12 : time.hour % 12;
      final meridiem = time.hour < 12 ? 'AM' : 'PM';
      return '$hour:${_two(time.minute)}$tail $meridiem';
  }
}
