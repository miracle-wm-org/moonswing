// The one seam between a Flutter surface and the Moonswing environment it is
// drawn in.
//
// A client — the todo board (`moonkan`) is the first — is written once against
// [MoonswingHost] and runs in two places: embedded in the Moonswing shell, or
// as an app of its own. Everything it needs from *around* it is asked of the
// host: the palette and font it is drawn in, the icons, the form controls it is
// built from, how a link is opened, text copied and a notification posted, and
// the few things only an environment knows (which day a week starts on, what
// floats over the client, where accounts are signed in).
//
// The shell's host (`lib/shell_host.dart` in the shell) hands it the shell's
// own theme, icon pack and settings controls, so an embedded client is drawn
// exactly as the shell's own surfaces are. The standalone host
// (`package:moonswing_host/standalone.dart`) reads the same theme from the
// shell's files and draws the same specs with controls of its own. A client
// imports neither: this package cannot see the shell, which is what lets a
// client run without it.

import 'package:flutter/widgets.dart';

import 'package:moonswing_host/src/controls.dart';
import 'package:moonswing_host/src/glyph.dart';
import 'package:moonswing_host/src/style.dart';

/// What a copy to the clipboard came to.
enum MoonswingCopyResult {
  copied,

  /// The tool that copies is not installed — [MoonswingHost.copyToolPackage]
  /// names what to install.
  unavailable,

  /// The tool ran and failed.
  failed,
}

/// Rich chips for links in a client's text — a GitHub issue drawn with its
/// title and state, say — supplied by an environment that has an account to
/// read them with.
///
/// A [Listenable] because whether chips can be drawn at all (an account signed
/// in or out) changes while a client is showing; text that carries a link it
/// [handles] listens, and no other.
abstract interface class MoonswingLinkChips implements Listenable {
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

/// Everything a client asks of the Moonswing environment it runs in.
///
/// Reached with [MoonswingHost.of]: from the nearest [MoonswingHostScope],
/// else [MoonswingHost.instance], which an environment sets once at start-up
/// so that a surface it did not wrap still finds it.
///
/// An environment implements the abstract members; the others have the
/// answer an environment with nothing more to offer gives.
abstract class MoonswingHost {
  const MoonswingHost();

  /// The process-wide host, used where no [MoonswingHostScope] is above. Null
  /// until an environment sets it.
  static MoonswingHost? instance;

  static MoonswingHost of(BuildContext context) {
    final scope = context
        .getInheritedWidgetOfExactType<MoonswingHostScope>()
        ?.host;
    final host = scope ?? instance;
    if (host == null) {
      throw FlutterError(
        'No MoonswingHost: wrap the surface in a MoonswingHostScope, or set '
        'MoonswingHost.instance at start-up.',
      );
    }
    return host;
  }

  // --- the look ------------------------------------------------------------

  /// The palette and font, read in [context] so a theme change rebuilds
  /// whatever asked.
  MoonswingStyle style(BuildContext context);

  /// [glyph] at [size] in [color], in the environment's icon pack.
  Widget icon(
    BuildContext context,
    MoonswingGlyph glyph, {
    required double size,
    Color? color,
  });

  /// Whatever the environment needs above a client's surface for its fields
  /// and keys to work — editing shortcuts, Tab between fields — when no app
  /// widget above it supplies them. [surface] is returned unchanged when
  /// nothing is needed. A client wraps its root in this once.
  Widget wrapSurface(BuildContext context, Widget surface) => surface;

  // --- the controls ----------------------------------------------------------
  //
  // One builder per control in `controls.dart`, each handed the spec widget
  // whose build called it.

  Widget actionButton(BuildContext context, MoonswingActionButton spec);
  Widget banner(BuildContext context, MoonswingBanner spec);
  Widget dropdown<T>(BuildContext context, MoonswingDropdown<T> spec);
  Widget hint(BuildContext context, MoonswingHint spec);
  Widget iconButton(BuildContext context, MoonswingIconButton spec);
  Widget optionButton(BuildContext context, MoonswingOptionButton spec);
  Widget tab(BuildContext context, MoonswingTab spec);
  Widget textField(BuildContext context, MoonswingTextField spec);
  Widget toggle(BuildContext context, MoonswingToggle spec);
  Widget tooltip(BuildContext context, MoonswingTooltip spec);
  Widget datePickerButton(BuildContext context, MoonswingDatePickerButton spec);
  Widget list(BuildContext context, MoonswingList spec);
  Widget listAddField(BuildContext context, MoonswingListAddField spec);
  Widget menuCard(BuildContext context, MoonswingMenuCard spec);
  Widget popupCard(BuildContext context, MoonswingPopupCard spec);
  Widget searchField(BuildContext context, MoonswingSearchField spec);
  Widget loadingIndicator(BuildContext context, MoonswingLoadingIndicator spec);

  /// Asks the user to confirm, and answers whether they did.
  Future<bool> confirm(
    BuildContext context, {
    required String title,
    required String message,
    required String confirmLabel,
    String? warning,
  });

  // --- the environment -------------------------------------------------------

  /// The first day of the week, as [DateTime.monday]…[DateTime.sunday], for
  /// date pickers and calendars.
  int weekStart(BuildContext context) => DateTime.sunday;

  /// Closes whatever the environment floats over the client on its behalf (a
  /// date picker, a dropdown's list), and answers whether there was anything
  /// — a client's Escape backs out of that first.
  bool dismissFloats(BuildContext context) => false;

  /// Opens wherever accounts are signed in to (the shell's Settings ›
  /// Accounts), or null where this environment has nowhere to send the user.
  VoidCallback? get openAccountSettings => null;

  /// The chips for links in a client's text, or null for plain links.
  MoonswingLinkChips? linkChips(BuildContext context) => null;

  /// Opens [uri] — a web address, or a `file:` directory — with the user's
  /// default application, and answers whether one was started.
  bool openUri(String uri);

  /// Puts [text] on the clipboard.
  Future<MoonswingCopyResult> copyText(String text);

  /// The package to install when [copyText] answers
  /// [MoonswingCopyResult.unavailable].
  String get copyToolPackage => 'wl-clipboard';

  /// The command [copyText] runs, named when it fails.
  String get copyToolCommand => 'wl-copy';

  /// Posts a notification as [appName]: into the shell's own list where the
  /// client is embedded, to the session's notification daemon otherwise.
  /// Never expires — a client posts what has to still be there when the user
  /// looks. A session with nobody to post to costs the notification, which is
  /// logged, and nothing else.
  Future<void> notify({
    required String appName,
    required String summary,
    String body = '',
  });
}

/// Puts [host] above [child], for [MoonswingHost.of].
class MoonswingHostScope extends InheritedWidget {
  const MoonswingHostScope({
    super.key,
    required this.host,
    required super.child,
  });

  final MoonswingHost host;

  @override
  bool updateShouldNotify(MoonswingHostScope oldWidget) =>
      host != oldWidget.host;
}
