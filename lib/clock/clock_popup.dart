// The clock's popup: what a click on the bar's date and time opens.
//
// A glance at the day, and nothing that is an app's job: the month with no
// events on it, the world clocks `[calendar] world_clocks` names, the board's
// cards that are today's, and the running timers and stopwatches with their
// controls. The calendar, the board and the world clocks' list are edited in
// Mooncal and Moonkan, which the popup opens; it reads their data — the config
// both write, Moonkan's `TodoStore` — and keeps none of its own.
//
// Two rules shape it, both a popup window's (see `quick_settings_panel.dart`):
//
// * **The card never changes size.** GTK places a popup once, from its first
//   frame. So the card is one fixed box, every section in it a fixed share,
//   and every list scrolls inside its own — a tenth world clock or a busy day
//   changes what a list holds, never where the card's edge is.
// * **A form is a page, not an expansion.** Starting a timer swaps the right
//   column for the composer over the same box, with a way back.
//
// The month follows today until it is paged, the clock ticks on the one
// `MinuteClockStore`, and the timers' readouts on `TimersStore`'s own ticker,
// which exists only while something runs — so an open popup with nothing
// counting wakes once a minute.

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mooncal/calendar/month.dart';
import 'package:mooncal/calendar/time_zones.dart';
import 'package:mooncal/clock/minute_clock_store.dart';
import 'package:moonkan/todo/todo_model.dart';
import 'package:moonkan/todo/todo_store.dart';
import 'package:moonsettings/settings/controls.dart';
import 'package:moonswing_core/config.dart' show CalendarConfig, WorldClock;
import 'package:moonswing_core/config_store.dart';
import 'package:moonswing_core/hover_region.dart';
import 'package:moonswing_core/icons/shell_glyph.dart';
import 'package:moonswing_core/icons/shell_icon.dart';
import 'package:moonswing_core/modules/clock_config.dart';
import 'package:moonswing_core/popup_surface.dart';
import 'package:moonswing_core/shared_scopes.dart';
import 'package:moonswing_core/shell_text_root.dart';
import 'package:moonswing_core/theme/tokens.dart';
import 'package:moonswing_core/timers/timer_sound.dart';

import 'package:moonswing/clock/clock_format.dart';
import 'package:moonswing/clock/today_todos.dart';
import 'package:moonswing/moonswing_apps.dart';
import 'package:moonswing/scroll_steps.dart';
import 'package:moonswing/timers/timer_store.dart';
import 'package:moonswing/timers/timer_widgets.dart';

/// The card's box. Fixed — see the header.
const double kClockPopupWidth = 660;
const double kClockPopupHeight = 464;

const double _kPadding = 14;

/// The left column: seven day cells of [_kDayCellWidth].
const double _kDayCellWidth = 36;
const double _kDayCellHeight = 28;
const double _kLeftWidth = 7 * _kDayCellWidth;

/// One world clock's row, and one of today's cards'.
const double kClockPopupRowHeight = 38;

/// How many timer rows the timers section shows before it scrolls.
const double _kTimerRowsShown = 2;

/// The first of [now]'s month, moved by [offset] months.
DateTime clockPopupMonth(DateTime now, int offset) =>
    DateTime(now.year, now.month + offset, 1);

/// `14:00 – 15:00`, or `All day` for an event that covers the whole of
/// [today]. An event that began on an earlier day shows where it ends.
String todayEventTime(
  DateTime start,
  DateTime end,
  DateTime today,
  ClockHourFormat format,
) {
  final day = DateTime(today.year, today.month, today.day);
  final next = DateTime(day.year, day.month, day.day + 1);
  if (!start.isAfter(day) && !end.isBefore(next)) return 'All day';
  final from = start.isBefore(day) ? '' : formatWallClock(start, format);
  final to = end.isAfter(next) ? '' : formatWallClock(end, format);
  if (from.isEmpty) return 'Until $to';
  if (to.isEmpty) return 'From $from';
  return '$from – $to';
}

class ClockPopup extends StatefulWidget {
  const ClockPopup({
    super.key,
    required this.onClose,
    this.config = const ClockConfig(),
    this.timers,
    this.todos,
    this.clock,
    this.zones = const SystemClockSource(),
    this.settings,
    this.calendar,
    this.timerSound,
    this.onOpenApp,
  });

  /// Closes the popup: Escape, and after an app has been asked for.
  final VoidCallback onClose;

  /// `[modules.clock]`, for the hour format. Snapshotted when the popup opens.
  final ClockConfig config;

  /// The timers and stopwatches, defaulting to the singleton.
  final TimersStore? timers;

  /// The board, defaulting to Moonkan's singleton, which the shell loads at
  /// start-up.
  final TodoStore? todos;

  /// The minute this is drawn for, defaulting to the shell's one minute clock.
  final MinuteClockStore? clock;

  /// How a zone's time is worked out. A test passes a fixed table.
  final ClockSource zones;

  /// Where `[calendar]` is read from, defaulting to the shell's config.
  final ConfigStore? settings;

  /// `[calendar]` itself, instead of reading [settings] — a widget test's.
  final CalendarConfig? calendar;

  /// Where the alarm's failure is read from; see [TimerComposer.sound].
  final TimerSoundStore? timerSound;

  /// Opens one of the apps. Defaults to starting it; a test records it.
  final void Function(MoonswingApp app)? onOpenApp;

  @override
  State<ClockPopup> createState() => _ClockPopupState();
}

class _ClockPopupState extends State<ClockPopup> {
  final FocusNode _focus = FocusNode(debugLabel: 'clock popup');

  /// Months paged away from today's. An offset rather than a month, so a
  /// popup left open over midnight on the 31st is still on "this month".
  int _monthOffset = 0;

  /// Whether the right column is the timer composer.
  bool _composing = false;

  TimersStore get _timers => widget.timers ?? TimersStore.instance;
  TodoStore get _todos => widget.todos ?? TodoStore.instance;
  MinuteClockStore get _clock => widget.clock ?? MinuteClockStore.instance;
  ConfigStore? get _settings => widget.calendar != null
      ? null
      : (widget.settings ?? ConfigStore.maybeInstance);

  CalendarConfig _calendar = const CalendarConfig();

  @override
  void initState() {
    super.initState();
    _clock
      ..acquire()
      ..addListener(_onMinute);
    _settings?.addListener(_onSettings);
    _calendar = _readCalendar();
  }

  @override
  void dispose() {
    _settings?.removeListener(_onSettings);
    _clock
      ..removeListener(_onMinute)
      ..release();
    _focus.dispose();
    super.dispose();
  }

  CalendarConfig _readCalendar() =>
      widget.calendar ??
      CalendarConfig.fromMap(
        _settings?.get<Map<String, dynamic>>(['calendar']),
      );

  void _onMinute() => setState(() {});

  /// The config notifies on every write, anybody's: only a `[calendar]` that
  /// reads differently is worth a rebuild.
  void _onSettings() {
    final next = _readCalendar();
    if (next == _calendar) return;
    setState(() => _calendar = next);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape) {
      return KeyEventResult.ignored;
    }
    if (_composing) {
      _showComposer(false);
    } else {
      widget.onClose();
    }
    return KeyEventResult.handled;
  }

  void _showComposer(bool composing) {
    if (_composing == composing) return;
    setState(() => _composing = composing);
    // The composer's field takes the keyboard as it is built; closing it has
    // to hand the keyboard back, or Escape would have nobody to hear it.
    if (!composing) _focus.requestFocus();
  }

  void _openApp(MoonswingApp app) {
    final open = widget.onOpenApp;
    if (open != null) {
      open(app);
    } else {
      unawaited(MoonswingApps.instance.open(app));
    }
    widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final now = _clock.now;
    final format = widget.config.hourFormat;
    return ShellTextRoot(
      style: TextStyle(
        color: theme.popupForeground,
        fontSize: ShellFontSizes.body,
      ),
      child: PopupCard(
        padding: const EdgeInsets.all(_kPadding),
        child: Focus(
          focusNode: _focus,
          autofocus: true,
          onKeyEvent: _onKey,
          child: SizedBox(
            width: kClockPopupWidth - 2 * _kPadding,
            height: kClockPopupHeight - 2 * _kPadding,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: _kLeftWidth,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _ClockHeader(
                        now: now,
                        format: format,
                        onOpenCalendar: () => _openApp(MoonswingApp.mooncal),
                      ),
                      const SizedBox(height: 12),
                      MiniCalendar(
                        today: now,
                        month: clockPopupMonth(now, _monthOffset),
                        weekStart: _calendar.weekStart,
                        onPage: (delta) =>
                            setState(() => _monthOffset += delta),
                        onToday: _monthOffset == 0
                            ? null
                            : () => setState(() => _monthOffset = 0),
                      ),
                      const SizedBox(height: 12),
                      Expanded(
                        child: _WorldClocks(
                          clocks: _calendar.worldClocks,
                          zones: widget.zones,
                          now: now,
                          format: format,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: _kPadding),
                Container(width: 1, color: theme.divider),
                const SizedBox(width: _kPadding),
                Expanded(
                  child: Stack(
                    children: [
                      // Laid out always, shown only while no form is over it:
                      // the lists keep their scroll positions under the
                      // composer, and nothing here can resize the card.
                      Visibility(
                        visible: !_composing,
                        maintainState: true,
                        maintainAnimation: true,
                        maintainSize: true,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: _TodaySection(
                                store: _todos,
                                now: now,
                                format: format,
                                onOpenBoard: () =>
                                    _openApp(MoonswingApp.moonkan),
                              ),
                            ),
                            const SizedBox(height: 12),
                            _TimersSection(
                              store: _timers,
                              onCompose: () => _showComposer(true),
                            ),
                          ],
                        ),
                      ),
                      if (_composing)
                        Positioned.fill(
                          child: _ComposerPage(
                            store: _timers,
                            sound: widget.timerSound,
                            config: widget.settings,
                            onBack: () => _showComposer(false),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Shared pieces
// ---------------------------------------------------------------------------

/// A section's heading, with what acts on the section at its far end.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title, {this.detail, this.actions = const []});

  final String title;

  /// A count or a note beside the title, dimmer than it.
  final String? detail;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    return SizedBox(
      height: 30,
      child: Row(
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: ShellFontSizes.secondary,
              color: theme.popupForeground.withValues(alpha: 0.6),
              fontWeight: FontWeight.w600,
            ),
          ),
          if (detail != null) ...[
            const SizedBox(width: 6),
            Text(
              detail!,
              style: TextStyle(
                fontSize: ShellFontSizes.secondary,
                color: theme.popupForeground.withValues(alpha: 0.4),
              ),
            ),
          ],
          const SizedBox(width: 8),
          // Scaled down before it overflows: at a large `font_size` three
          // actions are wider than the column, and the card cannot grow.
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < actions.length; i++) ...[
                      if (i > 0) const SizedBox(width: 4),
                      actions[i],
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One of a section's actions: a word, and a glyph before it where that says
/// more — a plus for what adds, an arrow for what opens an app.
class _HeaderAction extends StatelessWidget {
  const _HeaderAction(this.label, {this.icon, required this.onTap});

  final String label;
  final ShellGlyph? icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    // Its own layer, so the hover tint repaints the button and not the card.
    return RepaintBoundary(
      child: HoverRegion(
        onTap: onTap,
        builder: (context, hovered) => Container(
          constraints: const BoxConstraints(minHeight: ShellSizes.minTapTarget),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: hovered
                ? Color.alphaBlend(theme.surfaceHover, theme.controlSurface)
                : theme.controlSurface,
            borderRadius: BorderRadius.circular(ShellRadii.control),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon case final icon?) ...[
                ShellIcon(
                  icon,
                  size: 9,
                  color: theme.popupForeground.withValues(alpha: 0.6),
                ),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: ShellFontSizes.secondary,
                  color: theme.popupForeground,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What a list says when it has nothing to list, in the list's own box.
class _EmptyNote extends StatelessWidget {
  const _EmptyNote(this.text, {this.color});

  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Text(
          text,
          textAlign: TextAlign.center,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: ShellFontSizes.secondary,
            color: color ?? theme.popupForeground.withValues(alpha: 0.45),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// The time and the date
// ---------------------------------------------------------------------------

class _ClockHeader extends StatelessWidget {
  const _ClockHeader({
    required this.now,
    required this.format,
    required this.onOpenCalendar,
  });

  final DateTime now;
  final ClockHourFormat format;
  final VoidCallback onOpenCalendar;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Scaled down rather than clipped: at a large `font_size` the
              // readout must still be the time.
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  formatWallClock(now, format),
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 30,
                    height: 1.1,
                    color: theme.popupForeground,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${weekdayNames[now.weekday % 7]}, '
                '${monthNames[now.month - 1]} ${now.day}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: ShellFontSizes.secondary,
                  color: theme.popupForeground.withValues(alpha: 0.6),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        _HeaderAction(
          'Calendar',
          icon: ShellGlyph.externalLink,
          onTap: onOpenCalendar,
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// The month
// ---------------------------------------------------------------------------

/// One month as a grid of days, today marked — and nothing on any of them:
/// events are Mooncal's.
///
/// Always six weeks, so paging never changes its height.
class MiniCalendar extends StatelessWidget {
  const MiniCalendar({
    super.key,
    required this.today,
    required this.month,
    required this.weekStart,
    required this.onPage,
    required this.onToday,
  });

  final DateTime today;

  /// Any day of the month shown.
  final DateTime month;

  /// A [DateTime] weekday constant.
  final int weekStart;

  /// Pages by this many months: -1 or 1.
  final ValueChanged<int> onPage;

  /// Goes back to today's month; null while that is the month shown.
  final VoidCallback? onToday;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final grid = buildMonthGrid(month.year, month.month, weekStart: weekStart);
    return ScrollSteps(
      // Up is back, as a list scrolled up shows what came before.
      onSteps: (steps) => onPage(steps > 0 ? -1 : 1),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: ShellSizes.iconButton,
            child: Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: _MonthTitle(
                      label: '${monthNames[month.month - 1]} ${month.year}',
                      onTap: onToday,
                    ),
                  ),
                ),
                SettingsIconButton(
                  icon: ShellGlyph.chevronLeft,
                  size: 10,
                  onTap: () => onPage(-1),
                ),
                SettingsIconButton(
                  icon: ShellGlyph.chevronRight,
                  size: 10,
                  onTap: () => onPage(1),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: 20,
            child: Row(
              children: [
                for (var i = 0; i < 7; i++)
                  Expanded(
                    child: Center(
                      child: Text(
                        weekdayInitials[(weekStart + i) % 7],
                        style: TextStyle(
                          fontSize: ShellFontSizes.caption,
                          color: theme.popupForeground.withValues(alpha: 0.45),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          for (var week = 0; week < 6; week++)
            SizedBox(
              height: _kDayCellHeight,
              child: Row(
                children: [
                  for (var day = 0; day < 7; day++)
                    Expanded(
                      child: _DayCell(
                        day: grid.days[week * 7 + day],
                        inMonth: grid.isInMonth(week * 7 + day),
                        today: isSameDay(grid.days[week * 7 + day], today),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// The month's name; a click on it goes back to today's month.
class _MonthTitle extends StatelessWidget {
  const _MonthTitle({required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final text = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: ShellFontSizes.body,
        color: theme.popupForeground,
        fontWeight: FontWeight.w600,
      ),
    );
    if (onTap == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: text,
      );
    }
    return HoverRegion(
      onTap: onTap,
      builder: (context, hovered) => Container(
        constraints: const BoxConstraints(minHeight: ShellSizes.minTapTarget),
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          color: hovered ? theme.surfaceHover : null,
          borderRadius: BorderRadius.circular(ShellRadii.control),
        ),
        child: text,
      ),
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.inMonth,
    required this.today,
  });

  final DateTime day;
  final bool inMonth;
  final bool today;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final Color color;
    if (today) {
      color = kOnAccent;
    } else if (inMonth) {
      color = theme.popupForeground;
    } else {
      color = theme.popupForeground.withValues(alpha: 0.3);
    }
    return Center(
      child: Container(
        width: _kDayCellHeight - 2,
        height: _kDayCellHeight - 2,
        alignment: Alignment.center,
        decoration: today
            ? BoxDecoration(
                color: theme.accent,
                borderRadius: BorderRadius.circular(ShellRadii.control),
              )
            : null,
        child: Text(
          '${day.day}',
          maxLines: 1,
          style: TextStyle(
            fontSize: ShellFontSizes.secondary,
            color: color,
            fontWeight: today ? FontWeight.w700 : FontWeight.w400,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// The world clocks
// ---------------------------------------------------------------------------

class _WorldClocks extends StatelessWidget {
  const _WorldClocks({
    required this.clocks,
    required this.zones,
    required this.now,
    required this.format,
  });

  final List<WorldClock> clocks;
  final ClockSource zones;
  final DateTime now;
  final ClockHourFormat format;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionHeader('World clocks'),
        Expanded(
          child: clocks.isEmpty
              ? const _EmptyNote('None yet. Add time zones in the calendar.')
              : ListView.builder(
                  padding: EdgeInsets.zero,
                  itemExtent: kClockPopupRowHeight,
                  itemCount: clocks.length,
                  itemBuilder: (context, index) => WorldClockRow(
                    clock: clocks[index],
                    zone: zones.resolve(clocks[index].zone, now),
                    here: now,
                    format: format,
                  ),
                ),
        ),
      ],
    );
  }
}

/// One zone: where, how far from UTC, and what time it is there.
class WorldClockRow extends StatelessWidget {
  const WorldClockRow({
    super.key,
    required this.clock,
    required this.zone,
    required this.here,
    required this.format,
  });

  final WorldClock clock;

  /// The zone's time, or null for a name the database does not know.
  final ZoneTime? zone;
  final DateTime here;
  final ClockHourFormat format;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final zone = this.zone;
    final delta = zone == null ? '' : formatDayDelta(dayDelta(zone.time, here));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  clock.label ?? zoneCityLabel(clock.zone),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: ShellFontSizes.body,
                    color: theme.popupForeground,
                  ),
                ),
                Text(
                  zone == null
                      ? 'Unknown time zone'
                      : formatUtcOffset(zone.offset),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: ShellFontSizes.caption,
                    color: zone == null
                        ? theme.muted
                        : theme.popupForeground.withValues(alpha: 0.45),
                  ),
                ),
              ],
            ),
          ),
          if (zone != null) ...[
            const SizedBox(width: 8),
            if (delta.isNotEmpty) ...[
              Text(
                delta,
                style: TextStyle(
                  fontSize: ShellFontSizes.caption,
                  color: theme.popupForeground.withValues(alpha: 0.45),
                ),
              ),
              const SizedBox(width: 6),
            ],
            Text(
              formatWallClock(zone.time, format),
              maxLines: 1,
              style: TextStyle(
                fontSize: ShellFontSizes.title,
                color: theme.popupForeground,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Today's cards
// ---------------------------------------------------------------------------

class _TodaySection extends StatelessWidget {
  const _TodaySection({
    required this.store,
    required this.now,
    required this.format,
    required this.onOpenBoard,
  });

  final TodoStore store;
  final DateTime now;
  final ClockHourFormat format;
  final VoidCallback onOpenBoard;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final rows = store.loaded
          ? todaysTodos(store.items, now)
          : const <TodayTodo>[];
      final Widget body;
      final error = store.loadError;
      if (!store.loaded) {
        body = const _EmptyNote('Reading the board…');
      } else if (error != null && rows.isEmpty) {
        body = _EmptyNote(error, color: kErrorColor);
      } else if (rows.isEmpty) {
        body = const _EmptyNote('Nothing due today.');
      } else {
        body = ListView.builder(
          padding: EdgeInsets.zero,
          itemExtent: kClockPopupRowHeight,
          itemCount: rows.length,
          itemBuilder: (context, index) {
            final row = rows[index];
            return TodayTodoRow(
              key: ValueKey(row.item.id),
              todo: row,
              today: now,
              format: format,
              // A board that did not load is shown, never written to.
              onDone: store.editable
                  ? () => store.move(row.item.id, TodoColumn.finished)
                  : null,
            );
          },
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SectionHeader(
            'Today',
            detail: rows.isEmpty ? null : '${rows.length}',
            actions: [
              _HeaderAction(
                'Board',
                icon: ShellGlyph.externalLink,
                onTap: onOpenBoard,
              ),
            ],
          ),
          Expanded(child: body),
        ],
      );
    },
  );
}

/// One of today's cards: a button that finishes it, its title, and when —
/// a meeting's hours, or the day an overdue one was due.
class TodayTodoRow extends StatelessWidget {
  const TodayTodoRow({
    super.key,
    required this.todo,
    required this.today,
    required this.format,
    required this.onDone,
  });

  final TodayTodo todo;
  final DateTime today;
  final ClockHourFormat format;

  /// Moves the card to Finished; null while the board cannot be written.
  final VoidCallback? onDone;

  String get _when {
    final external = todo.item.external;
    if (external != null) {
      return todayEventTime(external.start, external.end, today, format);
    }
    final due = todo.item.due;
    if (!todo.overdue || due == null) return '';
    return 'Due ${monthAbbrev[due.month - 1]} ${due.day}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final when = _when;
    final title = todo.item.title.trim();
    // Its own layer: the check's hover repaints one row.
    return RepaintBoundary(
      child: Row(
        children: [
          _DoneButton(onTap: onDone),
          const SizedBox(width: 2),
          Expanded(
            child: Text(
              title.isEmpty ? 'Untitled' : title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: ShellFontSizes.body,
                color: title.isEmpty
                    ? theme.popupForeground.withValues(alpha: 0.5)
                    : theme.popupForeground,
              ),
            ),
          ),
          if (when.isNotEmpty) ...[
            const SizedBox(width: 8),
            Text(
              when,
              maxLines: 1,
              style: TextStyle(
                fontSize: ShellFontSizes.caption,
                // Amber, not red: an overdue card is stale, not broken.
                color: todo.overdue
                    ? kWarningColor
                    : theme.popupForeground.withValues(alpha: 0.5),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
          const SizedBox(width: 6),
        ],
      ),
    );
  }
}

class _DoneButton extends StatelessWidget {
  const _DoneButton({required this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final dim = theme.popupForeground.withValues(alpha: 0.45);
    if (onTap == null) {
      return SizedBox.square(
        dimension: ShellSizes.iconButton,
        child: Center(
          child: ShellIcon(ShellGlyph.circle, size: 13, color: dim),
        ),
      );
    }
    return HoverRegion(
      onTap: onTap,
      builder: (context, hovered) => SizedBox.square(
        dimension: ShellSizes.iconButton,
        child: Center(
          child: ShellIcon(
            hovered ? ShellGlyph.circleCheck : ShellGlyph.circle,
            size: 13,
            color: hovered ? theme.accentText : dim,
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Timers and stopwatches
// ---------------------------------------------------------------------------

class _TimersSection extends StatelessWidget {
  const _TimersSection({required this.store, required this.onCompose});

  final TimersStore store;
  final VoidCallback onCompose;

  @override
  Widget build(BuildContext context) {
    // The readouts repaint four times a second while something runs; the
    // boundary keeps that to this section.
    return RepaintBoundary(
      child: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final entries = store.entries;
          final now = store.now;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _SectionHeader(
                'Timers',
                actions: [
                  if (entries.length > 1)
                    _HeaderAction('Stop all', onTap: store.stopAll),
                  _HeaderAction(
                    'Timer',
                    icon: ShellGlyph.add,
                    onTap: onCompose,
                  ),
                  _HeaderAction(
                    'Stopwatch',
                    icon: ShellGlyph.add,
                    onTap: store.startStopwatch,
                  ),
                ],
              ),
              SizedBox(
                height: _kTimerRowsShown * kTimerRowHeight,
                child: entries.isEmpty
                    ? const _EmptyNote('No timers or stopwatches running.')
                    : ListView.builder(
                        padding: EdgeInsets.zero,
                        itemExtent: kTimerRowHeight,
                        itemCount: entries.length,
                        itemBuilder: (context, index) => TimerRow(
                          key: ValueKey(entries[index].id),
                          entry: entries[index],
                          now: now,
                          store: store,
                        ),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The timer composer, over the right column.
class _ComposerPage extends StatelessWidget {
  const _ComposerPage({
    required this.store,
    required this.sound,
    required this.config,
    required this.onBack,
  });

  final TimersStore store;
  final TimerSoundStore? sound;
  final ConfigStore? config;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 30,
          child: Row(
            children: [
              SettingsIconButton(
                icon: ShellGlyph.arrowLeft,
                size: 11,
                onTap: onBack,
              ),
              const SizedBox(width: 4),
              Text(
                'New timer',
                style: TextStyle(
                  fontSize: ShellFontSizes.body,
                  color: theme.popupForeground,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        // The quick timers' shelf is as tall as the user has made it, so the
        // form scrolls inside the column rather than growing it.
        Expanded(
          child: SingleChildScrollView(
            child: TimerComposer(
              store: store,
              sound: sound,
              config: config,
              autofocus: true,
              onStarted: (_) => onBack(),
            ),
          ),
        ),
      ],
    );
  }
}
