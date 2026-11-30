// `[modules.dock]`.

import 'package:moonswing_host/config_reader.dart';

class DockConfig {
  final List<String> apps;
  final int iconSize;

  /// Whether the app-directory button (and its divider) is shown at the end of
  /// the dock.
  final bool showAppDirectory;

  const DockConfig({
    this.apps = const [],
    this.iconSize = 24,
    this.showAppDirectory = true,
  });

  factory DockConfig.fromMap(Map<String, dynamic>? map) {
    if (map == null) return const DockConfig();
    return DockConfig(
      apps: map.stringListOr('apps'),
      iconSize: map.intOr('icon_size', 24),
      showAppDirectory: map.boolOr('show_app_directory', true),
    );
  }
}
