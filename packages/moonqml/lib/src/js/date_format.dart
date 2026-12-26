/// Qt's date and time format strings — `Qt.formatDateTime(date, "hh:mm AP")`
/// — and the options form JavaScript's `toLocale…String` takes.
library;

const kMonthNames = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', //
  'September', 'October', 'November', 'December',
];

const kDayNames = [
  'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday', //
];

String _two(int n) => n < 10 ? '0$n' : '$n';

/// The time zone's offset as `+0100`.
String _offset(DateTime t, {bool colon = false}) {
  final minutes = t.timeZoneOffset.inMinutes;
  final sign = minutes < 0 ? '-' : '+';
  final abs = minutes.abs();
  return '$sign${_two(abs ~/ 60)}${colon ? ':' : ''}${_two(abs % 60)}';
}

/// [t] spelt by a Qt format string: `d dd ddd dddd M MM MMM MMMM yy yyyy`,
/// `h hh H HH m mm s ss z zzz`, `AP A ap a`, `t`, and text in single quotes.
String formatQtDateTime(DateTime t, String format) {
  // An hour is twelve-hour exactly when the format carries an am/pm marker.
  final stripped = format.replaceAll(RegExp(r"'[^']*'"), '');
  final twelve = RegExp(r'AP|ap|A|a').hasMatch(
      stripped.replaceAll(RegExp(r'[^APap]'), ' '));
  final out = StringBuffer();
  var i = 0;
  int run(String c) {
    var n = 0;
    while (i + n < format.length && format[i + n] == c) {
      n++;
    }
    return n;
  }

  while (i < format.length) {
    final c = format[i];
    if (c == "'") {
      if (i + 1 < format.length && format[i + 1] == "'") {
        out.write("'");
        i += 2;
        continue;
      }
      final end = format.indexOf("'", i + 1);
      if (end < 0) {
        out.write(format.substring(i + 1));
        break;
      }
      out.write(format.substring(i + 1, end));
      i = end + 1;
      continue;
    }
    final n = run(c);
    switch (c) {
      case 'd':
        final take = n > 4 ? 4 : n;
        out.write(switch (take) {
          1 => '${t.day}',
          2 => _two(t.day),
          3 => kDayNames[t.weekday - 1].substring(0, 3),
          _ => kDayNames[t.weekday - 1],
        });
        i += take;
      case 'M':
        final take = n > 4 ? 4 : n;
        out.write(switch (take) {
          1 => '${t.month}',
          2 => _two(t.month),
          3 => kMonthNames[t.month - 1].substring(0, 3),
          _ => kMonthNames[t.month - 1],
        });
        i += take;
      case 'y':
        if (n >= 4) {
          out.write(t.year.toString().padLeft(4, '0'));
          i += 4;
        } else if (n >= 2) {
          out.write(_two(t.year % 100));
          i += 2;
        } else {
          out.write('y');
          i += 1;
        }
      case 'h':
        final take = n >= 2 ? 2 : 1;
        var hour = t.hour;
        if (twelve) hour = hour % 12 == 0 ? 12 : hour % 12;
        out.write(take == 2 ? _two(hour) : '$hour');
        i += take;
      case 'H':
        final take = n >= 2 ? 2 : 1;
        out.write(take == 2 ? _two(t.hour) : '${t.hour}');
        i += take;
      case 'm':
        final take = n >= 2 ? 2 : 1;
        out.write(take == 2 ? _two(t.minute) : '${t.minute}');
        i += take;
      case 's':
        final take = n >= 2 ? 2 : 1;
        out.write(take == 2 ? _two(t.second) : '${t.second}');
        i += take;
      case 'z':
        if (n >= 3) {
          out.write(t.millisecond.toString().padLeft(3, '0'));
          i += 3;
        } else {
          out.write('${t.millisecond}');
          i += 1;
        }
      case 'A':
      case 'a':
        final upper = c == 'A';
        final marker = t.hour < 12 ? 'am' : 'pm';
        out.write(upper ? marker.toUpperCase() : marker);
        final pair = upper ? 'AP' : 'ap';
        i += format.startsWith(pair, i) ? 2 : 1;
      case 't':
        if (n >= 4) {
          out.write(t.timeZoneName);
        } else if (n == 3) {
          out.write(_offset(t, colon: true));
        } else if (n == 2) {
          out.write(_offset(t));
        } else {
          out.write(t.timeZoneName);
        }
        i += n > 4 ? 4 : n;
      default:
        out.write(c);
        i += 1;
    }
  }
  return out.toString();
}

/// JavaScript's `toLocaleTimeString([], {hour: '2-digit', …})`, in English.
String formatWithOptions(DateTime t, Map options, String method) {
  String? opt(String key) {
    final v = options[key];
    return v is String ? v : null;
  }

  final wantsDate = method != 'toLocaleTimeString';
  final wantsTime = method != 'toLocaleDateString';
  final anyDate = ['weekday', 'year', 'month', 'day'].any(options.containsKey);
  final anyTime = ['hour', 'minute', 'second'].any(options.containsKey);
  final parts = <String>[];

  if (wantsDate && (anyDate || (!anyTime && method != 'toLocaleTimeString'))) {
    final weekday = opt('weekday');
    final month = opt('month') ?? (anyDate ? null : 'numeric');
    final day = opt('day') ?? (anyDate ? null : 'numeric');
    final year = opt('year') ?? (anyDate ? null : 'numeric');
    final date = StringBuffer();
    if (weekday != null) {
      final name = kDayNames[t.weekday - 1];
      date.write(weekday == 'long' ? name : name.substring(0, 3));
    }
    String? y = year == null
        ? null
        : (year == '2-digit' ? _two(t.year % 100) : '${t.year}');
    String? d = day == null ? null : (day == '2-digit' ? _two(t.day) : '${t.day}');
    if (month == 'long' || month == 'short' || month == 'narrow') {
      final name = kMonthNames[t.month - 1];
      final m = month == 'long'
          ? name
          : (month == 'short' ? name.substring(0, 3) : name.substring(0, 1));
      if (date.isNotEmpty) date.write(', ');
      date.write([m, ?d].join(' '));
      if (y != null) date.write(', $y');
    } else {
      final m = month == null
          ? null
          : (month == '2-digit' ? _two(t.month) : '${t.month}');
      final numeric = [?m, ?d, ?y].join('/');
      if (numeric.isNotEmpty) {
        if (date.isNotEmpty) date.write(', ');
        date.write(numeric);
      }
    }
    if (date.isNotEmpty) parts.add(date.toString());
  }

  if (wantsTime && (anyTime || (!anyDate && method != 'toLocaleDateString'))) {
    final hourOpt = opt('hour') ?? (anyTime ? null : 'numeric');
    final minuteOpt = opt('minute') ?? (anyTime ? null : '2-digit');
    final secondOpt = opt('second') ?? (anyTime ? null : '2-digit');
    final hour12 = options['hour12'] is bool
        ? options['hour12'] as bool
        : !(opt('hourCycle') == 'h23' || opt('hourCycle') == 'h24');
    final pieces = <String>[];
    if (hourOpt != null) {
      var hour = t.hour;
      if (hour12) hour = hour % 12 == 0 ? 12 : hour % 12;
      pieces.add(hourOpt == '2-digit' || !hour12 ? _two(hour) : '$hour');
    }
    if (minuteOpt != null) {
      pieces.add(pieces.isEmpty && minuteOpt != '2-digit'
          ? '${t.minute}'
          : _two(t.minute));
    }
    if (secondOpt != null) {
      pieces.add(pieces.isEmpty && secondOpt != '2-digit'
          ? '${t.second}'
          : _two(t.second));
    }
    var time = pieces.join(':');
    if (hourOpt != null && hour12) time += t.hour < 12 ? ' AM' : ' PM';
    if (time.isNotEmpty) parts.add(time);
  }
  return parts.join(', ');
}
