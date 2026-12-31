import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonswing_host/app_launcher.dart';

void main() {
  LaunchCommand? locate(
    MoonswingApp app, {
    List<String> arguments = const [],
    Map<String, String> environment = const {},
    String executable = '/usr/local/lib/moonswing/moonswing',
    Set<String> files = const {},
  }) => locateMoonswingApp(
    app,
    arguments,
    environment: environment,
    executable: executable,
    isFile: files.contains,
  );

  test('every app is found by the command it is installed as', () {
    expect(
      [for (final app in MoonswingApp.values) app.command],
      [
        'moonkan',
        'moonlab',
        'moonmonitor',
        'moonsettings',
        'mooncal',
        'moonfile',
        'mooncalc',
      ],
    );
    for (final app in MoonswingApp.values) {
      expect(MoonswingApp.fromCommand(app.command), app);
    }
    expect(MoonswingApp.fromCommand('moonpie'), isNull);
  });

  test('the desktop entry is the one each install writes', () {
    String id(Map<String, String> environment) =>
        MoonswingApp.moonkan.desktopId(environment: environment);
    expect(id(const {}), 'org.moonswing.Moonkan');
    expect(id(const {'SNAP_NAME': 'moonswing'}), 'moonswing_moonkan');
    expect(
      id(const {
        'SNAP_NAME': 'moonswing',
        'SNAP_INSTANCE_NAME': 'moonswing_beta',
      }),
      'moonswing+beta_moonkan',
    );
    // Started from another snap, whose variables are inherited.
    expect(id(const {'SNAP_NAME': 'miracle-wm'}), 'org.moonswing.Moonkan');
    for (final app in MoonswingApp.values) {
      final source = app.desktopId(environment: const {});
      expect(
        File('../../${app.command}/linux/$source.desktop.in').existsSync(),
        isTrue,
      );
      expect(
        File('../../snap/local/${app.command}.desktop').existsSync(),
        isTrue,
      );
    }
  });

  test('in the snap, through snap run, and marked so', () {
    final command = locate(
      MoonswingApp.moonkan,
      environment: const {
        'SNAP': '/snap/moonswing/42',
        'SNAP_NAME': 'moonswing',
        'PATH': '/usr/local/bin:/usr/bin',
      },
      // Never the wrapper itself: it would run with the caller's libraries.
      files: const {'/usr/bin/snap', '/snap/moonswing/42/bin/moonkan'},
    );
    expect(
      command,
      const LaunchCommand('/usr/bin/snap', ['run', 'moonswing.moonkan']),
    );
    expect(command!.throughSnap, isTrue);
  });

  test('a parallel install opens its own instance', () {
    expect(
      locate(
        MoonswingApp.mooncal,
        environment: const {
          'SNAP': '/snap/moonswing_beta/7',
          'SNAP_NAME': 'moonswing',
          'SNAP_INSTANCE_NAME': 'moonswing_beta',
        },
        files: const {'/usr/bin/snap'},
      )?.arguments,
      ['run', 'moonswing_beta.mooncal'],
    );
  });

  test('a make install, beside the shell\'s bundle, with its arguments', () {
    final command = locate(
      MoonswingApp.moonsettings,
      arguments: const ['shell', '--module=clock'],
      files: const {'/usr/local/lib/moonswing/../moonsettings/moonsettings'},
    );
    expect(command?.executable,
        '/usr/local/lib/moonswing/../moonsettings/moonsettings');
    expect(command?.arguments, ['shell', '--module=clock']);
    expect(command?.throughSnap, isFalse);
  });

  test('a source tree, from the shell\'s build and from an app\'s', () {
    const built = '/src/moonswing/moonlab/build/linux/x64/release/bundle/moonlab';
    // The shell's bundle is five levels under the repository.
    expect(
      locate(
        MoonswingApp.moonlab,
        executable: '/src/moonswing/build/linux/x64/debug/bundle/moonswing',
        files: const {
          '/src/moonswing/build/linux/x64/debug/bundle/../../../../../'
              'moonlab/build/linux/x64/release/bundle/moonlab',
        },
      )?.executable,
      endsWith('moonlab/build/linux/x64/release/bundle/moonlab'),
    );
    // An app's is six.
    expect(
      locate(
        MoonswingApp.moonlab,
        executable:
            '/src/moonswing/mooncal/build/linux/x64/debug/bundle/mooncal',
        files: const {
          '/src/moonswing/mooncal/build/linux/x64/debug/bundle/'
              '../../../../../../moonlab/build/linux/x64/release/bundle/moonlab',
        },
      )?.executable,
      endsWith(built.substring('/src/moonswing/'.length)),
    );
  });

  test('then PATH, and nowhere is nowhere', () {
    expect(
      locate(
        MoonswingApp.moonfile,
        environment: const {'PATH': '/usr/local/bin:/usr/bin'},
        files: const {'/usr/bin/moonfile'},
      ),
      const LaunchCommand('/usr/bin/moonfile', []),
    );
    expect(
      locate(
        MoonswingApp.moonfile,
        environment: const {'PATH': '/usr/local/bin:/usr/bin'},
      ),
      isNull,
    );
  });
}
