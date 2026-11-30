// The start-of-day reminder, from the standalone app: posted to whatever is
// the session's notification daemon — the Moonswing shell where it runs, any
// other otherwise. Only the process holding the board's keeper lock posts one
// (see `TodoStore`), so with the shell running too it is posted once.

import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';

/// Posts [summary] and [body] over `org.freedesktop.Notifications`. A session
/// with no daemon costs the reminder, which is logged, and nothing else.
Future<void> postReminderOverDbus(String summary, String body) async {
  final client = DBusClient.session();
  try {
    await client.callMethod(
      destination: 'org.freedesktop.Notifications',
      path: DBusObjectPath('/org/freedesktop/Notifications'),
      interface: 'org.freedesktop.Notifications',
      name: 'Notify',
      values: [
        const DBusString('Todo'),
        const DBusUint32(0),
        const DBusString('org.moonswing.Moonkan'),
        DBusString(summary),
        DBusString(body),
        DBusArray.string(const []),
        DBusDict.stringVariant(const {}),
        // Never expires: it is posted once a day, often before anybody is
        // looking, and has to still be there when they are.
        const DBusInt32(0),
      ],
      replySignature: DBusSignature('u'),
    );
  } catch (e) {
    debugPrint('moonkan: could not post the reminder: $e');
  } finally {
    await client.close();
  }
}
