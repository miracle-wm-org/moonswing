// A CalDAV calendar's `VEVENT`s as the events the Calendar tab draws.
//
// The tab's model is `GoogleEvent`, which is a plain event and nothing about
// it is Google's but the name and the `htmlLink` a CalDAV event leaves null:
// so a CalDAV event is one of those, keyed by its collection's URL (which no
// Google calendar id can be) and its `UID`, plus the occurrence for a
// recurring one.
//
// A recurring event is normally expanded by the server — the query asks for
// `<c:expand>`, and Radicale, Baïkal, Nextcloud, iCloud and Fastmail all
// answer each occurrence as its own `VEVENT` with a `RECURRENCE-ID`. For one
// that does not, and for a calendar *file*, which has no server to ask,
// [expandRecurrence] (`ical_recurrence.dart`) reads the `RRULE`, and `EXDATE`
// and `RDATE` are applied here; a rule it cannot read shows its first
// occurrence rather than nothing.
//
// Times: UTC is converted to local; a `TZID` goes through the converter the
// caller passes (the store hands in the IANA database), then — for a name the
// database does not know, which is every zone Outlook writes — through the
// `VTIMEZONE` the calendar itself carries (`ical_timezone.dart`). A zone
// neither knows is read as local wall-clock time, as is a floating time.
//
// Flutter-free, for `test/caldav_events_test.dart`.

import 'package:caldav/ical.dart';
import 'package:moonswing_core/caldav/ical_recurrence.dart';
import 'package:moonswing_core/caldav/ical_timezone.dart';
import 'package:moonswing_core/google/google_api.dart';

export 'package:moonswing_core/caldav/ical_recurrence.dart'
    show expandRecurrence;
export 'package:moonswing_core/caldav/ical_timezone.dart' show ZoneConverter;

/// The events in [data] — one calendar resource — that overlap [from]–[to],
/// drawn from the collection [calendarId] of the account [account].
List<GoogleEvent> eventsFromICalendar(
  String data, {
  required String calendarId,
  required String account,
  required DateTime from,
  required DateTime to,
  ZoneConverter? zone,
}) {
  final calendar = parseICalendar(data);
  if (calendar == null) return const [];
  return eventsFromCalendar(
    calendar,
    calendarId: calendarId,
    account: account,
    from: from,
    to: to,
    zone: zone,
  );
}

/// [eventsFromICalendar] for a calendar already parsed — a calendar file is
/// parsed once and asked for one window after another.
List<GoogleEvent> eventsFromCalendar(
  ICalComponent calendar, {
  required String calendarId,
  required String account,
  required DateTime from,
  required DateTime to,
  ZoneConverter? zone,
}) {
  // The calendar's own definition of a zone the caller's converter cannot
  // name.
  final own = ICalTimeZones(calendar);
  if (!own.isEmpty) {
    final outer = zone;
    zone = (wallClock, tzid) =>
        outer?.call(wallClock, tzid) ?? own.toLocal(wallClock, tzid);
  }
  final vevents = [
    if (calendar.name == 'VEVENT') calendar,
    ...calendar.childrenNamed('VEVENT'),
  ];
  // Overrides of single occurrences, by UID and the occurrence they replace.
  final overridden = <String, Set<DateTime>>{};
  for (final v in vevents) {
    final rid = _when(v.property('RECURRENCE-ID'), zone);
    final uid = v.text('UID');
    if (rid != null && uid != null) {
      (overridden[uid] ??= {}).add(rid.at);
    }
  }
  final out = <GoogleEvent>[];
  for (final v in vevents) {
    final start = _when(v.property('DTSTART'), zone);
    if (start == null) continue;
    final uid = v.text('UID') ?? '${start.at.toIso8601String()}-${out.length}';
    final length = _lengthOf(v, start, zone);
    final rid = _when(v.property('RECURRENCE-ID'), zone);
    final rule = v.property('RRULE')?.value;
    // Dates added to the set by hand. A `PERIOD` is read for its start.
    final extra = <DateTime>{
      if (rid == null)
        for (final p in v.all('RDATE'))
          for (final part in p.value.split(','))
            ?_when(
              ICalProperty('RDATE', part.split('/').first.trim(), p.params),
              zone,
            )?.at,
    }..remove(start.at);
    final List<DateTime> starts;
    if (rid == null && (rule != null || extra.isNotEmpty)) {
      final skip = {
        for (final p in v.all('EXDATE'))
          for (final part in p.value.split(','))
            ?_when(ICalProperty('EXDATE', part.trim(), p.params), zone)?.at,
        ...?overridden[uid],
      };
      // An occurrence that starts before the window may still run into it.
      final after = from.subtract(length);
      final all = <DateTime>{
        if (rule == null)
          start.at
        else
          ...expandRecurrence(
            start.at,
            rule,
            until: to,
            after: after,
            allDay: start.allDay,
          ),
        for (final s in extra)
          if (s.isBefore(to) && !s.isBefore(after)) s,
      };
      starts = [
        for (final s in all)
          if (!skip.contains(s)) s,
      ]..sort();
    } else {
      starts = [start.at];
    }
    for (final s in starts) {
      final end = start.allDay
          ? DateTime(s.year, s.month, s.day + length.inDays)
          : s.add(length);
      final event = _event(
        v,
        uid: uid,
        occurrence: rid != null || rule != null || extra.isNotEmpty
            ? (rid?.at ?? s)
            : null,
        start: s,
        end: end,
        allDay: start.allDay,
        calendarId: calendarId,
        account: account,
      );
      if (event.start.isBefore(to) && event.end.isAfter(from) ||
          (event.start == event.end &&
              !event.start.isBefore(from) &&
              event.start.isBefore(to))) {
        out.add(event);
      }
    }
  }
  return out;
}

GoogleEvent _event(
  ICalComponent v, {
  required String uid,
  required DateTime? occurrence,
  required DateTime start,
  required DateTime end,
  required bool allDay,
  required String calendarId,
  required String account,
}) {
  final location = _nonEmpty(v.text('LOCATION'));
  final description = _nonEmpty(v.text('DESCRIPTION'));
  final url = _nonEmpty(v.text('URL'));
  return GoogleEvent(
    id: occurrence == null ? uid : '$uid/${formatICalUtc(occurrence)}',
    calendarId: calendarId,
    account: account,
    summary: _nonEmpty(v.text('SUMMARY')) ?? '(No title)',
    start: start,
    end: end.isBefore(start) ? start : end,
    allDay: allDay,
    cancelled: v.text('STATUS')?.trim().toUpperCase() == 'CANCELLED',
    meetingLink: _meetingLink(v, location, description),
    description: description,
    location: location,
    iCalUid: uid,
    descriptionLinks: [?url],
  );
}

String? _nonEmpty(String? text) {
  final trimmed = text?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

/// Where to join the event: an RFC 7986 `CONFERENCE` with a web address, the
/// link Google writes into what it exports, or the first web address in the
/// location — where a pasted call link usually ends up.
String? _meetingLink(ICalComponent v, String? location, String? description) {
  for (final p in v.all('CONFERENCE')) {
    if (_isWeb(p.value.trim())) return p.value.trim();
  }
  final google = v.text('X-GOOGLE-CONFERENCE')?.trim();
  if (google != null && _isWeb(google)) return google;
  if (location != null) {
    final match = RegExp(r'https?://[^\s<>"]+').firstMatch(location);
    if (match != null) return match.group(0);
  }
  return null;
}

bool _isWeb(String value) {
  final uri = Uri.tryParse(value);
  return uri != null &&
      (uri.scheme == 'https' || uri.scheme == 'http') &&
      uri.host.isNotEmpty;
}

/// A `DTSTART`-like property as local time, and whether it is a date.
({DateTime at, bool allDay})? _when(ICalProperty? p, ZoneConverter? zone) {
  final parsed = parseICalDateTime(p);
  if (parsed == null) return null;
  if (parsed.dateOnly) return (at: parsed.value, allDay: true);
  if (parsed.utc) return (at: parsed.value.toLocal(), allDay: false);
  final tzid = p!.params['TZID'];
  if (tzid != null && zone != null) {
    final converted = zone(parsed.value, tzid);
    if (converted != null) return (at: converted, allDay: false);
  }
  return (at: parsed.value, allDay: false);
}

/// How long the event is: `DTEND` less `DTSTART`, else `DURATION`, else a day
/// for a date and nothing for a time (RFC 5545 §3.6.1). For an all-day event,
/// whole days.
Duration _lengthOf(
  ICalComponent v,
  ({DateTime at, bool allDay}) start,
  ZoneConverter? zone,
) {
  final end = _when(v.property('DTEND'), zone);
  if (end != null) {
    if (start.allDay) {
      final days = DateTime.utc(end.at.year, end.at.month, end.at.day)
          .difference(DateTime.utc(start.at.year, start.at.month, start.at.day))
          .inDays;
      return Duration(days: days < 1 ? 1 : days);
    }
    final length = end.at.difference(start.at);
    return length.isNegative ? Duration.zero : length;
  }
  final duration = parseICalDuration(v.property('DURATION')?.value);
  if (duration != null && !duration.isNegative) {
    if (start.allDay) {
      final days = duration.inDays;
      return Duration(days: days < 1 ? 1 : days);
    }
    return duration;
  }
  return start.allDay ? const Duration(days: 1) : Duration.zero;
}

/// An RFC 5545 `DURATION` (`P1D`, `PT1H30M`, `P2W`, `-PT15M`), or null.
Duration? parseICalDuration(String? value) {
  final match = RegExp(
    r'^([+-])?P(?:(\d+)W)?(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?$',
  ).firstMatch(value?.trim().toUpperCase() ?? '');
  if (match == null || value!.trim().toUpperCase().endsWith('T')) return null;
  int n(int group) => int.tryParse(match[group] ?? '') ?? 0;
  final d = Duration(
    days: n(2) * 7 + n(3),
    hours: n(4),
    minutes: n(5),
    seconds: n(6),
  );
  return match[1] == '-' ? -d : d;
}
