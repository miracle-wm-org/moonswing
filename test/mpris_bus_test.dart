// The MPRIS store over a real bus — an in-process `DBusServer` — with players
// that behave as the ones on a desktop do. `mpris_store_test.dart` seeds an
// offline store and so cannot see any of this: which message is read, in what
// order, and what a player that will not answer costs.

import 'dart:async';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonswing/media/mpris_store.dart';

/// A player's `/org/mpris/MediaPlayer2`, answering `GetAll` the way GDBus does
/// for Firefox and Rhythmbox alike.
class _FakePlayer extends DBusObject {
  _FakePlayer({this.status = 'Stopped', this.title = ''})
      : super(DBusObjectPath(kMprisPath));

  String status;
  String title;

  /// What the bus answers instead, when it will not let the caller through.
  DBusMethodErrorResponse? refusal;

  DBusValue get _metadata => DBusDict.stringVariant({
        'mpris:trackid': DBusObjectPath('/org/mpris/MediaPlayer2/firefox'),
        'xesam:title': DBusString(title),
        'xesam:album': const DBusString(''),
        'xesam:artist': DBusArray.string(const ['']),
        'mpris:length': const DBusInt64(120000000),
      });

  @override
  Future<DBusMethodResponse> getAllProperties(String interface) async {
    final refusal = this.refusal;
    if (refusal != null) return refusal;
    if (interface != kMprisPlayerInterface) {
      return DBusGetAllPropertiesResponse(const {});
    }
    // Firefox 162's answer, key for key.
    return DBusGetAllPropertiesResponse({
      'PlaybackStatus': DBusString(status),
      'Rate': const DBusDouble(1),
      'Metadata': _metadata,
      'Volume': const DBusDouble(1),
      'Position': const DBusInt64(0),
      'CanGoNext': const DBusBoolean(false),
      'CanGoPrevious': const DBusBoolean(false),
      'CanPlay': const DBusBoolean(true),
      'CanPause': const DBusBoolean(true),
      'CanSeek': const DBusBoolean(true),
      'CanControl': const DBusBoolean(true),
    });
  }

  Future<void> say({String? status, String? title}) {
    this.status = status ?? this.status;
    this.title = title ?? this.title;
    return emitPropertiesChanged(kMprisPlayerInterface, changedProperties: {
      if (status != null) 'PlaybackStatus': DBusString(status),
      if (title != null) 'Metadata': _metadata,
    });
  }
}

void main() {
  const firefox = '${kMprisPrefix}firefox.instance_1_23';
  const rhythmbox = '${kMprisPrefix}rhythmbox';

  late Directory dir;
  late DBusServer bus;
  late DBusAddress address;
  late MprisStore store;
  final clients = <DBusClient>[];

  /// A player's own connection, with [player] exported and [name] not yet
  /// taken — a browser exports first and asks for the name afterwards.
  Future<DBusClient> connect(_FakePlayer? player) async {
    final client = DBusClient(address);
    clients.add(client);
    if (player != null) await client.registerObject(player);
    return client;
  }

  Future<void> until(bool Function() test, {String? reason}) async {
    final limit = DateTime.now().add(const Duration(seconds: 5));
    while (!test()) {
      if (DateTime.now().isAfter(limit)) fail(reason ?? 'never happened');
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  /// Long enough for anything already on the bus to have been read.
  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 100));

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('mpris_bus');
    bus = DBusServer();
    address =
        await bus.listenAddress(DBusAddress.unix(path: '${dir.path}/bus'));
    store = MprisStore.onBus(() => DBusClient(address));
  });

  tearDown(() async {
    store.dispose();
    for (final client in clients) {
      await client.close();
    }
    clients.clear();
    await bus.close();
    await dir.delete(recursive: true);
  });

  test('a player already playing when the first lease is taken', () async {
    final player = _FakePlayer(status: 'Playing', title: 'A song');
    await (await connect(player)).requestName(rhythmbox);

    store.acquire();
    await until(() => store.active != null);

    expect(store.active!.busName, rhythmbox);
    expect(store.active!.isPlaying, isTrue);
    expect(store.active!.displayText, 'A song');
    expect(store.refused, isEmpty);
  });

  // What Firefox does as a YouTube tab starts: the name is taken with the
  // status already `Playing`, and the metadata follows in a change of its own
  // before anybody could have asked.
  test('a browser that takes its name while the store is running', () async {
    store.acquire();
    await settle();
    expect(store.active, isNull);

    final player = _FakePlayer(status: 'Playing', title: 'Watch - YouTube');
    final client = await connect(player);
    unawaited(client.requestName(firefox));
    unawaited(player.say(title: 'A video - YouTube'));

    await until(() => store.active?.title == 'A video - YouTube');
    expect(store.active!.busName, firefox);
    expect(store.active!.identity, 'firefox');
    expect(store.active!.isPlaying, isTrue);
    expect(store.active!.canControl, isTrue);
    expect(store.active!.length, const Duration(minutes: 2));
  });

  test('pausing, resuming and closing the tab are all followed', () async {
    store.acquire();
    final player = _FakePlayer(status: 'Playing', title: 'A video');
    final client = await connect(player);
    await client.requestName(firefox);
    await until(() => store.active?.isPlaying ?? false);

    await player.say(status: 'Paused');
    await until(() => store.active?.status == MprisPlaybackStatus.paused);

    await player.say(status: 'Playing');
    await until(() => store.active?.isPlaying ?? false);

    await client.releaseName(firefox);
    await until(() => store.active == null);
    expect(store.players, isEmpty);
  });

  test('a browser takes over from a paused player, and hands back', () async {
    final music = _FakePlayer(status: 'Paused', title: 'A song');
    await (await connect(music)).requestName(rhythmbox);
    store.acquire();
    await until(() => store.active?.busName == rhythmbox);

    final video = _FakePlayer(status: 'Playing', title: 'A video');
    final browser = await connect(video);
    await browser.requestName(firefox);
    await until(() => store.active?.busName == firefox);

    await browser.releaseName(firefox);
    await until(() => store.active?.busName == rhythmbox);
  });

  group('a player that cannot be read', () {
    // dbus-daemon's answer on behalf of a strictly confined snap, to a caller
    // AppArmor does not label `unconfined`.
    const denial = 'An AppArmor policy prevents this sender from sending this '
        'message to this recipient';

    test('is recorded with the reason the bus gave, and never shown',
        () async {
      store.acquire();
      final player = _FakePlayer(status: 'Playing', title: 'A video')
        ..refusal = DBusMethodErrorResponse.accessDenied(denial);
      final client = await connect(player);
      await client.requestName(firefox);

      await until(() => store.refused.isNotEmpty,
          reason: 'a refusal was dropped without a word');
      expect(store.refused[firefox], contains('AccessDenied'));
      expect(store.refused[firefox], contains(denial));
      expect(store.active, isNull);
      expect(store.players, isEmpty);

      // Once per player, not once per attempt.
      var notified = 0;
      store.addListener(() => notified++);
      await settle();
      expect(notified, 0);

      await client.releaseName(firefox);
      await until(() => store.refused.isEmpty);
    });

    test('costs nobody else their place', () async {
      final refused = _FakePlayer(status: 'Playing')
        ..refusal = DBusMethodErrorResponse.accessDenied(denial);
      await (await connect(refused)).requestName(firefox);
      final music = _FakePlayer(status: 'Playing', title: 'A song');
      await (await connect(music)).requestName(rhythmbox);

      store.acquire();
      await until(() => store.active != null);
      expect(store.active!.busName, rhythmbox);
      await until(() => store.refused.containsKey(firefox));
    });

    // Some players take the name first and export the object afterwards; the
    // read lands in between and is answered `UnknownObject`.
    test('is read on the first change it reports, once it answers', () async {
      store.acquire();
      final client = await connect(null);
      await client.requestName(firefox);
      await until(() => store.refused.containsKey(firefox));
      expect(store.active, isNull);

      final player = _FakePlayer(status: 'Stopped', title: 'A video');
      await client.registerObject(player);
      await player.say(status: 'Playing');

      await until(() => store.active?.isPlaying ?? false);
      expect(store.active!.title, 'A video');
      expect(store.refused, isEmpty);
    });
  });
}
