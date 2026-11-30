// `[modules.battery]`.

import 'package:moonswing_host/config_reader.dart';

class BatteryConfig {
  final int pollSeconds;

  const BatteryConfig({this.pollSeconds = 30});

  factory BatteryConfig.fromMap(Map<String, dynamic>? map) {
    if (map == null) return const BatteryConfig();
    return BatteryConfig(
      pollSeconds: map.intOr('poll_seconds', 30),
    );
  }
}
