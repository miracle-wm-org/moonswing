import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonswing_host/moonswing_host.dart';
import 'package:moonswing_host/standalone.dart';
import 'package:moonmonitor/monitor/monitor_view.dart';

/// The style the standalone host draws in with no shell settings to read.
final MoonswingStyle kTestStyle = MoonswingSettings.defaults.style;

/// The smallest and largest areas the monitor is pinned at: what the shell's
/// overview — where the monitor was a tab before it was only an app — handed
/// it at its panel's two clamps (720 and 1400 wide, at 1.5 to 1, less the rim,
/// padding and header). Kept as the extremes because Moonmonitor's own window
/// opens between the two.
const List<Size> kOverviewTabExtremes = [
  Size(720 - 23, 720 / 1.5 - 23 - 56),
  Size(1400 - 23, 1400 / 1.5 - 23 - 56),
];

/// What a page of the monitor gets of [kOverviewTabExtremes]: that area, less
/// the sidebar beside it and its hairline — open where that leaves the page
/// [kMonitorMinPageWidth], folded where it would not, as `MonitorView` lays
/// it out. The narrowest the page is ever drawn.
final List<Size> kOverviewPageExtremes = [
  for (final tab in kOverviewTabExtremes)
    if (tab.width - kMoonswingSidebarWidth - 1 >= kMonitorMinPageWidth)
      Size(tab.width - kMoonswingSidebarWidth - 1, tab.height)
    else
      Size(tab.width - kMoonswingSidebarCollapsedWidth - 1, tab.height),
];

/// [child] under the standalone host and an [Overlay] for what the monitor
/// floats — a tooltip, the kill confirmation — as Moonmonitor's window has.
/// The shell's own tests pump the same widgets under the shell's host.
///
/// [child] fills the test view, unless a [size] is given.
Future<void> pumpUnderHost(
  WidgetTester tester,
  Widget child, {
  Size? size,
}) async {
  await tester.pumpWidget(
    MoonswingHostScope(
      host: const StandaloneMoonswingHost(),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: DefaultTextStyle(
          style: const TextStyle(fontSize: 14),
          // `wrap`, not `initialEntries`, which an overlay reads once: a
          // second pump with a different child would show the first.
          child: Overlay.wrap(
            child: size == null
                ? child
                : Center(
                    child: SizedBox(
                      width: size.width,
                      height: size.height,
                      child: child,
                    ),
                  ),
          ),
        ),
      ),
    ),
  );
}
