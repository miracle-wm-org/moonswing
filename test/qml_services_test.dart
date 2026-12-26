import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonqml/moonqml.dart';
import 'package:moonswing/media/mpris_store.dart';
import 'package:moonswing/modules/battery.dart';
import 'package:moonswing/notification_service.dart';
import 'package:moonswing/qml/qml_compositor.dart';
import 'package:moonswing/qml/qml_host.dart';
import 'package:moonswing/qml/qml_module.dart';
import 'package:moonswing/qml/quickshell_services.dart';
import 'package:moonswing/quick_panel/audio_devices_store.dart';
import 'package:moonswing/quick_panel/bluetooth_store.dart';
import 'package:moonswing/quick_panel/wifi_store.dart';
import 'package:moonswing/scopes.dart';
import 'package:moonswing/status_notifier_service.dart';
import 'package:moonswing/switcher/open_window.dart';
import 'package:moonswing_core/network/network_status.dart';
import 'package:moonswing_core/theme/theme_config.dart';
import 'package:dbus/dbus.dart';

import 'power_profile_fakes.dart';
import 'quick_settings_test.dart'
    show FakeAudioBackend, FakeBluetoothBackend, FakeWifiBackend;

/// A window manager that answers from a list the test edits.
class FakeCompositor extends ChangeNotifier implements QmlCompositor {
  List<QmlWorkspaceInfo> list = const [];
  final List<String> commands = [];
  final StreamController<void> _changes = StreamController.broadcast();
  String? reason;

  @override
  bool available = true;

  @override
  String? get unsupportedReason => reason;

  @override
  Stream<void> get changes => _changes.stream;

  @override
  Future<List<QmlWorkspaceInfo>> workspaces() async => list;

  @override
  Future<void> command(String command) async => commands.add(command);

  void change(List<QmlWorkspaceInfo> to) {
    list = to;
    _changes.add(null);
  }
}

class FakeWindows implements QmlWindows {
  @override
  List<OpenWindow> windows = const [];
  final List<String> activated = [];

  @override
  void start() {}

  @override
  Future<void> activate(OpenWindow window) async =>
      activated.add(window.identifier);
}

/// One QML document on a bar, over the stores a test hands it.
class Bench {
  Bench(String source, QmlServiceStores stores)
      : host = QmlHost(
          watch: false,
          fileSystem: MemoryFileSystem({'/qml/Doc.qml': source}),
          registerServices: (engine) =>
              registerQuickshellServices(engine, stores),
        );

  final QmlHost host;

  Future<QmlObject> pump(WidgetTester tester) async {
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: ThemeScope(
        theme: const ThemeConfig(),
        child: BarScope(
          anchor: 'top',
          thickness: 32,
          child: Align(
            alignment: Alignment.topLeft,
            child: QmlBarModule(moduleKey: 'qml:/qml/Doc', host: host),
          ),
        ),
      ),
    ));
    await tester.pump();
    final view = tester.widget<QmlSceneView>(find.byType(QmlSceneView));
    return view.scene.contentItem.childItems.single;
  }

  List<String> get problems => [
        for (final m in host.messages)
          if (m.level == 'error' || m.level == 'warning') '$m',
      ];
}

void main() {
  testWidgets('Quickshell.Services.Mpris is the shell\'s MPRIS store',
      (tester) async {
    final mpris = MprisStore.forTesting();
    final bench = Bench('''
      import QtQuick
      import Quickshell.Services.Mpris
      Text {
        readonly property var player: Mpris.players.values[0] ?? null
        property int count: Mpris.players.values.length
        property bool playing: player?.playbackState === MprisPlaybackState.Playing
        text: player ? player.trackArtist + " - " + player.trackTitle : ""
        visible: player !== null
      }''', QmlServiceStores(mpris: mpris));
    final root = await bench.pump(tester);
    expect(root.getMember('count'), 0);
    mpris.seed([
      MprisPlayer(busName: 'org.mpris.MediaPlayer2.a')
        ..title = 'Song'
        ..artist = 'Band'
        ..status = MprisPlaybackStatus.playing,
    ]);
    await tester.pump();
    expect(root.getMember('text'), 'Band - Song');
    expect(root.getMember('playing'), true);
    mpris.seed([]);
    await tester.pump();
    expect(root.getMember('visible'), false);
    expect(bench.problems, isEmpty);
    bench.host.dispose();
  });

  testWidgets('Quickshell.Services.UPower is the battery and the power mode',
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
    final profiles = FakePowerProfilesClient();
    final power = fakePowerStore(profiles: profiles);
    final bench = Bench('''
      import QtQuick
      import Quickshell.Services.UPower
      Text {
        readonly property var device: UPower.displayDevice
        property bool charging: device.state === UPowerDeviceState.Charging
        property int mode: PowerProfiles.profile
        property bool fast: PowerProfiles.hasPerformanceProfile
        function saver() { PowerProfiles.profile = PowerProfile.PowerSaver }
        visible: device.isLaptopBattery
        text: Math.round(device.percentage * 100) + "%"
      }''', QmlServiceStores(battery: battery, power: power));
    final root = await bench.pump(tester);
    expect(root.getMember('text'), '42%');
    expect(root.getMember('charging'), false);
    await tester.pump();
    expect(root.getMember('mode'), 1);
    expect(root.getMember('fast'), true);
    root.callMember('saver', []);
    await tester.pump();
    expect(profiles.setProfiles, ['power-saver']);
    expect(bench.problems, isEmpty);
    bench.host.dispose();
    await tester.pump();
  });

  testWidgets('Quickshell.Services.Pipewire reads and sets the default sink',
      (tester) async {
    final backend = FakeAudioBackend();
    final audio = AudioDevicesStore.forTesting(backend);
    final bench = Bench('''
      import QtQuick
      import Quickshell.Services.Pipewire
      Text {
        readonly property var sink: Pipewire.defaultAudioSink
        property int count: Pipewire.nodes.values.length
        property string mic: Pipewire.defaultAudioSource?.name ?? ""
        PwObjectTracker { objects: [parent.sink] }
        text: sink ? Math.round(sink.audio.volume * 100) + (sink.audio.muted ? "m" : "") : "-"
        function louder() { sink.audio.volume = 0.9 }
        function mute() { sink.audio.muted = !sink.audio.muted }
      }''', QmlServiceStores(audio: audio));
    final root = await bench.pump(tester);
    await tester.pump();
    expect(root.getMember('text'), '50');
    expect(root.getMember('mic'), 'mic');
    // Two sinks and the one source that is not a monitor.
    expect(root.getMember('count'), 3);
    root.callMember('louder', []);
    await tester.pump();
    expect(backend.volumes.single, (AudioDirection.output, 'speakers', 0.9));
    expect(root.getMember('text'), '90');
    root.callMember('mute', []);
    await tester.pump();
    expect(backend.mutes.single, (AudioDirection.output, 'speakers', true));
    expect(root.getMember('text'), '90m');
    expect(bench.problems, isEmpty);
    bench.host.dispose();
    await tester.pump();
  });

  testWidgets('Quickshell.Services.SystemTray lists the tray\'s items',
      (tester) async {
    final tray = TrayStore.instance;
    addTearDown(() {
      for (final item in tray.items.toList()) {
        tray.remove(item.busName);
      }
    });
    final bench = Bench('''
      import QtQuick
      import Quickshell.Services.SystemTray
      Row {
        id: row
        property string icons: SystemTray.items.values.map(i => i.icon).join(" ")
        property string titles: ""
        Repeater {
          model: SystemTray.items
          Rectangle { required property var modelData
            width: 16; height: 16
            Component.onCompleted: row.titles += modelData.title + (modelData.hasMenu ? "*" : "") + ";" }
        }
      }''', QmlServiceStores(tray: tray));
    final root = await bench.pump(tester);
    expect(root.getMember('icons'), '');
    tray.upsert(TrayItem(
      busName: ':1.5',
      objectPath: DBusObjectPath('/StatusNotifierItem'),
      id: 'nm',
      title: 'Network',
      status: 'Active',
      iconName: 'network-wireless',
      iconPixmap: null,
      tooltip: '',
      menuPath: DBusObjectPath('/Menu'),
      itemIsMenu: false,
    ));
    await tester.pump();
    expect(root.getMember('icons'), 'image://icon/network-wireless');
    expect(root.getMember('titles'), 'Network*;');
    expect(tester.getSize(find.byType(QmlSceneView)).width, 16);
    tray.remove(':1.5');
    await tester.pump();
    expect(tester.getSize(find.byType(QmlSceneView)).width, 0);
    expect(bench.problems, isEmpty);
    bench.host.dispose();
  });

  testWidgets('Quickshell.Services.Notifications follows the shell\'s list',
      (tester) async {
    final store = NotificationStore.instance;
    addTearDown(() {
      store.resetDaemonState();
      store.dismissAll();
    });
    int post(String summary, {List<String> actions = const []}) =>
        store.addOrReplace(
            NotificationItem(
              id: store.allocateId(),
              appName: 'app',
              summary: summary,
              body: 'body',
              actions: actions,
              expireTimeout: 0,
              arrivedAt: DateTime(2026),
            ),
            chime: false);
    post('old');
    final bench = Bench('''
      import QtQuick
      import Quickshell.Services.Notifications
      Item {
        id: root
        property string arrived: ""
        property int count: server.trackedNotifications.values.length
        property string closed: ""
        function dismissFirst() { server.trackedNotifications.values[0].dismiss() }
        NotificationServer {
          id: server
          bodySupported: true
          onNotification: n => {
            n.tracked = true
            root.arrived += n.summary + "/" + n.actions.length + ";"
            n.closed.connect(() => root.closed += n.summary + ";")
          }
        }
      }''', QmlServiceStores(notifications: store));
    final root = await bench.pump(tester);
    // What was there is listed, and announced to nobody.
    expect(root.getMember('count'), 1);
    expect(root.getMember('arrived'), '');
    final id = post('new', actions: ['default', 'Open']);
    await tester.pump();
    expect(root.getMember('count'), 2);
    expect(root.getMember('arrived'), 'new/1;');
    store.dismiss(id);
    await tester.pump();
    expect(root.getMember('closed'), 'new;');
    root.callMember('dismissFirst', []);
    await tester.pump();
    expect(store.items, isEmpty);
    expect(root.getMember('count'), 0);
    expect(bench.problems, isEmpty);
    bench.host.dispose();
  });

  QmlWorkspaceInfo ws(String name, int num,
          {String output = 'DP-1',
          bool visible = false,
          bool focused = false,
          bool urgent = false}) =>
      QmlWorkspaceInfo(
          name: name,
          num: num,
          output: output,
          visible: visible,
          focused: focused,
          urgent: urgent);

  testWidgets('Quickshell.I3 lists Miracle\'s workspaces and switches them',
      (tester) async {
    final compositor = FakeCompositor()
      ..list = [
        ws('1', 1, visible: true, focused: true),
        ws('2', 2),
        ws('mail', -1, output: 'HDMI-1', visible: true),
      ];
    final bench = Bench('''
      import QtQuick
      import Quickshell.I3
      Row {
        id: row
        property string shown: I3.workspaces.values.map(w => w.name + (w.focused ? "!" : "") + (w.active ? "+" : "")).join(" ")
        property string focused: I3.focusedWorkspace?.name ?? ""
        property string monitors: I3.monitors.values.map(m => m.name + ":" + (m.activeWorkspace?.name ?? "")).join(" ")
        function go(i) { I3.workspaces.values[i].activate() }
        function raw() { I3.dispatch("workspace next") }
        Repeater { model: I3.workspaces
          Rectangle { required property var modelData; width: 10; height: 10 } }
      }''', QmlServiceStores(compositor: compositor));
    final root = await bench.pump(tester);
    await tester.pump();
    expect(root.getMember('shown'), '1!+ 2 mail+');
    expect(root.getMember('focused'), '1');
    expect(root.getMember('monitors'), 'DP-1:1 HDMI-1:mail');
    expect(tester.getSize(find.byType(QmlSceneView)).width, 30);
    root.callMember('go', [1]);
    root.callMember('go', [2]);
    root.callMember('raw', []);
    expect(compositor.commands,
        ['workspace number 2', 'workspace "mail"', 'workspace next']);
    compositor.change([ws('1', 1), ws('2', 2, visible: true, focused: true)]);
    await tester.pump();
    await tester.pump();
    expect(root.getMember('shown'), '1 2!+');
    expect(tester.getSize(find.byType(QmlSceneView)).width, 20);
    expect(bench.problems, isEmpty);
    bench.host.dispose();
  });

  testWidgets('Quickshell.Hyprland is the same workspaces under its names',
      (tester) async {
    final compositor = FakeCompositor()
      ..list = [ws('1', 1, visible: true, focused: true), ws('3', 3, urgent: true)];
    final windows = FakeWindows()
      ..windows = const [
        OpenWindow(identifier: 'b', appId: 'firefox', title: 'Docs'),
        OpenWindow(identifier: 'a', appId: 'foot', title: 'sh'),
      ];
    final bench = Bench('''
      import QtQuick
      import Quickshell
      import Quickshell.Hyprland
      import Quickshell.Wayland
      Item {
        property string ids: Hyprland.workspaces.values.map(w => w.id + (w.urgent ? "u" : "")).join(",")
        property int active: Hyprland.focusedMonitor?.activeWorkspace?.id ?? -1
        property string title: Hyprland.activeToplevel?.title ?? ""
        property string apps: ToplevelManager.toplevels.values.map(t => t.appId + (t.activated ? "*" : "")).join(",")
        property string onScreen: Hyprland.monitorFor(Quickshell.screens[0])?.name ?? ""
        function go(n) { Hyprland.dispatch("workspace " + n) }
        function others() {
          Hyprland.dispatch("workspace e+1"); Hyprland.dispatch("movetoworkspace 4")
          Hyprland.dispatch("killactive"); Hyprland.dispatch("pin")
        }
        function raise() { ToplevelManager.toplevels.values[0].activate() }
      }''', QmlServiceStores(compositor: compositor, windows: windows));
    final root = await bench.pump(tester);
    await tester.pump();
    expect(root.getMember('ids'), '1,3u');
    expect(root.getMember('active'), 1);
    expect(root.getMember('title'), 'Docs');
    expect(root.getMember('apps'), 'foot,firefox*');
    expect(root.getMember('onScreen'), 'DP-1');
    root.callMember('go', [3]);
    root.callMember('others', []);
    root.callMember('raise', []);
    expect(compositor.commands, [
      'workspace number 3',
      'workspace next',
      'move container to workspace number 4',
      'kill',
    ]);
    expect(windows.activated, ['a']);
    // The one dispatcher with no equivalent is named, once.
    expect(bench.problems.single, contains('Hyprland.dispatch("pin")'));
    bench.host.dispose();
  });

  test('Hyprland dispatchers are the i3 command that does the same', () {
    expect(hyprlandToI3('workspace 2'), 'workspace number 2');
    expect(hyprlandToI3('workspace name:web'), 'workspace "web"');
    expect(hyprlandToI3('workspace -1'), 'workspace prev');
    expect(hyprlandToI3('workspace r+1'), 'workspace next');
    expect(hyprlandToI3('workspace previous'), 'workspace back_and_forth');
    expect(hyprlandToI3('movetoworkspacesilent 5,address:0x1'),
        'move container to workspace number 5');
    expect(hyprlandToI3('exec foot -e htop'), 'exec foot -e htop');
    expect(hyprlandToI3('togglefloating'), 'floating toggle');
    expect(hyprlandToI3('fullscreen 1'), 'fullscreen toggle');
    expect(hyprlandToI3('movefocus l'), 'focus left');
    expect(hyprlandToI3('workspace'), isNull);
    expect(hyprlandToI3('togglespecialworkspace magic'), isNull);
  });

  testWidgets('a compositor that is not Miracle is said once, and lists nothing',
      (tester) async {
    final compositor = FakeCompositor()
      ..available = false
      ..reason = 'the window manager is not Miracle WM';
    final bench = Bench('''
      import QtQuick
      import Quickshell.Hyprland
      import Quickshell.I3
      Item { property int n: Hyprland.workspaces.values.length + I3.workspaces.values.length }''',
        QmlServiceStores(compositor: compositor));
    final root = await bench.pump(tester);
    expect(root.getMember('n'), 0);
    expect(bench.problems.length, 2);
    expect(bench.problems.first, contains('not Miracle WM'));
    bench.host.dispose();
  });

  testWidgets('Quickshell.Bluetooth is the adapter and its paired devices',
      (tester) async {
    final backend = FakeBluetoothBackend();
    final bluetooth = BluetoothStore.forTesting(backend);
    final bench = Bench('''
      import QtQuick
      import Quickshell.Bluetooth
      Item {
        property bool on: Bluetooth.defaultAdapter?.enabled ?? false
        property string names: Bluetooth.devices.values.map(d => d.name + (d.connected ? "*" : "")).join(",")
        function off() { Bluetooth.defaultAdapter.enabled = false }
        function toggleFirst() { const d = Bluetooth.devices.values[0]; d.connected = !d.connected }
      }''', QmlServiceStores(bluetooth: bluetooth));
    final root = await bench.pump(tester);
    await tester.pump();
    expect(root.getMember('on'), true);
    // The paired ones: a stranger in range is not listed.
    expect(root.getMember('names'), 'Buds*,Keyboard');
    root.callMember('toggleFirst', []);
    await tester.pump();
    expect(backend.connects.length + backend.disconnects.length, 1);
    root.callMember('off', []);
    await tester.pump();
    expect(backend.poweredCalls, [false]);
    expect(bench.problems, isEmpty);
    bench.host.dispose();
    await tester.pump();
  });

  testWidgets('Quickshell.Networking is the radio and what is in range',
      (tester) async {
    final backend = FakeWifiBackend();
    final wifi = WifiStore.forTesting(backend);
    final network = NetworkStatusStore.forTesting(
        query: () async => const NetworkInfo(
            type: NetworkType.wifi, name: 'home', signal: 70, ip: '10.0.0.2', prefix: 24));
    final bench = Bench('''
      import QtQuick
      import Quickshell.Networking
      Item {
        property bool on: Networking.wifiEnabled
        property string active: Networking.activeName
        readonly property var device: Networking.devices.values[0] ?? null
        property int inRange: device ? device.networks.values.length : -1
        function scan() { device.scannerEnabled = true }
        function off() { Networking.wifiEnabled = false }
      }''', QmlServiceStores(wifi: wifi, network: network));
    final root = await bench.pump(tester);
    await tester.pump();
    expect(root.getMember('on'), backend.radio.enabled);
    expect(root.getMember('active'), 'home');
    expect(root.getMember('inRange'), 0);
    root.callMember('scan', []);
    await tester.pump();
    await tester.pump();
    expect(backend.scans, 1);
    expect(root.getMember('inRange'), greaterThan(0));
    root.callMember('off', []);
    await tester.pump();
    expect(backend.enabledCalls, [false]);
    expect(bench.problems, isEmpty);
    bench.host.dispose();
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('what the shell does not stand behind still loads',
      (tester) async {
    final bench = Bench('''
      import QtQuick
      import Quickshell.Services.Pam
      import Quickshell.Services.Greetd
      import Quickshell.DBusMenu
      Item { width: 10; height: 10
        PamContext { id: pam; onCompleted: result => {} }
        QsMenuOpener { id: opener }
        Component.onCompleted: { pam.start(); opener.open() }
      }''', const QmlServiceStores());
    await bench.pump(tester);
    expect(tester.getSize(find.byType(QmlSceneView)), const Size(10, 10));
    expect(bench.problems, isEmpty);
    bench.host.dispose();
  });
}
