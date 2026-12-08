// `org.freedesktop.impl.portal.FileChooser`: the dialog an application gets
// when it asks the desktop for a file — every sandboxed application, and any
// GTK or Qt one told to use the portal. Answered by showing Moonfile.
//
// The third of the shell's portal interfaces, served on the name ScreenCast
// and InputCapture share (`lib/portal_bus.dart`). Each call exports an
// `org.freedesktop.impl.portal.Request` at the handle the frontend chose, for
// as long as the chooser is up: the frontend calls `Close` on it when the
// application goes away or withdraws the request, and the chooser goes with
// it.
//
// Flutter-free; the chooser is reached through a [ChooserLauncher], so tests
// answer for it.

import 'dart:async';
import 'dart:io';

import 'package:dbus/dbus.dart';

import '../dbus_service_object.dart';
import '../portal_bus.dart';
import '../screencast/screencast_portal.dart' show PortalRequest;
import 'file_chooser_request.dart';
import 'moonfile_launcher.dart';

const String fileChooserInterface = 'org.freedesktop.impl.portal.FileChooser';

/// The portal's response codes: answered, cancelled by the user, failed.
const int _responseSuccess = 0;
const int _responseCancelled = 1;
const int _responseError = 2;

class FileChooserPortalBackend extends DBusServiceObject {
  FileChooserPortalBackend(
    this._client, {
    ChooserLauncher launch = launchMoonfileChooser,
    this.onFailure,
    bool Function(String path)? exists,
  }) : _launch = launch,
       _exists = exists ?? _onDisk,
       super(DBusObjectPath(kPortalObjectPath));

  /// The connection that owns the backend name: a request's object is
  /// exported on it.
  final DBusClient _client;
  final ChooserLauncher _launch;
  final bool Function(String path) _exists;

  /// Told of every chooser that could not be shown. The application only
  /// hears "failed", so this is where the reason reaches the user.
  final void Function(ChooserFailed failure)? onFailure;

  final Set<ChooserRun> _running = {};

  static bool _onDisk(String path) =>
      FileSystemEntity.typeSync(path, followLinks: false) !=
      FileSystemEntityType.notFound;

  static DBusIntrospectArgument _arg(
    String signature,
    DBusArgumentDirection direction,
    String name,
  ) => DBusIntrospectArgument(DBusSignature(signature), direction, name: name);

  /// All three methods share one signature.
  static final List<DBusIntrospectArgument> _args = [
    _arg('o', DBusArgumentDirection.in_, 'handle'),
    _arg('s', DBusArgumentDirection.in_, 'app_id'),
    _arg('s', DBusArgumentDirection.in_, 'parent_window'),
    _arg('s', DBusArgumentDirection.in_, 'title'),
    _arg('a{sv}', DBusArgumentDirection.in_, 'options'),
    _arg('u', DBusArgumentDirection.out, 'response'),
    _arg('a{sv}', DBusArgumentDirection.out, 'results'),
  ];

  @override
  late final List<DBusServiceInterface> interfaces = [
    DBusServiceInterface(
      fileChooserInterface,
      methods: {
        'OpenFile': DBusServiceMethod(
          (call) => _choose(FileChooserKind.openFile, call),
          args: _args,
        ),
        'SaveFile': DBusServiceMethod(
          (call) => _choose(FileChooserKind.saveFile, call),
          args: _args,
        ),
        'SaveFiles': DBusServiceMethod(
          (call) => _choose(FileChooserKind.saveFiles, call),
          args: _args,
        ),
      },
      onError: (call, error) {
        stderr.writeln('FileChooser portal ${call.name} failed: $error');
        return _result(_responseError);
      },
    ),
  ];

  static DBusMethodResponse _result(
    int response, [
    Map<String, DBusValue> results = const {},
  ]) => DBusMethodSuccessResponse([
    DBusUint32(response),
    DBusDict.stringVariant(results),
  ]);

  Future<DBusMethodResponse> _choose(
    FileChooserKind kind,
    DBusMethodCall call,
  ) async {
    final values = call.values;
    if (values.length < 5 ||
        values[0] is! DBusObjectPath ||
        values[3] is! DBusString ||
        values[4] is! DBusDict) {
      return DBusMethodErrorResponse.invalidArgs();
    }
    final handle = values[0] as DBusObjectPath;
    final options = <String, DBusValue>{};
    for (final entry in (values[4] as DBusDict).children.entries) {
      final key = entry.key;
      if (key is DBusString) options[key.value] = entry.value;
    }
    final request = FileChooserCall.from(
      kind,
      title: (values[3] as DBusString).value,
      options: options,
    );

    final run = _launch(request.arguments);
    _running.add(run);
    final closer = PortalRequest(handle, run.cancel);
    var exported = false;
    try {
      await _client.registerObject(closer);
      exported = true;
    } catch (_) {
      // A handle that cannot be exported costs the frontend its `Close`,
      // never the user their dialog.
    }
    try {
      final outcome = await run.outcome;
      switch (outcome) {
        case ChooserChose(:final paths, :final filter):
          return _result(
            _responseSuccess,
            request.results(paths, filterIndex: filter, exists: _exists),
          );
        case ChooserCancelled():
          return _result(_responseCancelled);
        case ChooserFailed():
          onFailure?.call(outcome);
          return _result(_responseError);
      }
    } finally {
      _running.remove(run);
      if (exported) {
        try {
          await _client.unregisterObject(closer);
        } catch (_) {}
      }
    }
  }

  /// Takes down every chooser still up; each call answers "cancelled".
  void dispose() {
    for (final run in _running.toList()) {
      run.cancel();
    }
  }
}
