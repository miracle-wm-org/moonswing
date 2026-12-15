// What every native window a Flutter app here makes has to obey, whoever
// makes it: the shell's panels, popups and lock surfaces (`lib/popup.dart`
// re-exports all of this) and Moonsettings' native popups.
//
// ignore_for_file: implementation_imports
// ignore_for_file: invalid_use_of_internal_member

import 'dart:math' as math;

import 'package:flutter/rendering.dart' show RenderProxyBox;
import 'package:flutter/src/widgets/_window.dart' show BaseWindowController;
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

/// Destroys [controller]'s native window from the GLib main loop, without
/// waiting for Flutter to let go of its view. Calling it again, or for a window
/// the compositor has already destroyed, does nothing.
///
/// The view may still be mounted, and the raster thread may still be presenting
/// a frame to it, and neither matters: the embedder keeps a view's renderer, its
/// task runner and its frame mutex until the view is *finalized* (flutter#198302,
/// flutter#198307), and the raster thread holds a strong reference on the view
/// while it presents. A frame the framework still renders for a view the
/// destroy removed is dropped by the engine. Before those changes the destroy
/// cascade freed the renderer under the raster thread, which was a SIGSEGV or a
/// glib `abort()` on its held mutex, and every teardown here waited for the view
/// to detach and one frame more.
///
/// The destroy still goes through [runOnGlibIdle] rather than running where it
/// is asked for: this Dart may be running *inside* GTK's handling of this very
/// window — the embedder's wait for a frame of a new size runs engine tasks,
/// and so Dart, for up to 100ms — and GTK goes on using the window after that
/// wait returns. Destroying it there is a SIGSEGV in GTK.
void destroyWindowOnIdle(BaseWindowController controller) {
  if (controller.isDestroyed) return;
  runOnGlibIdle(() {
    // destroy() is idempotent in both controller implementations; this check
    // only skips the call.
    if (!controller.isDestroyed) controller.destroy();
  });
}
