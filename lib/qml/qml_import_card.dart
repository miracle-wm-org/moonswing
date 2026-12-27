// "Add Quickshell module…": a card on the bar where a link is pasted, what
// it names is downloaded, and one of the modules that arrived is picked —
// which writes it into the panel's layout.
//
// A link straight to one `.qml` file needs no picking: it is added as soon
// as it is on disk. A link to a repository lists what a bar can show, the
// likeliest first, and a click adds one.
//
// The card is one fixed box, like every popup on the bar that changes what
// it shows (GTK places a popup once, from its first frame): the field stays
// where it is and everything below it is one area that is a hint, a
// spinner, a reason or a list.

import 'dart:async';
import 'dart:isolate';

import 'package:flutter/widgets.dart';
import 'package:moonsettings/settings/controls.dart';
import 'package:moonswing/qml/qml_fetch.dart';
import 'package:moonswing_core/hover_region.dart';
import 'package:moonswing_core/icons/shell_glyph.dart';
import 'package:moonswing_core/icons/shell_icon.dart';
import 'package:moonswing_core/loading_indicator.dart';
import 'package:moonswing_core/popup_surface.dart';
import 'package:moonswing_core/shared_scopes.dart';
import 'package:moonswing_core/shell_text_root.dart';
import 'package:moonswing_core/theme/tokens.dart';

const double kQmlImportWidth = 440;
const double kQmlImportHeight = 480;

/// The height of one module's row in the list.
const double kQmlImportRowExtent = 44;

enum QmlImportStage { idle, fetching, ready, failed }

typedef QmlScan = Future<List<QmlCandidate>> Function(String directory);

class QmlImportController extends ChangeNotifier {
  QmlImportController({
    QmlFetcher? fetcher,
    required Set<String> knownModules,
    QmlScan? scan,
  })  : fetcher = fetcher ?? QmlFetcher(),
        _scan = scan ?? ((directory) => _scanOffIsolate(directory, knownModules));

  final QmlFetcher fetcher;
  final QmlScan _scan;

  QmlImportStage stage = QmlImportStage.idle;

  /// What is being fetched, or was.
  String source = '';
  String error = '';
  List<QmlCandidate> candidates = const [];
  String filter = '';

  /// A link named one file, which is on disk now: there is nothing to pick.
  QmlCandidate? direct;

  int _generation = 0;
  bool _disposed = false;

  /// A folder of a thousand files is a thousand short reads: off the
  /// isolate every bar is drawn on.
  static Future<List<QmlCandidate>> _scanOffIsolate(
      String directory, Set<String> known) {
    return Isolate.run(
        () => scanQmlModules(directory, knowsModule: known.contains));
  }

  /// The folders downloaded before, to pick from again without a download.
  List<String> get downloads => listQmlDownloads(fetcher.directory);

  List<QmlCandidate> get shown {
    final words = filter.trim().toLowerCase();
    if (words.isEmpty) return candidates;
    return [
      for (final c in candidates)
        if (c.relative.toLowerCase().contains(words)) c,
    ];
  }

  void setFilter(String text) {
    if (text == filter) return;
    filter = text;
    notifyListeners();
  }

  /// Back to the field, to name another source.
  void reset() {
    _generation++;
    stage = QmlImportStage.idle;
    candidates = const [];
    filter = '';
    error = '';
    direct = null;
    notifyListeners();
  }

  Future<void> fetch(String input) async {
    final parsed = parseQmlSource(input);
    if (parsed == null) {
      _fail(input.trim().isEmpty
          ? 'Paste a repository or a link to a .qml file'
          : '"${input.trim()}" is not a repository or a link to a .qml file');
      return;
    }
    await _run('$parsed', () => fetcher.fetch(parsed));
  }

  /// Lists a folder that is already here.
  Future<void> open(String directory) => _run(
      directory.substring(directory.lastIndexOf('/') + 1),
      () async => QmlDownload(directory, LocalSource(directory)));

  Future<void> _run(String name, Future<QmlDownload> Function() get) async {
    final generation = ++_generation;
    source = name;
    stage = QmlImportStage.fetching;
    error = '';
    direct = null;
    filter = '';
    notifyListeners();
    try {
      final download = await get();
      if (generation != _generation || _disposed) return;
      final selected = download.selected;
      final isFile = selected != null && selected.endsWith('.qml');
      // A folder the link pointed at is the part of the repository meant.
      final directory = selected != null && !isFile ? selected : download.directory;
      final found = await _scan(directory);
      if (generation != _generation || _disposed) return;
      candidates = found;
      if (isFile) {
        direct = found.where((c) => c.path == selected).firstOrNull ??
            QmlCandidate(
              path: selected,
              relative: selected.substring(selected.lastIndexOf('/') + 1),
              rootType: '',
              kind: QmlFileKind.widget,
              missing: const [],
              score: 0,
            );
      }
      stage = QmlImportStage.ready;
      notifyListeners();
    } on QmlFetchException catch (e) {
      if (generation == _generation) _fail(e.message);
    } catch (e) {
      if (generation == _generation) _fail('$e');
    }
  }

  void _fail(String reason) {
    if (_disposed) return;
    stage = QmlImportStage.failed;
    error = reason;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    super.dispose();
  }
}

class QmlImportCard extends StatefulWidget {
  const QmlImportCard({
    super.key,
    this.controller,
    this.knownModules = const {},
    required this.onAdd,
    required this.onClose,
    this.where = '',
  });

  /// The card's state. With none given the card makes its own, over the
  /// real fetcher, and disposes it when it closes.
  final QmlImportController? controller;

  /// The modules the engine has, for a card that makes its own controller:
  /// what a file imports beyond them is named on its row.
  final Set<String> knownModules;

  /// Adds a module to the bar. The card closes itself afterwards.
  final void Function(QmlCandidate candidate) onAdd;
  final VoidCallback onClose;

  /// Which part of which bar it is added to, for the heading.
  final String where;

  @override
  State<QmlImportCard> createState() => _QmlImportCardState();
}

class _QmlImportCardState extends State<QmlImportCard> {
  final TextEditingController _field = TextEditingController();
  final FocusNode _focus = FocusNode();

  late final QmlImportController _c = widget.controller ??
      QmlImportController(knownModules: widget.knownModules);

  @override
  void initState() {
    super.initState();
    _c.addListener(_changed);
  }

  @override
  void dispose() {
    _c.removeListener(_changed);
    if (widget.controller == null) _c.dispose();
    _field.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    // A link to one file is added the moment it has arrived.
    final direct = _c.direct;
    if (_c.stage == QmlImportStage.ready && direct != null) {
      _c.direct = null;
      _add(direct);
      return;
    }
    setState(() {});
  }

  void _add(QmlCandidate candidate) {
    widget.onAdd(candidate);
    widget.onClose();
  }

  void _submit(String text) {
    if (_c.stage == QmlImportStage.ready) return;
    _c.fetch(text);
  }

  void _another() {
    _field.clear();
    _c.reset();
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final listing = _c.stage == QmlImportStage.ready;
    return ShellTextRoot(
      style: TextStyle(
        color: theme.popupForeground,
        fontSize: ShellFontSizes.body,
      ),
      child: PopupCard(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (listing)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: HoverRegion(
                      onTap: _another,
                      builder: (context, hovered) => Container(
                        width: 24,
                        height: 24,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: hovered
                              ? theme.surfaceHover.atMostAlpha(0.16)
                              : null,
                          borderRadius:
                              BorderRadius.circular(ShellRadii.barButton),
                        ),
                        child: ShellIcon(ShellGlyph.arrowLeft,
                            size: 11, color: theme.popupForeground),
                      ),
                    ),
                  ),
                Expanded(
                  child: Text(
                    listing
                        ? _c.source
                        : 'Add a Quickshell module${widget.where}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: SettingsTextField(
                    controller: _field,
                    focusNode: _focus,
                    autofocus: true,
                    selectAllOnFocus: false,
                    hint: listing
                        ? 'Filter…'
                        : 'owner/repository, or a link to a .qml file',
                    onChanged: listing ? _c.setFilter : (_) {},
                    onSubmitted: _submit,
                  ),
                ),
                if (!listing) ...[
                  const SizedBox(width: 8),
                  SettingsActionButton(
                    label: 'Fetch',
                    primary: true,
                    loading: _c.stage == QmlImportStage.fetching,
                    enabled: _c.stage != QmlImportStage.fetching,
                    onTap: () => _submit(_field.text),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            Expanded(child: _body(context)),
            const SizedBox(height: 8),
            Text(
              'A module is a program: it can run commands as you. '
              'Add only what you trust.',
              style: TextStyle(
                  color: theme.muted, fontSize: ShellFontSizes.secondary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final theme = ThemeScope.of(context);
    Widget note(String text, {Color? color}) => Align(
          alignment: Alignment.topLeft,
          child: Text(text,
              style: TextStyle(
                  color: color ?? theme.muted,
                  fontSize: ShellFontSizes.secondary)),
        );
    switch (_c.stage) {
      case QmlImportStage.fetching:
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 10,
            children: [
              const LoadingIndicator(size: 20),
              Text('Fetching ${_c.source}…',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: theme.muted)),
            ],
          ),
        );
      case QmlImportStage.failed:
        return note(_c.error, color: kErrorColor);
      case QmlImportStage.ready:
        final shown = _c.shown;
        if (shown.isEmpty) {
          return note(_c.candidates.isEmpty
              ? 'Nothing in ${_c.source} is something a bar can show.'
              : 'No module matches "${_c.filter.trim()}".');
        }
        return ListView.builder(
          itemExtent: kQmlImportRowExtent,
          scrollCacheExtent:
              const ScrollCacheExtent.pixels(kQmlImportRowExtent * 4),
          itemCount: shown.length,
          itemBuilder: (context, index) => _CandidateRow(
            key: ValueKey(shown[index].path),
            candidate: shown[index],
            onTap: () => _add(shown[index]),
          ),
        );
      case QmlImportStage.idle:
        final downloads = _c.downloads;
        if (downloads.isEmpty) {
          return note('A repository is downloaded into '
              '~/.config/moonswing/qml and what it holds is listed here; '
              'click a module to put it on the bar.\n\n'
              'A link to one .qml file adds that file.');
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            note('Already downloaded'),
            const SizedBox(height: 4),
            Expanded(
              child: ListView.builder(
                itemExtent: 32,
                itemCount: downloads.length,
                itemBuilder: (context, index) {
                  final directory = downloads[index];
                  return _Row(
                    key: ValueKey(directory),
                    onTap: () => _c.open(directory),
                    icon: ShellGlyph.folder,
                    title: directory.substring(directory.lastIndexOf('/') + 1),
                  );
                },
              ),
            ),
          ],
        );
    }
  }
}

class _CandidateRow extends StatelessWidget {
  const _CandidateRow({super.key, required this.candidate, required this.onTap});

  final QmlCandidate candidate;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final missing = candidate.missing;
    return _Row(
      onTap: onTap,
      icon: candidate.kind == QmlFileKind.bar
          ? ShellGlyph.columns
          : ShellGlyph.code,
      title: candidate.name,
      detail: [
        if (candidate.kind == QmlFileKind.bar) 'a whole bar',
        if (candidate.folder.isNotEmpty) candidate.folder,
      ].join(' · '),
      warning: missing.isEmpty ? null : 'needs ${missing.join(', ')}',
    );
  }
}

/// One clickable line of the card: an icon, a name, and what there is to
/// say under it.
class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.onTap,
    required this.icon,
    required this.title,
    this.detail = '',
    this.warning,
  });

  final VoidCallback onTap;
  final ShellGlyph icon;
  final String title;
  final String detail;
  final String? warning;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final second = [
      if (detail.isNotEmpty) detail,
    ].join();
    final content = Row(
      children: [
        SizedBox(
          width: 22,
          child: ShellIcon(icon, size: 12, color: theme.accentText),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
              if (second.isNotEmpty || warning != null)
                Text.rich(
                  TextSpan(children: [
                    if (second.isNotEmpty) TextSpan(text: second),
                    if (second.isNotEmpty && warning != null)
                      const TextSpan(text: ' · '),
                    if (warning != null)
                      TextSpan(
                          text: warning,
                          style: const TextStyle(color: kWarningColor)),
                  ]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      color: theme.muted, fontSize: ShellFontSizes.secondary),
                ),
            ],
          ),
        ),
      ],
    );
    // The row's own boundary: a tint under the pointer repaints one row.
    return RepaintBoundary(
      child: HoverRegion(
        onTap: onTap,
        builder: (context, hovered) => DecoratedBox(
          decoration: BoxDecoration(
            color: hovered ? theme.surfaceHover.atMostAlpha(0.16) : null,
            borderRadius: BorderRadius.circular(ShellRadii.barButton),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: content,
          ),
        ),
      ),
    );
  }
}
