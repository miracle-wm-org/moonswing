// Quickshell's service modules, answered from the shell's own stores.
//
// A Quickshell widget reads the battery from `Quickshell.Services.UPower` and
// the playing track from `Quickshell.Services.Mpris`. The shell already keeps
// both — one poller, one bus connection for the machine — so these are views
// of `BatteryStore` and `MprisStore` under Quickshell's names, not a second
// reader of either. The lease is taken when a document first names the
// singleton and given back with the engine.
//
// What is here is what a bar widget reads; a member Quickshell has and this
// does not is `undefined` to the document, which is how QML already treats a
// property it cannot find.

import 'package:flutter/foundation.dart';
import 'package:moonqml/moonqml.dart';
import 'package:moonswing/media/mpris_store.dart';
import 'package:moonswing/modules/battery.dart';

/// `UPowerDeviceState`, as Quickshell numbers it.
const Map<String, int> kUPowerDeviceStates = {
  'Unknown': 0, 'Charging': 1, 'Discharging': 2, 'Empty': 3, //
  'FullyCharged': 4, 'PendingCharge': 5, 'PendingDischarge': 6,
};

/// `MprisPlaybackState`, as Quickshell numbers it.
const Map<String, int> kMprisPlaybackStates = {
  'Stopped': 0, 'Playing': 1, 'Paused': 2, //
};

/// `UPower`: the battery as one display device.
class QmlUPower extends QmlObject {
  QmlUPower(super.engine, this.store) {
    device = QmlObject(engine)
      ..define('percentage', 0.0, kind: PropKind.real, readOnly: true)
      ..define('state', 0, kind: PropKind.integer, readOnly: true)
      ..define('isPresent', false, kind: PropKind.boolean, readOnly: true)
      ..define('ready', false, kind: PropKind.boolean, readOnly: true)
      ..define('isLaptopBattery', false, kind: PropKind.boolean, readOnly: true)
      ..define('type', 2, kind: PropKind.integer, readOnly: true)
      ..define('iconName', 'battery-missing-symbolic',
          kind: PropKind.string, readOnly: true);
    adopt(device);
    define('displayDevice', device, kind: PropKind.object, readOnly: true);
    define('devices', <Object?>[device], kind: PropKind.list, readOnly: true);
    onBattery = define('onBattery', false, kind: PropKind.boolean, readOnly: true);
    store
      ..acquire()
      ..addListener(_read);
    _read();
  }

  final BatteryStore store;
  late final QmlObject device;
  late final Prop onBattery;

  void _read() {
    final reading = store.reading;
    final present = store.hasBattery && reading != null;
    engine.batch(() {
      void set(String name, Object? value) => device.props[name]!.store(value);
      set('isPresent', present);
      set('ready', present);
      set('isLaptopBattery', present);
      if (reading == null) {
        onBattery.store(false);
        return;
      }
      final level = reading.capacity.clamp(0, 100);
      set('percentage', level / 100);
      set(
          'state',
          reading.charging
              ? (level >= 100 ? 4 : 1)
              : (level <= 0 ? 3 : 2));
      // The freedesktop battery names: a level in tens, and whether it is
      // filling.
      final step = (level / 10).round() * 10;
      set(
          'iconName',
          'battery-level-$step${reading.charging ? '-charging' : ''}'
              '-symbolic');
      onBattery.store(!reading.charging);
    });
  }

  @override
  void onDestroy() {
    store
      ..removeListener(_read)
      ..release();
  }
}

/// One MPRIS player under Quickshell's names.
class QmlMprisPlayer extends QmlObject {
  QmlMprisPlayer(super.engine, this.store, this.busName) {
    for (final name in const [
      'identity', 'trackTitle', 'trackArtist', 'trackAlbum', 'trackArtUrl', //
      'dbusName',
    ]) {
      define(name, '', kind: PropKind.string, readOnly: true);
    }
    for (final name in const [
      'isPlaying', 'canPlay', 'canPause', 'canGoNext', 'canGoPrevious', //
      'canControl', 'canTogglePlaying', 'lengthSupported', 'positionSupported',
    ]) {
      define(name, false, kind: PropKind.boolean, readOnly: true);
    }
    define('playbackState', 0, kind: PropKind.integer, readOnly: true);
    define('length', 0.0, kind: PropKind.real, readOnly: true);
    define('position', 0.0, kind: PropKind.real, readOnly: true);
    props['dbusName']!.store(busName);
    // The store's controls go to the player it has chosen as active, so
    // only that one answers them — it is also the first in the list.
    void control(String name, Future<void> Function() act) =>
        method(name, (_) {
          if (store.active?.busName == busName) act();
          return undefined;
        });
    control('togglePlaying', store.playPause);
    control('play', store.playPause);
    control('pause', store.playPause);
    control('next', store.next);
    control('previous', store.previous);
    control('stop', store.stop);
  }

  final MprisStore store;
  final String busName;

  void read(MprisPlayer player) {
    void set(String name, Object? value) => props[name]!.store(value);
    set('identity', player.identity);
    set('trackTitle', player.title);
    set('trackArtist', player.artist);
    set('trackAlbum', player.album);
    set('trackArtUrl', player.artUrl);
    final playing = player.status == MprisPlaybackStatus.playing;
    set('isPlaying', playing);
    set(
        'playbackState',
        playing
            ? 1
            : (player.status == MprisPlaybackStatus.paused ? 2 : 0));
    set('canPlay', player.canPlay);
    set('canPause', player.canPause);
    set('canGoNext', player.canGoNext);
    set('canGoPrevious', player.canGoPrevious);
    set('canControl', player.canControl);
    set('canTogglePlaying', player.canPlay || player.canPause);
    final length = player.length;
    set('lengthSupported', length != null);
    set('length', (length?.inMilliseconds ?? 0) / 1000);
    set('positionSupported', player.positionAt != null);
    set('position', player.position.inMilliseconds / 1000);
  }
}

/// `Mpris`: the players on the session bus, as `Mpris.players.values`.
class QmlMpris extends QmlObject {
  QmlMpris(super.engine, this.store) {
    final model = QmlObject(engine);
    values = model.define('values', <Object?>[], kind: PropKind.list, readOnly: true);
    adopt(model);
    define('players', model, kind: PropKind.object, readOnly: true);
    store
      ..acquire()
      ..addListener(_read);
    _read();
  }

  final MprisStore store;
  late final Prop values;
  final Map<String, QmlMprisPlayer> _players = {};

  void _read() {
    engine.batch(() {
      final seen = <String>{};
      // The active player first: a widget that shows one shows `values[0]`.
      final ordered = [
        ?store.active,
        for (final p in store.players)
          if (!identical(p, store.active)) p,
      ];
      final list = <Object?>[];
      for (final player in ordered) {
        seen.add(player.busName);
        final object = _players[player.busName] ??=
            QmlMprisPlayer(engine, store, player.busName);
        object.read(player);
        list.add(object);
      }
      for (final gone in _players.keys.where((k) => !seen.contains(k)).toList()) {
        _players.remove(gone)!.destroy();
      }
      final current = values.peek as List;
      if (!listEquals(current, list)) values.store(list);
    });
  }

  @override
  void onDestroy() {
    store
      ..removeListener(_read)
      ..release();
    for (final p in _players.values) {
      p.destroy();
    }
    _players.clear();
  }
}

/// Registers the service modules the shell can answer. The stores default
/// to the shell's own; a test passes offline ones.
void registerQuickshellServices(
  QmlEngine engine, {
  BatteryStore? battery,
  MprisStore? mpris,
}) {
  engine.registerTypes('Quickshell.Services.UPower', [
    QmlTypeInfo('UPower',
        singleton: (e) => QmlUPower(e, battery ?? BatteryStore.instance)),
    QmlTypeInfo('UPowerDeviceState', enums: kUPowerDeviceStates),
    QmlTypeInfo('UPowerDeviceType', enums: const {
      'Unknown': 0, 'LinePower': 1, 'Battery': 2, 'Ups': 3, //
    }),
  ]);
  engine.registerTypes('Quickshell.Services.Mpris', [
    QmlTypeInfo('Mpris',
        singleton: (e) => QmlMpris(e, mpris ?? MprisStore.instance)),
    QmlTypeInfo('MprisPlaybackState', enums: kMprisPlaybackStates),
  ]);
}
