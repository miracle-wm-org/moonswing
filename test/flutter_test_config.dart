// Every test in the shell's suite runs under the shell's host, as the shell
// itself does (`main()` sets it): the settings pages and the overview are drawn
// through `package:moonswing_host`'s app layout, which asks for one. A test that
// is about another host puts a `MoonswingHostScope` above what it pumps.

import 'dart:async';

import 'package:moonswing/shell_host.dart';
import 'package:moonswing_host/moonswing_host.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  MoonswingHost.instance = const ShellMoonswingHost();
  await testMain();
}
