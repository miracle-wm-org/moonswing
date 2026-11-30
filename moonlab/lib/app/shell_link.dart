// Asking a running Moonswing shell to do something for Moonlab, over the
// shell's own control interface (`org.moonswing.Shell1`, the one `gdbus` and
// the MCP server drive too) — today, to open its Settings, where `[code]` is
// edited. With no shell on the bus, the call fails and the caller says what to
// do instead.

import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';

/// The shell's bus name, object and interface — `lib/control/control_api.dart`
/// in the shell, which this cannot import.
const String kShellBusName = 'org.moonswing.Shell';
const String kShellObjectPath = '/org/moonswing/Shell';
const String kShellInterface = 'org.moonswing.Shell1';

/// Asks the shell to open its Settings on [category] (`shell`, `accounts`, …),
/// and answers whether it did.
Future<bool> openShellSettings(String category) async {
  final client = DBusClient.session();
  try {
    await client.callMethod(
      destination: kShellBusName,
      path: DBusObjectPath(kShellObjectPath),
      interface: kShellInterface,
      name: 'OpenSettings',
      values: [DBusString(category), const DBusString('')],
      replySignature: DBusSignature.empty,
    );
    return true;
  } catch (e) {
    debugPrint('moonlab: the shell did not open its settings: $e');
    return false;
  } finally {
    await client.close();
  }
}
