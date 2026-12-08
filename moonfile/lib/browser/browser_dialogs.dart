// The cards the browser asks and tells with: what to do about names that
// are already taken, and what a file is.

import 'dart:isolate';

import 'package:flutter/widgets.dart';
import 'package:moonswing_host/format.dart';
import 'package:moonswing_host/moonswing_host.dart';

import 'package:moonfile/browser/browser_content.dart';
import 'package:moonfile/browser/browser_floats.dart';
import 'package:moonfile/files/file_entry.dart';
import 'package:moonfile/files/file_kind.dart';
import 'package:moonfile/files/file_native.dart';
import 'package:moonfile/files/file_operations.dart';
import 'package:moonfile/files/paths.dart';

/// Asks what a copy or a move should do about [names], which the folder it
/// is going to already has. [onChosen] is answered with the choice, or null
/// when nothing is to happen at all.
class BrowserConflictDialog extends StatelessWidget {
  const BrowserConflictDialog({
    super.key,
    required this.names,
    required this.destination,
    required this.onChosen,
  });

  final List<String> names;
  final String destination;
  final ValueChanged<ConflictPolicy?> onChosen;

  @override
  Widget build(BuildContext context) {
    final where = '“${basenameOf(destination)}”';
    final one = names.length == 1;
    return BrowserDialogCard(
      title: one
          ? '“${names.single}” is already in $where'
          : '${names.length} of these are already in $where',
      width: 480,
      actions: [
        MoonswingActionButton(label: 'Cancel', onTap: () => onChosen(null)),
        MoonswingActionButton(
          label: 'Skip',
          onTap: () => onChosen(ConflictPolicy.skip),
        ),
        MoonswingActionButton(
          label: 'Keep both',
          onTap: () => onChosen(ConflictPolicy.keepBoth),
        ),
        MoonswingActionButton(
          label: 'Replace',
          destructive: true,
          onTap: () => onChosen(ConflictPolicy.replace),
        ),
      ],
      child: BrowserDialogText(
        one
            ? 'Replacing it overwrites what is there. Keeping both gives '
                  'the new one another name.'
            : '${names.take(3).map((n) => '“$n”').join(', ')}'
                  '${names.length > 3 ? ' and ${names.length - 3} more' : ''}. '
                  'Replacing overwrites what is there. Keeping both gives the '
                  'new ones other names.',
        dim: true,
      ),
    );
  }
}

/// Asks before a save writes over [name].
class BrowserReplaceDialog extends StatelessWidget {
  const BrowserReplaceDialog({
    super.key,
    required this.name,
    required this.onAnswered,
  });

  final String name;
  final ValueChanged<bool> onAnswered;

  @override
  Widget build(BuildContext context) => BrowserDialogCard(
    title: 'Replace “$name”?',
    actions: [
      MoonswingActionButton(label: 'Cancel', onTap: () => onAnswered(false)),
      MoonswingActionButton(
        label: 'Replace',
        destructive: true,
        onTap: () => onAnswered(true),
      ),
    ],
    child: const BrowserDialogText(
      'A file with that name is already here. Saving over it replaces what '
      'it holds.',
      dim: true,
    ),
  );
}

/// The bytes under each of [paths], added up on another isolate: a folder
/// can be a long walk.
Future<int> measurePaths(List<String> paths) => Isolate.run(() {
  var total = 0;
  for (final path in paths) {
    total += sizeOnDisk(path);
  }
  return total;
});

/// What [entries] are: one entry's particulars, or a count and a size for
/// several.
class BrowserPropertiesDialog extends StatefulWidget {
  const BrowserPropertiesDialog({
    super.key,
    required this.entries,
    required this.onClose,
    required this.onChanged,
    this.measure = measurePaths,
  });

  final List<FileEntry> entries;
  final VoidCallback onClose;

  /// A permission was changed here, and the folder should be read again.
  final VoidCallback onChanged;
  final Future<int> Function(List<String> paths) measure;

  @override
  State<BrowserPropertiesDialog> createState() =>
      _BrowserPropertiesDialogState();
}

class _BrowserPropertiesDialogState extends State<BrowserPropertiesDialog> {
  int? _bytes;
  late int _mode = widget.entries.length == 1 ? widget.entries.single.mode : 0;
  String? _problem;

  static const int _executable = 0x49; // 0111

  bool get _needsMeasuring =>
      widget.entries.length > 1 || widget.entries.single.isDirectory;

  @override
  void initState() {
    super.initState();
    if (_needsMeasuring) {
      widget
          .measure([for (final entry in widget.entries) entry.path])
          .then(
            (bytes) {
              if (mounted) setState(() => _bytes = bytes);
            },
            onError: (Object _) {
              if (mounted) setState(() => _bytes = -1);
            },
          );
    }
  }

  String get _size {
    if (!_needsMeasuring) {
      final size = widget.entries.single.size;
      if (size < 0) return 'Unknown';
      return size < 1024
          ? (size == 1 ? '1 byte' : '$size bytes')
          : '${formatBytes(size)} ($size bytes)';
    }
    return switch (_bytes) {
      null => 'Measuring…',
      < 0 => 'Unknown',
      final bytes => formatBytes(bytes),
    };
  }

  void _setExecutable(bool on) {
    final entry = widget.entries.single;
    final next = on ? _mode | _executable : _mode & ~_executable;
    if (!setFileMode(entry.path, next)) {
      setState(() => _problem = 'The permissions could not be changed.');
      return;
    }
    setState(() {
      _mode = next;
      _problem = null;
    });
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final entries = widget.entries;
    final single = entries.length == 1 ? entries.single : null;
    final rows = <(String, String)>[
      if (single != null) ...[
        ('Kind', kindLabel(single)),
        ('Location', tildePath(parentOf(single.originalPath ?? single.path))),
        ('Size', _size),
        if (single.linkTarget case final target?) ('Links to', target),
        if (single.modified case final modified?)
          ('Modified', formatFullDate(modified)),
        if (single.deletedAt case final deleted?)
          ('Deleted', formatFullDate(deleted)),
        if (!single.isBroken) ('Permissions', formatMode(_mode)),
      ] else ...[
        ('Location', tildePath(parentOf(entries.first.path))),
        ('Size', _size),
      ],
    ];
    final canMark =
        single != null &&
        !single.isDirectory &&
        !single.isSymlink &&
        !single.isTrashed;
    return BrowserDialogCard(
      title: single?.name ?? '${entries.length} items',
      width: 460,
      actions: [
        MoonswingActionButton(
          label: 'Close',
          primary: true,
          onTap: widget.onClose,
        ),
      ],
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (single != null) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: EntryIcon(entry: single, box: 48),
              ),
              const SizedBox(height: 12),
            ],
            for (final (label, value) in rows) _PropertyRow(label, value),
            if (canMark) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  const Expanded(
                    child: BrowserDialogText('Allow running as a program'),
                  ),
                  MoonswingToggle(
                    value: _mode & _executable != 0,
                    onChanged: _setExecutable,
                  ),
                ],
              ),
            ],
            if (_problem case final problem?) ...[
              const SizedBox(height: 8),
              BrowserDialogText(problem, color: kMoonswingErrorColor),
            ],
          ],
        ),
      ),
    );
  }
}

class _PropertyRow extends StatelessWidget {
  const _PropertyRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final style = MoonswingStyle.of(context);
    final text = TextStyle(
      fontSize: MoonswingFontSizes.body,
      fontFamily: style.fontFamily,
      height: 1.35,
      color: style.popupForeground,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 104,
            child: Text(
              label,
              style: text.copyWith(
                color: style.popupForeground.withValues(alpha: 0.6),
              ),
            ),
          ),
          Expanded(child: Text(value, style: text)),
        ],
      ),
    );
  }
}
