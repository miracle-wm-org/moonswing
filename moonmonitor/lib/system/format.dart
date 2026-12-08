// How the monitor spells its figures — shared with the shell's bar module.
// The byte formatter is every app's (`package:moonswing_host/format.dart`,
// which the file manager's size column uses too) and is re-exported here for
// the sources (`df`, `/proc/net/dev`) that report bytes rather than KiB.

import 'package:moonswing_host/format.dart';

export 'package:moonswing_host/format.dart' show formatBytes;

/// Formats a KiB count the way `/proc` hands them to us.
String formatBytesKb(int kb) {
  if (kb >= 1024 * 1024) return '${(kb / 1024 / 1024).toStringAsFixed(1)}G';
  if (kb >= 1024) return '${(kb / 1024).toStringAsFixed(1)}M';
  return '${kb}K';
}

/// Formats a transfer rate.
String formatRate(double bytesPerSecond) =>
    '${formatBytes(bytesPerSecond.round())}/s';

/// Formats a duration for a process or the system that may have been up for
/// days. Deliberately days-aware: the old module's helper capped at hours, so a
/// week-old browser read as `147h`.
String formatUptime(Duration d) {
  final days = d.inDays;
  final hours = d.inHours.remainder(24);
  final minutes = d.inMinutes.remainder(60);
  final seconds = d.inSeconds.remainder(60);
  if (days > 0) return '${days}d ${hours}h';
  if (hours > 0) return '${hours}h ${minutes}m';
  if (minutes > 0) return '${minutes}m ${seconds}s';
  return '${seconds}s';
}

String formatTemperature(double celsius, String unit) {
  if (unit == 'fahrenheit') return '${(celsius * 9 / 5 + 32).round()}°F';
  return '${celsius.round()}°C';
}

/// A wall-clock time to the second, as a graph's hover readout names a sample.
String formatClockTime(DateTime t) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
}

/// How long before the newest sample [age] is, for a graph's hover readout:
/// `now` for the newest itself.
String formatSampleAge(Duration age) =>
    age.inSeconds <= 0 ? 'now' : '${formatUptime(age)} ago';
