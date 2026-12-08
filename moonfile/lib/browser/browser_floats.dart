// What the browser floats over itself: a menu at the pointer, or a card in
// the middle over a scrim.
//
// Both are drawn in the browser's own box, never as a window of their own —
// the browser is embedded in a full-screen overlay as often as not, and a
// native popup parented to one of those is the compositor's to stack, which
// in practice means it never shows.

import 'package:flutter/widgets.dart';
import 'package:moonswing_host/moonswing_host.dart';

/// One thing floating over the browser.
@immutable
sealed class BrowserFloat {
  const BrowserFloat();
}

/// A menu whose top-left corner is at [at], in the browser's coordinates.
class BrowserMenu extends BrowserFloat {
  const BrowserMenu(this.at, this.entries);

  final Offset at;
  final List<MoonswingMenuEntry> entries;
}

/// A card in the middle of the browser. A click off it closes it unless it
/// is [modal], which a card that would lose what was typed is.
class BrowserDialog extends BrowserFloat {
  const BrowserDialog(this.child, {this.modal = false});

  final Widget child;
  final bool modal;
}

class BrowserFloatLayer extends StatelessWidget {
  const BrowserFloatLayer({
    super.key,
    required this.float,
    required this.onDismiss,
  });

  final BrowserFloat float;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) => switch (float) {
    BrowserMenu(:final at, :final entries) => Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => onDismiss(),
            onSecondaryTapDown: (_) => onDismiss(),
          ),
        ),
        Positioned.fill(
          child: CustomSingleChildLayout(
            delegate: _AtPointerLayout(at),
            // Absorbs clicks on the card's own chrome, which would otherwise
            // fall through to the barrier.
            child: Listener(
              behavior: HitTestBehavior.opaque,
              child: MoonswingMenuCard(
                entries: [
                  for (final entry in entries)
                    MoonswingMenuEntry(
                      label: entry.label,
                      icon: entry.icon,
                      enabled: entry.enabled,
                      // The menu goes first: what it starts may float
                      // something of its own.
                      onTap: () {
                        onDismiss();
                        entry.onTap();
                      },
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
    BrowserDialog(:final child, :final modal) => Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: modal ? null : onDismiss,
            child: ColoredBox(color: MoonswingStyle.of(context).scrim),
          ),
        ),
        Positioned.fill(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Center(
              child: Listener(
                behavior: HitTestBehavior.opaque,
                child: MoonswingPopupCard(child: child),
              ),
            ),
          ),
        ),
      ],
    ),
  };
}

/// Puts the menu's top-left corner at the pointer, slid back inside the
/// browser where it would hang off its right or bottom edge.
class _AtPointerLayout extends SingleChildLayoutDelegate {
  const _AtPointerLayout(this.at);

  final Offset at;

  static const double _margin = 4;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen().deflate(const EdgeInsets.all(_margin));

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    double fit(double at, double child, double room) {
      final most = room - child - _margin;
      if (most <= _margin) return _margin;
      return at.clamp(_margin, most);
    }

    return Offset(
      fit(at.dx, childSize.width, size.width),
      fit(at.dy, childSize.height, size.height),
    );
  }

  @override
  bool shouldRelayout(_AtPointerLayout oldDelegate) => oldDelegate.at != at;
}

/// The frame every dialog card shares: a title, what it says or asks, and
/// its buttons at the bottom right.
class BrowserDialogCard extends StatelessWidget {
  const BrowserDialogCard({
    super.key,
    required this.title,
    required this.child,
    required this.actions,
    this.width = 420,
  });

  final String title;
  final Widget child;
  final List<Widget> actions;
  final double width;

  @override
  Widget build(BuildContext context) {
    final style = MoonswingStyle.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: width),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: MoonswingFontSizes.title,
                fontFamily: style.fontFamily,
                fontWeight: FontWeight.w600,
                color: style.popupForeground,
              ),
            ),
            const SizedBox(height: 12),
            Flexible(child: child),
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              // Each as wide as its label: a host's button fills what it is
              // offered, and a wrap offers the whole line.
              children: [
                for (final action in actions) IntrinsicWidth(child: action),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A line of a dialog's prose.
class BrowserDialogText extends StatelessWidget {
  const BrowserDialogText(this.text, {super.key, this.color, this.dim = false});

  final String text;
  final Color? color;
  final bool dim;

  @override
  Widget build(BuildContext context) {
    final style = MoonswingStyle.of(context);
    return Text(
      text,
      style: TextStyle(
        fontSize: MoonswingFontSizes.body,
        fontFamily: style.fontFamily,
        height: 1.35,
        color:
            color ?? style.popupForeground.withValues(alpha: dim ? 0.65 : 1.0),
      ),
    );
  }
}

/// Asks for a name: a new folder's, a new file's, or a new one for
/// something that has one.
///
/// [onSubmit] does the thing and answers why not when it could not, which
/// is shown under the field with the card still up — a taken name is fixed
/// by typing another, not by starting again.
class BrowserNameDialog extends StatefulWidget {
  const BrowserNameDialog({
    super.key,
    required this.title,
    required this.actionLabel,
    required this.onSubmit,
    required this.onClose,
    this.initial = '',
    this.selectStem = false,
    this.validate,
  });

  final String title;
  final String actionLabel;
  final String initial;

  /// Selects [initial] up to its extension, so typing replaces the name and
  /// keeps what kind of file it is.
  final bool selectStem;

  /// Why a name will not do, as it is typed; null when it will.
  final String? Function(String name)? validate;
  final String? Function(String name) onSubmit;
  final VoidCallback onClose;

  @override
  State<BrowserNameDialog> createState() => _BrowserNameDialogState();
}

class _BrowserNameDialogState extends State<BrowserNameDialog> {
  late final TextEditingController _name = TextEditingController(
    text: widget.initial,
  );
  final FocusNode _focus = FocusNode(debugLabel: 'moonfile name');
  String? _error;

  @override
  void initState() {
    super.initState();
    final text = widget.initial;
    final end = widget.selectStem ? _stemEnd(text) : text.length;
    _name.selection = TextSelection(baseOffset: 0, extentOffset: end);
    _focus.requestFocus();
  }

  static int _stemEnd(String name) {
    final dot = name.lastIndexOf('.');
    return dot > 0 ? dot : name.length;
  }

  @override
  void dispose() {
    _name.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    final problem = widget.validate?.call(name) ?? widget.onSubmit(name);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    widget.onClose();
  }

  @override
  Widget build(BuildContext context) => BrowserDialogCard(
    title: widget.title,
    actions: [
      MoonswingActionButton(label: 'Cancel', onTap: widget.onClose),
      MoonswingActionButton(
        label: widget.actionLabel,
        primary: true,
        onTap: _submit,
      ),
    ],
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MoonswingTextField(
          controller: _name,
          focusNode: _focus,
          hint: 'Name',
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          onSubmitted: (_) => _submit(),
        ),
        if (_error case final error?) ...[
          const SizedBox(height: 8),
          BrowserDialogText(error, color: kMoonswingErrorColor),
        ],
      ],
    ),
  );
}
