// `[modules.system_tray]`.

import 'package:moonswing_host/config_reader.dart';

/// Configuration for the system tray module (`[modules.system_tray]`).
class SystemTrayConfig {
  const SystemTrayConfig({
    this.iconSize = 16,
    this.collapsedOverlap = 10,
    this.expandedSpacing = 6,
    this.hiddenItems = const [],
  });

  /// Rendered width/height of each tray icon, in logical pixels.
  final double iconSize;

  /// How far each icon overlaps its neighbour when the tray is at rest.
  final double collapsedOverlap;

  /// Gap between icons when the tray is hovered and spread apart.
  final double expandedSpacing;

  /// SNI `Id` or `Title` values to hide from the tray.
  final List<String> hiddenItems;

  factory SystemTrayConfig.fromMap(Map<String, dynamic>? map) {
    if (map == null) return const SystemTrayConfig();
    return SystemTrayConfig(
      iconSize: map.doubleOr('icon_size', 16),
      collapsedOverlap: map.doubleOr('collapsed_overlap', 10),
      expandedSpacing: map.doubleOr('expanded_spacing', 6),
      hiddenItems: map.stringListOr('hidden_items'),
    );
  }
}
