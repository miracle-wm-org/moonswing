// The ways an instant is written down, and the one value they all come to: a
// whole number of nanoseconds since the Unix epoch.
//
// Every count — Unix seconds, a FILETIME, a Julian date — is the same
// arithmetic with another epoch and another unit, so a new one is a row in
// [TimeFormat]. `BigInt` throughout: a FILETIME or Unix nanoseconds run past
// what a double holds, and a digit lost there is a different time.
//
// Pure — no Flutter, no I/O. Leap seconds are not counted, as none of these
// counts them.

import 'package:mooncalc/time/zones.dart';

final BigInt _nanosPerMicro = BigInt.from(1000);
final BigInt _nanosPerSecond = BigInt.from(1000000000);

/// The years a calendar date is written for; an instant outside them is
/// refused, which is also what a count read in the wrong unit usually is.
final BigInt _earliest = _nanosOf(DateTime.utc(1));
final BigInt _latest = _nanosOf(DateTime.utc(10000)) - BigInt.one;

BigInt _nanosOf(DateTime time) =>
    BigInt.from(time.microsecondsSinceEpoch) * _nanosPerMicro;

/// [a] / [b] rounded down, where `~/` rounds towards zero.
BigInt _floorDiv(BigInt a, BigInt b) => (a - a % b) ~/ b;

/// How a time is written.
enum TimeFormat {
  dateTime('Date and time'),
  unixSeconds('Unix seconds', unitNanos: 1000000000),
  unixMillis('Unix milliseconds', unitNanos: 1000000),
  unixMicros('Unix microseconds', unitNanos: 1000),
  unixNanos('Unix nanoseconds', unitNanos: 1),
  // Days from noon on 24 November 4714 BC; the Unix epoch is day 2440587.5.
  julianDate(
    'Julian date',
    unitNanos: 86400000000000,
    epochSeconds: -210866760000,
  ),
  modifiedJulianDate(
    'Modified Julian date',
    unitNanos: 86400000000000,
    epochSeconds: -3506716800,
  ),
  fileTime('Windows FILETIME', unitNanos: 100, epochSeconds: -11644473600),
  dotNetTicks('.NET ticks', unitNanos: 100, epochSeconds: -62135596800),
  ntpSeconds('NTP seconds', unitNanos: 1000000000, epochSeconds: -2208988800),
  appleSeconds(
    'Apple (Cocoa) seconds',
    unitNanos: 1000000000,
    epochSeconds: 978307200,
  );

  const TimeFormat(this.label, {this.unitNanos = 0, this.epochSeconds = 0});

  final String label;

  /// Nanoseconds in one of what is counted; zero for the one that is no count.
  final int unitNanos;

  /// Where the count starts, in Unix seconds.
  final int epochSeconds;

  bool get isCount => unitNanos != 0;
}

/// A moment, to the nanosecond, in the years 1 to 9999.
class Instant {
  const Instant._(this.nanos);

  /// Since the Unix epoch.
  final BigInt nanos;

  static Instant? fromNanos(BigInt nanos) =>
      nanos < _earliest || nanos > _latest ? null : Instant._(nanos);

  /// [time], which a clock only ever reads inside the years above.
  factory Instant.of(DateTime time) => Instant._(_nanosOf(time));

  /// The start of the second this is in.
  Instant get wholeSecond => _floorTo(_nanosPerSecond);

  /// The start of the millisecond this is in.
  Instant get wholeMillisecond => _floorTo(BigInt.from(1000000));

  Instant _floorTo(BigInt unit) => Instant._(nanos - nanos % unit);

  /// To the microsecond, in UTC.
  DateTime get utc => DateTime.fromMicrosecondsSinceEpoch(
    _floorDiv(nanos, _nanosPerMicro).toInt(),
    isUtc: true,
  );

  /// The wall clock in [zone], its fields carried by a UTC [DateTime].
  DateTime wallClock(TimeZone zone) => utc.add(zone.at(utc).offset);

  @override
  bool operator ==(Object other) => other is Instant && other.nanos == nanos;

  @override
  int get hashCode => nanos.hashCode;

  @override
  String toString() => formatIso(this, const UtcZone());
}

// ---------------------------------------------------------------------------
// Reading
// ---------------------------------------------------------------------------

/// A time read, and the format it was taken to be in.
typedef ParsedTime = ({Instant instant, TimeFormat format});

/// The longest thing read as a time: room for any of them, and a pasted page
/// is not handed to `BigInt`.
const int _maxLength = 64;

/// Reads [text] as [format], or — with none — as whatever it looks like: a
/// bare number is Unix time in the unit its size says, anything else a date.
/// A date that names no offset is a wall clock in [zone]. Null for what is no
/// time. Never throws.
ParsedTime? parseTime(
  String text, {
  TimeFormat? format,
  TimeZone zone = const LocalZone(),
}) {
  final trimmed = text.trim();
  if (trimmed.isEmpty || trimmed.length > _maxLength) return null;
  final read = format ?? _guessFormat(trimmed);
  final instant = read.isCount
      ? _parseCount(trimmed, read)
      : _parseDateTime(trimmed, zone);
  return instant == null ? null : (instant: instant, format: read);
}

final RegExp _count = RegExp(r'^([+-]?)(\d+)(?:\.(\d*))?$');
final RegExp _grouping = RegExp(r'[,_]');

/// The unit a bare number is Unix time in. Each holds to the year 5138, which
/// is before 1973 in the next unit down.
TimeFormat _guessFormat(String text) {
  final match = _count.firstMatch(text.replaceAll(_grouping, ''));
  if (match == null) return TimeFormat.dateTime;
  final digits = match[2]!.replaceFirst(RegExp('^0+'), '').length;
  return switch (digits) {
    <= 11 => TimeFormat.unixSeconds,
    <= 14 => TimeFormat.unixMillis,
    <= 17 => TimeFormat.unixMicros,
    _ => TimeFormat.unixNanos,
  };
}

Instant? _parseCount(String text, TimeFormat format) {
  final match = _count.firstMatch(text.replaceAll(_grouping, ''));
  if (match == null) return null;
  final fraction = match[3] ?? '';
  final scale = BigInt.from(10).pow(fraction.length);
  var count = BigInt.parse('${match[2]}$fraction');
  if (match[1] == '-') count = -count;
  return Instant.fromNanos(
    _floorDiv(count * BigInt.from(format.unitNanos), scale) +
        BigInt.from(format.epochSeconds) * _nanosPerSecond,
  );
}

/// `2027-01-02`, `2027-01-02 15:04`, `2027-01-02T15:04:05.123Z`, `… +01:00`.
final RegExp _iso = RegExp(
  r'^(\d{4})-(\d{1,2})-(\d{1,2})'
  r'(?:(?:\s+|[Tt])(\d{1,2}):(\d{2})(?::(\d{2})(?:[.,](\d{1,9})\d*)?)?'
  r'\s*(Z|z|UTC|GMT|[+-]\d{2}:?\d{2}|[+-]\d{2})?)?$',
);

/// `Sat, 02 Jan 2027 15:04:05 +0000` — an email's date, or an HTTP header's.
final RegExp _rfc = RegExp(
  r'^(?:[A-Za-z]{3},?\s+)?(\d{1,2})\s+([A-Za-z]{3})\s+(\d{4})'
  r'\s+(\d{1,2}):(\d{2})(?::(\d{2}))?\s*(Z|UTC|GMT|[+-]\d{4})?$',
);

Instant? _parseDateTime(String text, TimeZone zone) {
  if (_iso.firstMatch(text) case final m?) {
    return _fromFields(
      year: int.parse(m[1]!),
      month: int.parse(m[2]!),
      day: int.parse(m[3]!),
      hour: int.parse(m[4] ?? '0'),
      minute: int.parse(m[5] ?? '0'),
      second: int.parse(m[6] ?? '0'),
      nanos: int.parse((m[7] ?? '').padRight(9, '0')),
      offset: m[8],
      zone: zone,
    );
  }
  if (_rfc.firstMatch(text) case final m?) {
    final month = _months.indexWhere(
      (name) => name.toLowerCase() == m[2]!.toLowerCase(),
    );
    return _fromFields(
      year: int.parse(m[3]!),
      month: month + 1,
      day: int.parse(m[1]!),
      hour: int.parse(m[4]!),
      minute: int.parse(m[5]!),
      second: int.parse(m[6] ?? '0'),
      nanos: 0,
      offset: m[7],
      zone: zone,
    );
  }
  return null;
}

Instant? _fromFields({
  required int year,
  required int month,
  required int day,
  required int hour,
  required int minute,
  required int second,
  required int nanos,
  required String? offset,
  required TimeZone zone,
}) {
  final wall = DateTime.utc(year, month, day, hour, minute, second);
  // `DateTime` rolls 30 February over into March; that is no date.
  if (wall.month != month ||
      wall.day != day ||
      hour > 23 ||
      minute > 59 ||
      second > 59) {
    return null;
  }
  final DateTime instant;
  if (offset == null) {
    instant = zone.instantOf(wall);
  } else {
    final ahead = _parseOffset(offset);
    if (ahead == null) return null;
    instant = wall.subtract(ahead);
  }
  return Instant.fromNanos(_nanosOf(instant) + BigInt.from(nanos));
}

Duration? _parseOffset(String text) {
  if (!text.startsWith(RegExp('[+-]'))) return Duration.zero;
  final digits = text.substring(1).replaceAll(':', '').padRight(4, '0');
  final hours = int.parse(digits.substring(0, 2));
  final minutes = int.parse(digits.substring(2));
  if (hours > 23 || minutes > 59) return null;
  final offset = Duration(hours: hours, minutes: minutes);
  return text.startsWith('-') ? -offset : offset;
}

// ---------------------------------------------------------------------------
// Writing
// ---------------------------------------------------------------------------

const List<String> _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

const List<String> _weekdays = [
  'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun', //
];

String _pad(int value, [int width = 2]) => value.toString().padLeft(width, '0');

String _date(DateTime t) =>
    '${_pad(t.year, 4)}-${_pad(t.month)}-${_pad(t.day)}';

String _clock(DateTime t) =>
    '${_pad(t.hour)}:${_pad(t.minute)}:${_pad(t.second)}';

/// `.5`, `.000001`, or nothing on a whole second.
String _fraction(Instant instant) {
  final nanos = (instant.nanos % _nanosPerSecond).toInt();
  if (nanos == 0) return '';
  return '.${_pad(nanos, 9).replaceFirst(RegExp(r'0+$'), '')}';
}

/// `+01:00`. Seconds, which zones had before clocks were standard, are dropped.
String _offset(Duration offset, {String separator = ':'}) {
  final minutes = offset.abs().inMinutes;
  return '${offset.isNegative ? '-' : '+'}'
      '${_pad(minutes ~/ 60)}$separator${_pad(minutes % 60)}';
}

/// [instant] as [format] writes it, and as [parseTime] reads it back in the
/// same [zone].
///
/// A count is exact, except in days, which are to the nearest billionth.
String formatTime(
  Instant instant,
  TimeFormat format, {
  TimeZone zone = const LocalZone(),
}) {
  if (!format.isCount) {
    final wall = instant.wallClock(zone);
    return '${_date(wall)} ${_clock(wall)}${_fraction(instant)}';
  }
  final unit = BigInt.from(format.unitNanos);
  final since =
      instant.nanos - BigInt.from(format.epochSeconds) * _nanosPerSecond;
  // In billionths of the unit, rounded to the nearest.
  final scaled = _floorDiv(
    since * _nanosPerSecond * BigInt.two + unit,
    unit * BigInt.two,
  );
  final whole = scaled.abs() ~/ _nanosPerSecond;
  final rest = (scaled.abs() % _nanosPerSecond)
      .toString()
      .padLeft(9, '0')
      .replaceFirst(RegExp(r'0+$'), '');
  return '${scaled.isNegative ? '-' : ''}$whole${rest.isEmpty ? '' : '.$rest'}';
}

/// `Sat 2 Jan 2027, 15:04:05 CET (+01:00)` — for reading, not for parsing.
String formatReadable(Instant instant, TimeZone zone) {
  final wall = instant.wallClock(zone);
  final (:offset, :abbreviation) = zone.at(instant.utc);
  final day =
      '${_weekdays[wall.weekday - 1]} ${wall.day} '
      '${_months[wall.month - 1]} ${wall.year}';
  // Some zones have no letters, and call themselves `+03`.
  final name = abbreviation.startsWith(RegExp('[+-]')) ? 'UTC' : abbreviation;
  return zone is UtcZone
      ? '$day, ${_clock(wall)} UTC'
      : '$day, ${_clock(wall)} $name (${_offset(offset)})';
}

/// `2027-01-02T15:04:05+01:00`, with a `Z` in UTC.
String formatIso(Instant instant, TimeZone zone) {
  final wall = instant.wallClock(zone);
  final offset = zone is UtcZone ? 'Z' : _offset(zone.at(instant.utc).offset);
  return '${_date(wall)}T${_clock(wall)}${_fraction(instant)}$offset';
}

/// `Sat, 02 Jan 2027 15:04:05 +0100`: RFC 2822, what email is dated with.
String formatRfc2822(Instant instant, TimeZone zone) {
  final wall = instant.wallClock(zone);
  return '${_weekdays[wall.weekday - 1]}, ${_pad(wall.day)} '
      '${_months[wall.month - 1]} ${_pad(wall.year, 4)} ${_clock(wall)} '
      '${_offset(zone.at(instant.utc).offset, separator: '')}';
}

/// `2026-W53-6`: the ISO 8601 week, which belongs to the year its Thursday is
/// in, and the day of it from Monday.
String formatIsoWeek(Instant instant, TimeZone zone) {
  final wall = instant.wallClock(zone);
  final thursday = DateTime.utc(
    wall.year,
    wall.month,
    wall.day + DateTime.thursday - wall.weekday,
  );
  final week = (dayOfYear(thursday) - 1) ~/ 7 + 1;
  return '${_pad(thursday.year, 4)}-W${_pad(week)}-${wall.weekday}';
}

/// From 1 on 1 January.
int dayOfYear(DateTime date) =>
    DateTime.utc(
      date.year,
      date.month,
      date.day,
    ).difference(DateTime.utc(date.year)).inDays +
    1;
