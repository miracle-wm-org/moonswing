// An `RRULE`, expanded here.
//
// A CalDAV server normally expands a recurring event itself (`<c:expand>`), so
// this was first written as the fallback for the one that does not. A calendar
// *file* has no server at all — every repeating event in an imported `.ics` is
// expanded by this — so it reads what calendars actually write: daily, weekly,
// monthly and yearly rules with an interval, a count or an end, on given
// weekdays (`BYDAY=MO,WE`), on the nth weekday of a month or a year
// (`BYDAY=2TU`, `BYDAY=-1FR`), on days of the month counted from either end
// (`BYMONTHDAY=15,-1`), in given months (`BYMONTH`), with a week that starts
// where `WKST` says, and narrowed by `BYSETPOS` ("the last weekday of the
// month"). What it does not read — a rule finer than a day, `BYYEARDAY`,
// `BYWEEKNO`, a time-of-day list — yields the first occurrence alone, which is
// an event on the calendar rather than nothing.
//
// Wall-clock arithmetic throughout: an occurrence keeps the first one's time
// of day across a daylight-saving change, as a calendar does.
//
// Flutter-free and pure, for `test/caldav_events_test.dart`.

import 'package:caldav/ical.dart';

/// The most occurrences one recurring event is expanded into, and the most
/// periods it is stepped through on the way to the window.
const int _kMaxOccurrences = 1000;
const int _kMaxSteps = 100000;

const Map<String, int> _weekdays = {
  'MO': DateTime.monday,
  'TU': DateTime.tuesday,
  'WE': DateTime.wednesday,
  'TH': DateTime.thursday,
  'FR': DateTime.friday,
  'SA': DateTime.saturday,
  'SU': DateTime.sunday,
};

/// `BYDAY`'s `2TU`: the weekday, and which one of its period when it says.
typedef _ByDay = ({int? nth, int weekday});

/// The starts of a recurring event whose first is [start], by the `RRULE`
/// [rule], up to (not including) [until], leaving out those before [after]
/// (which still count towards a `COUNT`). A rule this does not understand
/// yields [start] alone; one with no occurrence left in the span, none.
///
/// [start] is always the first occurrence, whether or not the rule would land
/// on it (RFC 5545 §3.8.5.3), and counts as one towards a `COUNT`.
List<DateTime> expandRecurrence(
  DateTime start,
  String rule, {
  required DateTime until,
  DateTime? after,
  bool allDay = false,
}) {
  final parts = <String, String>{
    for (final part in rule.split(';'))
      if (part.split('=') case [final k, final v])
        k.trim().toUpperCase(): v.trim().toUpperCase(),
  };
  final freq = parts['FREQ'];
  final interval = int.tryParse(parts['INTERVAL'] ?? '1') ?? 1;
  final count = int.tryParse(parts['COUNT'] ?? '');
  final end = switch (parts['UNTIL']) {
    final u? => _untilOf(u),
    null => null,
  };
  if (interval < 1 ||
      !const {'DAILY', 'WEEKLY', 'MONTHLY', 'YEARLY'}.contains(freq) ||
      parts.keys.any(
        const {
          'BYYEARDAY',
          'BYWEEKNO',
          'BYHOUR',
          'BYMINUTE',
          'BYSECOND',
        }.contains,
      )) {
    return [start];
  }

  final byMonth = _numbers(parts['BYMONTH'], min: 1, max: 12);
  final byMonthDay = _numbers(parts['BYMONTHDAY'], min: -31, max: 31);
  final bySetPos = _numbers(parts['BYSETPOS'], min: -366, max: 366);
  final byDay = _byDays(parts['BYDAY']);
  final weekStart = _weekdays[parts['WKST']] ?? DateTime.monday;
  if (byMonth == null ||
      byMonthDay == null ||
      bySetPos == null ||
      byDay == null ||
      // "The second Monday" of a day or a week is nothing.
      ((freq == 'DAILY' || freq == 'WEEKLY') &&
          byDay.any((d) => d.nth != null))) {
    return [start];
  }

  DateTime at(DateTime day) => allDay
      ? DateTime(day.year, day.month, day.day)
      : DateTime(
          day.year,
          day.month,
          day.day,
          start.hour,
          start.minute,
          start.second,
        );
  final first = DateTime(start.year, start.month, start.day);

  bool monthFits(DateTime day) =>
      byMonth.isEmpty || byMonth.contains(day.month);
  bool monthDayFits(DateTime day) {
    if (byMonthDay.isEmpty) return true;
    final last = DateTime(day.year, day.month + 1, 0).day;
    return byMonthDay.any(
      (n) => n > 0 ? n == day.day : last + 1 + n == day.day,
    );
  }

  bool weekdayFits(DateTime day) =>
      byDay.isEmpty || byDay.any((d) => d.weekday == day.weekday);

  /// The days of the month [month] of [year] the rule's day parts name.
  List<DateTime> inMonth(int year, int month) {
    final last = DateTime(year, month + 1, 0).day;
    if (byMonthDay.isNotEmpty) {
      return [
        for (final n in byMonthDay)
          if ((n > 0 ? n : last + 1 + n) case final d when d >= 1 && d <= last)
            if (weekdayFits(DateTime(year, month, d))) DateTime(year, month, d),
      ];
    }
    if (byDay.isNotEmpty) {
      return [
        for (final d in byDay)
          ..._nthWeekdays(
            DateTime(year, month, 1),
            DateTime(year, month, last),
            d,
          ),
      ];
    }
    // A month without the day (the 31st of April) has no occurrence.
    return [if (first.day <= last) DateTime(year, month, first.day)];
  }

  /// The rule's days in its period number [k] (already a multiple of the
  /// interval), and the day that period starts on.
  ({List<DateTime> days, DateTime from}) period(int k) {
    switch (freq) {
      case 'DAILY':
        final day = DateTime(first.year, first.month, first.day + k);
        return (
          days: [
            if (monthFits(day) && monthDayFits(day) && weekdayFits(day)) day,
          ],
          from: day,
        );
      case 'WEEKLY':
        final back = (first.weekday - weekStart + 7) % 7;
        final week = DateTime(
          first.year,
          first.month,
          first.day - back + k * 7,
        );
        final wanted = byDay.isEmpty
            ? {first.weekday}
            : {for (final d in byDay) d.weekday};
        return (
          days: [
            for (var i = 0; i < 7; i++)
              if (DateTime(week.year, week.month, week.day + i) case final day
                  when wanted.contains(day.weekday) &&
                      monthFits(day) &&
                      monthDayFits(day))
                day,
          ],
          from: week,
        );
      case 'MONTHLY':
        final month = DateTime(first.year, first.month + k);
        return (
          days: monthFits(month)
              ? inMonth(month.year, month.month)
              : const <DateTime>[],
          from: month,
        );
      default:
        final year = first.year + k;
        final from = DateTime(year);
        if (byMonth.isEmpty && byMonthDay.isEmpty && byDay.isNotEmpty) {
          // Weekdays of the year itself: "the 20th Monday".
          return (
            days: [
              for (final d in byDay)
                ..._nthWeekdays(from, DateTime(year, 12, 31), d),
            ],
            from: from,
          );
        }
        final months = byMonth.isNotEmpty
            ? byMonth
            : byMonthDay.isNotEmpty
            ? const [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]
            : [first.month];
        return (
          days: [for (final m in months) ...inMonth(year, m)],
          from: from,
        );
    }
  }

  final out = <DateTime>[];
  var seen = 0;
  bool take(DateTime s) {
    if (!s.isBefore(until)) return false;
    if (end != null && s.isAfter(end)) return false;
    if (count != null && seen >= count) return false;
    if (out.length >= _kMaxOccurrences) return false;
    seen++;
    if (after == null || !s.isBefore(after)) out.add(s);
    return true;
  }

  if (!take(start)) return out;

  // With nothing to count, the periods wholly before the window are skipped
  // rather than walked: a daily event from ten years back is not thousands of
  // steps on the way to this month.
  var k = 0;
  if (count == null && after != null && after.isAfter(start)) {
    final periods = switch (freq) {
      'DAILY' => after.difference(start).inDays,
      'WEEKLY' => after.difference(start).inDays ~/ 7,
      'MONTHLY' => (after.year - start.year) * 12 + after.month - start.month,
      _ => after.year - start.year,
    };
    k = ((periods - 1) ~/ interval) * interval;
    if (k < 0) k = 0;
  }

  final stop = end != null && end.isBefore(until) ? end : until;
  for (var steps = 0; steps < _kMaxSteps; steps++, k += interval) {
    final p = period(k);
    if (p.from.isAfter(stop)) break;
    var days = p.days.toSet().toList()..sort();
    if (bySetPos.isNotEmpty) {
      days = [
        for (final n in bySetPos)
          if ((n > 0 ? n - 1 : days.length + n) case final i
              when n != 0 && i >= 0 && i < days.length)
            days[i],
      ]..sort();
    }
    for (final day in days) {
      final s = at(day);
      if (!s.isAfter(start)) continue;
      if (!take(s)) return out;
    }
  }
  return out;
}

/// `UNTIL`'s value as a local time: a date, a UTC time, or a floating one.
DateTime? _untilOf(String value) {
  final parsed = parseICalDateTime(ICalProperty('UNTIL', value));
  if (parsed == null) return null;
  return parsed.utc ? parsed.value.toLocal() : parsed.value;
}

/// A comma-separated list of non-zero integers in [min]–[max]: empty when
/// [value] is absent, null when any of it is not one.
List<int>? _numbers(String? value, {required int min, required int max}) {
  if (value == null) return const [];
  final out = <int>[];
  for (final part in value.split(',')) {
    final n = int.tryParse(part.trim());
    if (n == null || n == 0 || n < min || n > max) return null;
    out.add(n);
  }
  return out;
}

/// `BYDAY`'s list: empty when [value] is absent, null when any of it will not
/// read.
List<_ByDay>? _byDays(String? value) {
  if (value == null) return const [];
  final out = <_ByDay>[];
  for (final part in value.split(',')) {
    final match = RegExp(
      r'^([+-]?\d{1,2})?([A-Z]{2})$',
    ).firstMatch(part.trim());
    final weekday = _weekdays[match?[2]];
    if (match == null || weekday == null) return null;
    final nth = match[1] == null ? null : int.parse(match[1]!);
    if (nth == 0) return null;
    out.add((nth: nth, weekday: weekday));
  }
  return out;
}

/// The days from [first] to [last] (inclusive) that fall on [day]'s weekday:
/// all of them, or the one its `nth` counts to from either end.
List<DateTime> _nthWeekdays(DateTime first, DateTime last, _ByDay day) {
  // Counted in whole days from the first, never by adding durations: a day
  // that is 23 hours long must not move the ones after it.
  final all = <DateTime>[];
  for (var i = (day.weekday - first.weekday + 7) % 7; ; i += 7) {
    final d = DateTime(first.year, first.month, first.day + i);
    if (d.isAfter(last)) break;
    all.add(d);
  }
  final nth = day.nth;
  if (nth == null) return all;
  final at = nth > 0 ? nth - 1 : all.length + nth;
  return [if (at >= 0 && at < all.length) all[at]];
}
