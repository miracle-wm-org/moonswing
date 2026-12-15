// A popup that is a window of its own — an xdg_popup the compositor places
// against the window it was opened from — for an app that draws in an ordinary
// window rather than on the shell's surfaces. Moonsettings' colour picker is
// the first: a card that floated in the settings window's root `Overlay` was cut
// off by the window's own edge, and one of these may hang past it.
//
// The shell's own popups are `lib/popup.dart`'s `PopupHost`, which carries the
// bar's business (attached cards, the rim break, the coordinator, borrowed
// keyboards); this carries only what any native popup must do, and the rules in
// `native_window.dart` it shares with them.
//
// ignore_for_file: implementation_imports
// ignore_for_file: invalid_use_of_internal_member

import 'dart:ffi' as ffi;

import 'package:flutter/gestures.dart';
import 'package:flutter/src/foundation/_features.dart' show isWindowingEnabled;
import 'package:flutter/src/widgets/_window.dart';
import 'package:flutter/src/widgets/_window_linux.dart'
    show BaseWindowControllerLinux;
import 'package:flutter/src/widgets/_window_positioner.dart';
import 'package:flutter/widgets.dart';

import 'package:moonswing_core/native_window.dart';


@ffi.Native<ffi.Void Function(ffi.Pointer<ffi.NativeType>, ffi.Int, ffi.Int)>(
  symbol: 'gtk_window_resize',
)
external void _gtkWindowResize(
  ffi.Pointer<ffi.NativeType> window,
  int width,
  int height,
);

/// A dropdown's placement: below the anchor, [gap] off it, left edges
/// aligned; above it when the room below will not hold the popup, and slid
/// back onto the output at either end.
WindowPositioner dropdownPositioner({double gap = 0}) => WindowPositioner(
  parentAnchor: WindowPositionerAnchor.bottomLeft,
  childAnchor: WindowPositionerAnchor.topLeft,
  offset: Offset(0, gap),
  constraintAdjustment: const WindowPositionerConstraintAdjustment(
    flipY: true,
    slideX: true,
    slideY: true,
  ),
);

/// One native popup window, open over the window [open] was given a context
/// in, and its content.
///
/// The owner shows the content by placing [view] in its own tree, as the
/// `view:` of a [ViewAnchor] — so the card is built under the owner's
/// inherited widgets (theme, host, text scale) though it renders into a
/// surface of its own — and drops it when [close] is called or [onDismissed]
/// reports the popup gone.
///
/// What closes one besides its owner:
///
///  * **A press anywhere outside it** in this app's other windows. The SDK's
///    popup takes no grab, so a click back in the window it hangs from is that
///    window's, and nothing would otherwise put the popup away. [keepOpenFor]
///    exempts a press — the button that opened it, which closes it itself.
///  * **Another window taking focus**: the SDK destroys a popup as its top
///    level goes inactive.
///  * **The compositor** taking the surface away.
class WindowPopup {
  WindowPopup._({
    required this.controller,
    required EdgeInsets margin,
    required BoxConstraints windowConstraints,
    required this.onDismissed,
    required this.keepOpenFor,
  }) : _margin = margin,
       _windowConstraints = windowConstraints;

  /// The window [context] is drawn in, when it is one a popup can hang from —
  /// a window this process made through the windowing API — and null when it
  /// is not: the window `runApp` draws into, a widget test, or an app built
  /// without windowing, all of which the owner answers in its own window.
  static BaseWindowController? parentOf(BuildContext context) {
    if (!isWindowingEnabled) return null;
    final parent = WindowScope.maybeOf(context);
    if (parent == null || parent.isDestroyed) return null;
    return parent;
  }

  /// Opens a popup over the window [context] is in, or answers null when there
  /// is no such window (see [parentOf]).
  ///
  /// [anchorRect] is in that window's logical coordinates and [positioner]
  /// places the *card*: [margin] is room around it the surface carries for
  /// what the card paints past its own box (a shadow), and is taken back out
  /// of the positioner's offset, so the card lands where the positioner says
  /// whatever the margin. A margin even top and bottom keeps a `flipY` exact.
  ///
  /// [constraints] are the card's. The surface takes the size the card lays
  /// out at, rounded up to whole pixels (see [PopupWholePixelBox]).
  static WindowPopup? open(
    BuildContext context, {
    required Rect anchorRect,
    required WindowPositioner positioner,
    required VoidCallback onDismissed,
    EdgeInsets margin = EdgeInsets.zero,
    BoxConstraints constraints = const BoxConstraints(),
    bool Function(PointerDownEvent event)? keepOpenFor,
  }) {
    final parent = parentOf(context);
    if (parent == null) return null;
    final windowConstraints = popupWindowConstraints(constraints, margin);
    late final WindowPopup popup;
    final controller = PopupWindowController(
      parent: parent,
      anchorRect: anchorRect,
      positioner: WindowPositioner(
        parentAnchor: positioner.parentAnchor,
        childAnchor: positioner.childAnchor,
        offset:
            positioner.offset +
            popupShadowAnchorOffset(positioner.childAnchor, margin),
        constraintAdjustment: positioner.constraintAdjustment,
      ),
      constraints: windowConstraints,
      delegate: _WindowPopupDelegate(() => popup._onDestroyed()),
    );
    popup = WindowPopup._(
      controller: controller,
      margin: margin,
      windowConstraints: windowConstraints,
      onDismissed: onDismissed,
      keepOpenFor: keepOpenFor,
    );
    // A view paints opaque black under anything it does not cover unless its
    // background is exactly transparent, and the margin is all uncovered.
    // (Not Linux's only under flutter_test's windowing owner.)
    if (controller is BaseWindowControllerLinux) {
      final native = controller as BaseWindowControllerLinux;
      native.setAppPaintable(true);
      native.setBackgroundColor(const Color(0x00000000));
    }
    GestureBinding.instance.pointerRouter.addGlobalRoute(popup._onPointer);
    return popup;
  }

  /// The popup's window.
  final PopupWindowController controller;

  /// Called once when the popup goes away other than by [close]: a press
  /// outside it, focus moving to another window, the compositor. The owner
  /// drops [view] from its tree; the window is already on its way out.
  final VoidCallback onDismissed;

  /// Whether a press outside the popup should leave it open.
  final bool Function(PointerDownEvent event)? keepOpenFor;

  final EdgeInsets _margin;
  final BoxConstraints _windowConstraints;
  final GlobalKey _contentKey = GlobalKey();
  bool _sized = false;
  bool _closed = false;

  /// Whether the popup has been closed or dismissed.
  bool get isClosed => _closed;

  /// The popup's content as the [Window] it renders into, for a [ViewAnchor]'s
  /// `view:` in the owner's tree. [card] is laid out inside [margin].
  Widget view(Widget card) {
    if (!_sized) {
      // A sized-to-content popup is told its size before it maps, or GTK3
      // places it once as its default 200x200 and never again — `PopupHost`
      // states the long version. A post-frame callback is after the frame that
      // laid the card out and before it is presented.
      WidgetsBinding.instance.addPostFrameCallback((_) => _applySize());
    }
    // `Window` rather than a bare `View`: the card's own descendants find the
    // popup's controller in `WindowScope`, so anything they open hangs off it.
    return Window(
      controller: controller,
      child: PopupWholePixelBox(
        window: _windowConstraints,
        child: KeyedSubtree(
          key: _contentKey,
          child: Padding(padding: _margin, child: card),
        ),
      ),
    );
  }

  void _applySize() {
    if (_sized || _closed || controller.isDestroyed) return;
    final box = _contentKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    _sized = true;
    if (controller is! BaseWindowControllerLinux) return;
    final size = wholePixelPopupSize(box.size, _windowConstraints);
    final native = controller as BaseWindowControllerLinux;
    _gtkWindowResize(
      native.windowHandle.cast(),
      size.width.toInt(),
      size.height.toInt(),
    );
  }

  /// Closes the popup. The owner drops [view] from its tree in the same turn;
  /// the window is unmapped at once and destroyed once Flutter has let go of
  /// it ([destroyWindowWhenDetached]). Calling it again does nothing.
  void close() {
    if (_closed) return;
    _closed = true;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    destroyWindowWhenDetached(controller);
  }

  void _dismiss() {
    if (_closed) return;
    close();
    onDismissed();
  }

  void _onDestroyed() {
    // Destroyed by the SDK or the compositor while still ours: there is no
    // window left to tear down, only an owner to tell.
    if (_closed) return;
    _closed = true;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    onDismissed();
  }

  void _onPointer(PointerEvent event) {
    if (_closed || event is! PointerDownEvent) return;
    // Inside the popup, margin included: the card's own business.
    if (event.viewId == controller.rootView.viewId) return;
    if (keepOpenFor?.call(event) ?? false) return;
    _dismiss();
  }
}

class _WindowPopupDelegate extends PopupWindowControllerDelegate {
  _WindowPopupDelegate(this.onDestroyed);

  final VoidCallback onDestroyed;

  @override
  void onWindowDestroyed() {
    super.onWindowDestroyed();
    onDestroyed();
  }
}
