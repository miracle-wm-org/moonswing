/// Bar modules written in QML: how a layout names one, and which are on
/// offer.
///
/// A layout entry `qml:Clock` is the file `Clock.qml` in
/// `~/.config/moonswing/qml/`; `qml:~/.config/quickshell/bar/Clock.qml` or
/// `qml:/abs/Clock.qml` is that file. Reading and drawing them is the shell's
/// (`lib/qml/`, over `package:moonqml`); this is the half Settings shares,
/// and it reads nothing but a directory listing.
library;

import 'dart:io';

/// What a layout entry begins with when it names a QML file.
const String kQmlModulePrefix = 'qml:';

bool isQmlModuleKey(String key) =>
    key.startsWith(kQmlModulePrefix) && key.length > kQmlModulePrefix.length;

String _home(Map<String, String> environment) => environment['HOME'] ?? '/';

/// Where a bare `qml:Name` is looked for: `qml/` beside `config.toml`.
String qmlModulesDirectory([Map<String, String>? environment]) {
  final env = environment ?? Platform.environment;
  final config = env['XDG_CONFIG_HOME'];
  final base = config != null && config.startsWith('/')
      ? config
      : '${_home(env)}/.config';
  return '$base/moonswing/qml';
}

/// The file a `qml:` layout entry names, or null where [key] is not one.
String? qmlModulePath(String key, [Map<String, String>? environment]) {
  if (!isQmlModuleKey(key)) return null;
  final env = environment ?? Platform.environment;
  var name = key.substring(kQmlModulePrefix.length).trim();
  if (name.isEmpty) return null;
  if (name == '~' || name.startsWith('~/')) {
    name = '${_home(env)}${name.substring(1)}';
  }
  if (!name.endsWith('.qml')) name = '$name.qml';
  return name.startsWith('/') ? name : '${qmlModulesDirectory(env)}/$name';
}

/// The layout entry that names the file at [path]: short where the file is
/// under [qmlModulesDirectory], the whole path where it is anywhere else.
String qmlModuleKey(String path, [Map<String, String>? environment]) {
  final base = '${qmlModulesDirectory(environment)}/';
  var name = path.startsWith(base) ? path.substring(base.length) : path;
  if (name.endsWith('.qml')) name = name.substring(0, name.length - 4);
  return '$kQmlModulePrefix$name';
}

/// What a `qml:` entry is called on a settings row: the file's name, without
/// the directory or `.qml`.
String qmlModuleTitle(String key) {
  var name = key.substring(kQmlModulePrefix.length).trim();
  final slash = name.lastIndexOf('/');
  if (slash >= 0) name = name.substring(slash + 1);
  if (name.endsWith('.qml')) name = name.substring(0, name.length - 4);
  return name.isEmpty ? key : name;
}

/// The keys of the QML files in [qmlModulesDirectory], sorted: what Settings
/// offers a panel slot beside the built-in modules.
///
/// Only a file a layout could name on its own: capitalised, as a QML
/// component is, and not a `pragma Singleton` — that one is a service the
/// others read, not something to draw.
List<String> listQmlModules([Map<String, String>? environment]) {
  final directory = Directory(qmlModulesDirectory(environment));
  final keys = <String>[];
  try {
    for (final entity in directory.listSync(followLinks: true)) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      if (!name.endsWith('.qml') || name.isEmpty) continue;
      final first = name.codeUnitAt(0);
      if (first < 0x41 || first > 0x5a) continue;
      try {
        final head = entity.openSync();
        final bytes = head.readSync(512);
        head.closeSync();
        if (String.fromCharCodes(bytes).contains('pragma Singleton')) continue;
      } on FileSystemException {
        continue;
      }
      keys.add('$kQmlModulePrefix${name.substring(0, name.length - 4)}');
    }
  } on FileSystemException {
    // No directory is no modules.
  }
  return keys..sort();
}
