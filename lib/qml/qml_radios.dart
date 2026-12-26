// `Quickshell.Bluetooth` and `Quickshell.Networking`, answered from the
// stores behind the quick settings panel: the adapter and its paired
// devices, the Wi-Fi radio and the networks in range.
//
// A switch a document flips is the store's own setter, so it is the same
// switch the panel has — and a failure is the store's to show.

import 'package:moonqml/moonqml.dart';
import 'package:moonsettings/settings/bluetooth.dart' show BluetoothDevice;
import 'package:moonswing/qml/qml_service_kit.dart';
import 'package:moonswing/quick_panel/bluetooth_store.dart';
import 'package:moonswing/quick_panel/wifi_store.dart';
import 'package:moonswing_core/network/network_status.dart';

class _BluetoothDevice extends QmlObject with HostSynced {
  _BluetoothDevice(super.engine, this.store, this.address) {
    for (final name in const ['name', 'deviceName', 'icon']) {
      define(name, '', kind: PropKind.string, readOnly: true);
    }
    define('address', address, kind: PropKind.string, readOnly: true);
    writable('connected', false, kind: PropKind.boolean, written: (v) {
      final device = _device;
      if (device != null && device.connected != toBool(v)) {
        store.toggleConnection(device);
      }
    });
    for (final name in const ['paired', 'bonded', 'trusted', 'blocked']) {
      define(name, false, kind: PropKind.boolean, readOnly: true);
    }
    define('pairing', false, kind: PropKind.boolean, readOnly: true);
    define('batteryAvailable', false, kind: PropKind.boolean, readOnly: true);
    define('battery', 0.0, kind: PropKind.real, readOnly: true);
    define('state', 0, kind: PropKind.integer, readOnly: true);
    define('adapter', null, kind: PropKind.object, readOnly: true);
    void toggle(bool to) {
      final device = _device;
      if (device != null && device.connected != to) {
        store.toggleConnection(device);
      }
    }

    method('connect', (_) {
      toggle(true);
      return undefined;
    });
    method('disconnect', (_) {
      toggle(false);
      return undefined;
    });
    // Pairing asks for a code on a page of its own: Settings › Bluetooth.
    for (final name in const ['pair', 'cancelPair', 'forget']) {
      method(name, (_) {
        engine.warnOnce('Bluetooth: pairing and forgetting a device are '
            "Settings › Bluetooth's");
        return undefined;
      });
    }
  }

  final BluetoothStore store;
  final String address;
  BluetoothDevice? _device;

  void read(BluetoothDevice device) {
    _device = device;
    sync(() {
      void set(String name, Object? value) => props[name]!.store(value);
      set('name', device.name);
      set('deviceName', device.name);
      set('icon', device.icon ?? '');
      set('connected', device.connected);
      set('paired', device.paired);
      set('bonded', device.paired);
      // BluetoothDeviceState: Disconnected, Connected.
      set('state', device.connected ? 1 : 0);
    });
  }
}

class QmlBluetooth extends QmlObject {
  QmlBluetooth(super.engine, this.store) {
    devices = QmlObjectModel(engine);
    adopt(devices);
    _adapter = _Adapter(engine, store, devices);
    adopt(_adapter);
    defaultAdapter =
        define('defaultAdapter', null, kind: PropKind.object, readOnly: true);
    adapters = QmlObjectModel(engine);
    adopt(adapters);
    define('adapters', adapters, kind: PropKind.object, readOnly: true);
    define('devices', devices, kind: PropKind.object, readOnly: true);
    store
      ..acquire()
      ..addListener(_read);
    _read();
  }

  final BluetoothStore store;
  late final QmlObjectModel devices, adapters;
  late final _Adapter _adapter;
  late final Prop defaultAdapter;
  final KeyedObjects<String, _BluetoothDevice> _devices = KeyedObjects();

  void _read() {
    if (isDestroyed) return;
    engine.batch(() {
      final paired = store.paired;
      final objects = _devices.reconcile(paired.map((d) => d.address),
          (address) => _BluetoothDevice(engine, store, address));
      for (var i = 0; i < paired.length; i++) {
        objects[i].read(paired[i]);
        objects[i].props['adapter']!.store(_adapter);
      }
      devices.setAll(List<Object?>.of(objects));
      _adapter.read();
      final has = store.hasAdapter;
      defaultAdapter.store(has ? _adapter : null);
      adapters.setAll(has ? <Object?>[_adapter] : <Object?>[]);
    });
  }

  @override
  void onDestroy() {
    store
      ..removeListener(_read)
      ..release();
    _devices.clear();
  }
}

class _Adapter extends QmlObject with HostSynced {
  _Adapter(super.engine, this.store, QmlObjectModel devices) {
    writable('enabled', false, kind: PropKind.boolean, written: (v) {
      store.setPowered(toBool(v));
    });
    define('state', 0, kind: PropKind.integer, readOnly: true);
    define('name', '', kind: PropKind.string, readOnly: true);
    define('adapterId', 'hci0', kind: PropKind.string, readOnly: true);
    // Discovery is a scan the panel does not run; the paired devices are
    // what there is.
    define('discovering', false, kind: PropKind.boolean);
    define('discoverable', false, kind: PropKind.boolean);
    define('pairable', false, kind: PropKind.boolean);
    define('devices', devices, kind: PropKind.object, readOnly: true);
  }

  final BluetoothStore store;

  void read() => sync(() {
        props['enabled']!.store(store.powered);
        // BluetoothAdapterState: Disabled, Enabled, Enabling, Disabling.
        props['state']!.store(store.toggling
            ? (store.powered ? 3 : 2)
            : (store.powered ? 1 : 0));
      });
}

// ---------------------------------------------------------------------------
// Networking
// ---------------------------------------------------------------------------

class _WifiNetwork extends QmlObject {
  _WifiNetwork(super.engine, this.store, String name) {
    define('name', name, kind: PropKind.string, readOnly: true);
    props['ssid'] = props['name']!;
    define('signalStrength', 0.0, kind: PropKind.real, readOnly: true);
    for (final key in const ['connected', 'known', 'secured']) {
      define(key, false, kind: PropKind.boolean, readOnly: true);
    }
    define('security', 0, kind: PropKind.integer, readOnly: true);
    method('connect', (_) {
      final network = _network;
      if (network == null) return undefined;
      if (wifiJoinsInPlace(network)) {
        store.connect(network);
      } else {
        // A new secured network needs a password, and a document has no
        // field to ask for one.
        engine.warnOnce('Networking: a network that needs a password is '
            "joined from Settings › Network");
      }
      return undefined;
    });
    for (final key in const ['disconnect', 'forget']) {
      method(key, (_) => undefined);
    }
  }

  final WifiStore store;
  AvailableNetwork? _network;

  void read(AvailableNetwork network) {
    _network = network;
    props['signalStrength']!.store(network.signal / 100);
    props['connected']!.store(network.isConnected);
    props['known']!.store(network.savedConnectionPath != null);
    props['secured']!.store(network.secured);
    props['security']!.store(network.secured ? 1 : 0);
  }
}

class QmlNetworking extends QmlObject with HostSynced {
  QmlNetworking(super.engine, this.wifi, this.status) {
    writable('wifiEnabled', false, kind: PropKind.boolean, written: (v) {
      wifi.setEnabled(toBool(v));
    });
    define('wifiHardwareEnabled', true, kind: PropKind.boolean, readOnly: true);
    define('backend', 1, kind: PropKind.integer, readOnly: true);
    devices = QmlObjectModel(engine);
    adopt(devices);
    define('devices', devices, kind: PropKind.object, readOnly: true);
    networks = QmlObjectModel(engine);
    device = QmlObject(engine)
      ..define('name', 'wifi', kind: PropKind.string, readOnly: true)
      ..define('address', '', kind: PropKind.string, readOnly: true)
      // DeviceType.Wifi
      ..define('type', 1, kind: PropKind.integer, readOnly: true)
      ..define('connected', false, kind: PropKind.boolean, readOnly: true)
      ..define('state', 0, kind: PropKind.integer, readOnly: true)
      ..define('mode', 0, kind: PropKind.integer, readOnly: true)
      ..define('networks', networks, kind: PropKind.object, readOnly: true);
    // Looking for networks is asked for, not left running.
    device.props['scannerEnabled'] = Prop(device, 'scannerEnabled', false,
        kind: PropKind.boolean, onChanged: () {
      if (device.props['scannerEnabled']!.peekFlag) wifi.scan();
    });
    device.method('disconnect', (_) => undefined);
    adopt(device);
    adopt(networks);
    // What the machine is on now, which a bar shows more often than a list.
    for (final key in const ['activeName', 'activeType', 'activeAddress']) {
      define(key, '', kind: PropKind.string, readOnly: true);
    }
    define('activeSignal', 0.0, kind: PropKind.real, readOnly: true);
    wifi
      ..acquire()
      ..addListener(_read);
    status
      ..acquire()
      ..addListener(_read);
    _read();
  }

  final WifiStore wifi;
  final NetworkStatusStore status;
  late final QmlObjectModel devices, networks;
  late final QmlObject device;
  final KeyedObjects<String, _WifiNetwork> _networks = KeyedObjects();

  void _read() {
    if (isDestroyed) return;
    sync(() {
      final radio = wifi.radio;
      props['wifiEnabled']!.store(radio.enabled);
      props['wifiHardwareEnabled']!.store(radio.hardwareEnabled);
      devices.setAll(radio.hasDevice ? <Object?>[device] : <Object?>[]);
      final info = status.info;
      device.props['connected']!.store(info.type == NetworkType.wifi);
      device.props['state']!.store(info.type == NetworkType.wifi ? 2 : 0);
      props['activeName']!.store(info.name);
      props['activeType']!.store(info.type.name);
      props['activeAddress']!.store(info.ip);
      props['activeSignal']!.store(info.signal / 100);
      // One row a name, the strongest of them: an access point is not a
      // network.
      final byName = <String, AvailableNetwork>{};
      for (final n in wifi.networks ?? const <AvailableNetwork>[]) {
        if (n.type != NetworkType.wifi || n.name.isEmpty) continue;
        final seen = byName[n.name];
        if (seen == null || n.isConnected || n.signal > seen.signal) {
          if (seen == null || !seen.isConnected) byName[n.name] = n;
        }
      }
      final names = byName.keys.toList();
      final objects = _networks.reconcile(
          names, (name) => _WifiNetwork(engine, wifi, name));
      for (var i = 0; i < names.length; i++) {
        objects[i].read(byName[names[i]]!);
      }
      networks.setAll(List<Object?>.of(objects));
    });
  }

  @override
  void onDestroy() {
    wifi
      ..removeListener(_read)
      ..release();
    status
      ..removeListener(_read)
      ..release();
    _networks.clear();
  }
}

void registerRadios(
  QmlEngine engine, {
  required BluetoothStore Function() bluetooth,
  required WifiStore Function() wifi,
  required NetworkStatusStore Function() network,
}) {
  engine.registerTypes('Quickshell.Bluetooth', [
    QmlTypeInfo('Bluetooth', singleton: (e) => QmlBluetooth(e, bluetooth())),
    QmlTypeInfo('BluetoothAdapter'),
    QmlTypeInfo('BluetoothDevice'),
    QmlTypeInfo('BluetoothAdapterState', enums: const {
      'Disabled': 0, 'Enabled': 1, 'Enabling': 2, 'Disabling': 3, 'Blocked': 4, //
    }),
    QmlTypeInfo('BluetoothDeviceState', enums: const {
      'Disconnected': 0, 'Connected': 1, 'Disconnecting': 2, 'Connecting': 3, //
    }),
    QmlTypeInfo('BluetoothPairingState',
        enums: const {'Unpaired': 0, 'Paired': 1, 'Pairing': 2}),
  ]);
  engine.registerTypes('Quickshell.Networking', [
    QmlTypeInfo('Networking',
        singleton: (e) => QmlNetworking(e, wifi(), network())),
    QmlTypeInfo('NetworkDevice'),
    QmlTypeInfo('WifiDevice'),
    QmlTypeInfo('WifiNetwork'),
    QmlTypeInfo('DeviceType',
        enums: const {'None': 0, 'Wifi': 1, 'Ethernet': 2}),
    QmlTypeInfo('DeviceConnectionState', enums: const {
      'Unknown': 0, 'Connecting': 1, 'Connected': 2, 'Disconnecting': 3, //
      'Disconnected': 4,
    }),
    QmlTypeInfo('NetworkBackendType',
        enums: const {'None': 0, 'NetworkManager': 1}),
    QmlTypeInfo('WifiSecurityType', enums: const {'Open': 0, 'Secured': 1}),
  ]);
}
