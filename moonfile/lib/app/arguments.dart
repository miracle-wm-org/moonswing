// What Moonfile was started to do, from its command line:
//
//   moonfile                     the home folder
//   moonfile ~/Pictures          a folder
//   moonfile ~/notes.txt         a file's folder, with the file selected
//   moonfile trash:///           the trash
//   moonfile --pick [options]    a chooser: the answer is printed, one path a
//                                line, and the exit status is 1 when it was
//                                cancelled
//
// `--pick` is how a program that is not written against `package:moonfile`
// asks for a file — a script, or the desktop portal's FileChooser, which the
// shell answers by running exactly this.

import 'dart:convert';

import 'package:moonfile/files/file_filter.dart';
import 'package:moonfile/files/paths.dart';
import 'package:moonfile/files/trash.dart';
import 'package:moonfile/picker/file_picker_request.dart';

const String kMoonfileUsage = '''
Usage: moonfile [FOLDER or FILE]
       moonfile --pick [options]

With no option, opens the file manager at FOLDER (the home folder by
default), or at a FILE's folder with the file selected.

--pick opens a chooser instead and prints what was chosen, one path a line.
It exits with 1, having printed nothing, when the chooser was cancelled.

  --multiple        let more than one be chosen
  --directory       choose folders, not files
  --save            choose where to save: one path, which need not exist
  --name NAME       the name a --save starts with
  --folder DIR      where the chooser opens
  --title TEXT      what the chooser is headed with
  --accept TEXT     what the button that answers says
  --filter SPEC     a kind of file to offer, as "Label:pattern,pattern";
                    a pattern is a glob (*.png), an extension (.png) or a
                    MIME type (image/*). Repeat it for more; the first is
                    the one applied to begin with.
  --json            print one JSON object instead: {"paths": [...],
                    "filter": the index of the filter chosen under}
  -h, --help        print this
''';

sealed class MoonfileArguments {
  const MoonfileArguments();
}

/// The file manager, at [location] — null for the home folder.
class BrowseArguments extends MoonfileArguments {
  const BrowseArguments([this.location]);

  final String? location;
}

/// A chooser.
class PickArguments extends MoonfileArguments {
  const PickArguments(this.request, {this.json = false});

  final FilePickerRequest request;
  final bool json;
}

/// Nothing to open: [message] is printed and the process ends with
/// [exitCode].
class UsageArguments extends MoonfileArguments {
  const UsageArguments(this.message, {this.exitCode = 0});

  final String message;
  final int exitCode;
}

/// A location given on the command line, as a path: a desktop entry's `%U`
/// hands over `file://` addresses, and a folder may be relative to where
/// the command was run.
String locationFromArgument(
  String argument, {
  required String workingDirectory,
}) {
  if (argument == 'trash:' || argument.startsWith('trash://')) {
    return kTrashLocation;
  }
  return expandTypedPath(argument, relativeTo: workingDirectory);
}

MoonfileArguments parseMoonfileArguments(
  List<String> arguments, {
  required String workingDirectory,
}) {
  var pick = false;
  var multiple = false;
  var directory = false;
  var save = false;
  var json = false;
  String? name;
  String? folder;
  String? title;
  String? accept;
  final filters = <FilePickerFilter>[];
  final words = <String>[];

  UsageArguments wrong(String message) =>
      UsageArguments('moonfile: $message\n\n$kMoonfileUsage', exitCode: 2);

  for (var i = 0; i < arguments.length; i++) {
    var argument = arguments[i];
    if (argument == '--') {
      words.addAll(arguments.sublist(i + 1));
      break;
    }
    if (!argument.startsWith('-') || argument == '-') {
      words.add(argument);
      continue;
    }
    // `--option=value` and `--option value` are the same thing.
    String? inline;
    final equals = argument.indexOf('=');
    if (argument.startsWith('--') && equals > 0) {
      inline = argument.substring(equals + 1);
      argument = argument.substring(0, equals);
    }
    String? value() {
      if (inline != null) return inline;
      if (i + 1 >= arguments.length) return null;
      return arguments[++i];
    }

    switch (argument) {
      case '-h' || '--help':
        return const UsageArguments(kMoonfileUsage);
      case '--pick':
        pick = true;
      case '--multiple':
        multiple = true;
      case '--directory':
        directory = true;
      case '--save':
        save = true;
      case '--json':
        json = true;
      case '--name' || '--folder' || '--title' || '--accept' || '--filter':
        final given = value();
        if (given == null) return wrong('$argument needs a value');
        switch (argument) {
          case '--name':
            name = given;
          case '--folder':
            folder = given;
          case '--title':
            title = given;
          case '--accept':
            accept = given;
          case '--filter':
            final filter = FilePickerFilter.parse(given);
            if (filter == null) return wrong('“$given” is not a filter');
            filters.add(filter);
        }
      default:
        return wrong('unknown option $argument');
    }
  }

  final where = folder ?? (words.isEmpty ? null : words.first);
  final location = where == null
      ? null
      : locationFromArgument(where, workingDirectory: workingDirectory);
  if (!pick) {
    if (multiple || directory || save || json || name != null) {
      return wrong('that option goes with --pick');
    }
    return BrowseArguments(location);
  }
  if (save && directory) {
    return wrong('--save and --directory do not go together');
  }
  return PickArguments(
    FilePickerRequest(
      filters: filters,
      allowMultiple: multiple && !save,
      directoriesOnly: directory,
      save: save,
      suggestedName: name,
      initialDirectory: location == kTrashLocation ? null : location,
      title: title,
      acceptLabel: accept ?? (save ? 'Save' : 'Open'),
    ),
    json: json,
  );
}

/// What `--pick` prints for [paths], chosen under the filter at
/// [filterIndex] (-1 when there were none to choose between).
String formatPickResult(
  List<String> paths, {
  required bool json,
  int filterIndex = -1,
}) => json
    ? '${jsonEncode({'paths': paths, 'filter': filterIndex})}\n'
    : paths.map((path) => '$path\n').join();
