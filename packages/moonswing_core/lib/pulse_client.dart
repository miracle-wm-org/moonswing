// ignore_for_file: implementation_imports

import 'dart:async';
import 'dart:ffi';
import 'dart:isolate';
import 'dart:math' as math;
import 'package:ffi/ffi.dart';
import 'package:moonswing_core/pulse_log.dart';
import 'package:pulseaudio/src/generated_bindings.dart';

// ---------------------------------------------------------------------------
// Data models
// ---------------------------------------------------------------------------

class PaSink {
  const PaSink({
    required this.index,
    required this.name,
    required this.description,
    required this.mute,
    required this.volume,
    required this.channelCount,
    required this.balance,
  });
  final int index;
  final String name;
  final String description;
  final bool mute;

  /// The loudest channel, 1.0 being 100% — never the average. A balance is a
  /// shape *under* this level: `pa_cvolume_set_balance` keeps the loudest side
  /// where it is, so reading the average instead moved the volume with every
  /// balance change, and the next write took the moved value as the volume.
  final double volume;
  final int channelCount;
  final double balance;
}

class PaSource {
  const PaSource({
    required this.index,
    required this.name,
    required this.description,
    required this.mute,
    required this.volume,
  });
  final int index;
  final String name;
  final String description;
  final bool mute;
  final double volume;
}

class PaServerInfo {
  const PaServerInfo({
    required this.defaultSinkName,
    required this.defaultSourceName,
  });
  final String defaultSinkName;
  final String defaultSourceName;
}

class PaSinkInput {
  const PaSinkInput({
    required this.index,
    required this.sinkIndex,
    required this.appName,
    required this.mediaName,
    required this.mute,
    required this.volume,
    required this.corked,
    required this.channelCount,
  });
  final int index;
  final int sinkIndex;
  final String appName;
  final String mediaName;
  final bool mute;
  final double volume;
  final bool corked;
  final int channelCount;
}

class PaCardProfile {
  const PaCardProfile({
    required this.name,
    required this.description,
    required this.available,
  });
  final String name;
  final String description;
  final bool available;
}

class PaCard {
  const PaCard({
    required this.index,
    required this.name,
    required this.description,
    required this.profiles,
    required this.activeProfileName,
    required this.isBluez,
  });
  final int index;
  final String name;
  final String description;
  final List<PaCardProfile> profiles;
  final String activeProfileName;
  final bool isBluez;
}

class PaModule {
  const PaModule({required this.index, required this.name, this.argument = ''});
  final int index;
  final String name;

  /// The argument string the module was loaded with — how a module this shell
  /// loaded is told apart from an identical one the user loaded themselves.
  final String argument;
}

// ---------------------------------------------------------------------------
// Isolate messages
//
// Requests cross the SendPort as one generic envelope: an id, a kind, and a
// positional args list. The isolate answers with a [_Reply] carrying the same
// id. Adding a request is one [_ReqKind] member, one [_PaIsolate._handleMsg]
// case, and a one-line public method on [PulseClient].
//
// Everything the isolate pushes *unrequested* — the ready handshake, device
// changes, level-meter frames — keeps its own event class: those carry no
// requesting id, so they are events rather than replies.
// ---------------------------------------------------------------------------

enum _ReqKind {
  getServerInfo,
  getSinkList,
  getSourceList,
  setSinkVolume,
  setSinkVolumeBalance,
  setSinkMute,
  setDefaultSink,
  setSourceVolume,
  setSourceMute,
  setDefaultSource,
  getSinkInputList,
  setSinkInputVolume,
  setSinkInputMute,
  moveSinkInput,
  getCardList,
  setCardProfile,
  getModuleList,
  loadModule,
  unloadModule,
  startLevelMeter,
  stopLevelMeter,
  dispose,
}

class _Request {
  const _Request(this.id, this.kind, [this.args = const []]);
  final int id;
  final _ReqKind kind;
  final List<Object?> args;
}

class _Reply {
  const _Reply(this.id, [this.payload]);
  final int id;
  final Object? payload;
}

// --- events (pushed from the isolate; not answers to any request) ---

class _ReadyEvent {
  const _ReadyEvent(this.loopAddress);

  /// Address of the isolate's `pa_mainloop`, so the main isolate can break the
  /// poll when it posts a request. See [PulseClient._post].
  final int loopAddress;
}

class _LevelEvent {
  const _LevelEvent(this.level);
  final double level;
}

class _SinkChangedEvent {
  const _SinkChangedEvent(this.sink);
  final PaSink sink;
}

class _SinkRemovedEvent {
  const _SinkRemovedEvent(this.index);
  final int index;
}

class _SourceChangedEvent {
  const _SourceChangedEvent(this.source);
  final PaSource source;
}

class _SourceRemovedEvent {
  const _SourceRemovedEvent(this.index);
  final int index;
}

/// The default sink and/or source moved.
///
/// PulseAudio reports this on the **server** facility and nowhere else: neither
/// the device being left nor the one being adopted emits an event of its own. So
/// for any consumer that resolved a device name once and filters events against
/// it — which is every consumer here — this is the only notice it gets.
class _ServerChangedEvent {
  const _ServerChangedEvent(this.info);
  final PaServerInfo info;
}

/// The isolate's context has connected again after the server went away.
///
/// Its own event rather than a [_ServerChangedEvent] because every consumer
/// filters that stream on the default device having *moved*, and a
/// `pipewire-pulse` restart normally brings the same device name back — so
/// reusing it would be a silent no-op leaving a stale reading on screen.
///
/// Nothing read before this survives it: the sink and source indices are the new
/// server's, and the level meter's `pa_stream` belonged to the context that died.
/// A consumer answers by re-running its start-up seeding.
class _ConnectedEvent {
  const _ConnectedEvent();
}

// ---------------------------------------------------------------------------
// PA isolate — runs libpulse in a dedicated Dart isolate
// ---------------------------------------------------------------------------

late PulseAudioBindings _pa;

/// `pa_stream_connect_record` with its flags as the C bitmask they are. The
/// generated binding takes a single `pa_stream_flags` enum member, so it cannot
/// express `PEAK_DETECT | ADJUST_LATENCY`, which is the whole point of the meter.
late int Function(
        Pointer<pa_stream>, Pointer<Char>, Pointer<pa_buffer_attr>, int)
    _connectRecord;

/// A device's volume per channel and the position of each channel, held as
/// plain Dart lists so nothing native outlives the info callback it came from.
class _ChannelVolumes {
  _ChannelVolumes(this.volumes, this.positions);

  /// What the server reported.
  factory _ChannelVolumes.read(
      Pointer<pa_cvolume> v, Pointer<pa_channel_map> map) {
    final vc = v.ref.channels.clamp(0, PA_CHANNELS_MAX);
    final mc = map.ref.channels.clamp(0, PA_CHANNELS_MAX);
    return _ChannelVolumes(
      [for (var i = 0; i < vc; i++) v.ref.values[i]],
      [for (var i = 0; i < mc; i++) map.ref.map[i]],
    );
  }

  /// What this isolate has just sent, so a second write before the server's
  /// echo lands composes with the first rather than undoing it. Positions are
  /// [map]'s, else [previous]'s, since a volume write leaves them alone.
  factory _ChannelVolumes.written(Pointer<pa_cvolume> v,
      _ChannelVolumes? previous, [Pointer<pa_channel_map>? map]) {
    final vc = v.ref.channels.clamp(0, PA_CHANNELS_MAX);
    final List<int> positions;
    if (map != null) {
      final mc = map.ref.channels.clamp(0, PA_CHANNELS_MAX);
      positions = [for (var i = 0; i < mc; i++) map.ref.map[i]];
    } else {
      positions = previous?.positions ?? const [];
    }
    return _ChannelVolumes(
        [for (var i = 0; i < vc; i++) v.ref.values[i]], positions);
  }

  final List<int> volumes;
  final List<int> positions;

  void writeVolume(Pointer<pa_cvolume> v) {
    v.ref.channels = volumes.length;
    for (var i = 0; i < volumes.length; i++) {
      v.ref.values[i] = volumes[i];
    }
  }

  /// The device's own channel map, if it is as wide as [channels].
  Pointer<pa_channel_map>? channelMap(Arena a, int channels) {
    if (positions.isEmpty || positions.length != channels) return null;
    final m = a<pa_channel_map>();
    m.ref.channels = positions.length;
    for (var i = 0; i < positions.length; i++) {
      m.ref.map[i] = positions[i];
    }
    return m;
  }
}

class _PaIsolate {
  _PaIsolate._(
    this.port,
    this.loop,
    this.api,
    this.ctx,
  );

  static _PaIsolate? _inst;

  final SendPort port;
  final Pointer<pa_mainloop> loop;
  final Pointer<pa_mainloop_api> api;

  // Not final: a context cannot be reconnected, only replaced. The mainloop and
  // its api outlive every context — `PulseClient._loop` holds the loop's address
  // for `pa_mainloop_wakeup`, so it must never move.
  Pointer<pa_context> ctx;

  // Pending PA operations → completion callbacks
  final ops = <Pointer<pa_operation>, void Function()>{};

  // Accumulator for list results keyed by requestId
  final accum = <int, dynamic>{};

  // Each device's per-channel volumes and channel positions (sink inputs by
  // index, sinks and sources by name), filled as infos arrive and updated by
  // every write. A volume set is the device's own shape scaled to the new level,
  // never a flat one: a flat write is the wrong width on a mono or surround
  // device, and it throws away the balance — a volume key would recentre it.
  final sinkInputVolumes = <int, _ChannelVolumes>{};
  final sinkVolumes = <String, _ChannelVolumes>{};
  final sourceVolumes = <String, _ChannelVolumes>{};

  // Level metering stream
  Pointer<pa_stream> levelStream = nullptr;

  // ---------------------------------------------------------------------------
  // Entry point (spawned in a new Dart isolate)
  // ---------------------------------------------------------------------------

  static void entry(SendPort port) {
    final lib = DynamicLibrary.open('libpulse.so.0');
    _pa = PulseAudioBindings(lib);
    _connectRecord = lib.lookupFunction<
        Int Function(Pointer<pa_stream>, Pointer<Char>,
            Pointer<pa_buffer_attr>, UnsignedInt),
        int Function(Pointer<pa_stream>, Pointer<Char>,
            Pointer<pa_buffer_attr>, int)>('pa_stream_connect_record');

    final loop = _pa.pa_mainloop_new();
    final api = _pa.pa_mainloop_get_api(loop);
    final ctx = _newContext(api);

    _inst = _PaIsolate._(port, loop, api, ctx);

    final recv = ReceivePort();
    port.send(recv.sendPort);
    recv.listen(_handleMsg);

    final exitRecv = ReceivePort();
    exitRecv.listen((_) {
      _dispose();
      exitRecv.close();
    });
    Isolate.current.addOnExitListener(exitRecv.sendPort);

    _loop();
  }

  /// Creates a context on [api], arms its state callback and connects it.
  ///
  /// Both the first connect and every [_reconnect] go through here, so the calls
  /// cannot drift apart. The callback is armed **before** the connect:
  /// `pa_context_connect` sets the new state from inside itself and invokes the
  /// callback synchronously, so arming it afterwards loses a connect that failed
  /// on the spot and the retry is never scheduled. [_onCtxState] can therefore
  /// run before `entry` has assigned `_inst`, which is safe only because the
  /// branch that touches it is READY.
  static Pointer<pa_context> _newContext(Pointer<pa_mainloop_api> api) {
    final pName = 'PulseClient'.toNativeUtf8();
    final ctx = _pa.pa_context_new(api, pName.cast());
    calloc.free(pName);
    _pa.pa_context_set_state_callback(
        ctx, Pointer.fromFunction(_onCtxState), nullptr);
    if (_pa.pa_context_connect(
            ctx, nullptr, pa_context_flags.PA_CONTEXT_NOAUTOSPAWN, nullptr) <
        0) {
      // A connect that is refused outright delivers no state change, so the
      // failure has to be recorded here or the retry would never be armed.
      pulseLog('pa_context_connect refused');
      _noteContextLost();
    }
    return ctx;
  }

  // ---------------------------------------------------------------------------
  // Main loop driver
  // ---------------------------------------------------------------------------

  /// How long one [_loop] turn may block inside `ppoll` waiting for something
  /// to happen. Only ever spent when the mainloop is completely idle.
  static const int _idleSliceUs = 50 * 1000;

  /// How long one [_loop] turn may keep *working* before handing the isolate
  /// back to the Dart event loop, so a burst of events cannot starve
  /// [_handleMsg].
  static const int _activityBudgetUs = 10 * 1000;

  /// How long a cycle following real work may block: enough for a round trip to
  /// land in the same turn, short enough that the tail after a burst is not felt.
  static const int _drainWaitUs = 2 * 1000;

  /// Set once the mainloop reports quit or a hard error. Past that the driver
  /// must never call `pa_mainloop_prepare` again: it asserts on its own state and
  /// `abort()`s instead of returning an error.
  static bool _dead = false;

  /// Set when the context reports FAILED or TERMINATED; cleared by [_reconnect].
  /// Deliberately *not* [_dead], which means the mainloop itself is unusable —
  /// a context dying under a `pipewire-pulse` restart leaves it healthy.
  static bool _lostContext = false;

  /// Set from [_reconnect] and cleared on the next READY, where it separates a
  /// reconnection (which consumers must re-seed from) from the first connection.
  static bool _reconnecting = false;

  /// How long to wait before the next connect attempt, doubling per failure, and
  /// the clock it is measured against. A server restart is two or three seconds
  /// of nothing listening, so the first attempt has to be prompt and the tail has
  /// to back off rather than storm a machine whose audio stack is not returning.
  static int _reconnectDelayMs = 0;
  static final Stopwatch _sinceContextLost = Stopwatch();

  static const int _reconnectFirstDelayMs = 250;
  static const int _reconnectMaxDelayMs = 5000;

  /// Records a lost context and arms the next attempt. Idempotent: several
  /// failures before the retry runs are one loss.
  static void _noteContextLost() {
    if (_lostContext) return;
    _lostContext = true;
    _reconnectDelayMs = _reconnectDelayMs == 0
        ? _reconnectFirstDelayMs
        : math.min(_reconnectDelayMs * 2, _reconnectMaxDelayMs);
    _sinceContextLost
      ..reset()
      ..start();
    pulseLog('context lost; reconnecting in ${_reconnectDelayMs}ms');
  }

  /// Replaces the dead context with a fresh one on the surviving mainloop.
  ///
  /// Called from the top of a [_loop] turn rather than from [_onCtxState],
  /// because libpulse does not allow a context to be freed from inside its own
  /// state callback.
  static void _reconnect(_PaIsolate inst) {
    if (_sinceContextLost.elapsedMilliseconds < _reconnectDelayMs) return;
    _lostContext = false;
    _reconnecting = true;

    final old = inst.ctx;
    // Detached first: `pa_context_disconnect` can deliver TERMINATED
    // synchronously, and a state callback for the context being torn down would
    // arm a second reconnect on the way out.
    _pa.pa_context_set_state_callback(old, nullptr, nullptr);

    // Every request in flight is owed an answer: `ops` holds the completions the
    // main isolate's `firstWhere`s are waiting on, and the operations belong to
    // the context about to be freed. Dropping them leaves one future pending per
    // in-flight request for the life of the process — [_reapOps]'s
    // cancelled-operation rule.
    for (final op in inst.ops.keys.toList()) {
      inst.ops.remove(op)!();
      _pa.pa_operation_unref(op);
    }
    inst.accum.clear();
    inst.sinkVolumes.clear();
    inst.sourceVolumes.clear();
    inst.sinkInputVolumes.clear();

    // The stream belonged to the context and does not survive it. Only unreffed,
    // never disconnected: `pa_stream_disconnect` wants a stream in READY, which
    // this has not been since the server went away. Its consumer restarts the
    // meter off `onReconnected`.
    if (inst.levelStream.address != 0) {
      _pa.pa_stream_unref(inst.levelStream);
      inst.levelStream = nullptr;
    }

    _pa.pa_context_disconnect(old);
    _pa.pa_context_unref(old);

    pulseLog('reconnecting');
    inst.ctx = _newContext(inst.api);
  }

  // Outcome of one prepare/poll/dispatch cycle.
  static const int _cycleIdle = 0; // nothing was ready
  static const int _cycleWorked = 1; // libpulse dispatched something
  static const int _cycleWoken = 2; // poll returned, nothing to dispatch
  static const int _cycleDead = 3; // quit requested, or an error

  /// One full turn of the libpulse state machine.
  ///
  /// `pa_mainloop_prepare` asserts `state == STATE_PASSIVE` and `abort()`s
  /// otherwise, and only `pa_mainloop_dispatch` restores that state — so once
  /// `prepare` has succeeded, `dispatch` is not optional even when `poll` failed.
  /// The one value that may skip it is `-2`, "quit requested".
  static int _cycle(_PaIsolate inst, int timeoutUs) {
    if (_pa.pa_mainloop_prepare(inst.loop, timeoutUs) < 0) return _cycleDead;
    // -2 is the one poll result that parks the loop in STATE_QUIT; every other
    // negative leaves it in STATE_POLLED, where dispatch is still required.
    final polled = _pa.pa_mainloop_poll(inst.loop);
    if (polled == -2) return _cycleDead;
    final dispatched = _pa.pa_mainloop_dispatch(inst.loop);
    if (dispatched < 0 || polled < 0) return _cycleDead;
    if (dispatched > 0) return _cycleWorked;
    // `polled > 0` with nothing dispatched is the wakeup pipe: it sits in the
    // pollfd set but has no `pa_io_event`, so it can never be counted as a
    // dispatched source and this is the only place a wakeup is visible. `_post`
    // wrote it, so a request is already in this isolate's message queue.
    if (polled > 0) return _cycleWoken;
    // Nothing at all: a bare timeout, or a `ppoll` the Dart VM's thread
    // interrupter cut short. libpulse maps EINTR onto "returned, nothing ready"
    // and does not retry, so retrying is this driver's job.
    return _cycleIdle;
  }

  /// Registers [op]'s completion, or runs it now if libpulse refused the call.
  ///
  /// Every `pa_context_*` request answers null once the context is no longer
  /// `PA_CONTEXT_IS_GOOD`, and `pa_operation_get_state(NULL)` is an assert inside
  /// libpulse — so a null key in [ops] takes the whole shell down with SIGABRT on
  /// the next [_reapOps].
  ///
  /// Answering on the spot is [_reapOps]'s `PA_OPERATION_CANCELLED` contract one
  /// step earlier: [done] sends whatever accumulated, so the awaiting
  /// `firstWhere` still completes and whatever the call site allocated is freed.
  static void _register(Pointer<pa_operation> op, void Function() done) {
    if (op.address == 0) {
      pulseLog('request refused (context not ready); answering empty');
      done();
      return;
    }
    _inst!.ops[op] = done;
  }

  /// Answers every operation that has stopped running.
  ///
  /// A `PA_OPERATION_CANCELLED` operation is answered too, not dropped: the
  /// registered callback is what completes the `firstWhere` the main isolate is
  /// awaiting, and forgetting it leaves that future pending for the life of the
  /// process.
  static void _reapOps(_PaIsolate inst) {
    if (inst.ops.isEmpty) return;
    for (final op in inst.ops.keys.toList()) {
      final state = _pa.pa_operation_get_state(op);
      if (state == pa_operation_state.PA_OPERATION_RUNNING) continue;
      if (state == pa_operation_state.PA_OPERATION_CANCELLED) {
        pulseLog('operation cancelled; answering with what accumulated');
      }
      inst.ops.remove(op)!();
      _pa.pa_operation_unref(op);
    }
  }

  /// Drives libpulse for a bounded slice, then re-arms through the Dart event
  /// loop so [_handleMsg] gets a turn.
  ///
  /// The rule is expressed on the pair (poll result, dispatched count):
  ///
  /// * dispatched > 0 — real work. **Keep cycling.** Delivering one external
  ///   volume change takes several cycles back to back, and returning to the
  ///   Dart event loop in between is what used to strand it.
  /// * poll > 0, dispatched == 0 — the wakeup pipe. **Yield now.**
  /// * both zero — idle, or EINTR. **Retry in place.** This is the anti-spin
  ///   case: re-arming through `Timer.run` on every signal-interrupted poll
  ///   turned an idle 20 Hz loop into an ~820 Hz spin.
  static void _loop() {
    final inst = _inst;
    if (inst == null || _dead) return;

    // Before driving the mainloop, not after: a turn spent polling a context
    // that is gone is a turn the reconnect is not attempted in.
    if (_lostContext) _reconnect(inst);

    final turn = Stopwatch()..start();
    var worked = false;
    var done = false;

    while (!done) {
      final elapsed = turn.elapsedMicroseconds;
      final int timeoutUs;
      if (worked) {
        final remaining = _activityBudgetUs - elapsed;
        if (remaining <= 0) break;
        timeoutUs = remaining < _drainWaitUs ? remaining : _drainWaitUs;
      } else {
        final remaining = _idleSliceUs - elapsed;
        if (remaining <= 0) break;
        timeoutUs = remaining;
      }

      switch (_cycle(inst, timeoutUs)) {
        case _cycleDead:
          _dead = true;
          pulseLog('mainloop quit or failed; driver stopped');
          return;
        case _cycleWorked:
          worked = true;
        case _cycleWoken:
          done = true;
        case _cycleIdle:
          // Nothing more to drain, so the burst is over.
          if (worked) done = true;
      }
      _reapOps(inst);
    }

    _reapOps(inst);
    Timer.run(_loop);
  }

  // ---------------------------------------------------------------------------
  // Message dispatch
  // ---------------------------------------------------------------------------

  /// Unpacks a [_Request] envelope into its handler. The one place the
  /// positional args list is interpreted, so each case defines a kind's arg
  /// order and types.
  static void _handleMsg(dynamic msg) {
    if (msg is! _Request) return;
    final id = msg.id;
    final a = msg.args;
    switch (msg.kind) {
      case _ReqKind.dispose:
        _dispose();
      case _ReqKind.getServerInfo:
        _getServerInfo(id);
      case _ReqKind.getSinkList:
        _getSinkList(id);
      case _ReqKind.getSourceList:
        _getSourceList(id);
      case _ReqKind.setSinkVolume:
        _setSinkVolume(id, a[0] as String, a[1] as double);
      case _ReqKind.setSinkVolumeBalance:
        _setSinkVolumeBalance(
            id, a[0] as String, a[1] as double, a[2] as double, a[3] as int);
      case _ReqKind.setSinkMute:
        _setSinkMute(id, a[0] as String, a[1] as bool);
      case _ReqKind.setDefaultSink:
        _setDefaultSink(id, a[0] as String);
      case _ReqKind.setSourceVolume:
        _setSourceVolume(id, a[0] as String, a[1] as double);
      case _ReqKind.setSourceMute:
        _setSourceMute(id, a[0] as String, a[1] as bool);
      case _ReqKind.setDefaultSource:
        _setDefaultSource(id, a[0] as String);
      case _ReqKind.getSinkInputList:
        _getSinkInputList(id);
      case _ReqKind.setSinkInputVolume:
        _setSinkInputVolume(id, a[0] as int, a[1] as double);
      case _ReqKind.setSinkInputMute:
        _setSinkInputMute(id, a[0] as int, a[1] as bool);
      case _ReqKind.moveSinkInput:
        _moveSinkInput(id, a[0] as int, a[1] as String);
      case _ReqKind.getCardList:
        _getCardList(id);
      case _ReqKind.setCardProfile:
        _setCardProfile(id, a[0] as String, a[1] as String);
      case _ReqKind.getModuleList:
        _getModuleList(id);
      case _ReqKind.loadModule:
        _loadModule(id, a[0] as String, a[1] as String);
      case _ReqKind.unloadModule:
        _unloadModule(id, a[0] as int);
      case _ReqKind.startLevelMeter:
        _startLevelMeter(id, a[0] as String);
      case _ReqKind.stopLevelMeter:
        _stopLevelMeter(id);
    }
  }

  // ---------------------------------------------------------------------------
  // Context state callback
  // ---------------------------------------------------------------------------

  static void _onCtxState(Pointer<pa_context> c, Pointer<Void> ud) {
    final state = _pa.pa_context_get_state(c);
    if (state == pa_context_state.PA_CONTEXT_READY) {
      _pa.pa_context_set_subscribe_callback(
          c, Pointer.fromFunction(_onSubscribe), nullptr);
      _pa.pa_context_subscribe(
          c, pa_subscription_mask.PA_SUBSCRIPTION_MASK_ALL, nullptr, nullptr);
      // The backoff is per outage, so a connection that lasted starts the next
      // one over rather than inheriting however long the last one took.
      _reconnectDelayMs = 0;
      _inst!.port.send(_ReadyEvent(_inst!.loop.address));
      if (_reconnecting) {
        _reconnecting = false;
        pulseLog('reconnected');
        // After the subscription is re-armed, never before: a consumer that
        // re-seeded here and then missed the events that followed would be
        // exactly as stale as one that never heard it.
        _inst!.port.send(const _ConnectedEvent());
      }
      return;
    }
    // FAILED is the server going away and TERMINATED is it closing cleanly. Both
    // are recoverable and neither is acted on here: libpulse forbids freeing a
    // context from inside its own state callback, so this only records and
    // [_reconnect] runs on the next [_loop] turn.
    if (state == pa_context_state.PA_CONTEXT_FAILED ||
        state == pa_context_state.PA_CONTEXT_TERMINATED) {
      _noteContextLost();
    }
  }

  // ---------------------------------------------------------------------------
  // Subscription callback — fires on device changes
  // ---------------------------------------------------------------------------

  static void _onSubscribe(
      Pointer<pa_context> c, int type, int idx, Pointer<Void> ud) {
    final facility = type & PA_SUBSCRIPTION_EVENT_FACILITY_MASK;
    final eventType = type & PA_SUBSCRIPTION_EVENT_TYPE_MASK;
    pulseLog('subscribe: facility=0x${facility.toRadixString(16)} '
        'event=0x${eventType.toRadixString(16)} index=$idx');

    Pointer<pa_operation> op = nullptr;

    switch (facility) {
      case PA_SUBSCRIPTION_EVENT_SERVER:
        // The default sink or source may have moved. The event carries no
        // payload, so re-read the server info; like the fetches below this is not
        // routed through `ops` — the info callback pushes the event itself.
        op = _pa.pa_context_get_server_info(
            c, Pointer.fromFunction(_onServerInfoChanged), nullptr);
      case PA_SUBSCRIPTION_EVENT_SINK:
        if (eventType == PA_SUBSCRIPTION_EVENT_REMOVE) {
          _inst!.port.send(_SinkRemovedEvent(idx));
        } else {
          op = _pa.pa_context_get_sink_info_by_index(
              c, idx, Pointer.fromFunction(_onSinkInfoChanged), nullptr);
        }
      case PA_SUBSCRIPTION_EVENT_SOURCE:
        if (eventType == PA_SUBSCRIPTION_EVENT_REMOVE) {
          _inst!.port.send(_SourceRemovedEvent(idx));
        } else {
          op = _pa.pa_context_get_source_info_by_index(
              c, idx, Pointer.fromFunction(_onSourceInfoChanged), nullptr);
        }
    }

    if (op.address != nullptr.address) _pa.pa_operation_unref(op);
  }

  // ---------------------------------------------------------------------------
  // Server info
  // ---------------------------------------------------------------------------

  static void _getServerInfo(int id) {
    final pId = calloc<Int>()..value = id;
    final op = _pa.pa_context_get_server_info(
        _inst!.ctx, Pointer.fromFunction(_onServerInfo), pId.cast());
    _register(op, () {
      // Unlike every other list query this does not pre-seed `accum`, so a
      // cancelled operation reaches here with nothing to send. Answer anyway, or
      // the main isolate awaits this id forever.
      _inst!.port.send(_Reply(
          id,
          _inst!.accum.remove(id) ??
              const PaServerInfo(defaultSinkName: '', defaultSourceName: '')));
      calloc.free(pId);
    });
  }

  static void _onServerInfo(
      Pointer<pa_context> c, Pointer<pa_server_info> info, Pointer<Void> ud) {
    // A failed query calls back with a null info, which `_getServerInfo`'s
    // completion already answers for — leave `accum` empty rather than
    // dereferencing this.
    if (info.address == 0) return;
    final id = ud.cast<Int>().value;
    _inst!.accum[id] = _serverInfoFromNative(info);
  }

  /// Unsolicited twin of [_onServerInfo]: no request id in `ud`, and the
  /// result is pushed as an event rather than accumulated for a [_Reply].
  static void _onServerInfoChanged(
      Pointer<pa_context> c, Pointer<pa_server_info> info, Pointer<Void> ud) {
    if (info.address == 0) return;
    final resolved = _serverInfoFromNative(info);
    pulseLog('server changed: sink=${resolved.defaultSinkName} '
        'source=${resolved.defaultSourceName}');
    _inst!.port.send(_ServerChangedEvent(resolved));
  }

  /// A server with no default device reports it as a null pointer rather than an
  /// empty string — the state a server event arrives in when the last sink has
  /// just been unplugged. Dereferencing it would take down the isolate, and with
  /// it every volume reading in the shell.
  static PaServerInfo _serverInfoFromNative(Pointer<pa_server_info> info) {
    final s = info.ref;
    return PaServerInfo(
      defaultSinkName: _stringOrEmpty(s.default_sink_name),
      defaultSourceName: _stringOrEmpty(s.default_source_name),
    );
  }

  // Typed on `NativeType` rather than the field's own pointer type: which of
  // `Pointer<Char>` / `Pointer<Int8>` ffigen emitted for `const char *` is a
  // detail of the generated bindings.
  static String _stringOrEmpty(Pointer<NativeType> p) =>
      p.address == 0 ? '' : p.cast<Utf8>().toDartString();

  // ---------------------------------------------------------------------------
  // Sink list
  // ---------------------------------------------------------------------------

  static void _getSinkList(int id) {
    final pId = calloc<Int>()..value = id;
    _inst!.accum[id] = <PaSink>[];
    final op = _pa.pa_context_get_sink_info_list(
        _inst!.ctx, Pointer.fromFunction(_onSinkListInfo), pId.cast());
    _register(op, () {
      final list = _inst!.accum.remove(id) as List<PaSink>;
      _inst!.port.send(_Reply(id, list));
      calloc.free(pId);
    });
  }

  static void _onSinkListInfo(Pointer<pa_context> c, Pointer<pa_sink_info> info,
      int eol, Pointer<Void> ud) {
    if (eol > 0 || info.address == 0) return;
    final id = ud.cast<Int>().value;
    (_inst!.accum[id] as List<PaSink>).add(_sinkFromNative(info.ref));
  }

  static void _onSinkInfoChanged(Pointer<pa_context> c,
      Pointer<pa_sink_info> info, int eol, Pointer<Void> ud) {
    if (eol > 0 || info.address == 0) return;
    final sink = _sinkFromNative(info.ref);
    pulseLog('sink changed: ${sink.name} vol=${sink.volume} mute=${sink.mute}');
    _inst!.port.send(_SinkChangedEvent(sink));
  }

  static PaSink _sinkFromNative(pa_sink_info s) {
    final pVol = calloc<pa_cvolume>()..ref = s.volume;
    final pMap = calloc<pa_channel_map>()..ref = s.channel_map;
    final vol = _pa.pa_cvolume_max(pVol) / PA_VOLUME_NORM;
    final ch = s.channel_map.channels;
    final balance =
        ch >= 2 ? _pa.pa_cvolume_get_balance(pVol, pMap).clamp(-1.0, 1.0) : 0.0;
    final name = s.name.cast<Utf8>().toDartString();
    _inst!.sinkVolumes[name] = _ChannelVolumes.read(pVol, pMap);
    calloc.free(pVol);
    calloc.free(pMap);
    return PaSink(
      index: s.index,
      name: name,
      description: s.description.cast<Utf8>().toDartString(),
      mute: s.mute == 1,
      volume: vol,
      channelCount: ch,
      balance: balance,
    );
  }

  // ---------------------------------------------------------------------------
  // Source list
  // ---------------------------------------------------------------------------

  static void _getSourceList(int id) {
    final pId = calloc<Int>()..value = id;
    _inst!.accum[id] = <PaSource>[];
    final op = _pa.pa_context_get_source_info_list(
        _inst!.ctx, Pointer.fromFunction(_onSourceListInfo), pId.cast());
    _register(op, () {
      final list = _inst!.accum.remove(id) as List<PaSource>;
      _inst!.port.send(_Reply(id, list));
      calloc.free(pId);
    });
  }

  static void _onSourceListInfo(Pointer<pa_context> c,
      Pointer<pa_source_info> info, int eol, Pointer<Void> ud) {
    if (eol > 0 || info.address == 0) return;
    final id = ud.cast<Int>().value;
    (_inst!.accum[id] as List<PaSource>).add(_sourceFromNative(info.ref));
  }

  static void _onSourceInfoChanged(Pointer<pa_context> c,
      Pointer<pa_source_info> info, int eol, Pointer<Void> ud) {
    if (eol > 0 || info.address == 0) return;
    final source = _sourceFromNative(info.ref);
    pulseLog(
        'source changed: ${source.name} vol=${source.volume} mute=${source.mute}');
    _inst!.port.send(_SourceChangedEvent(source));
  }

  static PaSource _sourceFromNative(pa_source_info s) {
    final pVol = calloc<pa_cvolume>()..ref = s.volume;
    final pMap = calloc<pa_channel_map>()..ref = s.channel_map;
    final vol = _pa.pa_cvolume_max(pVol) / PA_VOLUME_NORM;
    final name = s.name.cast<Utf8>().toDartString();
    _inst!.sourceVolumes[name] = _ChannelVolumes.read(pVol, pMap);
    calloc.free(pVol);
    calloc.free(pMap);
    return PaSource(
      index: s.index,
      name: name,
      description: s.description.cast<Utf8>().toDartString(),
      mute: s.mute == 1,
      volume: vol,
    );
  }

  // ---------------------------------------------------------------------------
  // Sink volume / mute / default
  // ---------------------------------------------------------------------------

  static void _setSinkVolume(int id, String name, double vol) {
    using((Arena a) {
      final known = _inst!.sinkVolumes[name];
      final pVol = _scaledVolume(a, known, 2, vol);
      _inst!.sinkVolumes[name] = _ChannelVolumes.written(pVol, known);
      final op = _pa.pa_context_set_sink_volume_by_name(_inst!.ctx,
          name.toNativeUtf8(allocator: a).cast(), pVol, nullptr, nullptr);
      _register(op, () => _inst!.port.send(_Reply(id)));
    });
  }

  static void _setSinkVolumeBalance(
      int id, String name, double vol, double balance, int channelCount) {
    using((Arena a) {
      final known = _inst!.sinkVolumes[name];
      final pVol =
          _scaledVolume(a, known, channelCount > 0 ? channelCount : 2, vol);
      final pMap = known?.channelMap(a, pVol.ref.channels) ??
          _autoChannelMap(a, pVol.ref.channels);
      // The balance is applied to the device's own channel map (the default one
      // for its width is not always the same order), then the level is put back
      // where it was asked for: set_balance keeps the louder *side*, which is not
      // the loudest channel on a device with a centre or LFE.
      if (pMap != null &&
          _pa.pa_cvolume_compatible_with_channel_map(pVol, pMap) != 0) {
        _pa.pa_cvolume_set_balance(pVol, pMap, balance.clamp(-1.0, 1.0));
        _pa.pa_cvolume_scale(pVol, _paVolume(vol));
      }
      _inst!.sinkVolumes[name] = _ChannelVolumes.written(pVol, known, pMap);
      final op = _pa.pa_context_set_sink_volume_by_name(_inst!.ctx,
          name.toNativeUtf8(allocator: a).cast(), pVol, nullptr, nullptr);
      _register(op, () => _inst!.port.send(_Reply(id)));
    });
  }

  static int _paVolume(double vol) =>
      (vol * PA_VOLUME_NORM).ceil().clamp(0, PA_VOLUME_MAX);

  /// [known]'s channels scaled so the loudest is at [vol] — which keeps the
  /// balance and every other channel's place relative to it — or, for a device
  /// not yet seen, [fallbackChannels] all at [vol]. A device whose channels are
  /// all at zero has no shape left to keep, and `pa_cvolume_scale` makes it flat.
  static Pointer<pa_cvolume> _scaledVolume(
      Arena a, _ChannelVolumes? known, int fallbackChannels, double vol) {
    final pVol = a<pa_cvolume>();
    _pa.pa_cvolume_init(pVol);
    if (known != null && known.volumes.isNotEmpty) {
      known.writeVolume(pVol);
      _pa.pa_cvolume_scale(pVol, _paVolume(vol));
    } else {
      _pa.pa_cvolume_set(pVol, fallbackChannels, _paVolume(vol));
    }
    return pVol;
  }

  static Pointer<pa_channel_map>? _autoChannelMap(Arena a, int channels) {
    final pMap = a<pa_channel_map>();
    final ok = _pa.pa_channel_map_init_auto(
        pMap, channels, pa_channel_map_def.PA_CHANNEL_MAP_DEFAULT);
    return ok.address == 0 ? null : pMap;
  }

  static void _setSinkMute(int id, String name, bool mute) {
    using((Arena a) {
      final op = _pa.pa_context_set_sink_mute_by_name(
          _inst!.ctx,
          name.toNativeUtf8(allocator: a).cast(),
          mute ? 1 : 0,
          nullptr,
          nullptr);
      _register(op, () => _inst!.port.send(_Reply(id)));
    });
  }

  static void _setDefaultSink(int id, String name) {
    using((Arena a) {
      final op = _pa.pa_context_set_default_sink(
          _inst!.ctx, name.toNativeUtf8(allocator: a).cast(), nullptr, nullptr);
      _register(op, () => _inst!.port.send(_Reply(id)));
    });
  }

  // ---------------------------------------------------------------------------
  // Source volume / mute / default
  // ---------------------------------------------------------------------------

  static void _setSourceVolume(int id, String name, double vol) {
    using((Arena a) {
      final known = _inst!.sourceVolumes[name];
      final pVol = _scaledVolume(a, known, 2, vol);
      _inst!.sourceVolumes[name] = _ChannelVolumes.written(pVol, known);
      final op = _pa.pa_context_set_source_volume_by_name(_inst!.ctx,
          name.toNativeUtf8(allocator: a).cast(), pVol, nullptr, nullptr);
      _register(op, () => _inst!.port.send(_Reply(id)));
    });
  }

  static void _setSourceMute(int id, String name, bool mute) {
    using((Arena a) {
      final op = _pa.pa_context_set_source_mute_by_name(
          _inst!.ctx,
          name.toNativeUtf8(allocator: a).cast(),
          mute ? 1 : 0,
          nullptr,
          nullptr);
      _register(op, () => _inst!.port.send(_Reply(id)));
    });
  }

  static void _setDefaultSource(int id, String name) {
    using((Arena a) {
      final op = _pa.pa_context_set_default_source(
          _inst!.ctx, name.toNativeUtf8(allocator: a).cast(), nullptr, nullptr);
      _register(op, () => _inst!.port.send(_Reply(id)));
    });
  }

  // ---------------------------------------------------------------------------
  // Sink inputs (per-app streams)
  // ---------------------------------------------------------------------------

  static void _getSinkInputList(int id) {
    final pId = calloc<Int>()..value = id;
    _inst!.accum[id] = <PaSinkInput>[];
    final op = _pa.pa_context_get_sink_input_info_list(
        _inst!.ctx, Pointer.fromFunction(_onSinkInputInfo), pId.cast());
    _register(op, () {
      final list = _inst!.accum.remove(id) as List<PaSinkInput>;
      _inst!.port.send(_Reply(id, list));
      calloc.free(pId);
    });
  }

  static void _onSinkInputInfo(Pointer<pa_context> c,
      Pointer<pa_sink_input_info> info, int eol, Pointer<Void> ud) {
    if (eol > 0 || info.address == 0) return;
    final id = ud.cast<Int>().value;
    final s = info.ref;

    final pVol = calloc<pa_cvolume>()..ref = s.volume;
    final pMap = calloc<pa_channel_map>()..ref = s.channel_map;
    final vol = _pa.pa_cvolume_max(pVol) / PA_VOLUME_NORM;
    _inst!.sinkInputVolumes[s.index] = _ChannelVolumes.read(pVol, pMap);
    calloc.free(pVol);
    calloc.free(pMap);

    final ch = s.channel_map.channels;

    String appName = '';
    String mediaName = '';
    if (s.proplist.address != 0) {
      final appPtr = _pa.pa_proplist_gets(
          s.proplist, 'application.name'.toNativeUtf8().cast());
      if (appPtr.address != 0) appName = appPtr.cast<Utf8>().toDartString();
      final mediaPtr =
          _pa.pa_proplist_gets(s.proplist, 'media.name'.toNativeUtf8().cast());
      if (mediaPtr.address != 0) {
        mediaName = mediaPtr.cast<Utf8>().toDartString();
      }
    }
    if (appName.isEmpty) {
      appName =
          s.name.address != 0 ? s.name.cast<Utf8>().toDartString() : 'Unknown';
    }
    if (mediaName.isEmpty) mediaName = appName;

    (_inst!.accum[id] as List<PaSinkInput>).add(PaSinkInput(
      index: s.index,
      sinkIndex: s.sink,
      appName: appName,
      mediaName: mediaName,
      mute: s.mute == 1,
      volume: vol.clamp(0.0, 2.0),
      corked: s.corked == 1,
      channelCount: ch,
    ));
  }

  static void _setSinkInputVolume(int id, int idx, double vol) {
    using((Arena a) {
      final known = _inst!.sinkInputVolumes[idx];
      final pVol = _scaledVolume(a, known, 2, vol);
      _inst!.sinkInputVolumes[idx] = _ChannelVolumes.written(pVol, known);
      final op = _pa.pa_context_set_sink_input_volume(
          _inst!.ctx, idx, pVol, nullptr, nullptr);
      _register(op, () => _inst!.port.send(_Reply(id)));
    });
  }

  static void _setSinkInputMute(int id, int idx, bool mute) {
    final op = _pa.pa_context_set_sink_input_mute(
        _inst!.ctx, idx, mute ? 1 : 0, nullptr, nullptr);
    _register(op, () => _inst!.port.send(_Reply(id)));
  }

  static void _moveSinkInput(int id, int inputIdx, String sinkName) {
    using((Arena a) {
      final op = _pa.pa_context_move_sink_input_by_name(_inst!.ctx, inputIdx,
          sinkName.toNativeUtf8(allocator: a).cast(), nullptr, nullptr);
      _register(op, () => _inst!.port.send(_Reply(id)));
    });
  }

  // ---------------------------------------------------------------------------
  // Cards & profiles
  // ---------------------------------------------------------------------------

  static void _getCardList(int id) {
    final pId = calloc<Int>()..value = id;
    _inst!.accum[id] = <PaCard>[];
    final op = _pa.pa_context_get_card_info_list(
        _inst!.ctx, Pointer.fromFunction(_onCardInfo), pId.cast());
    _register(op, () {
      final list = _inst!.accum.remove(id) as List<PaCard>;
      _inst!.port.send(_Reply(id, list));
      calloc.free(pId);
    });
  }

  static void _onCardInfo(Pointer<pa_context> c, Pointer<pa_card_info> info,
      int eol, Pointer<Void> ud) {
    if (eol > 0 || info.address == 0) return;
    final id = ud.cast<Int>().value;
    final s = info.ref;

    final name = s.name.cast<Utf8>().toDartString();

    String description = name;
    if (s.proplist.address != 0) {
      final ptr = _pa.pa_proplist_gets(
          s.proplist, 'device.description'.toNativeUtf8().cast());
      if (ptr.address != 0) description = ptr.cast<Utf8>().toDartString();
    }

    String activeProfileName = '';
    if (s.active_profile2.address != 0) {
      final ap = s.active_profile2.ref;
      if (ap.name.address != 0) {
        activeProfileName = ap.name.cast<Utf8>().toDartString();
      }
    }

    final profiles = <PaCardProfile>[];
    final n = s.n_profiles;
    if (s.profiles2.address != 0) {
      for (int k = 0; k < n; k++) {
        final pp = (s.profiles2 + k).value;
        if (pp.address == 0) continue;
        final p = pp.ref;
        final pName =
            p.name.address != 0 ? p.name.cast<Utf8>().toDartString() : '';
        final pDesc = p.description.address != 0
            ? p.description.cast<Utf8>().toDartString()
            : pName;
        profiles.add(PaCardProfile(
          name: pName,
          description: pDesc,
          available: p.available != 0,
        ));
      }
    }

    (_inst!.accum[id] as List<PaCard>).add(PaCard(
      index: s.index,
      name: name,
      description: description,
      profiles: profiles,
      activeProfileName: activeProfileName,
      isBluez: name.startsWith('bluez_card.'),
    ));
  }

  static void _setCardProfile(int id, String cardName, String profileName) {
    using((Arena a) {
      final op = _pa.pa_context_set_card_profile_by_name(
          _inst!.ctx,
          cardName.toNativeUtf8(allocator: a).cast(),
          profileName.toNativeUtf8(allocator: a).cast(),
          nullptr,
          nullptr);
      _register(op, () => _inst!.port.send(_Reply(id)));
    });
  }

  // ---------------------------------------------------------------------------
  // Modules
  // ---------------------------------------------------------------------------

  static void _getModuleList(int id) {
    final pId = calloc<Int>()..value = id;
    _inst!.accum[id] = <PaModule>[];
    final op = _pa.pa_context_get_module_info_list(
        _inst!.ctx, Pointer.fromFunction(_onModuleInfo), pId.cast());
    _register(op, () {
      final list = _inst!.accum.remove(id) as List<PaModule>;
      _inst!.port.send(_Reply(id, list));
      calloc.free(pId);
    });
  }

  static void _onModuleInfo(Pointer<pa_context> c, Pointer<pa_module_info> info,
      int eol, Pointer<Void> ud) {
    if (eol > 0 || info.address == 0) return;
    final id = ud.cast<Int>().value;
    final s = info.ref;
    final mName = s.name.address != 0 ? s.name.cast<Utf8>().toDartString() : '';
    final mArg =
        s.argument.address != 0 ? s.argument.cast<Utf8>().toDartString() : '';
    (_inst!.accum[id] as List<PaModule>)
        .add(PaModule(index: s.index, name: mName, argument: mArg));
  }

  static void _loadModule(int id, String name, String args) {
    final pId = calloc<Int>()..value = id;
    _inst!.accum[id] = -1; // will be overwritten by _onModuleIndex
    using((Arena a) {
      final op = _pa.pa_context_load_module(
          _inst!.ctx,
          name.toNativeUtf8(allocator: a).cast(),
          args.toNativeUtf8(allocator: a).cast(),
          Pointer.fromFunction(_onModuleIndex),
          pId.cast());
      _register(op, () {
        final idx = _inst!.accum.remove(id) as int;
        _inst!.port.send(_Reply(id, idx));
        calloc.free(pId);
      });
    });
  }

  static void _onModuleIndex(Pointer<pa_context> c, int idx, Pointer<Void> ud) {
    final id = ud.cast<Int>().value;
    // idx is PA_INVALID_INDEX (0xFFFFFFFF) on failure
    _inst!.accum[id] = (idx == 0xFFFFFFFF) ? -1 : idx;
  }

  static void _unloadModule(int id, int index) {
    final op =
        _pa.pa_context_unload_module(_inst!.ctx, index, nullptr, nullptr);
    _register(op, () => _inst!.port.send(_Reply(id)));
  }

  // ---------------------------------------------------------------------------
  // Level metering via pa_stream
  // ---------------------------------------------------------------------------

  /// Meter updates per second. With `PA_STREAM_PEAK_DETECT` the server resamples
  /// the source down to this rate by taking the peak of each window, so one
  /// float arrives per update and nothing between two readings is missed.
  static const int _meterRate = 30;

  /// Starts a peak-detecting record stream on [sourceName] — pavucontrol's
  /// recipe.
  ///
  /// The buffer attributes are the half that matters. With none, the server
  /// picks its default record fragment — two seconds under PulseAudio — and
  /// the read callback fires once per fragment, so the meter moved once every
  /// couple of seconds and showed the RMS of all of it. A fragment of one
  /// sample plus `ADJUST_LATENCY` asks for every reading as it is made.
  static void _startLevelMeter(int id, String sourceName) {
    _stopLevelMeter(id); // stop any previous meter

    using((Arena a) {
      final pSpec = a<pa_sample_spec>();
      pSpec.ref.formatAsInt = PA_SAMPLE_FLOAT32LE;
      pSpec.ref.rate = _meterRate;
      pSpec.ref.channels = 1;

      final stream = _pa.pa_stream_new(_inst!.ctx,
          'level-meter'.toNativeUtf8(allocator: a).cast(), pSpec, nullptr);
      if (stream.address == 0) {
        _inst!.port.send(_Reply(id));
        return;
      }

      _pa.pa_stream_set_read_callback(
          stream, Pointer.fromFunction(_onStreamRead), nullptr);

      // (uint32_t) -1 is "server default" for every field but fragsize.
      const unset = 0xFFFFFFFF;
      final pAttr = a<pa_buffer_attr>();
      pAttr.ref
        ..maxlength = unset
        ..tlength = unset
        ..prebuf = unset
        ..minreq = unset
        ..fragsize = sizeOf<Float>();

      // DONT_MOVE: the meter is of the source the page names; if that source
      // goes away the stream should die with it rather than be moved onto
      // another device and meter that under the old name.
      final ret = _connectRecord(
          stream,
          sourceName.toNativeUtf8(allocator: a).cast(),
          pAttr,
          PA_STREAM_PEAK_DETECT | PA_STREAM_ADJUST_LATENCY | PA_STREAM_DONT_MOVE);

      if (ret < 0) {
        _pa.pa_stream_unref(stream);
        _inst!.port.send(_Reply(id));
        return;
      }

      _inst!.levelStream = stream;
      _inst!.port.send(_Reply(id));
    });
  }

  static void _onStreamRead(
      Pointer<pa_stream> stream, int nbytes, Pointer<Void> ud) {
    if (_inst == null) return;

    final ppData = calloc<Pointer<Void>>();
    final pNbytes = calloc<Size>();

    // Drain everything queued: a late turn of the driver can find several
    // readings waiting, and only the loudest of them is worth a frame.
    var level = -1.0;
    while (_pa.pa_stream_readable_size(stream) > 0) {
      if (_pa.pa_stream_peek(stream, ppData, pNbytes) < 0) break;
      final byteCount = pNbytes.value;
      if (byteCount == 0) break; // nothing buffered after all; nothing to drop
      final dataPtr = ppData.value;
      // A null pointer with a length is a hole: dropped, not read.
      if (dataPtr.address != 0) {
        final samples =
            dataPtr.cast<Float>().asTypedList(byteCount ~/ sizeOf<Float>());
        for (final v in samples) {
          final peak = v.abs();
          if (peak > level) level = peak;
        }
      }
      _pa.pa_stream_drop(stream);
    }

    calloc.free(ppData);
    calloc.free(pNbytes);

    if (level < 0) return;
    _inst!.port.send(_LevelEvent(level.clamp(0.0, 1.0)));
  }

  static void _stopLevelMeter(int id) {
    final stream = _inst?.levelStream;
    if (stream != null && stream.address != 0) {
      _pa.pa_stream_disconnect(stream);
      _pa.pa_stream_unref(stream);
      _inst!.levelStream = nullptr;
    }
    _inst?.port.send(_Reply(id));
  }

  // ---------------------------------------------------------------------------
  // Dispose
  // ---------------------------------------------------------------------------

  static void _dispose() {
    final inst = _inst;
    if (inst == null) return;
    _inst = null;
    if (inst.levelStream.address != 0) {
      _pa.pa_stream_disconnect(inst.levelStream);
      _pa.pa_stream_unref(inst.levelStream);
    }
    _pa.pa_context_disconnect(inst.ctx);
    _pa.pa_context_unref(inst.ctx);
    _pa.pa_mainloop_free(inst.loop);
    Isolate.current.kill(priority: Isolate.immediate);
  }
}

// ---------------------------------------------------------------------------
// PulseClient — public API, lives in the main isolate
// ---------------------------------------------------------------------------

class PulseClient {
  PulseClient._(this._recv, this._broadcast);

  static PulseClient? _instance;

  final ReceivePort _recv;
  final Stream<dynamic> _broadcast;

  late final SendPort _sendPort;
  int _nextId = 0;
  int get _id => _nextId++;

  final _initCompleter = Completer<void>();
  bool _initStarted = false;

  factory PulseClient() {
    if (_instance != null) return _instance!;
    final recv = ReceivePort();
    final broadcast = recv.asBroadcastStream();
    _instance = PulseClient._(recv, broadcast);
    return _instance!;
  }

  Future<void> initialize() async {
    if (_initCompleter.isCompleted) return;
    if (_initStarted) return _initCompleter.future;
    _initStarted = true;

    _broadcast.listen((msg) {
      if (msg is SendPort) _sendPort = msg;
      if (msg is _ReadyEvent) {
        _loop = Pointer<pa_mainloop>.fromAddress(msg.loopAddress);
        if (!_initCompleter.isCompleted) _initCompleter.complete();
      }
    });

    await Isolate.spawn(_PaIsolate.entry, _recv.sendPort);
    await _initCompleter.future;
  }

  // --- request posting ---

  /// The PA isolate blocks inside `pa_mainloop_poll`, so a message posted to it
  /// is not seen until that poll returns. Waking the mainloop after the send
  /// keeps the poll slice long (cheap at idle) without making requests wait.
  ///
  /// Two limits. `pa_mainloop_wakeup` writes to a pipe with no `pa_io_event`, so
  /// the wake is invisible to `pa_mainloop_dispatch` and only the driver's
  /// (poll > 0, dispatched == 0) rule notices it. And `pa_mainloop_prepare`
  /// drains that pipe before every poll, so a byte written between turns is
  /// swallowed and the request simply waits for the message queue.
  Pointer<pa_mainloop>? _loop;
  late final PulseAudioBindings? _wakeBindings = () {
    try {
      return PulseAudioBindings(DynamicLibrary.open('libpulse.so.0'));
    } catch (_) {
      return null;
    }
  }();

  void _post(Object msg) {
    _sendPort.send(msg);
    final loop = _loop;
    if (loop != null) _wakeBindings?.pa_mainloop_wakeup(loop);
  }

  void dispose() {
    // Drop the pointer before the isolate frees the mainloop, so a late _post
    // cannot wake freed memory.
    _loop = null;
    _sendPort.send(const _Request(-1, _ReqKind.dispose));
    _recv.close();
    _instance = null;
  }

  // --- event streams ---

  Stream<PaSink> get onSinkChanged => _broadcast
      .where((m) => m is _SinkChangedEvent)
      .cast<_SinkChangedEvent>()
      .map((m) => m.sink);

  Stream<int> get onSinkRemoved => _broadcast
      .where((m) => m is _SinkRemovedEvent)
      .cast<_SinkRemovedEvent>()
      .map((m) => m.index);

  Stream<PaSource> get onSourceChanged => _broadcast
      .where((m) => m is _SourceChangedEvent)
      .cast<_SourceChangedEvent>()
      .map((m) => m.source);

  Stream<int> get onSourceRemoved => _broadcast
      .where((m) => m is _SourceRemovedEvent)
      .cast<_SourceRemovedEvent>()
      .map((m) => m.index);

  /// Fires when the default sink and/or source moves — see
  /// [_ServerChangedEvent] for why nothing else reports it.
  Stream<PaServerInfo> get onServerChanged => _broadcast
      .where((m) => m is _ServerChangedEvent)
      .cast<_ServerChangedEvent>()
      .map((m) => m.info);

  /// Fires when the isolate's connection has been rebuilt after the server went
  /// away, and never on the first connection.
  ///
  /// Everything read before it is stale: the sink and source indices belong to
  /// the server that died, and so did the level meter's stream. A consumer
  /// answers by re-running its own start-up seeding. See [_ConnectedEvent] for
  /// why this is not folded into [onServerChanged].
  Stream<void> get onReconnected =>
      _broadcast.where((m) => m is _ConnectedEvent).map((_) {});

  Stream<double> get _levelStream => _broadcast
      .where((m) => m is _LevelEvent)
      .cast<_LevelEvent>()
      .map((m) => m.level);

  // --- helpers ---

  void _assertReady() {
    if (!_initCompleter.isCompleted) {
      throw StateError('PulseClient not initialized');
    }
  }

  /// Posts [kind] to the isolate and completes when its [_Reply] arrives.
  Future<void> _call(_ReqKind kind, [List<Object?> args = const []]) {
    _assertReady();
    final id = _id;
    _post(_Request(id, kind, args));
    return _broadcast
        .firstWhere((m) => m is _Reply && m.id == id)
        .then((_) {});
  }

  /// Posts [kind] to the isolate and completes with its [_Reply]'s payload.
  Future<T> _callFor<T>(_ReqKind kind, [List<Object?> args = const []]) {
    _assertReady();
    final id = _id;
    _post(_Request(id, kind, args));
    return _broadcast
        .firstWhere((m) => m is _Reply && m.id == id)
        .then((m) => (m as _Reply).payload as T);
  }

  // --- server info ---

  Future<PaServerInfo> getServerInfo() => _callFor(_ReqKind.getServerInfo);

  // --- sinks ---

  Future<List<PaSink>> getSinkList() => _callFor(_ReqKind.getSinkList);

  Future<void> setSinkVolume(String name, double vol) =>
      _call(_ReqKind.setSinkVolume, [name, vol]);

  Future<void> setSinkVolumeBalance(
          String name, double vol, double balance, int channelCount) =>
      _call(_ReqKind.setSinkVolumeBalance, [name, vol, balance, channelCount]);

  Future<void> setSinkMute(String name, bool mute) =>
      _call(_ReqKind.setSinkMute, [name, mute]);

  Future<void> setDefaultSink(String name) =>
      _call(_ReqKind.setDefaultSink, [name]);

  // --- sources ---

  Future<List<PaSource>> getSourceList() => _callFor(_ReqKind.getSourceList);

  Future<void> setSourceVolume(String name, double vol) =>
      _call(_ReqKind.setSourceVolume, [name, vol]);

  Future<void> setSourceMute(String name, bool mute) =>
      _call(_ReqKind.setSourceMute, [name, mute]);

  Future<void> setDefaultSource(String name) =>
      _call(_ReqKind.setDefaultSource, [name]);

  // --- sink inputs (per-app) ---

  Future<List<PaSinkInput>> getSinkInputList() =>
      _callFor(_ReqKind.getSinkInputList);

  Future<void> setSinkInputVolume(int idx, double vol) =>
      _call(_ReqKind.setSinkInputVolume, [idx, vol]);

  Future<void> setSinkInputMute(int idx, bool mute) =>
      _call(_ReqKind.setSinkInputMute, [idx, mute]);

  Future<void> moveSinkInput(int inputIdx, String sinkName) =>
      _call(_ReqKind.moveSinkInput, [inputIdx, sinkName]);

  // --- cards & profiles ---

  Future<List<PaCard>> getCardList() => _callFor(_ReqKind.getCardList);

  Future<void> setCardProfile(String cardName, String profileName) =>
      _call(_ReqKind.setCardProfile, [cardName, profileName]);

  // --- modules ---

  Future<List<PaModule>> getModuleList() => _callFor(_ReqKind.getModuleList);

  Future<int> loadModule(String name, String args) =>
      _callFor(_ReqKind.loadModule, [name, args]);

  Future<void> unloadModule(int index) =>
      _call(_ReqKind.unloadModule, [index]);

  // --- level metering ---

  Stream<double> startLevelMeter(String sourceName) {
    _assertReady();
    _post(_Request(_id, _ReqKind.startLevelMeter, [sourceName]));
    // The isolate answers with a _Reply nobody awaits; the stream is returned
    // immediately and levels arrive as _LevelEvent frames on the broadcast.
    return _levelStream;
  }

  void stopLevelMeter() {
    if (!_initCompleter.isCompleted) return;
    _post(_Request(_id, _ReqKind.stopLevelMeter));
  }
}
