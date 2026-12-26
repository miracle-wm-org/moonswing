import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonqml/moonqml.dart';
import 'package:moonswing/media/mpris_store.dart';
import 'package:moonswing/modules/battery.dart';
import 'package:moonswing/qml/qml_host.dart';
import 'package:moonswing/qml/qml_module.dart';
import 'package:moonswing/qml/quickshell_services.dart';
import 'package:moonswing/scopes.dart';
import 'package:moonswing_core/theme/theme_config.dart';

Widget _bar(QmlHost host, String key) => Directionality(
      textDirection: TextDirection.ltr,
      child: ThemeScope(
        theme: const ThemeConfig(),
        child: BarScope(
          anchor: 'top',
          thickness: 32,
          child: Align(
            alignment: Alignment.topLeft,
            child: QmlBarModule(moduleKey: key, host: host),
          ),
        ),
      ),
    );

QmlObject _root(WidgetTester tester) => (tester
        .widget<QmlSceneView>(find.byType(QmlSceneView))
        .scene
        .contentItem
        .childItems
        .single);

void main() {
  testWidgets('Quickshell.Services.Mpris is the shell\'s MPRIS store',
      (tester) async {
    final mpris = MprisStore.forTesting();
    final host = QmlHost(
      watch: false,
      fileSystem: MemoryFileSystem({
        '/qml/Media.qml': '''
          import QtQuick
          import Quickshell.Services.Mpris
          Text {
            readonly property var player: Mpris.players.values[0] ?? null
            property int count: Mpris.players.values.length
            property bool playing: player?.playbackState === MprisPlaybackState.Playing
            text: player ? player.trackArtist + " - " + player.trackTitle : ""
            visible: player !== null
          }''',
      }),
      registerServices: (engine) =>
          registerQuickshellServices(engine, mpris: mpris),
    );
    await tester.pumpWidget(_bar(host, 'qml:/qml/Media'));
    final root = _root(tester);
    expect(root.getMember('count'), 0);
    expect(root.getMember('text'), '');

    mpris.seed([
      MprisPlayer(busName: 'org.mpris.MediaPlayer2.a')
        ..title = 'Song'
        ..artist = 'Band'
        ..status = MprisPlaybackStatus.playing,
    ]);
    await tester.pump();
    expect(root.getMember('count'), 1);
    expect(root.getMember('text'), 'Band - Song');
    expect(root.getMember('playing'), true);

    mpris.seed([]);
    await tester.pump();
    expect(root.getMember('count'), 0);
    expect(root.getMember('visible'), false);
    host.dispose();
  });

  testWidgets('Quickshell.Services.UPower is the shell\'s battery store',
      (tester) async {
    final sysfs = Directory.systemTemp.createTempSync('qml_battery');
    addTearDown(() => sysfs.deleteSync(recursive: true));
    final pack = Directory('${sysfs.path}/BAT0')..createSync();
    void write(String name, String value) =>
        File('${pack.path}/$name').writeAsStringSync('$value\n');
    write('type', 'Battery');
    write('status', 'Discharging');
    write('energy_now', '25200000');
    write('energy_full', '60000000');
    final battery = BatteryStore.forTesting(sysfsRoot: sysfs.path);
    addTearDown(battery.dispose);
    final host = QmlHost(
      watch: false,
      fileSystem: MemoryFileSystem({
        '/qml/Battery.qml': '''
          import QtQuick
          import Quickshell.Services.UPower
          Text {
            readonly property var device: UPower.displayDevice
            property bool charging: device.state === UPowerDeviceState.Charging
            visible: device.isLaptopBattery
            text: Math.round(device.percentage * 100) + "%"
          }''',
      }),
      registerServices: (engine) =>
          registerQuickshellServices(engine, battery: battery),
    );
    await tester.pumpWidget(_bar(host, 'qml:/qml/Battery'));
    final root = _root(tester);
    expect(root.getMember('text'), '42%');
    expect(root.getMember('charging'), false);
    expect(root.getMember('visible'), true);
    host.dispose();
  });
}
