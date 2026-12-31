// The clipboard history overlay: everything copied, newest first, in the
// launcher's shape. Choosing an entry puts it back on the clipboard and closes
// the overlay, which hands the keyboard back to the window the user is about
// to paste into.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'package:moonswing/clipboard/clipboard_entry.dart';
import 'package:moonswing/clipboard/clipboard_store.dart';
import 'package:moonswing/history_overlay.dart';
import 'package:moonswing_core/icons/shell_glyph.dart';
import 'package:moonswing_core/icons/shell_icon.dart';
import 'package:moonsettings/settings/controls.dart';
import 'package:moonswing_core/shared_scopes.dart';
import 'package:moonswing_core/theme/theme_config.dart';
import 'package:moonswing_core/theme/tokens.dart';

/// How much of a text entry is laid out under the list. It scrolls, but a
/// copied log file is not all to be shaped for a pane five lines tall.
const int _previewChars = 4000;

class ClipboardOverlay extends StatefulWidget {
  const ClipboardOverlay({
    super.key,
    required this.closingNotifier,
    required this.onClosed,
    required this.onCopy,
    this.store,
    this.now,
  });

  final ValueNotifier<bool> closingNotifier;
  final VoidCallback onClosed;

  /// Puts an entry back on the clipboard. The root's, because a copy that
  /// fails does so after this overlay has gone.
  final void Function(ClipboardEntry entry) onCopy;

  /// Defaults to the singleton; a widget test passes its own.
  final ClipboardHistoryStore? store;

  /// The clock the copy times are written against. For tests.
  final DateTime Function()? now;

  @override
  State<ClipboardOverlay> createState() => _ClipboardOverlayState();
}

class _ClipboardOverlayState extends State<ClipboardOverlay> {
  late final ClipboardHistoryStore _store =
      widget.store ?? ClipboardHistoryStore.instance;

  @override
  void initState() {
    super.initState();
    // The overlay's own lease, so the history keeps recording while it is open
    // even if the bar that opened it goes away (a monitor unplugged).
    _store.acquire();
  }

  @override
  void dispose() {
    _store.release();
    super.dispose();
  }

  /// What the search looks in: the contents where they are words, and what the
  /// entry is called where they are not, so "png" and "video" find something.
  static String _searchText(ClipboardEntry entry) => [
    describeClipboardEntry(entry),
    if (entry.kind == ClipboardKind.files)
      ...entry.paths
    else
      entry.text ?? entry.mime,
  ].join('\n');

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _store,
    builder: (context, _) => _build(context),
  );

  Widget _build(BuildContext context) {
    final entries = _store.entries;
    final pinned = entries.where((e) => e.pinned).length;
    final now = (widget.now ?? DateTime.now)();
    return HistoryOverlay<ClipboardEntry>(
      closingNotifier: widget.closingNotifier,
      onClosed: widget.onClosed,
      hint: 'Search the clipboard history…',
      items: entries,
      idOf: (entry) => entry.id,
      searchText: _searchText,
      loading: !_store.loaded,
      summary: entries.isEmpty
          ? null
          : [
              entries.length == 1 ? '1 item' : '${entries.length} items',
              if (pinned > 0) '$pinned pinned',
            ].join(', '),
      viewControls: [
        // Only while there is something it would remove: pinned entries are
        // exactly the ones it keeps.
        if (entries.length > pinned)
          HistoryControl(
            label: pinned > 0 ? 'Clear unpinned' : 'Clear',
            icon: ShellGlyph.trashCan,
            onTap: _store.clear,
          ),
      ],
      notice: switch (_store.error) {
        null => null,
        final error => SettingsBanner(
          title: _store.unsupported
              ? 'Not recording what you copy'
              : 'Clipboard history stopped',
          message: error,
          action: SettingsActionButton(
            label: 'Retry',
            compact: true,
            onTap: _store.retry,
          ),
        ),
      },
      empty: const HistoryEmpty(
        icon: ShellGlyph.clipboard,
        title: 'Nothing copied yet',
        message:
            'Text, pictures and files you copy appear here. Choose one to '
            'copy it again, then paste it wherever you like.',
      ),
      rowBuilder: (context, entry) =>
          _ClipboardRow(entry: entry, store: _store, now: now),
      previewBuilder: (context, entry) =>
          _ClipboardPreview(entry: entry, store: _store),
      itemControls: (entry, finish) => [
        HistoryControl(
          label: 'Copy',
          icon: ShellGlyph.copy,
          shortcut: 'Enter',
          onTap: () => finish(() => widget.onCopy(entry)),
        ),
        HistoryControl(
          label: entry.pinned ? 'Unpin' : 'Pin',
          icon: ShellGlyph.pin,
          shortcut: 'Ctrl+P',
          onTap: () => _store.togglePin(entry),
        ),
        HistoryControl(
          label: 'Delete',
          icon: ShellGlyph.trashCan,
          shortcut: 'Del',
          onTap: () => _store.remove(entry),
        ),
      ],
      onSelect: widget.onCopy,
      onDelete: _store.remove,
      shortcuts: {LogicalKeyboardKey.keyP: _store.togglePin},
    );
  }
}

class _ClipboardRow extends StatelessWidget {
  const _ClipboardRow({
    required this.entry,
    required this.store,
    required this.now,
  });

  final ClipboardEntry entry;
  final ClipboardHistoryStore store;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final what = describeClipboardEntry(entry);
    final (title, detail) = switch (entry.kind) {
      ClipboardKind.text => (historyOneLine(entry.text ?? ''), ''),
      ClipboardKind.files => (entry.paths.map(fileBaseName).join(', '), what),
      _ => (what, formatClipboardSize(entry.size)),
    };
    return Row(
      children: [
        SizedBox(
          width: 28,
          height: 28,
          child: entry.kind == ClipboardKind.image
              ? _Thumbnail(path: store.payloadPath(entry)!)
              : Center(
                  child: ShellIcon(
                    _kindIcon(entry),
                    size: ShellFontSizes.label,
                    color: theme.muted,
                  ),
                ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: HistoryRowText(
            title: title,
            detail: detail,
            trailing: formatCopiedAt(entry.copiedAt, now),
          ),
        ),
        if (entry.pinned) ...[
          const SizedBox(width: 10),
          ShellIcon(
            ShellGlyph.pin,
            size: ShellFontSizes.caption,
            color: theme.popupForeground,
          ),
        ],
      ],
    );
  }

  static ShellGlyph _kindIcon(ClipboardEntry entry) => switch (entry.kind) {
    ClipboardKind.text => ShellGlyph.alignLeft,
    ClipboardKind.image => ShellGlyph.image,
    ClipboardKind.files => ShellGlyph.folderOpen,
    ClipboardKind.media =>
      entry.mime.toLowerCase().startsWith('video/')
          ? ShellGlyph.film
          : ShellGlyph.music,
    ClipboardKind.binary => ShellGlyph.file,
  };
}

/// The selected entry, as much of it as there is room for.
class _ClipboardPreview extends StatelessWidget {
  const _ClipboardPreview({required this.entry, required this.store});

  final ClipboardEntry entry;
  final ClipboardHistoryStore store;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    switch (entry.kind) {
      case ClipboardKind.text:
        return SingleChildScrollView(
          child: Text(
            clipboardTextPreview(entry.text ?? '', maxChars: _previewChars),
            style: TextStyle(
              fontSize: ShellFontSizes.body,
              height: 1.3,
              color: theme.popupForeground,
            ),
          ),
        );
      case ClipboardKind.image:
        return _Thumbnail(path: store.payloadPath(entry)!);
      case ClipboardKind.files:
        return _FileList(paths: entry.paths);
      case ClipboardKind.media:
      case ClipboardKind.binary:
        return Align(
          alignment: Alignment.topLeft,
          child: Text(
            entry.mime,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: ShellFontSizes.body,
              color: theme.muted,
            ),
          ),
        );
    }
  }
}

/// A picture, scaled down to its box. Decoded at the size it is drawn, not the
/// size it was copied at: a 4K screenshot decoded whole is 33MB of memory per
/// row.
class _Thumbnail extends StatelessWidget {
  const _Thumbnail({required this.path});

  final String path;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : 64.0;
        return Align(
          alignment: Alignment.centerLeft,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(ShellRadii.control),
            child: Image.file(
              File(path),
              height: height,
              fit: BoxFit.contain,
              alignment: Alignment.centerLeft,
              cacheHeight: (height * dpr).round(),
              filterQuality: FilterQuality.medium,
              gaplessPlayback: true,
              errorBuilder: (context, _, _) => ShellIcon(
                ShellGlyph.image,
                size: 28,
                color: theme.popupForeground.withValues(alpha: 0.3),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// How many of a copied-files entry's paths are laid out.
const int _previewFiles = 50;

/// The files of a copied-files entry, by path. A single picture is drawn as
/// itself.
class _FileList extends StatelessWidget {
  const _FileList({required this.paths});

  final List<String> paths;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    if (paths.length == 1 &&
        fileKindForPath(paths.single) == ClipboardFileKind.image) {
      return Row(
        children: [
          // Capped, or a panorama would squeeze its own name off the card.
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 240),
            child: _Thumbnail(path: paths.single),
          ),
          const SizedBox(width: 10),
          Expanded(child: _fileRow(theme, paths.single)),
        ],
      );
    }
    final rest = paths.length - _previewFiles;
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final path in paths.take(_previewFiles)) _fileRow(theme, path),
          if (rest > 0)
            Text(
              '$rest more',
              style: TextStyle(
                fontSize: ShellFontSizes.secondary,
                color: theme.muted,
              ),
            ),
        ],
      ),
    );
  }

  Widget _fileRow(ThemeConfig theme, String path) {
    final glyph = switch (fileKindForPath(path)) {
      ClipboardFileKind.image => ShellGlyph.fileImage,
      ClipboardFileKind.video => ShellGlyph.fileVideo,
      ClipboardFileKind.audio => ShellGlyph.fileAudio,
      ClipboardFileKind.document => ShellGlyph.fileText,
      ClipboardFileKind.folder => ShellGlyph.folder,
      ClipboardFileKind.other => ShellGlyph.file,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Row(
        children: [
          SizedBox(
            width: 14,
            child: ShellIcon(
              glyph,
              size: ShellFontSizes.secondary,
              color: theme.muted,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              path,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: ShellFontSizes.body,
                color: theme.popupForeground,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
