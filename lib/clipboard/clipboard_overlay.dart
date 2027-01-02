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

/// The tallest a picture is shown. One is read whole at a glance, so it need
/// not fill the screen as a long text does.
const double _pictureHeight = 480;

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
        _RowButton(
          key: ValueKey(('copy', entry.id)),
          icon: ShellGlyph.copy,
          onTap: () => finish(() => widget.onCopy(entry)),
        ),
        _RowButton(
          key: ValueKey(('pin', entry.id)),
          icon: ShellGlyph.pin,
          active: entry.pinned,
          onTap: () => _store.togglePin(entry),
        ),
        _RowButton(
          key: ValueKey(('delete', entry.id)),
          icon: ShellGlyph.trashCan,
          hoverColor: kErrorColor,
          onTap: () => _store.remove(entry),
        ),
      ],
      onSelect: widget.onCopy,
      onDelete: _store.remove,
      shortcuts: {LogicalKeyboardKey.keyP: _store.togglePin},
    );
  }
}

/// One of a row's buttons. [active] is lit, on a tint of its own: a pinned
/// entry's pin, which is also how the list says it is pinned.
class _RowButton extends StatelessWidget {
  const _RowButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.active = false,
    this.hoverColor,
  });

  final ShellGlyph icon;
  final VoidCallback onTap;
  final bool active;
  final Color? hoverColor;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    return RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: active ? theme.popupForeground.withValues(alpha: 0.16) : null,
          borderRadius: BorderRadius.circular(ShellRadii.control),
        ),
        child: SettingsIconButton(
          icon: icon,
          size: ShellFontSizes.body,
          color: theme.popupForeground.withValues(alpha: active ? 1 : 0.55),
          // The row behind is a fill of the accent's in some palettes, so not
          // the accent.
          hoverColor: hoverColor ?? theme.popupForeground,
          onTap: onTap,
        ),
      ),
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

/// An entry in full, as short as its contents; what is taller than the room it
/// is given scrolls.
class _ClipboardPreview extends StatelessWidget {
  const _ClipboardPreview({required this.entry, required this.store});

  final ClipboardEntry entry;
  final ClipboardHistoryStore store;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    switch (entry.kind) {
      case ClipboardKind.text:
        return _TextPreview(text: entry.text ?? '');
      case ClipboardKind.image:
        return _Picture(path: store.payloadPath(entry)!);
      case ClipboardKind.files:
        return _FileList(paths: entry.paths);
      case ClipboardKind.media:
      case ClipboardKind.binary:
        return Text(
          '${entry.mime} · ${formatClipboardSize(entry.size)}',
          style: TextStyle(fontSize: ShellFontSizes.body, color: theme.muted),
        );
    }
  }
}

/// All of a text, in pieces: it may be two megabytes, and shaping that as one
/// paragraph would hold up every bar. Only the pieces in view are laid out.
class _TextPreview extends StatefulWidget {
  const _TextPreview({required this.text});

  final String text;

  @override
  State<_TextPreview> createState() => _TextPreviewState();
}

class _TextPreviewState extends State<_TextPreview> {
  late List<String> _pieces = clipboardTextPieces(widget.text);

  @override
  void didUpdateWidget(_TextPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.text != oldWidget.text) {
      _pieces = clipboardTextPieces(widget.text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    return _LazyColumn(
      count: _pieces.length,
      itemBuilder: (context, index) => Text(
        _pieces[index],
        style: TextStyle(
          fontSize: ShellFontSizes.body,
          height: 1.3,
          color: theme.popupForeground,
        ),
      ),
    );
  }
}

/// A scrolling column as short as its children, which builds only those in
/// view.
class _LazyColumn extends StatelessWidget {
  const _LazyColumn({required this.count, required this.itemBuilder});

  final int count;
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) => CustomScrollView(
    primary: false,
    shrinkWrap: true,
    slivers: [SliverList.builder(itemCount: count, itemBuilder: itemBuilder)],
  );
}

/// A picture at its own size, or as much smaller as the room makes it, and
/// decoded no larger than that.
class _Picture extends StatelessWidget {
  const _Picture({required this.path});

  final String path;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
    return Align(
      alignment: Alignment.topLeft,
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: _pictureHeight),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(ShellRadii.control),
          child: Image(
            image: ResizeImage(
              FileImage(File(path)),
              width: (kHistoryFloatWidth * dpr).round(),
              height: (_pictureHeight * dpr).round(),
              policy: ResizeImagePolicy.fit,
            ),
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
            gaplessPlayback: true,
            errorBuilder: (context, _, _) => ShellIcon(
              ShellGlyph.image,
              size: 28,
              color: theme.popupForeground.withValues(alpha: 0.3),
            ),
          ),
        ),
      ),
    );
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
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(child: _Picture(path: paths.single)),
          const SizedBox(height: 10),
          _fileRow(theme, paths.single),
        ],
      );
    }
    return _LazyColumn(
      count: paths.length,
      itemBuilder: (context, index) => _fileRow(theme, paths[index]),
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
