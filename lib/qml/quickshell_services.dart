// Quickshell's service modules, answered from the shell's own stores.
//
// A Quickshell widget reads the battery from `Quickshell.Services.UPower`,
// the playing track from `Quickshell.Services.Mpris`, the volume from
// `Quickshell.Services.Pipewire`, the workspaces from `Quickshell.Hyprland`.
// The shell already keeps all of it — one poller, one bus connection for the
// machine — so each is a view of the store the shell's own modules read,
// under Quickshell's names, and never a second reader. The lease is taken
// when a document first names the singleton and given back with the engine.
//
// This file is UPower, Mpris and the registration of all of them; the rest
// are beside it: `qml_audio.dart` (Pipewire), `qml_tray.dart` (SystemTray,
// Notifications), `qml_compositor.dart` (I3, Hyprland, Wayland's toplevels)
// and `qml_radios.dart` (Bluetooth, Networking).
//
// What is here is what a bar widget reads; a member Quickshell has and this
// does not is `undefined` to the document, which is how QML already treats a
// property it cannot find.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:moonqml/moonqml.dart';
import 'package:moonswing/media/mpris_store.dart';
import 'package:moonswing/modules/battery.dart';
import 'package:moonswing/notification_service.dart';
import 'package:moonswing/qml/qml_audio.dart';
import 'package:moonswing/qml/qml_compositor.dart';
import 'package:moonswing/qml/qml_radios.dart';
import 'package:moonswing/qml/qml_service_kit.dart';
import 'package:moonswing/qml/qml_tray.dart';
import 'package:moonswing/quick_panel/audio_devices_store.dart';
import 'package:moonswing/quick_panel/bluetooth_store.dart';
import 'package:moonswing/quick_panel/wifi_store.dart';
import 'package:moonswing/status_notifier_service.dart';
import 'package:moonswing_core/network/network_status.dart';
import 'package:moonswing_core/power_profile/power_profile_store.dart';
import 'package:moonswing_core/power_profile/power_profiles_client.dart';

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

/// `PowerProfiles`, beside `UPower` in the same module: the power mode,
/// which a document may read and set.
class QmlPowerProfiles extends QmlObject with HostSynced {
  QmlPowerProfiles(super.engine, this.store) {
    writable('profile', 1, kind: PropKind.integer, written: (v) {
      final index = toInt(v).clamp(0, _ids.length - 1);
      store.setProfile(_ids[index]);
    });
    define('hasPerformanceProfile', false,
        kind: PropKind.boolean, readOnly: true);
    define('degradationReason', 0, kind: PropKind.integer, readOnly: true);
    define('holds', <Object?>[], kind: PropKind.list, readOnly: true);
    store
      ..acquire()
      ..addListener(_read);
    _read();
  }

  /// `PowerProfile`'s members, in Quickshell's order.
  static const _ids = [
    PowerProfileId.powerSaver,
    PowerProfileId.balanced,
    PowerProfileId.performance,
  ];

  final PowerProfileStore store;

  void _read() {
    if (isDestroyed) return;
    final state = store.state;
    if (state == null) return;
    sync(() {
      final index = _ids.indexOf(state.active);
      props['profile']!.store(index < 0 ? 1 : index);
      props['hasPerformanceProfile']!
          .store(state.profile(PowerProfileId.performance) != null);
      props['degradationReason']!.store(state.degraded.isEmpty ? 0 : 1);
    });
  }

  @override
  void onDestroy() {
    store
      ..removeListener(_read)
      ..release();
  }
}

/// The stores the bridges read. Each defaults to the shell's own, asked for
/// only when a document first names the service, so a test names the few it
/// drives and the rest are never touched.
class QmlServiceStores {
  const QmlServiceStores({
    this.battery,
    this.mpris,
    this.power,
    this.audio,
    this.tray,
    this.notifications,
    this.bluetooth,
    this.wifi,
    this.network,
    this.compositor,
    this.windows,
    this.present,
  });

  final BatteryStore? battery;
  final MprisStore? mpris;
  final PowerProfileStore? power;
  final AudioDevicesStore? audio;
  final TrayStore? tray;
  final NotificationStore? notifications;
  final BluetoothStore? bluetooth;
  final WifiStore? wifi;
  final NetworkStatusStore? network;

  /// The window manager; with none, the workspace lists are empty.
  final QmlCompositor? compositor;
  final QmlWindows? windows;

  /// Opens a menu from the module the pointer is on.
  final QmlPresent? present;
}

/// A window manager that is not there: a shell started with none to ask.
class _NoCompositor extends ChangeNotifier implements QmlCompositor {
  @override
  bool get available => false;

  @override
  String? get unsupportedReason => null;

  @override
  Stream<void> get changes => const Stream.empty();

  @override
  Future<List<QmlWorkspaceInfo>> workspaces() async => const [];

  @override
  Future<void> command(String command) async {}
}

/// Registers every Quickshell service module the shell answers.
void registerQuickshellServices(QmlEngine engine,
    [QmlServiceStores stores = const QmlServiceStores()]) {
  engine.registerTypes('Quickshell.Services.UPower', [
    QmlTypeInfo('UPower',
        singleton: (e) => QmlUPower(e, stores.battery ?? BatteryStore.instance)),
    QmlTypeInfo('UPowerDeviceState', enums: kUPowerDeviceStates),
    QmlTypeInfo('UPowerDeviceType', enums: const {
      'Unknown': 0, 'LinePower': 1, 'Battery': 2, 'Ups': 3, //
    }),
    QmlTypeInfo('PowerProfiles',
        singleton: (e) =>
            QmlPowerProfiles(e, stores.power ?? PowerProfileStore.instance)),
    QmlTypeInfo('PowerProfile',
        enums: const {'PowerSaver': 0, 'Balanced': 1, 'Performance': 2}),
    QmlTypeInfo('PerformanceDegradationReason',
        enums: const {'None': 0, 'LapDetected': 1, 'HighTemperature': 2}),
  ]);
  engine.registerTypes('Quickshell.Services.Mpris', [
    QmlTypeInfo('Mpris',
        singleton: (e) => QmlMpris(e, stores.mpris ?? MprisStore.instance)),
    QmlTypeInfo('MprisPlaybackState', enums: kMprisPlaybackStates),
    QmlTypeInfo('MprisLoopState',
        enums: const {'None': 0, 'Track': 1, 'Playlist': 2}),
  ]);
  registerPipewire(engine, () => stores.audio ?? AudioDevicesStore.instance);
  registerTrayAndNotifications(
    engine,
    tray: () => stores.tray ?? TrayStore.instance,
    notifications: () => stores.notifications ?? NotificationStore.instance,
    present: stores.present ?? (_) {},
  );
  registerRadios(
    engine,
    bluetooth: () => stores.bluetooth ?? BluetoothStore.instance,
    wifi: () => stores.wifi ?? WifiStore.instance,
    network: () => stores.network ?? NetworkStatusStore.instance,
  );
  QmlCompositor? none;
  registerCompositor(
    engine,
    compositor: () => stores.compositor ?? (none ??= _NoCompositor()),
    windows: () => stores.windows ?? ShellWindows(null),
  );
  // Logging somebody in is not a document's to do here: the lock screen is
  // the shell's, and its password goes to a helper process, never to QML.
  engine.registerTypes('Quickshell.Services.Pam', [
    QmlTypeInfo('PamContext',
        create: (e) => inertWith(e, const ['start', 'respond', 'abort'])),
    QmlTypeInfo('PamResult', enums: const {
      'Success': 0, 'Failed': 1, 'Error': 2, 'MaxTries': 3, //
    }),
    QmlTypeInfo('PamError', enums: const {
      'StartFailed': 1, 'TryAuthFailed': 2, 'InternalError': 3, //
    }),
  ]);
  engine.registerTypes('Quickshell.Services.Greetd', [
    QmlTypeInfo('Greetd',
        singleton: (e) => inertWith(
            e, const ['createSession', 'respond', 'cancelSession', 'launch'])),
    QmlTypeInfo('GreetdState', enums: const {
      'Inactive': 0, 'Authenticating': 1, 'ReadyToLaunch': 2, 'Launching': 3, //
      'Launched': 4,
    }),
  ]);
  // A tray item's menu is opened whole by `SystemTrayItem.display`; the
  // pieces a document would build one from have nothing behind them.
  engine.registerTypes('Quickshell.DBusMenu', [
    for (final name in const ['QsMenuOpener', 'QsMenuAnchor', 'QsMenuHandle'])
      QmlTypeInfo(name,
          create: (e) => inertWith(e, const ['open', 'close'])),
    QmlTypeInfo('QsMenuButtonType',
        enums: const {'None': 0, 'CheckBox': 1, 'RadioButton': 2}),
  ]);
}
