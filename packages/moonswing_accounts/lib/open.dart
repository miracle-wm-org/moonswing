// How an account store opens a page: through the Moonswing environment it runs
// in. The shell's host launches through GIO, adopting the browser into a
// systemd scope of its own; the standalone host runs `xdg-open` with the snap's
// libraries taken back off. Tests inject an opener and never reach either.

import 'package:moonswing_host/moonswing_host.dart';

/// Opens [url] through [MoonswingHost.instance], or answers false when no
/// environment has set one.
bool openWithHost(String url) => MoonswingHost.instance?.openUri(url) ?? false;
