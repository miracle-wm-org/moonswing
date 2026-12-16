// How the Storage page spells its figures. Flutter-free.

import 'package:moonswing_host/format.dart';

/// A byte count that is a round number, said as one: `64K`, where the
/// shared formatter's one decimal would make it `64.0K`.
String formatRoundBytes(int bytes) => formatBytes(bytes).replaceFirst('.0', '');

/// A count with its thousands apart: `1,204,331`.
String formatCount(int count) {
  final digits = count.abs().toString();
  final buffer = StringBuffer(count < 0 ? '-' : '');
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return buffer.toString();
}

/// A count and its noun: `1 file`, `2,300 files`.
String formatCounted(int count, String singular, [String? plural]) =>
    '${formatCount(count)} ${count == 1 ? singular : (plural ?? '${singular}s')}';

/// A share of a whole as a percentage: `34%`, `<1%` for anything that would
/// round to nothing, and one decimal under ten where it says something.
String formatShare(double fraction) {
  if (fraction.isNaN || fraction <= 0) return '0%';
  final percent = fraction * 100;
  if (percent < 1) return '<1%';
  if (percent < 10) {
    final text = percent.toStringAsFixed(1);
    return text.endsWith('.0') ? '${percent.round()}%' : '$text%';
  }
  return '${percent.round()}%';
}

/// How long ago [then] was, in one unit: `today`, `3d`, `5mo`, `2y`. Null —
/// nothing known — is a dash.
String formatAge(DateTime? then, DateTime now) {
  if (then == null) return '—';
  final days = now.difference(then).inDays;
  if (days < 1) return 'today';
  if (days < 30) return '${days}d';
  if (days < 365) return '${days ~/ 30}mo';
  return '${days ~/ 365}y';
}

/// How long a scan took: `0.4 s`, `12 s`, `2 min 5 s`.
String formatScanTime(Duration elapsed) {
  final seconds = elapsed.inMilliseconds / 1000;
  if (seconds < 10) return '${seconds.toStringAsFixed(1)} s';
  if (seconds < 60) return '${seconds.round()} s';
  return '${elapsed.inMinutes} min ${elapsed.inSeconds.remainder(60)} s';
}

/// [path] with the home folder written as `~`.
String abbreviateHome(String path, String home) {
  if (home.length <= 1) return path;
  if (path == home) return '~';
  if (path.startsWith('$home/')) return '~${path.substring(home.length)}';
  return path;
}
