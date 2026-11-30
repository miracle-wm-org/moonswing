// The environment a host program is started with from inside the snap.
//
// The snap's launcher puts the staged libraries on LD_LIBRARY_PATH and points
// GDK_PIXBUF_MODULE_FILE at a cache of the staged image loaders (see
// snap/snapcraft.yaml and snap/local/pixbuf-env). Both are inherited by
// anything this process starts — and what it starts (`xdg-open`, and whatever
// that opens) is the host's, so a staged soname on its search path is a symbol
// error in somebody else's program. This takes them back off, as the shell's
// `lib/host_process.dart` does for the shell; outside a snap it changes
// nothing.

/// [environment] (the process's own) as a host program should get it: the
/// staged entries off `LD_LIBRARY_PATH` (unset when none are left), and the
/// snap's loader cache unset.
Map<String, String> hostEnvironment(Map<String, String> environment) {
  final prefixes = <String>[
    if (environment['SNAP'] case final snap? when snap.isNotEmpty) _trim(snap),
    if (environment['SNAP_NAME'] case final name? when name.isNotEmpty) ...[
      '/snap/$name',
      '/var/lib/snapd/snap/$name',
    ],
  ];
  if (prefixes.isEmpty) return environment;
  bool bundled(String path, List<String> under) {
    final p = _trim(path);
    return under.any((prefix) => p == prefix || p.startsWith('$prefix/'));
  }

  final result = {...environment};
  if (environment['LD_LIBRARY_PATH'] case final path?) {
    final kept = [
      for (final entry in path.split(':'))
        if (entry.isNotEmpty && !bundled(entry, prefixes)) entry,
    ];
    if (kept.isEmpty) {
      result.remove('LD_LIBRARY_PATH');
    } else {
      result['LD_LIBRARY_PATH'] = kept.join(':');
    }
  }
  if (environment['GDK_PIXBUF_MODULE_FILE'] case final file?) {
    final stateDirs = [
      ...prefixes,
      for (final key in const ['SNAP_USER_COMMON', 'SNAP_USER_DATA'])
        if (environment[key] case final dir? when dir.isNotEmpty) _trim(dir),
    ];
    if (bundled(file, stateDirs)) result.remove('GDK_PIXBUF_MODULE_FILE');
  }
  return result;
}

String _trim(String path) {
  var p = path;
  while (p.length > 1 && p.endsWith('/')) {
    p = p.substring(0, p.length - 1);
  }
  return p;
}
