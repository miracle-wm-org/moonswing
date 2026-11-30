import 'dart:async';
import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart';

import 'package:moonswing/notification_service.dart';
import 'package:moonswing/timers/timer_format.dart';
import 'package:moonswing_core/timers/timer_sound.dart';

/// How often the store re-notifies while something is counting.
///
/// The readouts show whole seconds, but the entries are aligned neither to each
/// other nor to the wall clock, so a one-second period would leave a countdown's
/// own boundary up to a full second late. Four times a second costs nothing when
/// nothing is running: the ticker exists only while at least one entry does.
const Duration kTimerTickInterval = Duration(milliseconds: 250);

/// Which way an entry counts.
enum ShellTimerKind {
  /// Counts down from [ShellTimer.total] and announces itself at zero.
  timer,

  /// Counts up from zero, with no end.
  stopwatch,
}

/// One running (or paused, or finished) timer or stopwatch.
///
/// The elapsed time is *derived*, never accumulated by the ticker: an entry holds
/// the time banked by previous runs plus the instant the current run began, and
/// every readout is a subtraction against the wall clock. A ticker that added its
/// own period would drift by however late each frame was, and would lose the
/// whole of a suspend.
@immutable
class ShellTimer {
  const ShellTimer({
    required this.id,
    required this.kind,
    required this.total,
    required this.accumulated,
    required this.startedAt,
    this.finished = false,
    this.label,
  });

  /// Stable within a session, and never reused — the popup and the overview
  /// address entries by it.
  final int id;

  final ShellTimerKind kind;

  /// What a countdown counts down from. [Duration.zero] for a stopwatch.
  final Duration total;

  /// Time banked by runs that have already been paused.
  final Duration accumulated;

  /// When the current run began, or null when the entry is not running.
  final DateTime? startedAt;

  /// Whether a countdown has reached zero. Never true for a stopwatch.
  final bool finished;

  /// What the user called it — a quick timer's name, or one typed into the
  /// composer — or null for an unnamed one. Fixed for the entry's life.
  final String? label;

  bool get running => startedAt != null;

  /// How long this entry has been counting, at [now].
  ///
  /// A backwards clock step (NTP, a resume from suspend on a machine whose RTC
  /// disagreed) yields a negative difference; it is dropped rather than
  /// subtracted, so a readout can stall but can never run backwards.
  Duration elapsedAt(DateTime now) {
    final start = startedAt;
    if (start == null) return accumulated;
    final delta = now.difference(start);
    return delta.isNegative ? accumulated : accumulated + delta;
  }

  /// What the readout shows: time left for a countdown, time spent for a
  /// stopwatch. Never negative.
  Duration displayAt(DateTime now) {
    final elapsed = elapsedAt(now);
    if (kind == ShellTimerKind.stopwatch) {
      return elapsed.isNegative ? Duration.zero : elapsed;
    }
    final left = total - elapsed;
    return left.isNegative ? Duration.zero : left;
  }

  /// Sentinel for [copyWith], so `startedAt: null` can mean "not running"
  /// rather than "leave it alone".
  static const Object _keep = Object();

  ShellTimer copyWith({
    Duration? total,
    Duration? accumulated,
    Object? startedAt = _keep,
    bool? finished,
  }) {
    return ShellTimer(
      id: id,
      kind: kind,
      total: total ?? this.total,
      accumulated: accumulated ?? this.accumulated,
      startedAt: identical(startedAt, _keep)
          ? this.startedAt
          : startedAt as DateTime?,
      finished: finished ?? this.finished,
      label: label,
    );
  }
}

/// The shell's timers and stopwatches.
///
/// The singleton-[ChangeNotifier] shape: the overview's floating timers and the
/// clock module's bar readout are separate widget trees in separate
/// FlutterViews, so a store is the only thing that can hold state both see.
///
/// Four things a change here has to keep true:
///
///  * **Nothing is persisted.** A countdown restored across a restart is either
///    wrong or a surprise, and a stopwatch that survived one measures nothing.
///    Timers are runtime state like the OSD's: no config schema, no start-up
///    service, nothing for `main()` to await.
///  * **Stopping removes.** "Stopped" is what makes an entry stop rendering in
///    the bar, so the verb has to be a removal rather than a third state — a
///    paused timer must stay visible, or the user could not resume it.
///  * **The ticker exists only while something runs**, started and stopped by
///    [_syncTicker] off every mutation, so an idle shell wakes for this never.
///  * **Elapsed time is derived, not counted.** See [ShellTimer.elapsedAt].
///
/// It also keeps where the overview draws each entry ([placeOf]), for the
/// same reason it keeps the entries: the overview is torn down on every close,
/// and a timer dragged out of the way should be where it was left when the
/// overview is opened again. Session-only, like the entries themselves.
class TimersStore extends ChangeNotifier {
  TimersStore._({
    DateTime Function()? now,
    this.tickInterval = kTimerTickInterval,
    bool autoTick = true,
  }) : _now = now ?? DateTime.now,
       _autoTick = autoTick;

  static final TimersStore instance = TimersStore._()
    // The one wiring the singleton needs, and it is deliberately here rather
    // than in a start-up service: a finished countdown that announced itself
    // only in the bar is one the user misses the moment they look away, and
    // the shell is its own notification daemon, so this is a store write.
    ..onFinished = announceFinishedTimer;

  /// A store a test drives by hand.
  ///
  /// [autoTick] is false because a pending [Timer] fails the widget binding's
  /// end-of-test invariants, and because a test watching a countdown finish
  /// should step its own clock. Call [tick] to advance it.
  @visibleForTesting
  factory TimersStore.forTesting({
    DateTime Function()? now,
    Duration tickInterval = kTimerTickInterval,
    bool autoTick = false,
  }) {
    return TimersStore._(
      now: now,
      tickInterval: tickInterval,
      autoTick: autoTick,
    );
  }

  final DateTime Function() _now;
  final bool _autoTick;

  /// How often [tick] runs while something is counting.
  final Duration tickInterval;

  /// Called once, with the finished entry, when a countdown reaches zero.
  ///
  /// Injectable so a unit test of this store never rings the machine's speakers
  /// or posts into the notification daemon's store; the singleton wires
  /// [announceFinishedTimer].
  void Function(ShellTimer entry)? onFinished;

  final List<ShellTimer> _entries = [];
  final Map<int, Offset> _places = {};
  Timer? _ticker;
  int _nextId = 1;

  /// Every entry, oldest first — running, paused and finished alike. All of
  /// them render; only a [stop] takes one out of this list.
  List<ShellTimer> get entries => List.unmodifiable(_entries);

  bool get isEmpty => _entries.isEmpty;

  int get length => _entries.length;

  /// The one entry, when there is exactly one — the case the bar renders as a
  /// readout rather than as an icon.
  ShellTimer? get onlyEntry => _entries.length == 1 ? _entries.single : null;

  /// The wall clock the readouts are measured against.
  DateTime get now => _now();

  ShellTimer? entry(int id) {
    for (final e in _entries) {
      if (e.id == id) return e;
    }
    return null;
  }

  /// Where the overview draws the entry with [id]: its centre, measured from
  /// the overview panel's centre so it travels with the panel. Null until the
  /// overview has placed it.
  Offset? placeOf(int id) => _places[id];

  /// Records where the overview has put the entry with [id]. A no-op for an
  /// entry that has been stopped, and silent when nothing moved.
  void place(int id, Offset at) {
    if (entry(id) == null || _places[id] == at) return;
    _places[id] = at;
    notifyListeners();
  }

  /// Starts a countdown of [duration], and returns its id. A [label] that is
  /// empty once trimmed is no label.
  ///
  /// Durations past [kMaxTimerDuration] are clamped rather than refused: the
  /// parser already rejects them at the field, so anything arriving here is a
  /// caller's arithmetic and clamping keeps the readout's layout honest.
  int startTimer(Duration duration, {String? label}) {
    final total = duration > kMaxTimerDuration ? kMaxTimerDuration : duration;
    final name = label?.trim();
    return _add(
      ShellTimer(
        id: _nextId++,
        kind: ShellTimerKind.timer,
        total: total.isNegative ? Duration.zero : total,
        accumulated: Duration.zero,
        startedAt: _now(),
        label: name == null || name.isEmpty ? null : name,
      ),
    );
  }

  /// Starts a stopwatch, and returns its id.
  int startStopwatch() {
    return _add(
      ShellTimer(
        id: _nextId++,
        kind: ShellTimerKind.stopwatch,
        total: Duration.zero,
        accumulated: Duration.zero,
        startedAt: _now(),
      ),
    );
  }

  int _add(ShellTimer entry) {
    _entries.add(entry);
    _syncTicker();
    notifyListeners();
    return entry.id;
  }

  /// Banks the current run and stops counting. A no-op on an entry that is
  /// already paused or finished.
  void pause(int id) {
    _mutate(id, (e) {
      if (!e.running) return null;
      return e.copyWith(accumulated: e.elapsedAt(_now()), startedAt: null);
    });
  }

  /// Starts counting again from where [pause] left off.
  ///
  /// A finished countdown is not resumed but restarted — there is nothing left
  /// of it to resume, and the alternative (a resume that finishes on the next
  /// tick) is a button that visibly does nothing.
  void resume(int id) {
    _mutate(id, (e) {
      if (e.running) return null;
      if (e.finished) {
        return e.copyWith(
          accumulated: Duration.zero,
          startedAt: _now(),
          finished: false,
        );
      }
      return e.copyWith(startedAt: _now());
    });
  }

  void toggle(int id) {
    final e = entry(id);
    if (e == null) return;
    if (e.running) {
      pause(id);
    } else {
      resume(id);
    }
  }

  /// Back to the start, keeping whether it was running: a running stopwatch
  /// keeps running from zero, a paused one sits at zero. A finished countdown
  /// starts over, which is the only reading of "reset" that does anything.
  void reset(int id) {
    _mutate(id, (e) {
      final restart = e.running || e.finished;
      return e.copyWith(
        accumulated: Duration.zero,
        startedAt: restart ? _now() : null,
        finished: false,
      );
    });
  }

  /// Removes the entry — the "stop" the bar readout disappears on.
  void stop(int id) {
    final before = _entries.length;
    _entries.removeWhere((e) => e.id == id);
    if (_entries.length == before) return;
    _places.remove(id);
    _syncTicker();
    notifyListeners();
  }

  void stopAll() {
    if (_entries.isEmpty) return;
    _entries.clear();
    _places.clear();
    _syncTicker();
    notifyListeners();
  }

  /// Applies [change] to the entry with [id]; a null return means no change.
  void _mutate(int id, ShellTimer? Function(ShellTimer entry) change) {
    final index = _entries.indexWhere((e) => e.id == id);
    if (index < 0) return;
    final next = change(_entries[index]);
    if (next == null) return;
    _entries[index] = next;
    _syncTicker();
    notifyListeners();
  }

  /// Retires any countdown that has run out, then asks every readout to
  /// repaint.
  ///
  /// Public for tests, which step [now] themselves rather than waiting out real
  /// seconds.
  @visibleForTesting
  void tick() {
    final now = _now();
    final finished = <ShellTimer>[];
    for (var i = 0; i < _entries.length; i++) {
      final e = _entries[i];
      if (!e.running || e.kind != ShellTimerKind.timer) continue;
      if (e.elapsedAt(now) < e.total) continue;
      // Parked at exactly its total, so the readout reads 00:00 rather than
      // however far past zero the tick happened to land.
      _entries[i] = e.copyWith(
        accumulated: e.total,
        startedAt: null,
        finished: true,
      );
      finished.add(_entries[i]);
    }
    if (finished.isNotEmpty) _syncTicker();
    // Announced after the list is settled, so a handler that reads `entries`
    // sees the finished state rather than the one that is about to be replaced.
    for (final e in finished) {
      onFinished?.call(e);
    }
    notifyListeners();
  }

  void _syncTicker() {
    final wanted = _autoTick && _entries.any((e) => e.running);
    if (wanted) {
      _ticker ??= Timer.periodic(tickInterval, (_) => tick());
      return;
    }
    _ticker?.cancel();
    _ticker = null;
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _ticker = null;
    super.dispose();
  }
}

/// What a finished countdown does: it rings, and then it says so.
///
/// Both halves, in that order, because they answer different failures. The
/// alarm is what reaches somebody who has walked away from the screen — which
/// is what a timer is *for* — and the notification is what is still there when
/// they come back, because a sound that has already played tells a user who
/// missed it nothing at all.
///
/// The sound is asked for first so that a `sound = "none"` and a mis-spelled
/// one are the same story either way: the notification is posted regardless,
/// and [TimerSoundStore.error] is what says a configured alarm made no noise.
void announceFinishedTimer(ShellTimer entry) {
  playTimerSound();
  postTimerFinishedNotification(entry);
}

/// Posts a finished countdown to the shell's own notification store.
///
/// The bar readout is not enough: a timer that runs out while the user is looking
/// elsewhere has to say so, and the shell already owns
/// `org.freedesktop.Notifications`, so this is one store write rather than a
/// D-Bus round trip to ourselves. No timeout — a fired timer stays until dismissed.
///
/// Posted **chimeless**: [announceFinishedTimer] has just rung this timer's own
/// alarm, and letting the notification chime answer it as well would be two
/// sounds a frame apart for one event. See
/// [NotificationStore.chimelessArrivals]. It holds even when the alarm is
/// switched off — a user who silenced the timer sound has said what they want
/// a finished timer to sound like.
void postTimerFinishedNotification(ShellTimer entry) {
  final store = NotificationStore.instance;
  store.addOrReplace(
    NotificationItem(
      id: store.allocateId(),
      appName: 'Moonswing',
      summary: 'Timer finished',
      // A named timer says which: three running at once is the case a name
      // is for, and "03:00 is up" does not say whether that was the tea.
      body: entry.label == null
          ? '${formatTimerDuration(entry.total)} is up.'
          : '${entry.label} (${formatTimerDuration(entry.total)}) is up.',
      actions: const [],
      expireTimeout: 0,
      arrivedAt: DateTime.now(),
    ),
    chime: false,
  );
}
