// What every native window a Flutter app here makes has to obey, whoever
// makes it: the shell's panels, popups and lock surfaces (`lib/popup.dart`
// re-exports all of this) and Moonsettings' native popups.
//
// ignore_for_file: implementation_imports
// ignore_for_file: invalid_use_of_internal_member

import 'dart:ffi' as ffi;
import 'dart:math' as math;
import 'dart:ui' show FlutterView;

import 'package:flutter/rendering.dart' show RenderProxyBox, RenderView;
import 'package:flutter/src/widgets/_window.dart' show BaseWindowController;
import 'package:flutter/src/widgets/_window_linux.dart'
    show BaseWindowControllerLinux;
import 'package:flutter/src/widgets/_window_positioner.dart'
    show WindowPositionerAnchor;
import 'package:flutter/widgets.dart';

import 'package:moonswing_core/native/glib_idle.dart';

/// The positioner offset that puts a shadowed popup's *card* where an
/// unshadowed one's window would have gone.
///
/// A popup surface is grown by [popupShadowInsets] so the shadow has room to
/// paint, which leaves the card sitting `insets` inside its own window. The
/// compositor aligns the *window's* [childAnchor] to the anchor rect, so without
/// this every menu would walk away from its button by the shadow's extent.
///
/// The halved cases are not a rounding convenience: [popupAnchorsForBar] returns
/// edge-*centred* anchors, so an asymmetric shadow would otherwise shift every
/// bar popup sideways by half the asymmetry.
Offset popupShadowAnchorOffset(
  WindowPositionerAnchor childAnchor,
  EdgeInsets insets,
) {
  final double dx;
  switch (childAnchor) {
    case WindowPositionerAnchor.left:
    case WindowPositionerAnchor.topLeft:
    case WindowPositionerAnchor.bottomLeft:
      dx = -insets.left;
    case WindowPositionerAnchor.right:
    case WindowPositionerAnchor.topRight:
    case WindowPositionerAnchor.bottomRight:
      dx = insets.right;
    case WindowPositionerAnchor.center:
    case WindowPositionerAnchor.top:
    case WindowPositionerAnchor.bottom:
      dx = (insets.right - insets.left) / 2;
  }
  final double dy;
  switch (childAnchor) {
    case WindowPositionerAnchor.top:
    case WindowPositionerAnchor.topLeft:
    case WindowPositionerAnchor.topRight:
      dy = -insets.top;
    case WindowPositionerAnchor.bottom:
    case WindowPositionerAnchor.bottomLeft:
    case WindowPositionerAnchor.bottomRight:
      dy = insets.bottom;
    case WindowPositionerAnchor.center:
    case WindowPositionerAnchor.left:
    case WindowPositionerAnchor.right:
      dy = (insets.bottom - insets.top) / 2;
  }
  return Offset(dx, dy);
}

/// The constraints a shadowed popup's *window* is given, grown from the card's.
///
/// [PopupWindowController]'s `constraints` are not layout constraints. The Linux
/// backend registers a sized-to-content view with an unbounded metrics range —
/// so they never reach Flutter's layout — and turns them into the GTK window's
/// `GDK_HINT_MIN_SIZE`/`GDK_HINT_MAX_SIZE` instead. They cap the *surface*, and
/// with a shadow the surface is the card plus [popupShadowInsets].
///
/// This is the third piece of the shadow arithmetic and the one that was
/// missing: without it GTK clamped the `gtkWindow.resize` back to the card's own
/// maximum, so every popup pinning a width with `minWidth == maxWidth` mapped a
/// window exactly as wide as its card and drew that card `insets.left` inside it
/// — off its button by half the shadow's reach and clipped on the far side. The
/// loose-constrained menus were never clamped, which is what made it look like
/// only some popups had drifted.
///
/// An infinite maximum stays infinite, and a shadowless theme's zero insets hand
/// the card's constraints straight back.
BoxConstraints popupWindowConstraints(BoxConstraints card, EdgeInsets shadow) {
  if (shadow == EdgeInsets.zero) return card;
  return BoxConstraints(
    minWidth: card.minWidth + shadow.horizontal,
    maxWidth: card.maxWidth.isFinite
        ? card.maxWidth + shadow.horizontal
        : card.maxWidth,
    minHeight: card.minHeight + shadow.vertical,
    maxHeight: card.maxHeight.isFinite
        ? card.maxHeight + shadow.vertical
        : card.maxHeight,
  );
}

/// The size a popup's surface is laid out at: [content] rounded up to whole
/// logical pixels, inside the GTK size hints [window] becomes.
///
/// A popup is a *sized-to-content* view, and the engine's Linux renderer only
/// draws a frame of such a view once the GTK allocation, times the scale, is
/// exactly the frame's size in physical pixels. When it is not,
/// `fl_view_renderer_resize_to_frame` (`fl_view_renderer.cc`, shared by every
/// renderer) asks GTK for `frame_width / scale_factor` — integer division — and
/// the frame callback (`frame_presented_cb` in `fl_view_renderer_subsurface.cc`
/// on Wayland) returns *without the redraw* that would commit it: a
/// sized-to-content view's subsurface stays synchronized, so nothing it is
/// given shows until GTK commits the window. So on a scale-2 output a
/// card 150.7 logical pixels wide renders a 301-pixel frame, GTK is asked for
/// 150, allocates 300, and no frame of that popup is ever drawn again: the
/// surface keeps whatever GTK last painted while it was being resized, which is
/// an early frame of the entrance. That was issue #236 — a context menu frozen
/// nearly transparent partway through its fade, no hover ever showing — and why
/// only *some* menus: an [IntrinsicWidth] card is as wide as its longest label,
/// so whether its size came out whole was down to the text.
///
/// A whole number of logical pixels is a whole number of physical ones at any
/// integer scale, which is the only kind GTK3 has. The bounds are the hints'
/// own, truncated the way the backend truncates them (`toInt()` in
/// `_window_linux.dart`): a size past the maximum hint is one GTK would clamp,
/// and the frame would be the wrong size again.
Size wholePixelPopupSize(Size content, BoxConstraints window) {
  int whole(double extent, double min, double max) {
    final lo = math.max(1, min.toInt());
    final hi = max.isFinite ? math.max(lo, max.toInt()) : 0x7fffffff;
    // Less a whisker of tolerance, so a width that is whole but for float
    // noise is not grown by a pixel.
    return (extent - 1e-6).ceil().clamp(lo, hi);
  }

  return Size(
    whole(content.width, window.minWidth, window.maxWidth).toDouble(),
    whole(content.height, window.minHeight, window.maxHeight).toDouble(),
  );
}

/// Lays its child out as it likes and takes [wholePixelPopupSize] of it, the
/// child at the top-left — so a popup's view is always a size the engine will
/// draw. The odd fraction of a pixel it adds is transparent.
class PopupWholePixelBox extends SingleChildRenderObjectWidget {
  const PopupWholePixelBox({
    super.key,
    required this.window,
    super.child,
  });

  /// The popup *window's* constraints — what [PopupWindowController] is given,
  /// which become the GTK size hints.
  final BoxConstraints window;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      RenderPopupWholePixelBox(window);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderPopupWholePixelBox renderObject,
  ) {
    renderObject.window = window;
  }
}

/// The render object behind [PopupWholePixelBox].
class RenderPopupWholePixelBox extends RenderProxyBox {
  RenderPopupWholePixelBox(this._window);

  BoxConstraints _window;
  set window(BoxConstraints value) {
    if (value == _window) return;
    _window = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    final child = this.child;
    var content = Size.zero;
    if (child != null) {
      child.layout(constraints.loosen(), parentUsesSize: true);
      content = child.size;
    }
    size = constraints.constrain(wholePixelPopupSize(content, _window));
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final content = child?.getDryLayout(constraints.loosen()) ?? Size.zero;
    return constraints.constrain(wholePixelPopupSize(content, _window));
  }
}

/// Unmaps a native window without destroying it, so a close still *looks*
/// instant while [WindowTeardown] waits out the frames the destroy needs.
///
/// gtk-layer-shell's [GtkWidget] wrapper binds realize/show/destroy but not
/// hide; this belongs upstream in `layer_shell` on the next pin bump.
@ffi.Native<ffi.Void Function(ffi.Pointer<ffi.NativeType>)>(
    symbol: 'gtk_widget_hide')
external void _gtkWidgetHide(ffi.Pointer<ffi.NativeType> widget);

/// Destroys a native window only once Flutter has let go of its view, and one
/// frame after that.
///
/// `gtk_widget_destroy` on a window whose Flutter view is still live aborts the
/// process. The GTK destroy cascade disposes the embedder's per-view renderer,
/// whose `frame_mutex` the *raster* thread holds while it composites, and
/// `g_mutex_clear` on a held mutex is a glib `abort()`. The same abort answers a
/// *second* destroy, because `gtk_widget_destroy` goes through
/// `g_object_run_dispose`, which re-runs dispose on an already-disposed widget.
///
/// Upstream defends against neither: `PopupWindowControllerLinux.destroy` calls
/// `gtk_widget_destroy` *before* it unregisters the view. A single
/// `addPostFrameCallback` hop is not enough either — it assumes the rebuild that
/// drops the view happened in the frame it landed after. Under the dock, whose
/// tooltips open and close a surface per hover, that assumption fails.
///
/// The probe and callbacks are injected so the loop is a plain widget test
/// (`test/popup_teardown_test.dart`).
class WindowTeardown {
  WindowTeardown({
    required this.viewAttached,
    required this.destroy,
    this.hide,
    this.maxFrames = 8,
  });

  /// Whether Flutter is still rendering into the window's view.
  final bool Function() viewAttached;

  /// Tears the native window down. Called exactly once.
  final VoidCallback destroy;

  /// Unmaps the surface immediately, if it can be. Called at most once, before
  /// any frame is waited on.
  final VoidCallback? hide;

  /// Frames to wait before destroying anyway.
  ///
  /// A window nobody ever detaches would otherwise leak on every close, which is
  /// worse than the residual race — and a view can legitimately outlive its
  /// owner's expectations.
  final int maxFrames;

  bool _started = false;
  bool _done = false;
  bool _detached = false;
  int _frames = 0;

  /// Whether [destroy] has run.
  bool get isDone => _done;

  void start() {
    if (_started) return;
    _started = true;
    hide?.call();
    _scheduleFrame();
  }

  void _scheduleFrame() {
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback(_onFrame);
    // addPostFrameCallback does not request a frame of its own, and a shell
    // with nothing animating produces none — the callback would never run.
    binding.scheduleFrame();
  }

  void _onFrame(Duration _) {
    if (_done) return;
    _frames++;
    if (viewAttached()) {
      if (_frames >= maxFrames) {
        debugPrint('WindowTeardown: view still attached after $_frames frames; '
            'destroying anyway');
        _finish();
        return;
      }
      _scheduleFrame();
      return;
    }
    // Detach is observed on the platform thread; the raster thread may still be
    // presenting the last frame that carried this view. One more frame is the
    // only wait Dart can express for that.
    if (_detached) {
      _finish();
      return;
    }
    _detached = true;
    _scheduleFrame();
  }

  void _finish() {
    _done = true;
    destroy();
  }
}

/// Whether the framework still holds a render tree for [view].
///
/// The framework's own view of it: the engine only drops the view when the
/// window is destroyed, which is the thing being waited for, so
/// `platformDispatcher.views` would never answer no.
bool viewIsAttached(FlutterView view) => WidgetsBinding.instance.renderViews
    .any((RenderView rv) => identical(rv.flutterView, view));

/// Starts a [WindowTeardown] for [controller]'s window.
///
/// [hide] unmaps the surface up front so the close is visually immediate; pass
/// false where an unmap would show something that must stay covered (the lock
/// screen, whose surfaces hide the desktop).
void destroyWindowWhenDetached(
  BaseWindowController controller, {
  bool hide = true,
}) {
  if (controller.isDestroyed) return;
  final FlutterView view = controller.rootView;
  WindowTeardown(
    viewAttached: () => viewIsAttached(view),
    // Both native halves go through the GLib main loop rather than running
    // where they are asked for: this Dart may be running *inside* GTK's draw
    // handler for this very window — the embedder's wait for a frame of a new
    // size runs engine tasks, and so Dart, for up to 100ms, which is enough
    // frames for the whole teardown — and GTK goes on using the window's
    // GdkWindow and renderer after that wait returns. Destroying it there was a
    // SIGSEGV in `gdk_window_get_width` (or a hang on the freed frame mutex).
    // See [runOnGlibIdle].
    hide: hide ? () => runOnGlibIdle(() => _hideWindowOf(controller)) : null,
    // destroy() is idempotent in both controller implementations, so a
    // compositor-initiated destroy arriving mid-wait costs nothing.
    destroy: () => runOnGlibIdle(() {
      if (!controller.isDestroyed) controller.destroy();
    }),
  ).start();
}

void _hideWindowOf(BaseWindowController controller) {
  // windowHandle throws once the controller is destroyed, and hiding a freed
  // GtkWidget is the same class of bug this file exists to close.
  if (controller.isDestroyed || controller is! BaseWindowControllerLinux) {
    return;
  }
  final native = controller as BaseWindowControllerLinux;
  _gtkWidgetHide(native.windowHandle.cast());
}

