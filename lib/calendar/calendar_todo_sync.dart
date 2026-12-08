// Today's meetings on the todo board.
//
// Two places a meeting comes from, and one board: the Google calendars chosen
// for the board (`[google] todo_calendars`, while `todo_sync` is on and an
// account is signed in) and the calendar files switched on for it
// (`[[calendar.files]]` with `todo_sync`). For each one in use this holds a
// calendar lease on *today* and hands the day's timed events to
// `TodoStore.applyCalendarSync`, which does the arithmetic
// (`todo_calendar_sync.dart`). It re-applies when either answers, when the
// board finishes loading, and at the next moment some card changes column — a
// one-shot timer to the nearest start or end, or to midnight, when the leases
// move on to the new day. It never polls the clock. With neither in use it
// holds no lease and no timer, and the shell does no work for it.
//
// **Each source answers only for its own cards.** The board abandons a card
// whose meeting has left today, so it must be told whose silence means that:
// Google being unreachable is not every Google meeting cancelled, and must not
// stop a calendar file's cards landing either. A source that has not answered
// whole contributes nothing and loses nothing.

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:moonswing_core/calendar_files/calendar_file_store.dart';
import 'package:moonswing_core/google/google_account_store.dart';
import 'package:moonswing_core/google/google_api.dart';
import 'package:moonswing_core/google/google_calendar_store.dart';
import 'package:moonswing_core/google/google_config.dart';
import 'package:moonkan/todo/todo_calendar_sync.dart';
import 'package:moonkan/todo/todo_model.dart';
import 'package:moonkan/todo/todo_store.dart';

/// Keeps the board's calendar cards in step with the calendars.
class CalendarTodoSync {
  CalendarTodoSync({
    GoogleAccountStore? account,
    GoogleCalendarStore? calendar,
    CalendarFileStore? files,
    TodoStore? todo,
    DateTime Function()? now,
    bool autoTimers = true,
  }) : _account = account ?? GoogleAccountStore.instance,
       _calendar = calendar ?? GoogleCalendarStore.instance,
       _files = files ?? CalendarFileStore.instance,
       _todo = todo ?? TodoStore.instance,
       _now = now ?? DateTime.now,
       _autoTimers = autoTimers;

  static final CalendarTodoSync instance = CalendarTodoSync();

  final GoogleAccountStore _account;
  final GoogleCalendarStore _calendar;
  final CalendarFileStore _files;
  final TodoStore _todo;
  final DateTime Function() _now;
  final bool _autoTimers;

  bool _googleEnabled = false;
  bool _listening = false;
  GoogleCalendarLease? _lease;
  CalendarFileLease? _fileLease;
  Timer? _timer;
  bool _todoWasEditable = false;

  /// Whether anything is being synced.
  @visibleForTesting
  bool get active => _lease != null || _fileLease != null;

  /// Applies `[google] todo_sync`, and starts following the calendar files,
  /// whose own switches the file store carries.
  void configure(GoogleConfig config) {
    _googleEnabled = config.todoSync;
    if (!_listening) {
      _listening = true;
      _account.addListener(_update);
      _files.addListener(_update);
    }
    _update();
  }

  void _update() {
    final wasActive = active;
    final day = dateOnly(_now());
    var acquired = false;

    final google = _googleEnabled && _account.signedIn;
    if (google && _lease == null) {
      _lease = _calendar.acquire(day, addDays(day, 1));
      _calendar.addListener(_apply);
      acquired = true;
    } else if (!google && _lease != null) {
      _lease!.release();
      _lease = null;
      _calendar.removeListener(_apply);
    }

    final files = _listening && _files.syncing;
    if (files && _fileLease == null) {
      _fileLease = _files.acquire(day, addDays(day, 1));
      _files.addListener(_apply);
      acquired = true;
    } else if (!files && _fileLease != null) {
      _fileLease!.release();
      _fileLease = null;
      _files.removeListener(_apply);
    }

    if (active && !wasActive) {
      _todo.addListener(_onTodo);
      _todoWasEditable = _todo.editable;
    } else if (!active && wasActive) {
      _todo.removeListener(_onTodo);
      _timer?.cancel();
      _timer = null;
    }
    if (acquired) _apply();
  }

  /// Re-applies once the board has loaded; every other board change is the
  /// user's own and needs no sync.
  void _onTodo() {
    final editable = _todo.editable;
    if (editable == _todoWasEditable) return;
    _todoWasEditable = editable;
    if (editable) _apply();
  }

  CalendarCardSource _googleSource(GoogleEvent e) => CalendarCardSource(
    key: e.key,
    legacyKey: e.legacyKey,
    title: e.summary,
    start: e.start,
    end: e.end,
    link: e.meetingLink,
    url: e.htmlLink,
    calendar: _calendar.calendarOf(e)?.summary,
    color: _calendar.colorOf(e),
  );

  CalendarCardSource _fileSource(GoogleEvent e) => CalendarCardSource(
    key: e.key,
    title: e.summary,
    start: e.start,
    end: e.end,
    link: e.meetingLink,
    calendar: _files.calendarLabelOf(e),
    color: _files.colorOf(e),
  );

  void _apply() {
    final lease = _lease;
    final fileLease = _fileLease;
    if (lease == null && fileLease == null) return;
    final now = _now();
    final day = dateOnly(now);
    final tomorrow = addDays(day, 1);
    // The day turned over while nothing was watching: move the windows, and
    // come back when the calendars have answered for the new day.
    if (lease != null && lease.from != day) lease.update(day, tomorrow);
    if (fileLease != null && fileLease.from != day) {
      fileLease.update(day, tomorrow);
    }

    // Only a whole answer for today may abandon a card whose event is
    // missing, and each source answers for its own.
    final googleWhole = lease != null && _calendar.covers(day, tomorrow);
    final filesWhole = fileLease != null && _files.covers(day, tomorrow);

    final google = [
      if (lease != null)
        for (final e in _calendar.todoEventsOn(day))
          if (!e.allDay) e,
    ];
    final files = [
      if (fileLease != null)
        for (final e in _files.todoEventsOn(day))
          if (!e.allDay) e,
    ];
    if (googleWhole || filesWhole) {
      // One card per meeting: an invitation sent to two of the accounts read,
      // or exported into a file as well, arrives once through each under the
      // same iCalendar UID.
      final meetings = <String>{};
      bool first(GoogleEvent e) =>
          e.iCalUid == null ||
          meetings.add('${e.iCalUid}@${e.start.toIso8601String()}');
      _todo.applyCalendarSync(
        [
          if (googleWhole)
            for (final e in google)
              if (first(e)) _googleSource(e),
          if (filesWhole)
            for (final e in files)
              if (first(e)) _fileSource(e),
        ],
        day: day,
        answersFor: (key) => _isFileKey(key) ? filesWhole : googleWhole,
      );
    }
    _arm(
      [...google.map(_googleSource), ...files.map(_fileSource)],
      now,
      tomorrow,
    );
  }

  /// Whether a card's key is a calendar file's: those start with the file's
  /// calendar id, `file:` and its path, which no Google calendar id does.
  static bool _isFileKey(String key) => key.startsWith('file:');

  void _arm(List<CalendarCardSource> sources, DateTime now, DateTime tomorrow) {
    _timer?.cancel();
    _timer = null;
    if (!_autoTimers) return;
    final next = nextCalendarBoundary(sources, now) ?? tomorrow;
    final wake = next.isAfter(tomorrow) ? tomorrow : next;
    // A second past the boundary, so the comparison on waking lands after it.
    _timer = Timer(wake.difference(now) + const Duration(seconds: 1), () {
      _timer = null;
      _apply();
    });
  }

  /// Catches up after the machine slept, whose time the pending timer did not
  /// count (Dart's timers run on the monotonic clock).
  void resumed() => _apply();

  @visibleForTesting
  void dispose() {
    _googleEnabled = false;
    if (_listening) {
      _account.removeListener(_update);
      _files.removeListener(_update);
    }
    _listening = false;
    _update();
  }
}
