// Text the user can select and copy, on the board: the standup summary and an
// opened card.

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import 'package:moonswing_host/moonswing_host.dart';

/// [child]'s text in a [SelectableRegion]: dragged over, double- or
/// triple-clicked, and copied with Ctrl+C.
///
/// The region's own copy goes through Flutter's `Clipboard`, which is a silent
/// no-op on a layer-shell surface (see the shell's `emoji/emoji_clipboard.dart`),
/// so its [CopySelectionTextIntent] is overridden to hand the selection to
/// [onCopy] instead. No `WidgetsApp` is mounted, so the editing keys that
/// reach that intent and select-all are supplied here too.
///
/// A button or link inside [child] still takes its own click: its recognizer
/// sits deeper than the region's and so is first into the arena.
///
/// A right click is not the region's. All it would do is show the toolbar
/// [emptyTextSelectionControls] draws as nothing — on Linux too — and that
/// toolbar outlives a region whose card a right-click menu deletes, rebuilt
/// against an element already gone. So it is claimed at the press, inside
/// the region, and a right click around this one ([Listener]s see it either
/// way) is what opens a menu.
class TodoSelectable extends StatefulWidget {
  const TodoSelectable({
    super.key,
    required this.onCopy,
    required this.child,
    this.debugLabel = 'todo selectable',
  });

  final ValueChanged<String> onCopy;
  final Widget child;
  final String debugLabel;

  @override
  State<TodoSelectable> createState() => _TodoSelectableState();
}

class _TodoSelectableState extends State<TodoSelectable> {
  late final FocusNode _focus = FocusNode(debugLabel: widget.debugLabel);

  /// What is selected, as plain text; null or empty while nothing is.
  String? _selection;

  void _copy() {
    final selection = _selection;
    if (selection == null || selection.isEmpty) return;
    widget.onCopy(selection);
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    return DefaultSelectionStyle(
      selectionColor: theme.accent.withValues(alpha: 0.4),
      mouseCursor: SystemMouseCursors.text,
      child: DefaultTextEditingShortcuts(
        child: Actions(
          actions: {
            CopySelectionTextIntent: CallbackAction<CopySelectionTextIntent>(
              onInvoke: (_) {
                _copy();
                return null;
              },
            ),
          },
          child: SelectableRegion(
            focusNode: _focus,
            selectionControls: emptyTextSelectionControls,
            onSelectionChanged: (content) => _selection = content?.plainText,
            child: RawGestureDetector(
              behavior: HitTestBehavior.translucent,
              gestures: {
                _SecondaryClaim:
                    GestureRecognizerFactoryWithHandlers<_SecondaryClaim>(
                      () => _SecondaryClaim(debugOwner: this),
                      (_) {},
                    ),
              },
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

/// Wins every secondary-button press it is offered, the moment it is pressed,
/// so no recognizer above it — a [SelectableRegion]'s right click — ever
/// hears one: rejected before its press deadline, it calls nothing.
class _SecondaryClaim extends OneSequenceGestureRecognizer {
  _SecondaryClaim({super.debugOwner})
    : super(allowedButtonsFilter: (buttons) => buttons == kSecondaryButton);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerUpEvent || event is PointerCancelEvent) {
      stopTrackingPointer(event.pointer);
    }
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}

  @override
  String get debugDescription => 'secondary claim';
}
