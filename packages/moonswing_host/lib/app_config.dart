/// Which configuration belongs to which app, and where it lives.
///
/// Every app's settings are a `config.toml` in a folder of its own beside the
/// shell's: `~/.config/mooncal/`, `~/.config/moonlab/`,
/// `~/.config/moonmonitor/`. An app with nothing to configure has none.
///
/// **In memory there is still one document.** Readers and the settings pages
/// name a value by its logical path (`['modules', 'github', 'scopes']`), and
/// [AppConfigTable] says which file that path is kept in, under its last
/// segment (`[github]` in Moonlab's). So the shell, which needs some of an
/// app's configuration — the clock popup its world clocks, the bar the GitHub
/// inbox's options — loads it like its own and need not know whose it is.
///
/// These tables were all in the shell's `config.toml` once. One still there is
/// read as long as the app's own file does not have the table, and
/// `ConfigStore.initShared` moves it over.
///
/// Flutter-free: maps and paths only.
library;

/// A table of the logical configuration that an app's own file holds.
enum AppConfigTable {
  calendar('mooncal', ['calendar']),
  google('mooncal', ['google']),
  caldav('mooncal', ['caldav']),
  code('moonlab', ['code']),
  github('moonlab', ['modules', 'github']),
  systemMonitor('moonmonitor', ['modules', 'system_monitor']);

  const AppConfigTable(this.app, this.path);

  /// The app's folder under the configuration home.
  final String app;

  /// Where the table sits in the logical document — and where it sat in the
  /// shell's file before the apps had their own.
  final List<String> path;

  /// The table's name in the app's file.
  String get key => path.last;
}

/// The apps with a configuration file, each once.
final List<String> kConfiguredApps = List.unmodifiable({
  for (final table in AppConfigTable.values) table.app,
});

/// [app]'s configuration file under [configHome] (`~/.config`).
String appConfigFile(String configHome, String app) =>
    '$configHome/$app/config.toml';

/// The value at [path] in [document], or null.
Object? configValueAt(Map<String, dynamic> document, List<String> path) {
  Object? node = document;
  for (final key in path) {
    if (node is! Map) return null;
    node = node[key];
  }
  return node;
}

/// [document] with [value] at [path]. The maps on the way are copied, never
/// changed; one that is not a table is replaced by one.
Map<String, dynamic> withConfigValue(
  Map<String, dynamic> document,
  List<String> path,
  Object? value,
) {
  final child = document[path.first];
  return {
    ...document,
    path.first: path.length == 1
        ? value
        : withConfigValue(
            child is Map<String, dynamic> ? child : const {},
            path.sublist(1),
            value,
          ),
  };
}

/// [document] with nothing at [path], and without a parent that leaves empty.
Map<String, dynamic> withoutConfigValue(
  Map<String, dynamic> document,
  List<String> path,
) {
  final key = path.first;
  if (!document.containsKey(key)) return document;
  if (path.length == 1) return {...document}..remove(key);
  final child = document[key];
  if (child is! Map<String, dynamic>) return document;
  final rest = withoutConfigValue(child, path.sublist(1));
  if (identical(rest, child)) return document;
  return rest.isEmpty ? ({...document}..remove(key)) : {...document, key: rest};
}

/// The one logical document: the [shell]'s own file with each app's tables
/// laid over it. [apps] is each app's file by its folder. A table the app's
/// file has is the app's, whatever an old copy in the shell's says.
Map<String, dynamic> withAppConfigs(
  Map<String, dynamic> shell,
  Map<String, Map<String, dynamic>> apps,
) {
  var document = shell;
  for (final table in AppConfigTable.values) {
    final file = apps[table.app];
    if (file == null || !file.containsKey(table.key)) continue;
    document = withConfigValue(document, table.path, file[table.key]);
  }
  return document;
}
