import 'package:flutter_test/flutter_test.dart';

import 'package:mooncal/app/moonsettings_launcher.dart';

void main() {
  LaunchCommand? locate({
    Map<String, String> environment = const {},
    String executable = '/opt/mooncal/mooncal',
    Set<String> files = const {},
  }) => locateMoonsettings(
    kCalendarSettingsArguments,
    environment: environment,
    executable: executable,
    isFile: files.contains,
  );

  test('opens on Shell › Calendar, as Moonsettings spells it', () {
    // `moonsettings/lib/app/arguments.dart`: a sidebar id, then the Shell
    // category's title.
    expect(kCalendarSettingsArguments, ['shell', 'Calendar']);
  });

  test('in the snap, through snap run, so snapd sets its loader path', () {
    expect(
      locate(
        environment: const {
          'SNAP': '/snap/moonswing/42',
          'SNAP_NAME': 'moonswing',
          'PATH': '/usr/local/bin:/usr/bin',
        },
        // Never the wrapper itself: it would run with this app's libraries.
        files: const {'/usr/bin/snap', '/snap/moonswing/42/bin/moonsettings'},
      ),
      const LaunchCommand('/usr/bin/snap', [
        'run',
        'moonswing.moonsettings',
        'shell',
        'Calendar',
      ]),
    );
  });

  test('a parallel install opens its own instance', () {
    expect(
      locate(
        environment: const {
          'SNAP': '/snap/moonswing_beta/7',
          'SNAP_NAME': 'moonswing',
          'SNAP_INSTANCE_NAME': 'moonswing_beta',
        },
        files: const {'/usr/bin/snap'},
      )?.arguments.take(2),
      ['run', 'moonswing_beta.moonsettings'],
    );
  });

  test('a make install, beside this bundle', () {
    expect(
      locate(
        executable: '/usr/local/lib/mooncal/mooncal',
        files: const {'/usr/local/lib/mooncal/../moonsettings/moonsettings'},
        environment: const {'PATH': '/usr/bin'},
      ),
      const LaunchCommand(
        '/usr/local/lib/mooncal/../moonsettings/moonsettings',
        ['shell', 'Calendar'],
      ),
    );
  });

  test('a source tree, Moonsettings built beside Mooncal', () {
    const bundle = '/src/moonswing/mooncal/build/linux/x64/debug/bundle';
    const built =
        '$bundle/../../../../../../moonsettings/build/linux/x64/debug/'
        'bundle/moonsettings';
    expect(
      locate(executable: '$bundle/mooncal', files: const {built})?.executable,
      built,
    );
  });

  test('then PATH', () {
    expect(
      locate(
        environment: const {'PATH': '/usr/local/bin::/home/me/.local/bin'},
        files: const {'/home/me/.local/bin/moonsettings'},
      )?.executable,
      '/home/me/.local/bin/moonsettings',
    );
  });

  test('a snap with no snap command still finds a host install', () {
    expect(
      locate(
        environment: const {
          'SNAP': '/snap/moonswing/42',
          'SNAP_NAME': 'moonswing',
          'PATH': '/usr/bin',
        },
        files: const {'/usr/bin/moonsettings'},
      )?.executable,
      '/usr/bin/moonsettings',
    );
  });

  test('nothing installed is null, for the window to say so', () {
    expect(locate(environment: const {'PATH': '/usr/bin'}), isNull);
  });
}
