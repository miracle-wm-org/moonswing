/// What a theme draws on the windows of one output: the content of the
/// full-screen surface the root gives each monitor while `window_decor` is on.
///
/// The surface covers the output, sits above the windows and takes no input
/// at all — the root gives it an empty input region and does not create it if
/// it cannot — so everything here is paint. Where that paint goes is
/// [WindowGeometryStore]'s to say (miracle's tree, by lease) and what it looks
/// like is `frost.dart`'s; this file is the clockwork between them.
///
/// Three things can drive a repaint, and at most one is ever running:
///
///  * **a ticker**, only while shards are in the air or ice is fading back
///    into view — under a second, each time;
///  * **a one-shot timer** to the moment the ice next grows a step, while any
///    window in view is still frosting over;
///  * **nothing**, once every window in view is fully frosted, which is where
///    an idle desktop spends its time.
///
/// The ice and the shards are two layers with a repaint boundary each, so a
/// second of shards over a screen of frost re-records the shards alone.
library;

import 'dart:async';

import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/widgets.dart';
import 'package:moonswing_core/shared_scopes.dart';

import 'package:moonswing/window_decor/frost.dart';
import 'package:moonswing/window_decor/window_geometry_store.dart';

class WindowDecorOverlay extends StatefulWidget {
  const WindowDecorOverlay({
    super.key,
    required this.connector,
    this.origin,
    this.store,
    this.now,
  });

  /// The connector name of the output this surface covers — what miracle's
  /// tree names an output by too. Empty where GDK could not say.
  final String connector;

  /// Where GDK puts that output, for a tree that does not list it.
  final Offset? origin;

  /// The process-wide store when null; a test passes its own.
  final WindowGeometryStore? store;

  /// The clock the ice grows by. The wall clock when null; a test passes the
  /// binding's, so that pumping time is what frosts a window.
  final DateTime Function()? now;

  @override
  State<WindowDecorOverlay> createState() => _WindowDecorOverlayState();

  /// The model behind [state], for a test to ask how frosted a window is.
  @visibleForTesting
  static FrostField? debugField(State<WindowDecorOverlay> state) =>
      (state as _WindowDecorOverlayState)._field;
}

class _WindowDecorOverlayState extends State<WindowDecorOverlay>
    with SingleTickerProviderStateMixin {
  late WindowGeometryStore _store;

  /// Whether this overlay holds a lease on [_store]: only under a theme that
  /// draws something, so one that does not asks the compositor nothing.
  bool _leased = false;

  FrostField? _field;
  Object? _fieldKey;

  Ticker? _ticker;
  Timer? _grow;
  final ValueNotifier<int> _ice = ValueNotifier(0);
  final ValueNotifier<int> _air = ValueNotifier(0);

  late final DateTime _epoch = _wall();
  double _latest = 0;

  DateTime _wall() => (widget.now ?? DateTime.now)();

  /// Seconds since this overlay was made. Never goes backwards: a clock
  /// stepped back is held where it was rather than thawing a window.
  double _now() {
    final t = _wall().difference(_epoch).inMicroseconds / 1e6;
    if (t > _latest) _latest = t;
    return _latest;
  }

  @override
  void initState() {
    super.initState();
    _store = widget.store ?? WindowGeometryStore.instance;
    _store.addListener(_onScene);
  }

  void _lease(bool wanted) {
    if (wanted == _leased) return;
    _leased = wanted;
    wanted ? _store.acquire() : _store.release();
  }

  @override
  void didUpdateWidget(WindowDecorOverlay old) {
    super.didUpdateWidget(old);
    final store = widget.store ?? WindowGeometryStore.instance;
    if (!identical(store, _store)) {
      final leased = _leased;
      _lease(false);
      _store.removeListener(_onScene);
      _store = store..addListener(_onScene);
      _lease(leased);
    }
    if (old.connector != widget.connector || old.origin != widget.origin) {
      _onScene();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final theme = ThemeScope.of(context);
    // Only what the ice is *planned* from: a colour edit repaints it, and
    // must not start every window again from nothing.
    final key = (
      theme.decoratesWindows,
      theme.windowDecor,
      theme.windowDecorReach,
      theme.windowDecorGrowth,
    );
    if (key == _fieldKey) return;
    _fieldKey = key;
    _field = theme.decoratesWindows
        ? FrostField(
            reach: theme.windowDecorReach,
            growth: theme.windowDecorGrowth,
          )
        : null;
    _lease(_field != null);
    _onScene();
  }

  @override
  void dispose() {
    _store.removeListener(_onScene);
    _lease(false);
    _ticker?.dispose();
    _grow?.cancel();
    _ice.dispose();
    _air.dispose();
    super.dispose();
  }

  void _onScene() {
    final field = _field;
    if (field == null) {
      _stop();
      return;
    }
    final scene = _store.scene;
    if (scene.outputs.isEmpty) {
      field.clear();
    } else {
      field.update(
        scene.on(widget.connector, fallbackOrigin: widget.origin),
        _now(),
      );
    }
    _ice.value++;
    _air.value++;
    _drive();
  }

  void _stop() {
    if (_ticker?.isActive ?? false) _ticker!.stop();
    _grow?.cancel();
    _grow = null;
  }

  /// Starts whatever the ice's state now calls for, and stops the rest.
  void _drive() {
    final field = _field;
    if (!mounted || field == null) return;
    final now = _now();
    _grow?.cancel();
    _grow = null;
    if (field.animating(now)) {
      final ticker = _ticker ??= createTicker(_onTick);
      if (!ticker.isActive) ticker.start();
      return;
    }
    if (_ticker?.isActive ?? false) _ticker!.stop();
    field.prune(now);
    final next = field.nextStageAt(now);
    if (next == null) return;
    final wait = ((next - now) * 1e6).ceil();
    _grow = Timer(Duration(microseconds: wait < 0 ? 0 : wait), () {
      _grow = null;
      if (!mounted) return;
      _ice.value++;
      _drive();
    });
  }

  void _onTick(Duration _) {
    final field = _field;
    if (field == null) {
      _stop();
      return;
    }
    final now = _now();
    _air.value++;
    // Ice fading back in is the ice layer's to repaint; shards alone are not.
    if (field.revealing(now)) _ice.value++;
    if (!field.animating(now)) {
      // One last frame of each, so neither layer is left showing its
      // second-to-last.
      _ice.value++;
      _drive();
    }
  }

  @override
  Widget build(BuildContext context) {
    final field = _field;
    if (field == null) return const SizedBox.shrink();
    final color = ThemeScope.of(context).windowDecorColor;
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: CustomPaint(painter: _IcePainter(field, _now, color, _ice)),
          ),
          RepaintBoundary(
            child: CustomPaint(
              painter: _ShardPainter(field, _now, color, _air),
            ),
          ),
        ],
      ),
    );
  }
}

class _IcePainter extends CustomPainter {
  _IcePainter(this.field, this.now, this.color, Listenable repaint)
    : super(repaint: repaint);

  final FrostField field;
  final double Function() now;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    field.paint(canvas, now(), color: color);
  }

  @override
  bool shouldRepaint(_IcePainter old) =>
      !identical(old.field, field) || old.color != color;

  @override
  bool? hitTest(Offset position) => false;
}

class _ShardPainter extends CustomPainter {
  _ShardPainter(this.field, this.now, this.color, Listenable repaint)
    : super(repaint: repaint);

  final FrostField field;
  final double Function() now;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    field.paintShards(canvas, now(), color: color);
  }

  @override
  bool shouldRepaint(_ShardPainter old) =>
      !identical(old.field, field) || old.color != color;

  @override
  bool? hitTest(Offset position) => false;
}
