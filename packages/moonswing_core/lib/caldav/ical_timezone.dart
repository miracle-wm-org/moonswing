// A calendar's own time zones: the `VTIMEZONE`s it carries.
//
// A `TZID` is normally an IANA name and goes through the IANA database. But
// the name is whatever the writing program chose — Outlook writes Windows'
// ("W. Europe Standard Time"), others a label of their own — and the standard
// says only that the calendar must then define it, in a `VTIMEZONE` listing
// when standard and daylight time start and the offset each one runs at. This
// reads those, so a time in a zone the database cannot name is still placed
// where its calendar says rather than taken for local time.
//
// Flutter-free and pure.

import 'package:caldav/ical.dart';
import 'package:moonswing_core/caldav/ical_recurrence.dart';

/// Turns a wall-clock time in the zone named [tzid] into local time, or null
/// when the zone is unknown.
typedef ZoneConverter = DateTime? Function(DateTime wallClock, String tzid);

/// One `STANDARD` or `DAYLIGHT` block: when it first took effect, how it
/// repeats, and the offset from UTC while it runs.
class _Observance {
  _Observance({
    required this.start,
    required this.offset,
    required this.before,
    this.rule,
    this.dates = const [],
  });

  /// Wall-clock time, in the zone as it was just before the change.
  final DateTime start;
  final Duration offset;

  /// The offset this one replaced, for a time before every change listed.
  final Duration before;
  final String? rule;
  final List<DateTime> dates;

  /// The last time this took effect at or before [wallClock], or null.
  DateTime? lastOnset(DateTime wallClock) {
    if (wallClock.isBefore(start)) return null;
    var best = start;
    for (final d in dates) {
      if (!d.isAfter(wallClock) && d.isAfter(best)) best = d;
    }
    final rule = this.rule;
    if (rule != null) {
      final until = wallClock.add(const Duration(seconds: 1));
      // A yearly change: the last one is within the year and a bit. A rule
      // that ended before then is walked whole, for the year it ended in.
      var onsets = expandRecurrence(
        start,
        rule,
        until: until,
        after: DateTime(wallClock.year - 1, wallClock.month, wallClock.day),
      );
      if (onsets.isEmpty) onsets = expandRecurrence(start, rule, until: until);
      if (onsets.isNotEmpty && onsets.last.isAfter(best)) best = onsets.last;
    }
    return best;
  }
}

/// The zones [calendar] defines, by `TZID`.
class ICalTimeZones {
  ICalTimeZones(ICalComponent calendar) {
    for (final zone in calendar.childrenNamed('VTIMEZONE')) {
      final id = zone.text('TZID')?.trim();
      if (id == null || id.isEmpty) continue;
      final observances = <_Observance>[
        for (final c in zone.children)
          if (c.name == 'STANDARD' || c.name == 'DAYLIGHT') ?_observance(c),
      ];
      if (observances.isNotEmpty) _zones[id] = observances;
    }
  }

  final Map<String, List<_Observance>> _zones = {};

  bool get isEmpty => _zones.isEmpty;

  /// [wallClock] — read as the time on a clock in the zone [tzid] — as local
  /// time, or null when this calendar does not define that zone.
  DateTime? toLocal(DateTime wallClock, String tzid) {
    final observances = _zones[tzid.trim()];
    if (observances == null) return null;
    _Observance? current;
    DateTime? since;
    for (final o in observances) {
      final onset = o.lastOnset(wallClock);
      if (onset != null && (since == null || onset.isAfter(since))) {
        current = o;
        since = onset;
      }
    }
    // Before the first change the calendar lists: what that change replaced.
    final offset =
        current?.offset ??
        observances.reduce((a, b) => a.start.isBefore(b.start) ? a : b).before;
    return DateTime.utc(
      wallClock.year,
      wallClock.month,
      wallClock.day,
      wallClock.hour,
      wallClock.minute,
      wallClock.second,
    ).subtract(offset).toLocal();
  }
}

_Observance? _observance(ICalComponent c) {
  final start = parseICalDateTime(c.property('DTSTART'));
  final offset = _offset(c.property('TZOFFSETTO')?.value);
  if (start == null || offset == null) return null;
  return _Observance(
    start: start.value,
    offset: offset,
    before: _offset(c.property('TZOFFSETFROM')?.value) ?? offset,
    rule: c.property('RRULE')?.value,
    dates: [
      for (final p in c.all('RDATE'))
        for (final part in p.value.split(','))
          ?parseICalDateTime(
            ICalProperty('RDATE', part.split('/').first.trim()),
          )?.value,
    ],
  );
}

/// `+0100`, `-0530`, `+013000`.
Duration? _offset(String? value) {
  final match = RegExp(
    r'^([+-])(\d{2})(\d{2})(\d{2})?$',
  ).firstMatch(value?.trim() ?? '');
  if (match == null) return null;
  final d = Duration(
    hours: int.parse(match[2]!),
    minutes: int.parse(match[3]!),
    seconds: int.parse(match[4] ?? '0'),
  );
  return match[1] == '-' ? -d : d;
}
