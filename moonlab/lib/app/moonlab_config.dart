// What standalone Moonlab reads from `~/.config/moonlab/config.toml`: `[code]`
// (the stale thresholds, the cadence, the shipped window) and `[github]` (what
// the GitHub inbox lists, and what a sign-in asks for) — which the shell loads
// too, for its bar module, so the two agree.
//
// Read, never written: Moonsettings and the shell each hold the file in memory
// and reconcile their writes (`ConfigStore`), which another writer would have
// to as well. It is edited in Settings, or by hand, and watched here (inotify),
// so an edit lands in an open Moonlab.

import 'dart:async';
import 'dart:io';

import 'package:moonswing_host/standalone.dart';

import 'package:moonlab/code/code_config.dart';
import 'package:moonlab/code/code_store.dart';
import 'package:moonlab/github/github_config.dart';
import 'package:moonlab/github/github_store.dart';

/// The two tables out of the whole configuration (`readMoonswingConfig`), where
/// the inbox's is `modules.github`.
(CodeConfig, GithubConfig) moonlabConfigFrom(Map<String, Object?> config) {
  Map<String, dynamic>? table(Object? value) =>
      value is Map ? Map<String, dynamic>.from(value) : null;
  final modules = table(config['modules']);
  return (
    CodeConfig.fromMap(table(config['code'])),
    GithubConfig.fromMap(table(modules?['github'])),
  );
}

/// Applies the configuration to the stores, and keeps applying it.
class MoonlabConfig {
  MoonlabConfig(this.directory, {CodeStore? code, GithubStore? inbox})
    : _code = code ?? CodeStore.instance,
      _inbox = inbox ?? GithubStore.instance;

  /// The shell's configuration directory, which the app's is beside.
  final String directory;
  final CodeStore _code;
  final GithubStore _inbox;

  StreamSubscription<FileSystemEvent>? _watch;
  bool _disposed = false;

  /// Reads the configuration and hands both tables to their stores, which compare and
  /// do nothing when nothing moved.
  void apply() {
    final (code, github) = moonlabConfigFrom(readMoonswingConfig(directory));
    _code.configure(code);
    _inbox.configure(github);
  }

  /// Applies now, then on every change to `~/.config/moonlab/config.toml`.
  void watch() {
    apply();
    _watch ??= watchAppConfig(directory, 'moonlab', () {
      if (!_disposed) apply();
    }, create: true);
  }

  void dispose() {
    _disposed = true;
    unawaited(_watch?.cancel());
  }
}
