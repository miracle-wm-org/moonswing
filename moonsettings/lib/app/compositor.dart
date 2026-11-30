// Whether this session's compositor is Miracle WM, for the Window Manager
// pane — the one question about the session the settings need answered. The
// shell's `MiracleManager` answers it there; this is the same rule without the
// shell's connection.

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:miracle/miracle.dart';
import 'package:moonswing_core/miracle_session.dart';

/// True when the compositor is not Miracle WM.
///
/// Settled from the environment where it can be. With only an i3-compatible
/// socket (`SWAYSOCK`/`I3SOCK` and no desktop name) the socket is asked for
/// `GET_KEYBINDS`, which miracle answers and sway never does — the shell's
/// probe, for the shell's reason: such a socket alone is never taken as
/// miracle's. Until that answer the pane is offered.
ValueListenable<bool> watchNotMiracle({
  Map<String, String>? environment,
  Duration timeout = const Duration(seconds: 2),
}) {
  final env = environment ?? Platform.environment;
  final session = detectMiracleSession(env);
  final notMiracle = ValueNotifier(session == MiracleSession.other);
  if (session == MiracleSession.undetermined) {
    unawaited(() async {
      final connection = MiracleConnection();
      try {
        await connection.connect(
          socketPath: MiracleConnection.resolveSocketPath(env),
          requestTimeout: timeout,
        );
        await connection.getKeybinds().timeout(timeout);
      } catch (_) {
        notMiracle.value = true;
      } finally {
        try {
          await connection.disconnect();
        } catch (_) {}
      }
    }());
  }
  return notMiracle;
}
