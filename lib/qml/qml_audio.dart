// `Quickshell.Services.Pipewire`, answered from `AudioDevicesStore`.
//
// The shell talks to the sound server through PulseAudio's protocol, which
// PipeWire serves too; a Quickshell widget asks PipeWire by name. So the
// sinks and sources the store already lists are shown as `PwNode`s, and a
// document's `sink.audio.volume = 0.4` is the store's `setVolume`.

import 'package:moonqml/moonqml.dart';
import 'package:moonswing/qml/qml_service_kit.dart';
import 'package:moonswing/quick_panel/audio_devices_store.dart';

class QmlPwAudio extends QmlObject with HostSynced {
  QmlPwAudio(super.engine, this._owner) {
    volume = writable('volume', 0.0, kind: PropKind.real, written: (v) {
      _owner._setVolume(toDouble(v));
    });
    muted = writable('muted', false, kind: PropKind.boolean, written: (v) {
      _owner._setMuted(toBool(v));
    });
    volumes = define('volumes', <Object?>[0.0, 0.0],
        kind: PropKind.list, readOnly: true);
    define('channels', <Object?>[], kind: PropKind.list, readOnly: true);
  }

  final QmlPwNode _owner;
  late final Prop volume, muted, volumes;
}

class QmlPwNode extends QmlObject {
  QmlPwNode(super.engine, this._service, this.direction, this.deviceName) {
    define('id', 0, kind: PropKind.integer, readOnly: true);
    define('name', deviceName, kind: PropKind.string, readOnly: true);
    description = define('description', '', kind: PropKind.string, readOnly: true);
    nickname = define('nickname', '', kind: PropKind.string, readOnly: true);
    define('isSink', direction == AudioDirection.output,
        kind: PropKind.boolean, readOnly: true);
    define('isStream', false, kind: PropKind.boolean, readOnly: true);
    define('ready', true, kind: PropKind.boolean, readOnly: true);
    define('properties', <String, Object?>{}, readOnly: true);
    audio = QmlPwAudio(engine, this);
    adopt(audio);
    define('audio', audio, kind: PropKind.object, readOnly: true);
  }

  final QmlPipewire _service;
  final AudioDirection direction;
  final String deviceName;
  late final Prop description, nickname;
  late final QmlPwAudio audio;

  void read(AudioDevice device) {
    props['id']!.store(device.index);
    description.store(device.description);
    nickname.store(device.label);
    audio.sync(() {
      audio.volume.store(device.volume);
      audio.muted.store(device.muted);
      audio.volumes.store(<Object?>[device.volume, device.volume]);
    });
  }

  bool get _isDefault => _service.store.defaultName(direction) == deviceName;

  void _setVolume(double value) {
    if (_isDefault) {
      _service.store.setVolume(direction, value);
    } else {
      _service._onlyDefault();
    }
  }

  void _setMuted(bool value) {
    if (_isDefault) {
      _service.store.setMuted(direction, value);
    } else {
      _service._onlyDefault();
    }
  }
}

class QmlPipewire extends QmlObject {
  QmlPipewire(super.engine, this.store) {
    sink = define('defaultAudioSink', null, kind: PropKind.object, readOnly: true);
    source =
        define('defaultAudioSource', null, kind: PropKind.object, readOnly: true);
    // A document may also choose the default by assigning one.
    props['preferredDefaultAudioSink'] = sink;
    props['preferredDefaultAudioSource'] = source;
    nodes = QmlObjectModel(engine);
    adopt(nodes);
    define('nodes', nodes, kind: PropKind.object, readOnly: true);
    define('links', QmlObjectModel(engine), kind: PropKind.object, readOnly: true);
    define('linkGroups', QmlObjectModel(engine),
        kind: PropKind.object, readOnly: true);
    ready = define('ready', false, kind: PropKind.boolean, readOnly: true);
    store
      ..acquire()
      ..addListener(_read);
    _read();
  }

  final AudioDevicesStore store;
  late final Prop sink, source, ready;
  late final QmlObjectModel nodes;
  final KeyedObjects<(AudioDirection, String), QmlPwNode> _nodes = KeyedObjects();

  void _onlyDefault() => engine.warnOnce(
      'Pipewire: only the default output and input can be changed from here');

  void _read() {
    engine.batch(() {
      final devices = <((AudioDirection, String), AudioDevice)>[
        for (final direction in AudioDirection.values)
          for (final device in store.devices(direction))
            ((direction, device.name), device),
      ];
      final objects = _nodes.reconcile(
          devices.map((d) => d.$1),
          (key) => QmlPwNode(engine, this, key.$1, key.$2));
      for (var i = 0; i < devices.length; i++) {
        objects[i].read(devices[i].$2);
      }
      nodes.setAll(List<Object?>.of(objects));
      sink.store(
          _nodes[(AudioDirection.output, store.defaultName(AudioDirection.output))]);
      source.store(
          _nodes[(AudioDirection.input, store.defaultName(AudioDirection.input))]);
      ready.store(store.status == AudioDevicesStatus.ready);
    });
  }

  @override
  void onDestroy() {
    store
      ..removeListener(_read)
      ..release();
    _nodes.clear();
  }
}

void registerPipewire(QmlEngine engine, AudioDevicesStore Function() store) {
  engine.registerTypes('Quickshell.Services.Pipewire', [
    QmlTypeInfo('Pipewire', singleton: (e) => QmlPipewire(e, store())),
    // A real PipeWire node has to be bound before it reports; these always
    // do, so the trackers have nothing to track.
    QmlTypeInfo('PwObjectTracker', create: InertObject.new),
    QmlTypeInfo('PwNodeLinkTracker', create: InertObject.new),
    QmlTypeInfo('PwNodeType', enums: const {
      'Untracked': 0, 'Audio': 1, 'Video': 2, 'Stream': 4, 'Source': 8, //
      'Sink': 16, 'AudioSink': 17, 'AudioSource': 9, 'AudioOutStream': 13,
      'AudioInStream': 21,
    }),
    QmlTypeInfo('PwAudioChannel', enums: const {
      'Unknown': 0, 'Mono': 2, 'FrontLeft': 3, 'FrontRight': 4, //
    }),
  ]);
}
