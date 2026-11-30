// The one seam between the board and whatever it is running in.
//
// The board is the same code in two places: the overview's Kanban tab inside
// the Moonswing shell, and the standalone `moonkan` app. Everything about it
// that is the board — the store, the database, the columns, the cards, the
// editor, the backups and standup cards — lives in this package. Everything
// the board needs from *around* it is asked of a [KanbanHost]: the palette and
// icons it is drawn in, the form controls it is built from, how a link is
// opened and text copied, and the few things only an embedding knows (where
// Settings › Accounts is, which day a week starts on, what floats over it).
//
// The shell's host hands it the shell's own theme, icon pack and settings
// controls, so the embedded board is drawn exactly as every other overview tab
// is; the standalone app's host draws the same specs with controls of its own.
// The board never imports either: this package cannot see the shell, which is
// what lets the app run without it.

import 'package:flutter/widgets.dart';

import 'package:moonkan/host/kanban_controls.dart';
import 'package:moonkan/host/kanban_glyph.dart';
import 'package:moonkan/host/kanban_style.dart';

/// What a copy to the clipboard came to.
enum KanbanCopyResult {
  copied,

  /// The tool that copies is not installed — [KanbanHost.copyToolPackage]
  /// names what to install.
  unavailable,

  /// The tool ran and failed.
  failed,
}

/// Rich chips for links a card's text carries — a GitHub issue drawn with its
/// title and state, say — supplied by an embedding that has an account to read
/// them with.
///
/// A [Listenable] because whether chips can be drawn at all (an account signed
/// in or out) changes under an open board; a card that carries a link [handles]
/// listens, and no other card does.
abstract interface class KanbanLinkChips implements Listenable {
  /// Whether [url] is a link this draws as a chip.
  bool handles(String url);

  /// Whether chips are drawn now. False draws every link as underlined text.
  bool get enabled;

  /// The chip for [url], which [handles] answered true for.
  InlineSpan chip(
    String url, {
    required bool highlighted,
    required double fontSize,
    required VoidCallback onOpen,
  });
}

/// Everything the board asks of what it is running in.
///
/// Reached with [KanbanHost.of]: from the nearest [KanbanHostScope], else
/// [KanbanHost.instance], which an embedding sets once at start-up so that a
/// surface it did not wrap still finds it.
abstract class KanbanHost {
  const KanbanHost();

  /// The process-wide host, used where no [KanbanHostScope] is above. Null
  /// until an embedding sets it.
  static KanbanHost? instance;

  static KanbanHost of(BuildContext context) {
    final scope = context
        .getInheritedWidgetOfExactType<KanbanHostScope>()
        ?.host;
    final host = scope ?? instance;
    if (host == null) {
      throw FlutterError(
        'No KanbanHost: wrap the board in a KanbanHostScope, or set '
        'KanbanHost.instance at start-up.',
      );
    }
    return host;
  }

  // --- the look ------------------------------------------------------------

  /// The palette and font, read in [context] so a theme change rebuilds
  /// whatever asked.
  KanbanStyle style(BuildContext context);

  /// [glyph] at [size] in [color].
  Widget icon(
    BuildContext context,
    KanbanGlyph glyph, {
    required double size,
    Color? color,
  });

  /// Whatever the embedding needs above the board for its fields and keys to
  /// work — editing shortcuts, Tab between fields — when no app widget above
  /// it supplies them. [board] is returned unchanged when nothing is needed.
  Widget wrapBoard(BuildContext context, Widget board) => board;

  // --- the controls ----------------------------------------------------------
  //
  // One builder per control in `kanban_controls.dart`, each handed the spec
  // widget whose build called it.

  Widget actionButton(BuildContext context, KanbanActionButton spec);
  Widget banner(BuildContext context, KanbanBanner spec);
  Widget dropdown<T>(BuildContext context, KanbanDropdown<T> spec);
  Widget hint(BuildContext context, KanbanHint spec);
  Widget iconButton(BuildContext context, KanbanIconButton spec);
  Widget optionButton(BuildContext context, KanbanOptionButton spec);
  Widget textField(BuildContext context, KanbanTextField spec);
  Widget toggle(BuildContext context, KanbanToggle spec);
  Widget tooltip(BuildContext context, KanbanTooltip spec);
  Widget datePickerButton(BuildContext context, KanbanDatePickerButton spec);
  Widget list(BuildContext context, KanbanList spec);
  Widget listAddField(BuildContext context, KanbanListAddField spec);
  Widget menuCard(BuildContext context, KanbanMenuCard spec);
  Widget popupCard(BuildContext context, KanbanPopupCard spec);
  Widget searchField(BuildContext context, KanbanSearchField spec);
  Widget loadingIndicator(BuildContext context, KanbanLoadingIndicator spec);

  /// Asks the user to confirm, and answers whether they did.
  Future<bool> confirm(
    BuildContext context, {
    required String title,
    required String message,
    required String confirmLabel,
    String? warning,
  });

  // --- the embedding ---------------------------------------------------------

  /// The first day of the week, as [DateTime.monday]…[DateTime.sunday], for
  /// the date pickers.
  int weekStart(BuildContext context) => DateTime.sunday;

  /// Closes whatever the embedding floats over the board on its behalf (a
  /// date picker in the overview's root overlay), and answers whether there
  /// was anything — the board's Escape backs out of that first.
  bool dismissFloats(BuildContext context) => false;

  /// Opens wherever CalDAV accounts are signed in to, or null where this
  /// embedding has nowhere to send the user.
  VoidCallback? get openAccounts => null;

  /// The chips for links on cards, or null for plain links.
  KanbanLinkChips? linkChips(BuildContext context) => null;

  /// Opens [uri] — a web address, or a `file:` directory — with the user's
  /// default application, and answers whether one was started.
  bool openUri(String uri);

  /// Puts [text] on the clipboard.
  Future<KanbanCopyResult> copyText(String text);

  /// The package to install when [copyText] answers
  /// [KanbanCopyResult.unavailable].
  String get copyToolPackage => 'wl-clipboard';

  /// The command [copyText] runs, named when it fails.
  String get copyToolCommand => 'wl-copy';
}

/// Puts [host] above [child], for [KanbanHost.of].
class KanbanHostScope extends InheritedWidget {
  const KanbanHostScope({super.key, required this.host, required super.child});

  final KanbanHost host;

  @override
  bool updateShouldNotify(KanbanHostScope oldWidget) => host != oldWidget.host;
}
