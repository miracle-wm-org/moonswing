// What standalone Moonlab reads from the shell's `config.toml`: `[code]` (the
// stale thresholds, the cadence, the shipped window) and `[modules.github]`
// (what the GitHub inbox lists, and what a sign-in asks for) — the same tables
// the shell's Code tab and bar module read, so the two agree.
//
// Read, never written: the shell holds that file in memory and rewrites it
// whole on every settings edit, so a second writer would be overwritten — or
// would overwrite. They are edited in the shell's Settings, or by hand, and
// watched here (inotify), so an edit lands in an open Moonlab.

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:moonswing_host/standalone.dart';

import 'package:moonlab/code/code_config.dart';
import 'package:moonlab/code/code_store.dart';
import 'package:moonlab/github/github_config.dart';
import 'package:moonlab/github/github_store.dart';

/// `[code]` and `[modules.github]` out of the configuration table.
(CodeConfig, GithubConfig) moonlabConfigFrom(Map<String, Object?> config) {
  Map<String, dynamic>? table(Object? value) =>
      value is Map ? Map<String, dynamic>.from(value) : null;
  final modules = table(config['modules']);
  return (
    CodeConfig.fromMap(table(config['code'])),
    GithubConfig.fromMap(table(modules?['github'])),
  );
}

/// Applies the shell's configuration to the stores, and keeps applying it.
class MoonlabConfig {
  MoonlabConfig(this.directory, {CodeStore? code, GithubStore? inbox})
    : _code = code ?? CodeStore.instance,
      _inbox = inbox ?? GithubStore.instance;

  final String directory;
  final CodeStore _code;
  final GithubStore _inbox;

  StreamSubscription<FileSystemEvent>? _watch;
  Timer? _settle;

  /// Reads the file and hands both tables to their stores, which compare and
  /// do nothing when nothing moved.
  void apply() {
    final (code, github) = moonlabConfigFrom(readMoonswingConfig(directory));
    _code.configure(code);
    _inbox.configure(github);
  }

  /// Applies now, then on every change to `config.toml`. A directory that is
  /// not there is not watched: the defaults stand.
  void watch() {
    apply();
    final dir = Directory(directory);
    if (_watch != null || !dir.existsSync()) return;
    try {
      _watch = dir.watch().listen((event) {
        // The shell writes atomically, a temporary file renamed over this
        // one, so the rename's destination is what names it: one read for the
        // burst.
        if (!watchedPathsOf(event).any((p) => p.endsWith('/config.toml'))) {
          return;
        }
        _settle?.cancel();
        _settle = Timer(const Duration(milliseconds: 200), apply);
      });
    } catch (e) {
      debugPrint('moonlab: could not watch $directory: $e');
    }
  }

  void dispose() {
    _settle?.cancel();
    unawaited(_watch?.cancel());
  }
}
