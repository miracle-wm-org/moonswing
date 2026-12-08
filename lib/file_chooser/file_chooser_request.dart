// What an `org.freedesktop.impl.portal.FileChooser` call becomes on Moonfile's
// command line, and what Moonfile's answer becomes on the way back.
//
// Pure, and Flutter-free: the D-Bus values in, a list of arguments out, with no
// process and no bus — which is what lets `test/file_chooser_portal_test.dart`
// pin every option the portal can send without a file chooser on screen.
//
// The portal's dialog is Moonfile's own `--pick` mode (`moonfile/lib/app/
// arguments.dart`), so nothing here draws anything: a key the portal sends that
// Moonfile has no option for (`choices`, the extra combo boxes an application
// may add to GTK's dialog) is left out rather than approximated.

import 'dart:convert';

import 'package:dbus/dbus.dart';

/// The three methods of the interface. They differ in what is asked for and
/// in how the chosen paths become the `uris` the application is handed.
enum FileChooserKind { openFile, saveFile, saveFiles }

/// One of the portal's filters, `(sa(us))`: a label and its patterns, each a
/// glob (`0`) or a MIME type (`1`).
class PortalFileFilter {
  const PortalFileFilter(this.label, this.patterns, this.value);

  final String label;

  /// Globs and MIME types alike, in the order sent. Moonfile tells the two
  /// apart the way the portal's own kinds do: a MIME type has a slash.
  final List<String> patterns;

  /// The filter as it arrived, handed back as `current_filter` unchanged — an
  /// application compares it against the ones it sent.
  final DBusValue value;

  /// Read off the wire. Null for anything that is not a filter: a bad one costs
  /// that filter, never the dialog.
  static PortalFileFilter? read(DBusValue? sent) {
    final value = _unwrap(sent);
    if (value is! DBusStruct || value.children.length != 2) return null;
    final label = value.children[0];
    final rules = value.children[1];
    if (label is! DBusString || rules is! DBusArray) return null;
    final patterns = <String>[];
    for (final rule in rules.children) {
      if (rule is! DBusStruct || rule.children.length != 2) continue;
      final pattern = rule.children[1];
      if (pattern is! DBusString) continue;
      final text = pattern.value.trim();
      // The spec is `Label:pattern,pattern`, so a pattern holding a comma
      // could only be read as two.
      if (text.isEmpty || text.contains(',')) continue;
      patterns.add(text);
    }
    return PortalFileFilter(label.value.trim(), patterns, value);
  }

  /// `--filter`'s value. The first colon ends the label, so a label's own are
  /// taken out.
  String get spec =>
      '${label.replaceAll(':', ' ').trim()}:${patterns.join(',')}';

  /// False for a filter Moonfile would refuse: no name and no pattern.
  bool get usable => label.isNotEmpty || patterns.isNotEmpty;

  bool sameAs(PortalFileFilter other) {
    if (label != other.label || patterns.length != other.patterns.length) {
      return false;
    }
    for (var i = 0; i < patterns.length; i++) {
      if (patterns[i] != other.patterns[i]) return false;
    }
    return true;
  }
}

/// One portal call, ready to run.
class FileChooserCall {
  const FileChooserCall({
    required this.kind,
    required this.arguments,
    this.filters = const [],
    this.saveNames = const [],
  });

  final FileChooserKind kind;

  /// Moonfile's arguments, `--pick` first.
  final List<String> arguments;

  /// The filters in the order they were passed, which is the order the index
  /// in Moonfile's answer counts in — the one to start on first, so it is not
  /// the order the application sent.
  final List<PortalFileFilter> filters;

  /// `SaveFiles`' names: the user chooses a folder, and these go in it.
  final List<String> saveNames;

  /// Builds the call from the method's `title` and `options`.
  factory FileChooserCall.from(
    FileChooserKind kind, {
    required String title,
    required Map<String, DBusValue> options,
  }) {
    final arguments = <String>['--pick', '--json'];
    void option(String name, String? value) {
      // `--name=value`, never two words: a title may begin with a dash.
      if (value != null && value.isNotEmpty) arguments.add('--$name=$value');
    }

    final save = kind == FileChooserKind.saveFile;
    final folderOnly =
        kind == FileChooserKind.saveFiles ||
        (kind == FileChooserKind.openFile && _flag(options['directory']));
    if (save) arguments.add('--save');
    if (folderOnly) arguments.add('--directory');
    if (kind == FileChooserKind.openFile && _flag(options['multiple'])) {
      arguments.add('--multiple');
    }

    option('title', title.trim());
    option('accept', _withoutMnemonic(_string(options['accept_label'])));

    // `current_file` names a file to save over: its folder is where to start,
    // and its name the suggestion unless one was sent outright.
    var folder = _path(options['current_folder']);
    var name = _string(options['current_name']);
    final file = save ? _path(options['current_file']) : null;
    if (file != null && file.contains('/')) {
      final slash = file.lastIndexOf('/');
      folder ??= slash == 0 ? '/' : file.substring(0, slash);
      if (name == null || name.isEmpty) name = file.substring(slash + 1);
    }
    option('folder', folder);
    if (save) option('name', name);

    final filters = <PortalFileFilter>[];
    if (kind != FileChooserKind.saveFiles) {
      final sent = _unwrap(options['filters']);
      if (sent is DBusArray) {
        for (final value in sent.children) {
          final filter = PortalFileFilter.read(value);
          if (filter != null && filter.usable) filters.add(filter);
        }
      }
      // Moonfile opens on its first filter, so the one asked for goes first —
      // and is offered even where the application left it out of its list.
      final wanted = PortalFileFilter.read(options['current_filter']);
      if (wanted != null && wanted.usable) {
        filters.removeWhere(wanted.sameAs);
        filters.insert(0, wanted);
      }
      for (final filter in filters) {
        arguments.add('--filter=${filter.spec}');
      }
    }

    final saveNames = <String>[];
    if (kind == FileChooserKind.saveFiles) {
      final files = _unwrap(options['files']);
      if (files is DBusArray) {
        for (final value in files.children) {
          // Bare names, but nothing stops an application sending more.
          final path = _bytes(value);
          if (path == null) continue;
          final leaf = path.substring(path.lastIndexOf('/') + 1);
          if (leaf.isNotEmpty && leaf != '.' && leaf != '..') {
            saveNames.add(leaf);
          }
        }
      }
    }

    return FileChooserCall(
      kind: kind,
      arguments: arguments,
      filters: filters,
      saveNames: saveNames,
    );
  }

  /// The `results` of a successful call: [paths] as Moonfile printed them,
  /// chosen under the filter at [filterIndex].
  ///
  /// [exists] is asked only by `SaveFiles`, which must not hand an application
  /// a name already taken in the folder it was given.
  Map<String, DBusValue> results(
    List<String> paths, {
    int filterIndex = -1,
    required bool Function(String path) exists,
  }) {
    final chosen = switch (kind) {
      FileChooserKind.saveFiles when paths.isNotEmpty => _saveTargets(
        paths.first,
        exists,
      ),
      FileChooserKind.saveFiles => const <String>[],
      _ => paths,
    };
    return {
      'uris': DBusArray.string([
        for (final path in chosen) Uri.file(path).toString(),
      ]),
      if (filterIndex >= 0 && filterIndex < filters.length)
        'current_filter': filters[filterIndex].value,
      // GTK's dialog has a read-only box; Moonfile's does not.
      if (kind == FileChooserKind.openFile) 'writable': const DBusBoolean(true),
    };
  }

  List<String> _saveTargets(String folder, bool Function(String) exists) {
    final base = folder.endsWith('/') ? folder : '$folder/';
    final taken = <String>{};
    final targets = <String>[];
    for (final name in saveNames) {
      var target = '$base$name';
      // `report.pdf`, then `report (1).pdf`: the application writes to what it
      // is given without asking, so a taken name is never given.
      for (var n = 1; exists(target) || taken.contains(target); n++) {
        final dot = name.lastIndexOf('.');
        target = dot > 0
            ? '$base${name.substring(0, dot)} ($n)${name.substring(dot)}'
            : '$base$name ($n)';
      }
      taken.add(target);
      targets.add(target);
    }
    return targets;
  }
}

/// What Moonfile printed: the chosen paths and the index of the filter they
/// were chosen under. Null when nothing it printed is an answer.
///
/// The *last* line that reads as one, because a debug build's engine writes
/// its own lines to stdout first.
({List<String> paths, int filter})? parseChooserOutput(String output) {
  for (final line in const LineSplitter().convert(output).reversed) {
    final text = line.trim();
    if (!text.startsWith('{')) continue;
    Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      continue;
    }
    if (decoded is! Map) continue;
    final paths = decoded['paths'];
    if (paths is! List) continue;
    final filter = decoded['filter'];
    return (
      paths: [
        for (final path in paths)
          if (path is String && path.isNotEmpty) path,
      ],
      filter: filter is int ? filter : -1,
    );
  }
  return null;
}

DBusValue? _unwrap(DBusValue? value) =>
    value is DBusVariant ? value.value : value;

bool _flag(DBusValue? value) {
  final inner = _unwrap(value);
  return inner is DBusBoolean && inner.value;
}

String? _string(DBusValue? value) {
  final inner = _unwrap(value);
  return inner is DBusString ? inner.value : null;
}

/// Text sent as the portal sends file names: bytes, with the terminating NUL.
String? _bytes(DBusValue? value) {
  final inner = _unwrap(value);
  if (inner is! DBusArray) return null;
  final bytes = <int>[];
  for (final child in inner.children) {
    if (child is! DBusByte) return null;
    if (child.value == 0) break;
    bytes.add(child.value);
  }
  return bytes.isEmpty ? null : utf8.decode(bytes, allowMalformed: true);
}

/// An absolute path sent that way; anything else is no path.
String? _path(DBusValue? value) {
  final path = _bytes(value);
  return path != null && path.startsWith('/') ? path : null;
}

/// A GTK label without its mnemonic marker: `_Open` is "Open", `__` an
/// underscore.
String? _withoutMnemonic(String? label) {
  if (label == null) return null;
  final out = StringBuffer();
  for (var i = 0; i < label.length; i++) {
    if (label[i] != '_') {
      out.write(label[i]);
    } else if (i + 1 < label.length && label[i + 1] == '_') {
      out.write('_');
      i++;
    }
  }
  return out.toString().trim();
}
