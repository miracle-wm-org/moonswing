// The bar's calculator button: a click opens Mooncalc's Calculator page in a
// popup.
//
// The calculator is the `mooncalc` package's, whole — the field, the tape, the
// keypad and the arithmetic — drawn through the shell's `MoonswingHost`. What is
// here is the button, the card's box, and the session the popups share.

import 'package:flutter/widgets.dart';
import 'package:mooncalc/calculator/calculator_page.dart';
import 'package:mooncalc/calculator/calculator_session.dart';
import 'package:moonswing_core/icons/shell_glyph.dart';
import 'package:moonswing_core/icons/shell_icon.dart';
import 'package:moonswing_core/module.dart';
import 'package:moonswing_core/popup_surface.dart';
import 'package:moonswing_core/shell_text_root.dart';
import 'package:moonswing_core/theme/theme_provider.dart';
import 'package:moonswing_core/theme/tokens.dart';
import 'package:moonswing_host/moonswing_host.dart';

import 'package:moonswing/bar_button.dart';
import 'package:moonswing/popup.dart';
import 'package:moonswing/scopes.dart';

/// The card's box. Fixed, because GTK places a popup once, from its first
/// frame; the page lays itself out in whatever it is given.
const double kCalculatorPopupWidth = 380;
const double kCalculatorPopupHeight = 500;

/// The tape, `ans` and what is typed, for the shell's life and shared by every
/// bar: a popup closes as focus moves to another window, and what was in it
/// should still be there when it is opened again.
final CalculatorSession _sharedSession = CalculatorSession();

/// The bar's calculator icon.
class CalculatorButton extends StatefulWidget {
  const CalculatorButton({super.key});

  @override
  State<CalculatorButton> createState() => _CalculatorButtonState();
}

class _CalculatorButtonState extends State<CalculatorButton>
    with PopupHost<CalculatorButton> {
  @override
  void dispose() {
    closePopup();
    super.dispose();
  }

  void _togglePopup() {
    if (isPopupOpen) {
      closePopup();
      return;
    }
    openBarPopup(
      context,
      preferredConstraints: const BoxConstraints.tightFor(
        width: kCalculatorPopupWidth,
        height: kCalculatorPopupHeight,
      ),
      child: ThemeProvider(
        child: CalculatorPopup(session: _sharedSession, onClose: closePopup),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => BarButton(
    active: isPopupOpen,
    // Tap-*down*, like every bar button that opens a popup: the coordinator's
    // reopen guard is armed and consumed inside the one pointer-down.
    onTapDown: (_) => _togglePopup(),
    child: ShellIcon(
      ShellGlyph.calculator,
      size: ShellFontSizes.label,
      color: ThemeScope.of(context).foreground,
    ),
  );
}

/// The popup: Mooncalc's [CalculatorPage] on the theme's popup card, filling
/// the box it is given.
class CalculatorPopup extends StatelessWidget {
  const CalculatorPopup({
    super.key,
    required this.session,
    required this.onClose,
  });

  final CalculatorSession session;

  /// Closes the popup: Escape with nothing typed.
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => ShellTextRoot(
    style: TextStyle(
      color: ThemeScope.of(context).popupForeground,
      fontSize: ShellFontSizes.body,
    ),
    child: PopupCard(
      // The keys' and copy buttons' tooltips float in the nearest overlay,
      // and a popup's window has none of its own.
      child: Overlay.wrap(
        child: Builder(
          builder: (context) => MoonswingHost.of(context).wrapSurface(
            context,
            CalculatorPage(session: session, onDismiss: onClose),
          ),
        ),
      ),
    ),
  );
}

final Module calculatorModule = Module.plain(
  configKey: 'calculator',
  builder: (context) => const CalculatorButton(),
);
