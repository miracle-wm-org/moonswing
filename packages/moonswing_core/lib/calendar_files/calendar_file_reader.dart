// A calendar file, read: iCalendar, or a spreadsheet's CSV export.
//
// What a file *is* is decided by what is in it, never by its name — an
// `.ics`, `.ical`, `.ifb` or `.vcs` is the same `BEGIN:VCALENDAR`, and a
// download with no extension at all is still a calendar. Two shapes are read:
//
//  * **iCalendar** (RFC 5545), through the same `VEVENT` reader a CalDAV
//    calendar goes through (`caldav_events.dart`) — repeating events expanded
//    here, since a file has no server to do it.
//  * **CSV**, as Google Calendar imports it and Outlook exports it: a header
//    row naming a subject and a start date, with the time, the end, all-day,
//    description and location columns read where they are there. Dates are
//    read as written by either program, and a `1/2/2026` is settled for the
//    whole file by any row that can only be read one way.
//
// Anything else is no calendar, and says so: [parseCalendarFile] throws a
// [CalendarFileException] whose message is for the user.
//
// Flutter-free and, [loadCalendarFiles] apart, pure. That one reads the disk,
// synchronously, and is what the store runs on a background isolate.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:caldav/ical.dart';
import 'package:moonswing_core/caldav/caldav_events.dart';
import 'package:moonswing_core/calendar_files/calendar_file_config.dart';
import 'package:moonswing_core/google/google_api.dart';

/// A file that could not be read as a calendar, and why, worded for a row.
class CalendarFileException implements Exception {
  const CalendarFileException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The largest file read. A calendar of decades is a few megabytes; past this
/// it is something else that happens to start like one.
const int kMaxCalendarFileBytes = 64 * 1024 * 1024;

/// A calendar file's contents, parsed once and asked for any window.
class CalendarFileData {
  CalendarFileData._({
    this.name,
    this.color,
    required this.eventCount,
    ICalComponent? calendar,
    List<_CsvEvent>? rows,
  }) : _calendar = calendar,
       _rows = rows;

  /// What the file calls itself (`X-WR-CALNAME`), when it does.
  final String? name;

  /// `#rrggbb` the file asks to be drawn in, when it does.
  final String? color;

  /// How many events it holds, a repeating one counted once.
  final int eventCount;

  final ICalComponent? _calendar;
  final List<_CsvEvent>? _rows;

  /// The events that overlap [from]–[to], as the calendar [calendarId]'s.
  List<GoogleEvent> eventsIn(
    DateTime from,
    DateTime to, {
    required String calendarId,
    ZoneConverter? zone,
  }) {
    final calendar = _calendar;
    if (calendar != null) {
      return eventsFromCalendar(
        calendar,
        calendarId: calendarId,
        account: '',
        from: from,
        to: to,
        zone: zone,
      );
    }
    return [
      for (final row in _rows ?? const <_CsvEvent>[])
        if (row.start.isBefore(to) && row.end.isAfter(from) ||
            (row.start == row.end &&
                !row.start.isBefore(from) &&
                row.start.isBefore(to)))
          row.toEvent(calendarId),
    ];
  }
}

/// [bytes] as text: UTF-8 or UTF-16 by its byte-order mark, else UTF-8, else
/// — for an export from a program that still writes its locale's code page —
/// Latin-1, which at least keeps every ASCII character where it was.
String decodeCalendarBytes(List<int> bytes) {
  if (bytes.length >= 3 &&
      bytes[0] == 0xEF &&
      bytes[1] == 0xBB &&
      bytes[2] == 0xBF) {
    return utf8.decode(bytes.sublist(3), allowMalformed: true);
  }
  if (bytes.length >= 2 &&
      ((bytes[0] == 0xFF && bytes[1] == 0xFE) ||
          (bytes[0] == 0xFE && bytes[1] == 0xFF))) {
    final data = ByteData.sublistView(Uint8List.fromList(bytes));
    final endian = bytes[0] == 0xFF ? Endian.little : Endian.big;
    return String.fromCharCodes([
      for (var i = 2; i + 1 < bytes.length; i += 2) data.getUint16(i, endian),
    ]);
  }
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return latin1.decode(bytes);
  }
}

/// Reads [bytes] as a calendar file, or throws a [CalendarFileException].
CalendarFileData parseCalendarFile(List<int> bytes) {
  if (bytes.length > kMaxCalendarFileBytes) {
    throw const CalendarFileException('The file is too large to be a calendar');
  }
  return parseCalendarText(decodeCalendarBytes(bytes));
}

/// [parseCalendarFile] for text already decoded.
CalendarFileData parseCalendarText(String text) {
  if (RegExp(
    r'^[ \t]*BEGIN:(VCALENDAR|VEVENT)[ \t]*$',
    multiLine: true,
    caseSensitive: false,
  ).hasMatch(text)) {
    // A bare `VEVENT`, as some programs attach to an invitation, is a
    // calendar of one.
    final calendar =
        parseICalendar(text) ??
        parseICalendar('BEGIN:VCALENDAR\n$text\nEND:VCALENDAR');
    if (calendar != null) {
      String? own(String property) {
        final value = calendar.text(property)?.trim();
        return value == null || value.isEmpty ? null : value;
      }

      // Apple writes `#RRGGBBAA`; RFC 7986's `COLOR` is a CSS name, which is
      // read only when it happens to be spelt as a hex.
      final color = own('X-APPLE-CALENDAR-COLOR') ?? own('COLOR');
      return CalendarFileData._(
        name: own('X-WR-CALNAME') ?? own('NAME'),
        color: calendarFileColor(
          color != null && color.length == 9 ? color.substring(0, 7) : color,
        ),
        eventCount: {
          for (final v in calendar.childrenNamed('VEVENT'))
            v.text('UID') ?? identityHashCode(v),
        }.length,
        calendar: calendar,
      );
    }
  }
  final rows = _parseCsvCalendar(text);
  if (rows != null) {
    return CalendarFileData._(eventCount: rows.length, rows: rows);
  }
  throw const CalendarFileException(
    'Not a calendar: expected an iCalendar file (.ics) or a CSV export',
  );
}

// ---------------------------------------------------------------------------
// Reading from disk, for the store's background isolate
// ---------------------------------------------------------------------------

/// What [loadCalendarFiles] is asked: the files, the window, and how a `TZID`
/// becomes local time. Sent to another isolate, so [zone] must be a top-level
/// function.
class CalendarFilesRequest {
  const CalendarFilesRequest({
    required this.files,
    required this.from,
    required this.to,
    this.zone,
  });

  /// Each file's calendar id and resolved path.
  final List<({String id, String path})> files;
  final DateTime from;
  final DateTime to;
  final ZoneConverter? zone;
}

/// One file's answer: its events in the window, or why there are none.
typedef CalendarFileResult = ({List<GoogleEvent>? events, String? error});

/// Reads every file in [request] and expands it over the window. One file
/// failing — gone, unreadable, not a calendar — is that file's error and
/// nobody else's. Synchronous: this is the body of a background isolate.
List<CalendarFileResult> loadCalendarFiles(CalendarFilesRequest request) => [
  for (final file in request.files) _loadOne(file, request),
];

CalendarFileResult _loadOne(
  ({String id, String path}) file,
  CalendarFilesRequest request,
) {
  try {
    final source = File(file.path);
    if (!source.existsSync()) {
      return (events: null, error: 'File not found: ${file.path}');
    }
    final data = parseCalendarFile(source.readAsBytesSync());
    return (
      events: data.eventsIn(
        request.from,
        request.to,
        calendarId: file.id,
        zone: request.zone,
      ),
      error: null,
    );
  } on CalendarFileException catch (e) {
    return (events: null, error: e.message);
  } on FileSystemException catch (e) {
    return (
      events: null,
      error: 'Could not read ${file.path}: ${e.osError?.message ?? e.message}',
    );
  } catch (e) {
    return (events: null, error: 'Could not read ${file.path}');
  }
}

// ---------------------------------------------------------------------------
// CSV
// ---------------------------------------------------------------------------

class _CsvEvent {
  _CsvEvent({
    required this.id,
    required this.summary,
    required this.start,
    required this.end,
    required this.allDay,
    this.description,
    this.location,
  });

  final String id;
  final String summary;
  final DateTime start;
  final DateTime end;
  final bool allDay;
  final String? description;
  final String? location;

  GoogleEvent toEvent(String calendarId) => GoogleEvent(
    id: id,
    calendarId: calendarId,
    summary: summary,
    start: start,
    end: end,
    allDay: allDay,
    description: description,
    location: location,
    meetingLink: switch (location) {
      final l? => RegExp(r'https?://[^\s<>"]+').firstMatch(l)?.group(0),
      null => null,
    },
  );
}

/// The header names each column is known by, lower-cased with everything but
/// letters removed: Google's import format, Outlook's export, and the plain
/// words a hand-made sheet uses.
const Map<String, Set<String>> _csvColumns = {
  'summary': {'subject', 'title', 'summary', 'event', 'name', 'eventname'},
  'startDate': {'startdate', 'date', 'start'},
  'startTime': {'starttime', 'time'},
  'endDate': {'enddate', 'end'},
  'endTime': {'endtime'},
  'allDay': {'alldayevent', 'allday'},
  'description': {'description', 'notes', 'details', 'body'},
  'location': {'location', 'place', 'where'},
};

/// The events of a CSV whose header names a subject and a start date, or null
/// when [text] is not one.
List<_CsvEvent>? _parseCsvCalendar(String text) {
  final table = parseCsv(text);
  if (table.length < 2) return null;
  final columns = <String, int>{};
  for (var i = 0; i < table.first.length; i++) {
    final header = table.first[i].toLowerCase().replaceAll(
      RegExp('[^a-z]'),
      '',
    );
    for (final entry in _csvColumns.entries) {
      if (entry.value.contains(header)) columns.putIfAbsent(entry.key, () => i);
    }
  }
  if (!columns.containsKey('summary') || !columns.containsKey('startDate')) {
    return null;
  }
  String? cell(List<String> row, String column) {
    final at = columns[column];
    if (at == null || at >= row.length) return null;
    final value = row[at].trim();
    return value.isEmpty ? null : value;
  }

  final body = table.skip(1).toList();
  // `3/4/2026` is March or April depending on who wrote it. One row that can
  // only be read one way settles the file; none leaves it month first, which
  // is how Google's own format has it.
  var dayFirst = false;
  for (final row in body) {
    for (final column in const ['startDate', 'endDate']) {
      final match = _slashDate.firstMatch(cell(row, column) ?? '');
      if (match == null) continue;
      if (int.parse(match[1]!) > 12) dayFirst = true;
    }
  }

  final out = <_CsvEvent>[];
  final ids = <String, int>{};
  for (final row in body) {
    final summary = cell(row, 'summary');
    final startText = cell(row, 'startDate');
    if (startText == null) continue;
    final start = _csvMoment(
      startText,
      cell(row, 'startTime'),
      dayFirst: dayFirst,
    );
    if (start == null) continue;
    final flagged = const {
      'true',
      'yes',
      'y',
      '1',
      'on',
    }.contains(cell(row, 'allDay')?.toLowerCase());
    final allDay = flagged || !start.timed;
    final endText = cell(row, 'endDate');
    final endTime = cell(row, 'endTime');
    final end = endText != null || endTime != null
        ? _csvMoment(
            endText ?? startText,
            endTime,
            dayFirst: dayFirst,
            // "10:00" in an end column of its own is on the start's day.
            day: endText == null ? start.at : null,
          )
        : null;
    final DateTime from;
    final DateTime to;
    if (allDay) {
      from = DateTime(start.at.year, start.at.month, start.at.day);
      // The sheet's last day is inclusive; an event's end is not.
      final last = end == null || end.at.isBefore(from) ? from : end.at;
      to = DateTime(last.year, last.month, last.day + 1);
    } else {
      from = start.at;
      to = end != null && end.timed && !end.at.isBefore(from)
          ? end.at
          : from.add(const Duration(hours: 1));
    }
    final title = summary ?? '(No title)';
    // No UID in a sheet: the row is known by when it is and what it is
    // called, so the same export read again keeps the same ids.
    final base = '${from.toIso8601String()}/$title';
    final seen = ids.update(base, (n) => n + 1, ifAbsent: () => 1);
    out.add(
      _CsvEvent(
        id: seen == 1 ? base : '$base#$seen',
        summary: title,
        start: from,
        end: to,
        allDay: allDay,
        description: cell(row, 'description'),
        location: cell(row, 'location'),
      ),
    );
  }
  // A header that fits and not one row that reads as a date is some other
  // sheet with a "Name" and a "Date" in it.
  return out.isEmpty ? null : out;
}

final RegExp _slashDate = RegExp(r'^(\d{1,2})[/.-](\d{1,2})[/.-](\d{2,4})\b');
final RegExp _isoDate = RegExp(r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})\b');
final RegExp _clock = RegExp(
  r'(\d{1,2})[:.](\d{2})(?:[:.](\d{2}))?\s*([ap])?\.?(m\.?)?\s*$',
  caseSensitive: false,
);
final RegExp _hourOnly = RegExp(
  r'^(\d{1,2})\s*([ap])\.?m\.?$',
  caseSensitive: false,
);

/// ISO 8601's time with where it is from: `14:30:00Z`, `14:30+01:00`.
final RegExp _zonedClock = RegExp(
  r'^(\d{2}):(\d{2})(?::(\d{2})(?:\.\d+)?)?\s*(?:(Z)|([+-])(\d{2}):?(\d{2}))$',
  caseSensitive: false,
);

/// A date cell and, beside it or inside it, a time: `2026-03-04`,
/// `3/4/2026`, `04.03.2026`, with `14:30`, `2:30 PM` or nothing.
({DateTime at, bool timed})? _csvMoment(
  String date,
  String? time, {
  required bool dayFirst,
  DateTime? day,
}) {
  var text = date.trim();
  int year, month, dayOfMonth;
  if (day != null) {
    year = day.year;
    month = day.month;
    dayOfMonth = day.day;
    text = '';
  } else if (_isoDate.firstMatch(text) case final iso?) {
    year = int.parse(iso[1]!);
    month = int.parse(iso[2]!);
    dayOfMonth = int.parse(iso[3]!);
    text = text.substring(iso.end);
  } else if (_slashDate.firstMatch(text) case final slash?) {
    final a = int.parse(slash[1]!);
    final b = int.parse(slash[2]!);
    // A dot is only ever written day first.
    final dayLeads = dayFirst || text.contains('.') || a > 12;
    dayOfMonth = dayLeads ? a : b;
    month = dayLeads ? b : a;
    year = int.parse(slash[3]!);
    if (year < 100) year += 2000;
    text = text.substring(slash.end);
  } else {
    return null;
  }
  if (month < 1 ||
      month > 12 ||
      dayOfMonth < 1 ||
      dayOfMonth > DateTime(year, month + 1, 0).day) {
    return null;
  }
  // The time is its own cell, or what follows the date in this one
  // (`2026-03-04T14:30`, `3/4/2026 2:30 PM`).
  final clock = (time ?? text.replaceFirst(RegExp(r'^[T\s,]+'), '')).trim();
  if (clock.isEmpty) {
    return (at: DateTime(year, month, dayOfMonth), timed: false);
  }
  if (_zonedClock.firstMatch(clock) case final z?) {
    var offset = Duration.zero;
    if (z[5] != null) {
      offset = Duration(hours: int.parse(z[6]!), minutes: int.parse(z[7]!));
      if (z[5] == '-') offset = -offset;
    }
    return (
      at: DateTime.utc(
        year,
        month,
        dayOfMonth,
        int.parse(z[1]!),
        int.parse(z[2]!),
      ).subtract(offset).toLocal(),
      timed: true,
    );
  }
  int hour, minute;
  String? meridiem;
  if (_clock.firstMatch(clock) case final c?) {
    hour = int.parse(c[1]!);
    minute = int.parse(c[2]!);
    meridiem = c[4]?.toLowerCase();
  } else if (_hourOnly.firstMatch(clock) case final h?) {
    hour = int.parse(h[1]!);
    minute = 0;
    meridiem = h[2]!.toLowerCase();
  } else {
    return (at: DateTime(year, month, dayOfMonth), timed: false);
  }
  if (meridiem == 'p' && hour < 12) hour += 12;
  if (meridiem == 'a' && hour == 12) hour = 0;
  if (hour > 23 || minute > 59) {
    return (at: DateTime(year, month, dayOfMonth), timed: false);
  }
  return (at: DateTime(year, month, dayOfMonth, hour, minute), timed: true);
}

/// [text] as rows of cells: quoted cells may hold the separator, a doubled
/// quote and line breaks. The separator is whichever of `,`, `;` and tab the
/// first line uses most, since a spreadsheet writes its locale's.
List<List<String>> parseCsv(String text) {
  final firstLine = text
      .split(RegExp(r'\r\n|\n|\r'))
      .firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
  var separator = ',';
  var most = 0;
  for (final candidate in const [',', ';', '\t']) {
    final n = candidate.allMatches(firstLine).length;
    if (n > most) {
      most = n;
      separator = candidate;
    }
  }
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false;
  var wasQuoted = false;
  void endCell() {
    row.add(wasQuoted ? cell.toString() : cell.toString().trim());
    cell.clear();
    wasQuoted = false;
  }

  void endRow() {
    endCell();
    if (row.any((c) => c.isNotEmpty)) rows.add(row);
    row = <String>[];
  }

  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (quoted) {
      if (c == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        cell.write(c);
      }
    } else if (c == '"' && cell.toString().trim().isEmpty) {
      cell.clear();
      quoted = true;
      wasQuoted = true;
    } else if (c == separator) {
      endCell();
    } else if (c == '\n' || c == '\r') {
      if (c == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
      endRow();
    } else {
      cell.write(c);
    }
  }
  endRow();
  return rows;
}
