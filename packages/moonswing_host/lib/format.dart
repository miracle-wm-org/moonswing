// How every Moonswing app spells a byte count. One formatter, so the monitor's
// disk card and the file manager's size column cannot disagree about a file
// they are both showing. Flutter-free.

/// Formats a byte count: `512B`, `4.2K`, `1.5G`.
String formatBytes(int bytes) {
  const units = ['B', 'K', 'M', 'G', 'T'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final digits = unit == 0 || value >= 100 ? 0 : 1;
  return '${value.toStringAsFixed(digits)}${units[unit]}';
}
