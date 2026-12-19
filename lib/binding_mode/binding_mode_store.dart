// The window manager's binding mode — `default`, `resize`, `dragging`,
// `moving`, `overview`, `locked` — as the `mode` bar module shows it.
//
// Read off the shell's one Miracle connection, never a second one: the store is
// pointed at whatever `MiracleManager` holds, as `WorkspaceAppsStore` is. And
// nothing polls. The first lease reads `GET_BINDING_STATE` once and subscribes
// to miracle's `mode` event, which the compositor sends on every change; after
// that the store only listens.
//
// The subscription is taken lazily, on the first lease against each
// connection, rather than by the manager at connect: a shell with no `mode`
// module on any bar asks miracle for no mode events at all. Miracle ORs a
// subscription into what the client already has (`ipc_message_handler.cpp`),
// so this one cannot cost the workspace row its own; nor is there a way to give
// it back, so the last release only stops listening.
//
// The store rules hold: one connection for the machine, held by leases (one
// per bar that shows the module); a read that finds nothing new does not
// notify; and a failure is a visible state — the reason is kept, the last mode
// read stays, and [retry] is what the module's click calls.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:miracle/miracle.dart';

/// What [BindingModeStore] needs from a connection: the seam its tests fake.
///
/// `WorkspaceTreeSource`'s shape. [token] is what tells one connection from
/// the next — a [MiracleConnection] is single-use, so every reconnect is a new
/// instance.
class BindingModeSource {
  const BindingModeSource({
    required this.token,
    required this.events,
    required this.subscribe,
    required this.readMode,
  });

  factory BindingModeSource.of(MiracleConnection connection) =>
      BindingModeSource(
        token: connection,
        // MiracleConnection *is* the event stream.
        events: connection,
        subscribe: () => connection.subscribe([SubscriptionType.mode]),
        readMode: () async => (await connection.getBindingState()).name,
      );

  final Object token;
  final Stream<Event> events;

  /// Asks the compositor for `mode` events on this connection.
  final Future<void> Function() subscribe;

  /// The mode the compositor is in now (`GET_BINDING_STATE`).
  final Future<String> Function() readMode;
}

/// How a mode name reads on the bar: miracle's own word, capitalised —
/// `resize` is "Resize". A mode miracle grows later reads as itself.
String bindingModeLabel(String mode) {
  final trimmed = mode.trim();
  if (trimmed.isEmpty) return mode;
  return '${trimmed[0].toUpperCase()}${trimmed.substring(1)}';
}

class BindingModeStore extends ChangeNotifier {
  BindingModeStore._();

  static final BindingModeStore instance = BindingModeStore._();

  /// A detached store, so the reads and the event handling are testable with
  /// no compositor behind them.
  @visibleForTesting
  factory BindingModeStore.forTesting() => BindingModeStore._();

  BindingModeSource? _source;
  StreamSubscription<Event>? _events;
  int _leases = 0;

  /// The connection the `mode` subscription has been sent on. Per connection,
  /// because a reconnect starts with no subscriptions at all.
  Object? _subscribedToken;

  /// Counts the mode events heard, so a `GET_BINDING_STATE` reply that an
  /// event overtook is dropped rather than drawn over the newer answer.
  int _eventCount = 0;

  String? _mode;
  String? _error;

  /// The mode the compositor is in, as miracle names it, or null before the
  /// first read lands (and while nothing holds a lease).
  String? get mode => _mode;

  /// Why the mode could not be read, or null. The last [mode] read stays on
  /// screen beside it.
  String? get error => _error;

  /// Whether anything is holding a lease.
  bool get active => _leases > 0;

  /// Points the store at the shell's current Miracle connection, or at nothing.
  void attach(MiracleConnection? connection) => attachSource(
    connection == null ? null : BindingModeSource.of(connection),
  );

  @visibleForTesting
  void attachSource(BindingModeSource? source) {
    if (identical(source?.token, _source?.token)) return;
    _stopListening();
    _source = source;
    // Cleared without notifying: this is reached from the module's
    // `didChangeDependencies`, which runs during build, and a notify from there
    // is a `setState` in the build phase. Whoever attached is rebuilding
    // anyway. What was read off the old connection is not this one's answer —
    // and a dropped connection is what the manager's own error says.
    _mode = null;
    _error = null;
    if (source != null && _leases > 0) _start(source);
  }

  /// Takes a lease. The first one subscribes and reads, so a bar shows the
  /// mode at once rather than after the user next changes it.
  ///
  /// Never notifies synchronously: it runs inside the acquirer's `initState`.
  void acquire() {
    _leases++;
    final source = _source;
    if (_leases == 1 && source != null) _start(source);
  }

  void release() {
    if (_leases == 0) return;
    _leases--;
    if (_leases > 0) return;
    _stopListening();
    // Not kept: with nobody listening, the next lease's answer would be stale
    // until its own read lands.
    _mode = null;
    _error = null;
  }

  /// Subscribes and reads again — the module's click while [error] is set.
  void retry() {
    final source = _source;
    if (source == null || _leases == 0) return;
    _stopListening();
    _start(source);
  }

  void _start(BindingModeSource source) {
    _events = source.events.listen(
      (event) {
        if (event is! ModeEvent) return;
        _eventCount++;
        _publish(event.mode, null);
      },
      // miracle.dart reports an undecodable payload as a stream error rather
      // than killing the stream; an event we cannot read is one change we miss
      // until the next, and nothing more.
      onError: (Object error) =>
          debugPrint('mode: undecodable IPC event: $error'),
    );
    unawaited(_subscribeAndRead(source));
  }

  void _stopListening() {
    _events?.cancel();
    _events = null;
  }

  /// Subscribes first and reads second, so no change can fall between the two:
  /// one that lands after the read is an event, and one before it is in the
  /// reply.
  Future<void> _subscribeAndRead(BindingModeSource source) async {
    try {
      if (!identical(_subscribedToken, source.token)) {
        await source.subscribe();
        _subscribedToken = source.token;
      }
      if (!_current(source)) return;
      final heard = _eventCount;
      final mode = await source.readMode();
      if (!_current(source)) return;
      // An event that arrived while the read was in flight is at least as new
      // as the reply, whichever of the two was sent first.
      if (_eventCount != heard) return;
      _publish(mode, null);
    } catch (error) {
      if (!_current(source)) return;
      debugPrint('mode: could not read the binding mode: $error');
      _publish(_mode, _describe(error));
    }
  }

  /// Whether a read against [source] still matters: nobody released the last
  /// lease and nobody reconnected while it was in flight.
  bool _current(BindingModeSource source) =>
      _leases > 0 && identical(_source?.token, source.token);

  void _publish(String? mode, String? error) {
    // Every bar on every monitor listens: an answer that changes nothing
    // drawn must not wake them.
    if (mode == _mode && error == _error) return;
    _mode = mode;
    _error = error;
    notifyListeners();
  }

  static String _describe(Object error) {
    if (error is MiracleConnectionException) return error.message;
    if (error is TimeoutException) return 'Miracle did not answer in time.';
    final text = error.toString();
    const prefix = 'Exception: ';
    return text.startsWith(prefix) ? text.substring(prefix.length) : text;
  }

  @override
  void dispose() {
    _stopListening();
    _leases = 0;
    super.dispose();
  }
}
