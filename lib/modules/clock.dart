import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:moonswing/bar_button.dart';
import 'package:moonswing/clock/clock_format.dart';
import 'package:moonswing/clock/clock_popup.dart';
import 'package:moonswing_core/icons/shell_glyph.dart';
import 'package:moonswing_core/icons/shell_icon.dart';
import 'package:moonswing_core/module.dart';
import 'package:moonswing/popup.dart';
import 'package:moonswing/scopes.dart';
import 'package:moonswing_core/theme/theme_provider.dart';
import 'package:moonswing_core/timers/timer_sound.dart';
import 'package:moonswing/timers/timer_store.dart';
import 'package:moonswing/timers/timer_widgets.dart';
import 'package:moonswing_core/modules/clock_config.dart';
export 'package:moonswing_core/modules/clock_config.dart';

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// The ISO 8601 week [date] falls in: weeks start on Monday, and week 1 is the
/// one holding the year's first Thursday — so 1 January can be in week 52 or
/// 53 of the year before, and 31 December in week 1 of the next.
///
/// Counted on UTC midnights, so a daylight-saving change inside the span
/// cannot make a day 23 hours long and drop it from the division.
int isoWeekNumber(DateTime date) {
  final day = DateTime.utc(date.year, date.month, date.day);
  final thursday = day.add(Duration(days: DateTime.thursday - day.weekday));
  final firstOfYear = DateTime.utc(thursday.year);
  return thursday.difference(firstOfYear).inDays ~/ 7 + 1;
}

/// What the bar shows for [now] under [config], one string per part, in the
/// order they are drawn: weekday, date, year, week, time. Empty when every part
/// is off.
///
/// Pure, and what the widget compares between ticks — a tick that would draw
/// the same strings rebuilds nothing.
List<String> clockParts(ClockConfig config, DateTime now) => [
      if (config.showWeekday) _weekdays[now.weekday - 1],
      if (config.showDate) '${_months[now.month - 1]} ${now.day}',
      if (config.showYear) '${now.year}',
      if (config.showWeekNumber) 'W${_two(isoWeekNumber(now))}',
      if (config.showTime) _formatTime(config, now),
    ];

String _two(int n) => n.toString().padLeft(2, '0');

String _formatTime(ClockConfig config, DateTime now) =>
    formatWallClock(now, config.hourFormat, seconds: config.showSeconds);

/// The bar's date and time. A click on it — or on the timers readout beside
/// it — opens the clock's popup (`clock/clock_popup.dart`): the month, the
/// world clocks, today's cards and the timers.
class Clock extends StatefulWidget {
  const Clock({
    super.key,
    required this.config,
    this.timers,
    this.popupBuilder,
  });

  final ClockConfig config;

  /// What the popup holds, handed the callback that closes it. Defaults to
  /// [ClockPopup] over the process's stores; a widget test passes its own.
  final Widget Function(VoidCallback onClose)? popupBuilder;

  /// Where the running timers and stopwatches come from, defaulting to the
  /// singleton. Injected by widget tests, which drive a store with no ticker
  /// behind it — a pending [Timer] fails the binding's end-of-test invariants.
  final TimersStore? timers;

  @override
  ClockState createState() => ClockState();
}

// ignore: library_private_types_in_public_api
class ClockState extends State<Clock> with PopupHost<Clock> {
  late List<String> _parts;
  Timer? _timer;
  bool _hovered = false;

  @override
  void initState() {
    super.initState();
    _parts = clockParts(widget.config, DateTime.now());
    _scheduleNextTick();
  }

  /// One popup for the whole module, anchored to the whole module: the timers
  /// readout opens the same card the date and time do, since that card is
  /// where the timers' controls are.
  void _togglePopup() {
    if (isPopupOpen) {
      closePopup();
      return;
    }
    final builder = widget.popupBuilder;
    openBarPopup(
      context,
      // Pinned: the card is one fixed box (see `clock_popup.dart`), so
      // nothing it shows while open can move it off its button. The height
      // is the card's own; the maximum is a runaway guard.
      preferredConstraints: const BoxConstraints(
        minWidth: kClockPopupWidth,
        maxWidth: kClockPopupWidth,
        maxHeight: 2 * kClockPopupHeight,
      ),
      child: ThemeProvider(
        child: builder != null
            ? builder(closePopup)
            : ClockPopup(
                config: widget.config,
                timers: widget.timers,
                onClose: closePopup,
              ),
      ),
    );
  }

  @override
  void didUpdateWidget(Clock oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A `[modules.clock]` edit lands here as a new config; the parts are
    // re-read at once rather than at the next tick, or switching the date on
    // would wait up to a second to show it.
    if (oldWidget.config != widget.config) {
      _parts = clockParts(widget.config, DateTime.now());
    }
  }

  // Ticks on the second even with seconds hidden, and rebuilds only when the
  // readout changed. A once-a-minute timer would be fewer wake-ups, but timers
  // run on the monotonic clock, which stops across a suspend: after a resume
  // the bar's one clock would show the time it went to sleep at for up to a
  // minute.
  void _scheduleNextTick() {
    final now = DateTime.now();
    final msUntilNextSecond = 1000 - now.millisecond;
    _timer = Timer(Duration(milliseconds: msUntilNextSecond), () {
      _updateTime();
      _scheduleNextTick();
    });
  }

  void _updateTime() {
    if (!mounted) return;
    final parts = clockParts(widget.config, DateTime.now());
    if (listEquals(parts, _parts)) return;
    setState(() => _parts = parts);
  }

  @override
  void dispose() {
    _timer?.cancel();
    closePopup();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final style = TextStyle(fontSize: 16, color: theme.foreground);
    final vertical = BarScope.isVerticalOf(context);
    // The timers readout follows the date and time along the bar, whichever
    // way the bar runs.
    return BarFlex(
      children: [
        // Tap-*down*, like every bar button that opens a popup: the
        // coordinator's reopen guard is armed and consumed inside the one
        // pointer-down.
        MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => _togglePopup(),
            child: Container(
              decoration: BoxDecoration(
                color: (_hovered || isPopupOpen) ? theme.surfaceHover : null,
                borderRadius: BorderRadius.circular(6),
              ),
              padding: vertical
                  ? const EdgeInsets.symmetric(horizontal: 4, vertical: 8)
                  : const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: BarFill(
                // On its side on a side bar, so it reads along the bar as it
                // does across a top one — stacked or shrunk to the bar's depth,
                // "Nov 2 14:05" stops being a glance. The bare glyph stays
                // upright: it reads the same either way.
                child: _parts.isEmpty
                    ? ShellIcon(
                        ShellGlyph.clock,
                        size: 14,
                        color: theme.foreground,
                      )
                    : BarRotated(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (var i = 0; i < _parts.length; i++) ...[
                              if (i > 0) const SizedBox(width: 8),
                              Text(_parts[i], style: style),
                            ],
                          ],
                        ),
                      ),
              ),
            ),
          ),
        ),
        // Renders itself away when nothing is running, separator included.
        TimerBarIndicator(
          store: widget.timers,
          active: isPopupOpen,
          onTap: (_) => _togglePopup(),
        ),
      ],
    );
  }
}

final Module clockModule = Module.simple(
  configKey: 'clock',
  fromMap: (map) {
    final config = ClockConfig.fromMap(map);
    // A side effect in `fromMap`, the shape `screenshot.dart` has and for its
    // reason: the store is where the alarm reads its settings, and a countdown
    // finishes whether or not any panel on any monitor carries this module.
    // `Module.simple`'s signature guard stops this re-running per keystroke,
    // and pushing from here rather than from `TimersStore` resolves a spelling
    // once per edit rather than once per timer.
    TimerSoundStore.instance.configure(config.timerSoundConfig);
    return config;
  },
  builder: (context, config) => Clock(config: config),
);
