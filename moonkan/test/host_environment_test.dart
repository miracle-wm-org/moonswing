import 'package:flutter_test/flutter_test.dart';

import 'package:moonkan/app/host_environment.dart';

void main() {
  const snap = {
    'SNAP': '/snap/moonswing/x12',
    'SNAP_NAME': 'moonswing',
    'SNAP_USER_COMMON': '/home/u/snap/moonswing/common',
    'HOME': '/home/u',
  };

  test('outside a snap nothing changes', () {
    const env = {
      'LD_LIBRARY_PATH': '/opt/lib',
      'GDK_PIXBUF_MODULE_FILE': '/x/cache',
    };
    expect(hostEnvironment(env), env);
  });

  test('the staged libraries come off, the user\'s own stay', () {
    final env = hostEnvironment({
      ...snap,
      'LD_LIBRARY_PATH':
          '/snap/moonswing/x12/moonkan/lib:'
          '/snap/moonswing/current/usr/lib/x86_64-linux-gnu:/opt/mine',
    });
    expect(env['LD_LIBRARY_PATH'], '/opt/mine');
    expect(env['HOME'], '/home/u');
  });

  test('with nothing of the user\'s left, the path is unset', () {
    final env = hostEnvironment({
      ...snap,
      'LD_LIBRARY_PATH': '/snap/moonswing/x12/moonkan/lib',
    });
    expect(env.containsKey('LD_LIBRARY_PATH'), isFalse);
  });

  test('the snap\'s loader cache is unset, a user\'s own is not', () {
    expect(
      hostEnvironment({
        ...snap,
        'GDK_PIXBUF_MODULE_FILE':
            '/home/u/snap/moonswing/common/gdk-pixbuf-loaders.cache',
      }).containsKey('GDK_PIXBUF_MODULE_FILE'),
      isFalse,
    );
    expect(
      hostEnvironment({
        ...snap,
        'GDK_PIXBUF_MODULE_FILE': '/home/u/loaders.cache',
      })['GDK_PIXBUF_MODULE_FILE'],
      '/home/u/loaders.cache',
    );
  });
}
