// Starts the FileChooser portal backend: other applications' "Open…" and
// "Save as…" are Moonfile.

import 'dart:async';
import 'dart:io';

import '../notification_service.dart';
import '../portal_bus.dart';
import 'file_chooser_portal.dart';
import 'moonfile_launcher.dart';

FileChooserService? _service;

/// The running service, if the backend came up.
FileChooserService? get fileChooserService => _service;

/// Serves `org.freedesktop.impl.portal.FileChooser` on the shell's portal name.
///
/// One graceful decline: the name already taken means another backend owns it,
/// so this logs and returns. A bus error throws, which `ShellServices.run`
/// records as failed.
///
/// Whether applications reach it is `portals.conf`'s to say, not the shell's:
/// serving an interface the frontend routes elsewhere costs nothing, so there
/// is no switch for this in `config.toml`. Nor is Moonfile looked for here — a
/// request finds it or says it is missing, so installing it later needs no
/// restart.
Future<void> startFileChooserService() async {
  final bus = await PortalBus.acquire();
  if (bus == null) {
    stderr.writeln(
      'file chooser portal unavailable: '
      '$kPortalBusName is already taken',
    );
    return;
  }
  try {
    final backend = FileChooserPortalBackend(
      bus.client,
      onFailure: postChooserFailure,
    );
    bus.serve(backend);
    _service = FileChooserService._(bus, backend);
  } catch (_) {
    unawaited(bus.release());
    rethrow;
  }
}

class FileChooserService {
  FileChooserService._(this._bus, this._backend);

  final PortalBus _bus;
  final FileChooserPortalBackend _backend;

  Future<void> dispose() async {
    _backend.dispose();
    await _bus.withdraw(_backend);
    _service = null;
  }
}

int? _failureNotification;

/// Says why an application's file chooser never appeared. The application is
/// told only that it failed, so without this a missing Moonfile is a button
/// that does nothing.
///
/// One entry, rewritten: an application that retries must not stack them.
void postChooserFailure(ChooserFailed failure) {
  final store = NotificationStore.instance;
  final id = _failureNotification ??= store.allocateId();
  store.addOrReplace(
    NotificationItem(
      id: id,
      appName: 'Moonswing',
      summary: failure.missing
          ? 'Moonfile is not installed'
          : 'The file chooser could not be shown',
      body: failure.missing
          ? 'An application asked for a file chooser, which is Moonfile. '
                'It is installed with Moonswing, as “moonfile”.'
          : failure.reason,
      actions: const [],
      expireTimeout: 0,
      arrivedAt: DateTime.now(),
    ),
  );
}
