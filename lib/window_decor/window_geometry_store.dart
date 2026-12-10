/// Where every window is, kept current for as long as something draws on them.
///
/// One reader for the machine, held by leases: the overlay on each output
/// takes one while a theme decorates windows, and with none held this store
/// asks the compositor nothing and wakes for nothing.
///
/// **Events first, and a poll only for what they do not cover.** Miracle's
/// `window` events are already on the shell's one IPC connection, and a tiled
/// window reports a `move` whenever its place in the layout is committed — a
/// neighbour opening, a split dragged, the window dropped into another slot.
/// So with nothing but tiled windows on screen every read here is answered by
/// an event and nothing is timed.
///
/// A *floating* window is the exception the poll exists for: miracle reports
/// its move once, as the drag ends, and nothing at all for a resize — while
/// its `rect` in the tree is the live one throughout. So while a floating
/// window is in view the tree is re-read on a timer: a few times a second at
/// rest, and for a moment after anything has moved, fast enough to follow a
/// drag. No floating window in view, no timer.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:miracle/miracle.dart';

import 'package:moonswing/miracle_manager.dart';
import 'package:moonswing/window_decor/window_boxes.dart';

/// How often the tree is re-read while a floating window is in view and
/// nothing has moved lately.
const Duration kWindowPollIdle = Duration(milliseconds: 250);

/// How often it is re-read for [kWindowPollChase] after something did.
const Duration kWindowPollActive = Duration(milliseconds: 50);
const Duration kWindowPollChase = Duration(milliseconds: 1200);

/// What the store reads the windows from: miracle's connection, or a test's
/// stand-in for it.
abstract interface class WindowTreeSource {
  Future<BaseNode> readTree();

  StreamSubscription<Event> listen(
    void Function(Event event) onEvent, {
    Function? onError,
  });
}

class _ConnectionSource implements WindowTreeSource {
  _ConnectionSource(this.connection);

  final MiracleConnection connection;

  @override
  Future<BaseNode> readTree() => connection.getTree();

  @override
  StreamSubscription<Event> listen(
    void Function(Event event) onEvent, {
    Function? onError,
  }) => connection.listen(onEvent, onError: onError);
}

class WindowGeometryStore extends ChangeNotifier {
  WindowGeometryStore._({DateTime Function()? now})
    : _now = now ?? DateTime.now;

  static final WindowGeometryStore instance = WindowGeometryStore._();

  /// A detached store, so the reading, the event filter and the poll are
  /// testable with no compositor.
  @visibleForTesting
  factory WindowGeometryStore.forTesting({DateTime Function()? now}) =>
      WindowGeometryStore._(now: now);

  final DateTime Function() _now;

  MiracleConnection? _connection;
  WindowTreeSource? _source;
  StreamSubscription<Event>? _events;
  Timer? _poll;
  int _leases = 0;

  bool _reading = false;
  bool _again = false;
  DateTime? _lastChange;

  final Map<int, int> _moves = {};
  WindowScene _scene = WindowScene.empty;
  String? _error;

  /// The windows as of the last read. Empty with no lease held, and on a
  /// compositor that is not miracle.
  WindowScene get scene => _scene;

  /// Why the last read failed, or null when it did not. The scene keeps its
  /// last good value meanwhile.
  String? get error => _error;

  /// Whether the tree is being re-read on a timer right now. Tests only.
  @visibleForTesting
  bool get polling => _poll != null;

  /// Points the store at the shell's current Miracle connection, or at
  /// nothing. `OpenWindowStore.attach`'s shape: a connection is single-use, so
  /// identity is what tells a reconnect from the one before it.
  void attach(MiracleConnection? connection) {
    if (identical(connection, _connection)) return;
    _connection = connection;
    attachSource(connection == null ? null : _ConnectionSource(connection));
  }

  /// [attach], over anything that can answer for the tree.
  void attachSource(WindowTreeSource? source) {
    if (identical(source, _source)) return;
    _stop();
    _source = source;
    if (source == null) {
      // The compositor went away; its windows are nobody's to draw on.
      _moves.clear();
      _publish(WindowScene.empty);
      return;
    }
    if (_leases > 0) _start();
  }

  /// Starts following the windows, if nothing was. Never notifies
  /// synchronously: it runs inside the acquirer's `initState`.
  void acquire() {
    _leases++;
    if (_leases == 1 && _source != null) _start();
  }

  void release() {
    if (_leases == 0) return;
    _leases--;
    if (_leases > 0) return;
    _stop();
    // Nobody is listening, so nobody is told: the next lease reads afresh
    // rather than drawing on where the windows were when the last one went.
    _scene = WindowScene.empty;
    _moves.clear();
  }

  void _start() {
    final source = _source;
    if (source == null || _events != null) return;
    _events = source.listen(
      _onEvent,
      // An event that cannot be decoded is one read not made; the next one,
      // or the poll, makes it.
      onError: (Object error) =>
          debugPrint('window decor: undecodable IPC event: $error'),
    );
    _read();
  }

  void _stop() {
    _events?.cancel();
    _events = null;
    _poll?.cancel();
    _poll = null;
    _again = false;
  }

  void _onEvent(Event event) {
    switch (event) {
      case WindowEvent(:final change, :final container):
        switch (change) {
          case WindowChange.moved:
            _moves[container.id] = (_moves[container.id] ?? 0) + 1;
          case WindowChange.created ||
              WindowChange.closed ||
              WindowChange.focused ||
              WindowChange.floating ||
              WindowChange.fullscreenMode:
            break;
          // A mark, urgency, or something newer than this: none of them moves
          // a window.
          case WindowChange.marked ||
              WindowChange.urgent ||
              WindowChange.unknown:
            return;
        }
      case WorkspaceEvent() || OutputEvent():
        break;
      default:
        return;
    }
    _read();
  }

  Future<void> _read() async {
    final source = _source;
    if (source == null || _leases == 0) return;
    if (_reading) {
      // One request at a time: whatever happened meanwhile is in the next.
      _again = true;
      return;
    }
    _reading = true;
    _poll?.cancel();
    _poll = null;
    try {
      final tree = await source.readTree();
      if (!identical(source, _source) || _leases == 0) return;
      final scene = readWindowScene(tree, moves: _moves);
      final present = {for (final window in scene.windows) window.id};
      _moves.removeWhere((id, _) => !present.contains(id));
      _error = null;
      _publish(scene);
    } catch (error) {
      if (!identical(source, _source)) return;
      final message = '$error';
      // Said once per failure, not once per event that ran into it.
      if (message != _error) {
        debugPrint('window decor: could not read the window tree: $error');
      }
      _error = message;
    } finally {
      _reading = false;
    }
    if (!identical(source, _source) || _leases == 0) return;
    if (_again) {
      _again = false;
      unawaited(_read());
      return;
    }
    _schedulePoll();
  }

  void _schedulePoll() {
    _poll?.cancel();
    _poll = null;
    if (!_scene.hasVisibleFloating) return;
    final last = _lastChange;
    final chasing =
        last != null && _now().difference(last).abs() < kWindowPollChase;
    _poll = Timer(chasing ? kWindowPollActive : kWindowPollIdle, () {
      _poll = null;
      _read();
    });
  }

  void _publish(WindowScene scene) {
    // Every overlay on every output listens, and at rest the poll reads the
    // same tree four times a second.
    if (scene == _scene) return;
    _scene = scene;
    _lastChange = _now();
    notifyListeners();
  }

  @override
  void dispose() {
    _stop();
    _source = null;
    _connection = null;
    super.dispose();
  }
}

/// Keeps the shared store pointed at the shell's Miracle connection.
///
/// `startWindowSwitcherService`'s shape: nothing to await, and nothing is read
/// until an overlay takes a lease — which the root only makes under a theme
/// that decorates windows.
void startWindowDecorService(MiracleManager miracle) {
  final store = WindowGeometryStore.instance;
  store.attach(miracle.connection);
  miracle.addListener(() => store.attach(miracle.connection));
}
