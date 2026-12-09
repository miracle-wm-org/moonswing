// What the clock's popup lists under "Today": the board's cards that are
// today's business, in the order a day is read.
//
// Pure — the board is Moonkan's (`TodoStore`), and this is only the question
// the popup asks of it.

import 'package:moonkan/todo/todo_model.dart';

/// One row of the list.
class TodayTodo {
  const TodayTodo(this.item, {required this.overdue});

  final TodoItem item;

  /// Due before today, and still open.
  final bool overdue;

  /// A calendar card: it has a start and an end rather than a due date.
  bool get timed => item.external != null;
}

/// The open cards that belong to [now]'s day:
///
/// - **today's meetings** — calendar cards that overlap today — by start time,
///   since a day's fixed points are read first;
/// - then **what is due**, overdue first and oldest first among those, as the
///   board itself orders an open column; cards due on one day keep the board's
///   order, which is the user's.
///
/// A finished or abandoned card is not somebody's to do, and is left out.
List<TodayTodo> todaysTodos(Iterable<TodoItem> items, DateTime now) {
  final today = dateOnly(now);
  final tomorrow = DateTime(today.year, today.month, today.day + 1);
  final timed = <TodoItem>[];
  final due = <TodoItem>[];
  for (final item in items) {
    if (!item.column.isOpen) continue;
    final external = item.external;
    if (external != null) {
      // Overlapping today — and an all-day event's end is the *next*
      // midnight, so one that ended as today began is yesterday's.
      final begun = external.start.isBefore(tomorrow);
      final notOver =
          external.end.isAfter(today) || !external.start.isBefore(today);
      if (begun && notOver) timed.add(item);
      continue;
    }
    if (item.isDueBy(now)) due.add(item);
  }
  timed.sort((a, b) => a.external!.start.compareTo(b.external!.start));
  // A merge sort, so equal days keep the order they came in.
  final ordered = [for (var i = 0; i < due.length; i++) (i, due[i])]
    ..sort((a, b) {
      final byDay = a.$2.due!.compareTo(b.$2.due!);
      return byDay != 0 ? byDay : a.$1.compareTo(b.$1);
    });
  return [
    for (final item in timed) TodayTodo(item, overdue: false),
    for (final (_, item) in ordered)
      TodayTodo(item, overdue: dateOnly(item.due!).isBefore(today)),
  ];
}
