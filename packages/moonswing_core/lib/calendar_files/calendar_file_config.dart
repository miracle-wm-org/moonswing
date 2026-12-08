// `[[calendar.files]]`: calendars read from a file on this machine, with no
// account behind them — an `.ics` exported from somewhere, or one another
// program keeps up to date.
//
// Each entry is a path and what the shell does with the calendar found there,
// which is the same two choices a Google calendar has: draw it on the Calendar
// tab, put its meetings on the todo board, either, both or neither.
//
// Flutter-free.

import 'dart:io';

import 'package:moonswing_host/config_reader.dart';

/// The colours a calendar file is given in turn when it does not name one, so
/// two imported calendars are told apart without the user choosing anything.
const List<String> kCalendarFileColors = [
  '#7986cb',
  '#33b679',
  '#f6bf26',
  '#e67c73',
  '#8e24aa',
  '#039be5',
  '#f4511e',
  '#0b8043',
];

/// `#rrggbb`, lower-cased, or null for anything else.
String? calendarFileColor(String? value) {
  final trimmed = value?.trim().toLowerCase();
  return trimmed != null && RegExp(r'^#[0-9a-f]{6}$').hasMatch(trimmed)
      ? trimmed
      : null;
}

/// One `[[calendar.files]]` entry.
class CalendarFileConfig {
  const CalendarFileConfig({
    required this.path,
    this.name,
    this.color,
    this.showInCalendar = true,
    this.todoSync = false,
  });

  /// Where the file is, as written: absolute, or under `~/`.
  final String path;

  /// What the calendar is called. Null falls back to the file's own name.
  final String? name;

  /// `#rrggbb` its events are drawn in, or null for the theme's accent.
  final String? color;

  /// Whether the Calendar tab shows its events.
  final bool showInCalendar;

  /// Whether its timed events today become cards on the todo board.
  final bool todoSync;

  /// [path] with `~` resolved.
  String get resolvedPath {
    if (path != '~' && !path.startsWith('~/')) return path;
    final home = Platform.environment['HOME'] ?? '';
    return home.isEmpty ? path : '$home${path.substring(1)}';
  }

  /// What the calendar's events name as their calendar: `file:` and the path,
  /// which neither a Google calendar id nor a CalDAV collection's URL can be.
  String get id => 'file:$resolvedPath';

  /// The name to show: [name], else the file's without its extension.
  String get label {
    final named = name;
    if (named != null) return named;
    final base = path.substring(path.lastIndexOf('/') + 1);
    final dot = base.lastIndexOf('.');
    return dot > 0 ? base.substring(0, dot) : base;
  }

  /// Whether anything reads the file at all.
  bool get used => showInCalendar || todoSync;

  /// Parses one table, or null when it names no path.
  static CalendarFileConfig? fromMap(Map<String, dynamic> map) {
    final path = map.stringOrNull('path')?.trim();
    if (path == null || path.isEmpty) return null;
    final name = map.stringOrNull('name')?.trim();
    return CalendarFileConfig(
      path: path,
      name: name == null || name.isEmpty ? null : name,
      color: calendarFileColor(map.stringOrNull('color')),
      showInCalendar: map.boolOr('show_in_calendar', true),
      todoSync: map.boolOr('todo_sync', false),
    );
  }

  /// The TOML table for this entry, with the defaults left out.
  Map<String, dynamic> toMap() => <String, dynamic>{
    'path': path,
    if (name != null) 'name': name,
    if (color != null) 'color': color,
    if (!showInCalendar) 'show_in_calendar': false,
    if (todoSync) 'todo_sync': true,
  };

  CalendarFileConfig copyWith({
    String? path,
    String? name,
    String? color,
    bool? showInCalendar,
    bool? todoSync,
  }) => CalendarFileConfig(
    path: path ?? this.path,
    name: name ?? this.name,
    color: color ?? this.color,
    showInCalendar: showInCalendar ?? this.showInCalendar,
    todoSync: todoSync ?? this.todoSync,
  );

  /// Parses a raw `files` value, dropping entries with no path and any after
  /// the first that name the same file: a calendar read twice would draw
  /// every event twice.
  ///
  /// Shared by `CalendarConfig.fromMap` and the settings page's own
  /// `ConfigStore` read, so the two cannot disagree about what a valid row is.
  static List<CalendarFileConfig> parseList(Object? raw) {
    if (raw is! List) return const [];
    final seen = <String>{};
    return [
      for (final map in raw.whereType<Map<String, dynamic>>())
        if (fromMap(map) case final file? when seen.add(file.id)) file,
    ];
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CalendarFileConfig &&
          other.path == path &&
          other.name == name &&
          other.color == color &&
          other.showInCalendar == showInCalendar &&
          other.todoSync == todoSync;

  @override
  int get hashCode => Object.hash(path, name, color, showInCalendar, todoSync);
}
