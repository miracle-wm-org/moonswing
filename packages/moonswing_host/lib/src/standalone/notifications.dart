// Notifications from a standalone client: posted to whatever is the session's
// notification daemon — the Moonswing shell where it runs, any other
// otherwise.

import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';

/// Posts [summary] and [body] as [appName] over
/// `org.freedesktop.Notifications`, never expiring. [appIcon] is an icon name
/// or path, as the specification reads it. A session with no daemon costs the
/// notification, which is logged, and nothing else.
Future<void> postSessionNotification({
  required String appName,
  required String summary,
  String body = '',
  String appIcon = '',
}) async {
  final client = DBusClient.session();
  try {
    await client.callMethod(
      destination: 'org.freedesktop.Notifications',
      path: DBusObjectPath('/org/freedesktop/Notifications'),
      interface: 'org.freedesktop.Notifications',
      name: 'Notify',
      values: [
        DBusString(appName),
        const DBusUint32(0),
        DBusString(appIcon),
        DBusString(summary),
        DBusString(body),
        DBusArray.string(const []),
        DBusDict.stringVariant(const {}),
        const DBusInt32(0),
      ],
      replySignature: DBusSignature('u'),
    );
  } catch (e) {
    debugPrint('moonswing_host: could not post a notification: $e');
  } finally {
    await client.close();
  }
}
