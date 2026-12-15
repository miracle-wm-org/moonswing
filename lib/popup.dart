// Windowing infrastructure built on Flutter's regular (experimental) windowing
// API. Two things live here:
//   * [PopupHost] — compositor-positioned popups (xdg_popup), placed from the
//     parent-local [anchorRect] and [WindowPositioner].
//   * [LayerShellHost] — full layer-shell windows (panels/overlays/dialogs)
//     whose [LayershellWindowController] the module creates itself.
// Both register a [WindowEntry] into the [WindowRegistry] the root's
// [WindowManager] publishes, so every window in the shell is rendered by one
// mechanism in one place.

// ignore_for_file: implementation_imports
// ignore_for_file: invalid_use_of_internal_member

import 'dart:async';
import 'dart:ffi' as ffi;
import 'dart:math' as math;
import 'dart:ui' show FlutterView;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderProxyBox, RenderView;
// BaseWindowController is the one piece of the SDK's windowing layer that
// layer_shell does not re-export; both host mixins' controllers implement it.
import 'package:flutter/src/widgets/_window.dart' show BaseWindowController;
// Only _window_linux.dart is imported directly: layer_shell re-exports the
// windowing and positioner pieces this file needs, but not the Linux-specific
// BaseWindowControllerLinux.
import 'package:flutter/src/widgets/_window_linux.dart';
import 'package:moonswing/desktop_cursor.dart';
import 'package:moonswing/native/glib_source.dart';
import 'package:moonswing/native/input_region.dart';
import 'package:moonswing/panel_rim.dart';
import 'package:moonswing/popup_coordinator.dart';
import 'package:moonswing_core/popup_surface.dart';
import 'package:moonswing_core/popup_transition.dart';
import 'package:moonswing/scopes.dart';
import 'package:moonswing_core/theme/panel_shape.dart';
import 'package:moonswing_core/theme/popup_effect.dart';
import 'package:moonswing_core/theme/tokens.dart';
import 'package:layer_shell/layer_shell.dart';
import 'package:layer_shell/src/gtk.dart';

/// Minimum size floor applied to every popup/tooltip so a sized-to-content
/// window never collapses to a degenerate size.
const BoxConstraints kMinPopupConstraints =
    BoxConstraints(minWidth: 48, minHeight: 24);

/// Every popup is anchored to a widget in a bar that may sit near a screen edge,
/// so let the compositor translate the window along both axes to keep it
/// on-screen. Slide (rather than flip) preserves the popup's side of the bar,
/// which is what [popupAnchorsForBar]'s anchor pair encodes.
const WindowPositionerConstraintAdjustment kPopupSlide =
    WindowPositionerConstraintAdjustment(slideX: true, slideY: true);

/// Adjustment for a flyout submenu anchored to the side of its parent: flip to
/// the opposite side when the preferred one would run off-screen, and slide
/// vertically. Used for the app-directory category submenus.
const WindowPositionerConstraintAdjustment kPopupFlipX =
    WindowPositionerConstraintAdjustment(flipX: true, slideY: true);

/// Shared delegate that forwards [onWindowDestroyed] to a callback.
class PopupDelegate extends PopupWindowControllerDelegate {
  PopupDelegate({required this.onDestroyed});
  final VoidCallback onDestroyed;

  @override
  void onWindowDestroyed() {
    super.onWindowDestroyed();
    onDestroyed();
  }
}

/// Maps a panel's anchor edge to the (parentAnchor, childAnchor) pair that makes
/// a popup appear flush against the inner edge of the bar.
///
/// The popup's [anchorRect] is the triggering widget's rect in the parent
/// window's space, so only the anchor pair varies per edge.
(WindowPositionerAnchor, WindowPositionerAnchor) popupAnchorsForBar(
    String anchor) {
  switch (anchor) {
    case 'bottom':
      return (WindowPositionerAnchor.top, WindowPositionerAnchor.bottom);
    case 'left':
      return (WindowPositionerAnchor.right, WindowPositionerAnchor.left);
    case 'right':
      return (WindowPositionerAnchor.left, WindowPositionerAnchor.right);
    default: // 'top'
      return (WindowPositionerAnchor.bottom, WindowPositionerAnchor.top);
  }
}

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
/// exactly the frame's size in physical pixels. When it is not, `redraw_cb`
/// (`fl_view_renderer_opengl.cc`) asks GTK for `frame_width / scale_factor` —
/// integer division — and returns *without drawing*. So on a scale-2 output a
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

/// Computes the parent-window-local anchor rect for the widget behind [context].
Rect popupAnchorRect(BuildContext context) {
  final box = context.findRenderObject() as RenderBox;
  return box.localToGlobal(Offset.zero) & box.size;
}

/// [widget]'s rect grown across the panel, so a bar popup is anchored to the
/// panel's *inner edge* while staying centred on the module that opened it.
///
/// [popupAnchorsForBar] returns edge-centred anchors, so what the compositor
/// reads off this rect is a single point. Handing it the widget's own rect put
/// that point wherever the module's padding happened to end, so every popup
/// opened a couple of pixels *inside* the bar, by an amount differing per
/// module. Spanning the panel's whole cross-axis extent makes the anchor the
/// bar's own edge for every module alike, and leaves the other axis alone, which
/// keeps the popup centred on its icon.
///
/// [panel] is the panel surface's size, the space [popupAnchorRect] reports in.
/// A degenerate one falls back to [widget] rather than emitting a zero-extent
/// rect, which `xdg_positioner` rejects as a protocol error.
///
/// **The anchor edge is the panel's, flush, and the popup lands below it.** A
/// bar popup is never placed *over* its panel: the compositor puts the card on
/// the far side of the anchor edge, which is what makes an attached card read as
/// growing out of the bar. Nothing the card paints can therefore reach the bar's
/// own inner rim, and two attempts to make it — a *collar* on the card's shape
/// asking for a negative [WindowPositioner.offset], and an inset on this rect —
/// are why that is worth stating here. The bar's rim is the bar's to leave off;
/// see `PanelRimBreaks` (`panel_rim.dart`).
Rect barAnchorRect(Rect widget, Size panel, String anchor,
    {double? thickness}) {
  if (panel.isEmpty) return widget;
  // A surface grown past its bar for a theme's foliage is deeper than the bar,
  // and a popup belongs at the *bar's* inner edge, over the leaves, not at the
  // surface's. The bar is against the screen edge, so the grown strip is on
  // the inner side: a top bar spans `0..thickness`, a bottom one ends at the
  // surface's far edge.
  switch (anchor) {
    case 'left':
      return Rect.fromLTRB(
          0, widget.top, math.min(thickness ?? panel.width, panel.width), widget.bottom);
    case 'right':
      final t = math.min(thickness ?? panel.width, panel.width);
      return Rect.fromLTRB(panel.width - t, widget.top, panel.width, widget.bottom);
    case 'bottom':
      final t = math.min(thickness ?? panel.height, panel.height);
      return Rect.fromLTRB(widget.left, panel.height - t, widget.right, panel.height);
    default: // 'top'
      return Rect.fromLTRB(
          widget.left, 0, widget.right, math.min(thickness ?? panel.height, panel.height));
  }
}

/// [barAnchorRect] for the widget behind [context], in a panel anchored to
/// [anchor].
///
/// The panel surface's size comes from the [MediaQuery] its `View` installs,
/// which is the very space [RenderBox.localToGlobal] maps into.
/// [setPanelMargin]'s margin is native and outside the surface, so there is
/// nothing to correct for.
Rect barAnchorRectFor(BuildContext context, String anchor) {
  final box = context.findRenderObject() as RenderBox;
  return barAnchorRect(
    box.localToGlobal(Offset.zero) & box.size,
    MediaQuery.sizeOf(context),
    anchor,
    thickness: BarScope.thicknessOf(context),
  );
}

/// [barAnchorRect] for a point on the bar rather than a widget — a right-click
/// on its blank space — so the popup lands at the bar's inner edge under the
/// pointer. [at] is in the panel surface's space, as a pointer event's
/// `globalPosition` is. Two pixels wide rather than none: a zero-extent rect is
/// a protocol error for `xdg_positioner`.
Rect barAnchorRectAt(BuildContext context, String anchor, Offset at) =>
    barAnchorRect(
      Rect.fromCenter(center: at, width: 2, height: 2),
      MediaQuery.sizeOf(context),
      anchor,
      thickness: BarScope.thicknessOf(context),
    );

/// The positioner offset that floats a bar popup [gap] px off the panel edge it
/// is anchored to.
///
/// Keyed on the *bar's* anchor, the string [popupAnchorsForBar] takes: the popup
/// sits on the far side of that edge, so this always pushes it away from the
/// panel. Added to [popupShadowAnchorOffset] rather than folded into it — that
/// one cancels the margin the shadow added, this is the distance the theme asked
/// for.
Offset popupGapOffset(String anchor, double gap) {
  switch (anchor) {
    case 'bottom':
      return Offset(0, -gap);
    case 'left':
      return Offset(gap, 0);
    case 'right':
      return Offset(-gap, 0);
    default: // 'top'
      return Offset(0, gap);
  }
}

/// Tells the compositor not to shrink [controller]'s surface to make room for
/// other layer-shell surfaces' exclusive zones.
///
/// gtk-layer-shell defaults the zone to 0, which per wlr-layer-shell means "move
/// me so I don't occlude surfaces that reserved space" — so a full-screen
/// surface is shrunk to the gap *between* the panels. -1 means "extend me to the
/// edges I'm anchored to".
///
/// This is what makes a translucent panel show the wallpaper: without it a
/// see-through bar reveals a flat black strip. It went unnoticed while every
/// panel was opaque.
void spanFullOutput(LayershellWindowController controller) {
  controller.setExclusiveZone(-1);
}

/// Floats a panel off each screen edge it is anchored to, by [margin] — given
/// as the screen reads it (`panelScreenMargins`, which turns the theme's frame
/// onto the screen and closes a `panel_join` frame): its outer side's, and its
/// two ends'.
///
/// A native layer-shell margin rather than a Flutter inset because the shell has
/// no input-region support: padding inside a full-size surface would leave the
/// surface swallowing every click in the gap, where a real margin shrinks it.
///
/// The exclusive zone is deliberately untouched. Per wlr-layer-shell's
/// `set_margin`, "the exclusive zone includes the margin", so the compositor
/// already adds it; reserving `height + margin` would reserve it twice and leave
/// a dead strip no window would occupy.
///
/// **The surface is re-stretched along the bar every time**, or a margin that
/// shrinks leaves the bar short. Mir records the length the client last acked
/// as though the client had asked for it (`LayerSurfaceV1::ack_configure`), and
/// `set_margin` sends no configure of its own: so after a theme with margins at
/// the bar's ends, switching to one without them asked for the old, shorter
/// length plus no padding, the window manager stretched the window to the same
/// output width it already had, and nothing told the client — the bar stayed
/// short and centred, the old margin still showing at both ends. (A growing
/// margin worked only because asking for more than the output is clamped.)
/// A `set_size` of 0 along the stretched axis is what drops that recorded
/// length and makes Mir configure on the next commit, from the window's size
/// less the new margins; gtk-layer-shell sends one only when its cached request
/// changes, so the bar re-sends its size ([settlePanelSize]).
void setPanelMargin(
  LayershellWindowController controller, {
  required String anchor,
  required PanelMargins margin,
}) {
  for (final edge in anchorEdgesForPosition(anchor)) {
    controller.setMargin(edge, margin.of(edge.name));
  }
  settlePanelSize(controller, anchor: anchor);
}

/// Sends the compositor a bar's size again, as GTK has it now, and commits it
/// at once.
///
/// gtk-layer-shell sends `set_size` only when the size it would ask for differs
/// from the last one it sent, so a size the compositor has *lost* is never sent
/// again. Mir loses one two ways. It records the length the client last acked
/// as though the client had asked for it — the margin case above. And when the
/// client acks the last configure it has in flight, Mir takes that configure's
/// size as the client's, over a `set_size` the client has sent but not yet
/// committed (`LayerSurfaceV1::ack_configure`). A configure answering one
/// change (a margin's) that crosses the `set_size` of the next (the reach's)
/// on the wire is acked in that gap, and Mir goes on placing the surface at
/// the old depth while GTK draws the new one: the extra depth of a bottom bar
/// hangs off the bottom of the screen, taking the bar with it, and nothing
/// would ever send the size again.
///
/// So the bar lets go of one end's anchor and takes it again —
/// `set_size(length)` then `set_size(0)`, gtk-layer-shell sending the size it
/// has allocated both times — and commits in the same synchronous stretch, so
/// no ack can come between the size and the commit that applies it. Harmless
/// when nothing was lost: the same size again, and a configure that moves
/// nothing.
void settlePanelSize(
  LayershellWindowController controller, {
  required String anchor,
}) {
  if (controller.isDestroyed) return;
  final end = panelStretchEdge(anchor);
  controller
    ..setAnchor(end, false)
    ..setAnchor(end, true)
    ..tryForceCommit();
}

/// One of the two edges a bar anchored to [anchor] is stretched between: the
/// screen's left edge for a top or bottom bar, its top edge for a side one.
///
/// Which end does not matter — [settlePanelSize] releases and retakes it within
/// one commit, only to make gtk-layer-shell send a fresh `set_size`.
LayerShellEdge panelStretchEdge(String anchor) =>
    isVerticalAnchor(anchor) ? LayerShellEdge.top : LayerShellEdge.left;

/// Grows a panel's surface [reach] px past its bar, for what a theme hangs off
/// the bar's inner edge, and hands that strip back to whatever is beneath it.
///
/// The bar keeps its [thickness] against the screen edge and its exclusive zone
/// (set at creation) does not move: windows tile up to the bar, and the
/// overhang lies over them. The strip is cut out of the surface's input region
/// first, and the surface grows **only if that worked** — an overhang that took
/// the pointer would swallow every click on the windows under the leaves. A
/// [reach] of 0 gives the surface back its whole input region and its old size.
///
/// A docked panel's window goes through here too, for its shadow: a column
/// against the left or right edge is a vertical bar to this arithmetic.
///
/// **This only asks; GTK's next frame sends it.** Nothing here commits: the
/// size request and resize are queued for GTK's layout, where gtk-layer-shell
/// sends the `set_size`, and the paint that follows commits it together with
/// the input region and a frame drawn at that size — one commit, so the
/// compositor places the surface at the depth of what it shows. A commit
/// forced from here would send the input region on its own, and could land
/// inside a GTK frame: a shrink is committed from a post-frame callback, which
/// can be running inside a bar's draw (the embedder's `wait_for_frame`). So it
/// is safe to call from anywhere, and the caller [settlePanelSize]s once the
/// view has laid out at the new depth.
///
/// Answers the reach actually applied.
int setPanelReach(
  LayershellWindowController controller, {
  required String anchor,
  required int thickness,
  required int reach,
}) {
  if (controller.isDestroyed) return 0;
  final handle = controller.windowHandle;
  var applied = reach < 0 ? 0 : reach;
  if (applied > 0) {
    final ok = setInputRegion(
      handle,
      panelInputRect(
        anchor: anchor,
        thickness: thickness.toDouble(),
        reach: applied.toDouble(),
      ),
    );
    if (!ok) applied = 0;
  }
  if (applied == 0) setInputRegion(handle, null);
  final depth = thickness + applied;
  final window = GtkWindow.fromHandle(handle);
  final vertical = anchor == 'left' || anchor == 'right';
  // The size request is a floor, so it has to move down as well as up or the
  // surface could never shrink back to the bar.
  if (vertical) {
    window.setSizeRequest(depth, -1);
  } else {
    window.setSizeRequest(-1, depth);
  }
  final current = window.getSize();
  if (vertical) {
    window.resize(depth, math.max(1, current.height.round()));
  } else {
    window.resize(math.max(1, current.width.round()), depth);
  }
  // A frame even when the depth did not move, for the input region.
  window.queueDraw();
  return applied;
}

/// Counts the holders of each surface's keyboard, so the first one flips the
/// surface and the last one flips it back.
///
/// A count rather than a flag because holders overlap: a popup that is still
/// playing its exit holds the surface while its successor opens on the same bar,
/// and the desktop's rename starts from a menu that has not finished closing. A
/// flag would have the outgoing holder take the keyboard away from the incoming
/// one. Generic, and free of any window type, so a test can drive it.
class KeyboardLoans<T extends Object> {
  final Expando<int> _held = Expando<int>('keyboard loans');

  /// Whether anything holds [surface]'s keyboard.
  bool isLent(T surface) => (_held[surface] ?? 0) > 0;

  /// Adds a holder, answering whether it is the first — the one that has to
  /// flip the surface.
  bool take(T surface) {
    final held = _held[surface] ?? 0;
    _held[surface] = held + 1;
    return held == 0;
  }

  /// Drops a holder, answering whether it was the last — the one that has to
  /// flip the surface back. False, changing nothing, for a surface nobody holds.
  bool give(T surface) {
    final held = _held[surface] ?? 0;
    if (held <= 0) return false;
    _held[surface] = held == 1 ? null : held - 1;
    return held == 1;
  }
}

final KeyboardLoans<LayershellWindowController> _surfaceKeyboard =
    KeyboardLoans<LayershellWindowController>();

/// Makes [surface] able to take keyboard focus for as long as something is open
/// on it, answering the surface to hand back to [returnSurfaceKeyboard] — and
/// null when there is nothing to hand back.
///
/// Every popup but a hover label borrows, for two reasons that are one
/// mechanism. A bar popup is an `xdg_popup` child of the panel's layer surface,
/// and per `set_keyboard_interactivity` the setting "is inherited by child
/// surfaces set by the get_popup request" — so under a panel at
/// [LayerShellKeyboardMode.none], which every panel is, a field in a popup never
/// sees a key event. And the SDK's popup controller closes a popup when the top
/// level it belongs to goes from active to inactive, which is how a click into
/// some other application's window takes a menu down: a surface that cannot be
/// focused is never active, so it can never become inactive, and the popup would
/// sit there until something of the shell's was clicked.
///
/// The surface is not simply left `onDemand`, because a bar that can take focus
/// takes it on every click anywhere on it. Borrowing only while a popup is open
/// costs the keyboard for as long as the menu is up and nothing else.
///
/// Answers null — changing nothing — when the surface is `onDemand` or
/// `exclusive` in its own right, or is not a layer surface at all (a popup
/// opened from inside another popup: its top level is already on loan to the
/// one it is nested in). Only a borrow that was counted is given back, so `none`
/// is never sent to a surface that wanted `onDemand`.
LayershellWindowController? borrowSurfaceKeyboard(
  BaseWindowController? surface,
) {
  if (surface is! LayershellWindowController) return null;
  if (surface.isDestroyed) return null;
  if (!_surfaceKeyboard.isLent(surface) &&
      surface.keyboardMode != LayerShellKeyboardMode.none) {
    return null;
  }
  if (_surfaceKeyboard.take(surface)) {
    surface.setKeyboardMode(LayerShellKeyboardMode.onDemand);
    // A keyboard-mode change on a mapped surface only queues a resize, so
    // without this it would sit unsent until something else forced a frame —
    // and the popup would come up unable to be typed into. [setPanelMargin]'s
    // rule.
    surface.tryForceCommit();
  }
  return surface;
}

/// Gives back what [borrowSurfaceKeyboard] took; the last holder out returns
/// the surface to [LayerShellKeyboardMode.none].
///
/// Guarded on [LayershellWindowController.isDestroyed] rather than assumed live:
/// a monitor unplugged while a popup is open destroys the panel before the
/// module closes it, and every getter on a destroyed controller throws.
void returnSurfaceKeyboard(LayershellWindowController? surface) {
  if (surface == null) return;
  if (!_surfaceKeyboard.give(surface)) return;
  if (surface.isDestroyed) return;
  surface.setKeyboardMode(LayerShellKeyboardMode.none);
  surface.tryForceCommit();
}

/// Carries the [TransientHandle] of the popup a subtree is rendered inside.
///
/// This is what makes nesting work without a call site passing a parent.
/// [PopupHost.openPopup] wraps every popup's content in one, so a module opening
/// a popup from *inside* another popup's content resolves its parent from
/// `context` — the walk that already finds [WindowScope] and [WindowRegistry].
class TransientScope extends InheritedWidget {
  const TransientScope({
    super.key,
    required this.handle,
    required super.child,
  });

  final TransientHandle handle;

  /// The enclosing popup's handle, or null in a panel or the desktop surface.
  ///
  /// Deliberately not a `dependOnInheritedWidgetOfExactType`: this is read from
  /// tap handlers rather than `build`, so there is nothing to rebuild.
  static TransientHandle? maybeOf(BuildContext context) => context
      .getInheritedWidgetOfExactType<TransientScope>()
      ?.handle;

  @override
  bool updateShouldNotify(TransientScope oldWidget) => false;
}

/// Dismisses every open transient surface when a pointer goes down on [child].
///
/// Wrapped around the two surfaces that cover real screen area and are not
/// themselves transient — a panel and the desktop surface — because nothing else
/// can tell us the user clicked elsewhere: the Linux popup controller takes no
/// `gdk_seat_grab`, so the compositor never sends `popup_done`, and no
/// layer-shell surface reports focus loss.
///
/// Translucent, so a click on a panel's empty space dismisses too. It cannot
/// catch a click on an ordinary application window; nothing available to the
/// shell can.
///
/// Inside a surface that is itself registered with the coordinator — an
/// overlay given a [TransientScope], which the todo board is so its date
/// pickers can open as popups of it — the click spares that surface's chain:
/// a click on the board closes the picker, never the board.
class PopupDismissArea extends StatelessWidget {
  const PopupDismissArea({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) =>
          PopupCoordinator.instance.dismissFromPointerDown(
            event,
            within: TransientScope.maybeOf(context),
          ),
      child: child,
    );
  }
}

/// Whether [State.setState] may still be called from here.
///
/// [State.mounted] is not that test on its own. Every module that owns a popup
/// closes it from its own `dispose()`, and `State.mounted` stays true for the
/// whole of `dispose()` — the framework clears `state._element` only after it
/// returns — while the *element* was made defunct before the call. A `setState`
/// from there is a `markNeedsBuild` on a dead element, which asserts in debug and
/// queues an unbuildable build in release. [BuildContext.mounted] is the
/// element's own liveness, so the pair answers "still in the tree" for both the
/// ordinary close and the teardown one.
extension on State {
  bool get _canRebuild => mounted && context.mounted;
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

/// Runs [callback] after the next frame, and asks for that frame.
///
/// `addPostFrameCallback` alone does not request a frame, and a shell with
/// nothing animating produces none — [WindowTeardown]'s rule. A right-click
/// changes no state of its own, so a menu opened through a bare post-frame hop
/// waited for whatever painted next: the hover exit, which is why a workspace's
/// or a dock icon's menu appeared only once the pointer left it.
void afterNextFrame(VoidCallback callback) {
  final binding = WidgetsBinding.instance;
  binding.addPostFrameCallback((_) => callback());
  binding.scheduleFrame();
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
  if (controller.isDestroyed) return;
  final native = controller as BaseWindowControllerLinux;
  _gtkWidgetHide(native.windowHandle.cast());
}

/// [child] under a [PopupAttachScope], or [child] itself when [edge] is null.
///
/// A floating popup builds exactly the tree it built before attaching existed —
/// no extra element, and no extra inherited lookup for the cards inside it.
Widget _maybeAttached(String? edge, Widget child) =>
    edge == null ? child : PopupAttachScope(edge: edge, child: child);

/// How long past its own animation a popup's exit is given before the window is
/// torn down anyway.
///
/// [PopupTransition] normally answers well inside this. The timer is for the
/// cases where it never will: a window whose view was dropped before the
/// transition built, a host disposed mid-animation, a compositor that took the
/// surface away. A popup leaked on every close is worse than one that disappears
/// a moment early.
const Duration _kPopupExitGrace = Duration(milliseconds: 250);

/// The deadline for an exit lasting [exit].
///
/// Measured off the exit the theme actually plays rather than fixed, or a theme
/// with a long `popup_animation_duration` would have every popup cut off partway
/// out by the very timer that exists for the popups that never animate at all.
Duration _popupExitTimeout(Duration exit) => exit + _kPopupExitGrace;

/// A popup the host has let go of but that is still on screen, playing its exit
/// animation.
///
/// The host drops every reference the instant [PopupHost.closePopup] is called —
/// `isPopupOpen` answers false and a fresh popup may open in the same turn, which
/// `dock.dart`, `app_directory.dart` and `desktop_surface.dart` rely on.
/// Everything still owed to the outgoing window lives here until [finish] pays
/// it: the [WindowEntry], the native window, and the opener's `onClosed`.
///
/// The coordinator handle is **not** among them — it is released synchronously in
/// [PopupHost.closePopup]. A handle left registered through the exit is one
/// `dismissOutside` would find when the next popup opens, and its `onDismiss` is
/// the host's `closePopup`: what that would close is the *new* popup, in the
/// same gesture that asked for it.
class _ClosingPopup {
  _ClosingPopup({
    required this.controller,
    required this.registry,
    required this.entry,
    required this.onClosed,
    required this.closing,
    required this.timeout,
    required this.keyboardLender,
    required this.onFinished,
  });

  final PopupWindowController controller;
  final WindowRegistry? registry;
  final WindowEntry entry;
  final VoidCallback? onClosed;

  /// The surface this popup borrowed keyboard focus from, given back by
  /// [finish] — at the *end* of the exit, not its start.
  ///
  /// Giving it back is what deactivates the panel, and the panel going inactive
  /// is the SDK's cue to destroy every popup on it there and then (see
  /// [borrowSurfaceKeyboard]). Handed back as the close began, that cue reached
  /// the card a round trip later and cut its exit off after a frame or two. The
  /// cost is the keyboard for the length of the exit, which the theme keeps to a
  /// fraction of a second.
  final LayershellWindowController? keyboardLender;

  /// The flag [PopupTransition] watches. Deliberately never disposed: the
  /// transition removes its listener from `dispose`, which runs a frame *after*
  /// [finish] drops the entry, and a `ValueNotifier` throws when a listener is
  /// removed from a disposed one.
  final ValueNotifier<bool> closing;

  /// How long [beginExit] waits before finishing the close itself. Snapshotted
  /// from the theme at open, with the effect — see [_popupExitTimeout].
  final Duration timeout;

  final void Function(_ClosingPopup) onFinished;

  Timer? _fallback;
  bool _done = false;

  /// Asks the card to animate out; [finish] runs when it reports back, or when
  /// [timeout] runs out, whichever is first.
  void beginExit() {
    _fallback = Timer(timeout, finish);
    closing.value = true;
  }

  void finish() {
    if (_done) return;
    _done = true;
    _fallback?.cancel();
    _fallback = null;
    returnSurfaceKeyboard(keyboardLender);
    registry?.unregister(entry);
    // The unregister above only drops the view on the *next* frame's rebuild,
    // and destroying the window before that aborts the process — see
    // [WindowTeardown], which waits for the detach rather than assuming it.
    destroyWindowWhenDetached(controller);
    // The host decides whether [onClosed] is still owed — see
    // [PopupHost._dropOutgoing].
    onFinished(this);
  }
}

/// Mixin for [State] classes that own a single popup window.
///
/// Encapsulates the controller/view lifecycle and WindowRegistry registration so
/// each module only computes its anchor geometry and calls [openPopup] — plus
/// the [PopupTransition] the card is wrapped in and the [_ClosingPopup] that
/// outlives the close.
mixin PopupHost<T extends StatefulWidget> on State<T> {
  PopupWindowController? _popupController;
  WindowRegistry? _registry;
  WindowEntry? _entry;
  VoidCallback? _onClosed;
  TransientHandle? _handle;

  /// The surface the open popup borrowed keyboard focus from, and null when it
  /// borrowed none — a hover label, or a popup nested in another. Held rather
  /// than re-derived at close time because the closing popup's own `context` is
  /// gone by then, and because only a borrow that was counted may be given
  /// back. See [borrowSurfaceKeyboard].
  LayershellWindowController? _keyboardLender;

  /// The flag the open popup's [PopupTransition] watches, handed to its
  /// [_ClosingPopup] when the popup is closed.
  ValueNotifier<bool>? _closing;

  /// Whether the open popup's effect has an exit to play. False for
  /// [PopupEffect.none], and forced false when the window is destroyed under
  /// us — by the compositor, or by the SDK as focus moves to another window.
  bool _exitAnimates = false;

  /// The deadline the open popup's [_ClosingPopup] will be given, snapshotted
  /// with the effect at open for the same reason: a theme edited while a popup
  /// is open must not shorten the exit of a card already playing one.
  Duration _exitTimeout = _popupExitTimeout(ShellDurations.popupOut);

  /// Popups this host has closed that are still on screen, animating out.
  ///
  /// Normally at most one, but a host that closes and immediately reopens (the
  /// dock's tooltip giving way to its menu) can have the outgoing card still
  /// fading while the new one arrives, and a host disposed mid-animation has to
  /// finish them all.
  final List<_ClosingPopup> _outgoing = <_ClosingPopup>[];

  /// The panel whose rim this host's open popup is breaking, if any.
  ///
  /// Held rather than re-derived, because [closePopup] runs from `dispose` as
  /// well and a defunct element cannot be asked for its view.
  Object? _rimBreakPanel;

  /// Records how much of [view]'s inner rim this popup's mouth covers.
  ///
  /// The card is centred on its module and the window is the card plus its
  /// surface margin, so the mouth starts one leading inset into the window and
  /// runs the card's own extent — widened by the flare, which bows the card
  /// outward exactly where it meets the bar. See [attachedMouthRange] for the
  /// slide the compositor may apply and that this has to predict.
  void _publishRimBreak({
    required Object view,
    required Size panel,
    required Size window,
    required Rect anchor,
    required String edge,
    required EdgeInsets insets,
    required double flare,
  }) {
    final vertical = edge == 'left' || edge == 'right';
    final windowExtent = vertical ? window.height : window.width;
    final leading = vertical ? insets.top : insets.left;
    final trailing = vertical ? insets.bottom : insets.right;
    final cardExtent = windowExtent - leading - trailing;
    if (cardExtent <= 0) return;
    _rimBreakPanel = view;
    PanelRimBreaks.instance.set(
      view,
      attachedMouthRange(
        anchorCentre: vertical ? anchor.center.dy : anchor.center.dx,
        windowExtent: windowExtent,
        leadingInset: leading,
        cardExtent: cardExtent,
        flare: flare < 0 ? 0 : flare,
        panelExtent: vertical ? panel.height : panel.width,
      ),
    );
  }

  /// Whether a popup is currently open.
  ///
  /// A popup animating *out* is not open: the host has let go of it and a new one
  /// may open over it in the same turn. Every close-then-reopen call site depends
  /// on that being true synchronously.
  bool get isPopupOpen => _popupController != null;

  /// Opens a popup anchored to the triggering widget, choosing the anchor pair
  /// from the panel's [BarScope] edge. This is the common case; use [openPopup]
  /// directly only when custom anchor geometry is needed. A no-op if one is
  /// already open — call [closePopup] first.
  ///
  /// [attach] governs the card's *shape* alone. Every bar popup is anchored to
  /// the panel edge, pushed off it by `popup_gap`, and kept from painting its
  /// shadow over the bar; one that declines to attach simply keeps all four
  /// corners and its whole rim. The hover tooltips pass false — a label that
  /// appears under the pointer reads as a floating card, not as furniture.
  ///
  /// [effect] overrides the theme's `popup_animation` for this popup alone. The
  /// dock is the one caller that passes it: its hover labels and unpin menu
  /// belong to a strip the pointer sweeps across, where a card that animates on
  /// every button it passes is the shell twitching rather than responding.
  ///
  /// [at] anchors the popup under that point of the bar instead of centred on
  /// [context]'s widget — see [barAnchorRectAt].
  void openBarPopup(
    BuildContext context, {
    required Widget child,
    required BoxConstraints preferredConstraints,
    TransientPolicy policy = TransientPolicy.menu,
    Object? ownerKey,
    bool attach = true,
    PopupEffect? effect,
    Offset? at,
  }) {
    final barAnchor = BarScope.of(context);
    final (parentAnchor, childAnchor) = popupAnchorsForBar(barAnchor);
    openPopup(
      context,
      child: child,
      preferredConstraints: preferredConstraints,
      anchorRect: at == null
          ? barAnchorRectFor(context, barAnchor)
          : barAnchorRectAt(context, barAnchor, at),
      parentAnchor: parentAnchor,
      childAnchor: childAnchor,
      policy: policy,
      ownerKey: ownerKey,
      barAnchor: barAnchor,
      attach: attach,
      effect: effect,
    );
  }

  void openPopup(
    BuildContext context, {
    required Widget child,
    required BoxConstraints preferredConstraints,
    required Rect anchorRect,
    required WindowPositionerAnchor parentAnchor,
    required WindowPositionerAnchor childAnchor,
    WindowPositionerConstraintAdjustment constraintAdjustment = kPopupSlide,
    VoidCallback? onClosed,
    TransientPolicy policy = TransientPolicy.menu,
    Object? ownerKey,
    String? barAnchor,
    bool attach = true,
    PopupEffect? effect,
  }) {
    if (isPopupOpen) return;
    // Identity for the reopen guard, defaulting to the host State because one
    // State owns one popup. A host that opens a *different* popup per trigger —
    // the tray, whose one State serves every icon — passes something finer, or
    // clicking the second icon would be mistaken for re-clicking the first.
    final owner = ownerKey ?? this;
    // The click that opened this is the same one that just dismissed our own
    // popup from [PopupDismissArea], which runs first: a [Listener] sits above
    // every recognizer on the hit-test path. Without this the toggle would close
    // and immediately reopen, and no bar popup could be dismissed by its own icon.
    if (PopupCoordinator.instance.consumeReopenGuard(owner)) return;
    _onClosed = onClosed;
    final parentController = WindowScope.of(context);
    // Before the popup is created, so the surface is already `onDemand` when
    // the compositor reads the parent's interactivity for the new child.
    //
    // Every popup but a hover label. One of those opens under a pointer that is
    // only passing, and taking the keyboard for it would pull focus out of
    // whatever is being typed into each time the pointer crossed the dock; it
    // goes away with the pointer instead.
    if (policy.dismissesOthers) {
      _keyboardLender = borrowSurfaceKeyboard(parentController);
    }
    final constraints = preferredConstraints.enforce(kMinPopupConstraints);
    // Snapshotted at open, the discipline [constraints] has and for its reason:
    // GTK3 resolves gdk_window_move_to_rect exactly once at map time, so neither
    // the surface's size nor its placement can be revised afterwards. A theme
    // edit while a popup is open therefore restyles the card — PopupCard reads
    // the scope live — without resizing the window it sits in.
    final theme = ThemeScope.of(context);
    // Attached is a shape and the theme's gap is its switch: at any gap at all
    // the card is free-floating, and a join flare would be reaching for a bar
    // that is no longer there.
    final attachEdge =
        barAnchor != null && attach && theme.popupGap <= 0 ? barAnchor : null;
    // Snapshotted with the rest of the theme, for a reason of its own: the
    // entrance and the exit have to be the same effect, and a theme edited while
    // a popup is open would otherwise close it with an animation that is not the
    // reverse of the one it opened with.
    final resolvedEffect = effect ?? theme.popupEffect;
    final resolvedDuration = theme.popupInDuration;
    // The panel this popup is attached to, and its extent, for the break in its
    // rim — snapshotted here for the same reason everything else is, and read
    // from the *module's* context, which is inside the panel's own view.
    final panelView = attachEdge == null ? null : View.maybeOf(context);
    final panelSize = attachEdge == null ? null : MediaQuery.sizeOf(context);
    final closing = _closing = ValueNotifier<bool>(false);
    _exitAnimates = resolvedEffect.animates;
    _exitTimeout = _popupExitTimeout(theme.popupOutDuration);
    // Both terms are margin outside the card that the surface has to carry, or
    // the compositor clips what should have been painted there — the shadow's
    // reach, and an attached card's flare, which bows out past its own box on the
    // two sides that meet the bar.
    final surfaceInsets = popupSurfaceInsets(
      popupShadowInsets(theme, attachEdge: barAnchor),
      popupAttachInsets(theme, attachEdge: attachEdge),
    );
    final windowConstraints =
        popupWindowConstraints(constraints, surfaceInsets);
    PopupWindowController? thisController;
    _popupController = thisController = PopupWindowController(
      parent: parentController,
      anchorRect: anchorRect,
      positioner: WindowPositioner(
        parentAnchor: parentAnchor,
        childAnchor: childAnchor,
        // Two terms. The first cancels the margin the shadow adds, so the card
        // lands where an unshadowed popup's window would have; the second is the
        // distance off the panel edge the theme asked for. They compose without
        // interfering, because on the joined edge the inset has already been
        // clamped to the gap: the first contributes `gap - min(reach, gap)`
        // there, so the sum is the gap exactly.
        offset: popupShadowAnchorOffset(childAnchor, surfaceInsets) +
            (barAnchor == null
                ? Offset.zero
                : popupGapOffset(barAnchor, theme.popupGap)),
        constraintAdjustment: constraintAdjustment,
      ),
      // The *window's* constraints, not the card's: these become GTK geometry
      // hints capping the surface, which the shadow and the flare have just
      // grown. See [popupWindowConstraints] — the [ConstrainedBox] below still
      // holds the card to what the call site asked for.
      constraints: windowConstraints,
      delegate: PopupDelegate(onDestroyed: () {
        if (_popupController == thisController) {
          // The window is already gone — the compositor took the surface away,
          // or the SDK destroyed it because focus moved to another window (see
          // [borrowSurfaceKeyboard]) — so there is nothing left to animate:
          // asking for an exit would keep a dead window
          // registered for the length of one. Set on the field rather than passed
          // as an argument because `closePopup` is what modules override
          // (`dock.dart`), and that override has to keep running.
          _exitAnimates = false;
          closePopup();
        } else {
          // An outgoing card whose window the compositor destroyed mid-exit.
          _finishOutgoing(thisController!);
        }
      }),
    );
    // The popup surface defaults to opaque black (fl_view_renderer paints the
    // view background unless it is exactly #00000000), so make it transparent the
    // way LayershellWindowController does for panels.
    // BaseWindowControllerLinux, not WindowControllerLinux: the latter is the
    // *regular*-window controller, and a popup's only implements the base
    // interface. Casting to the wrong one compiles and then throws on the first
    // popup opened.
    final native = thisController as BaseWindowControllerLinux;
    final gtkWindow = GtkWindow.fromHandle(native.windowHandle);
    gtkWindow.setAppPaintable(true);
    FlView.fromHandle(native.flutterViewHandle).setBackgroundColor('#00000000');
    // A sized-to-content popup has to be told its size before it maps, or it is
    // positioned as though it were some other size.
    //
    // PopupWindowControllerLinux resolves the placement exactly once, from its
    // constructor, and GTK3 does not set the positioner's reactive flag — so
    // `gdk_window_move_to_rect` is evaluated against whatever size the window has
    // at map time and never revisited. The window maps from the engine's
    // first-frame callback, but fl_view_renderer only applies the content size
    // when it *presents* a frame, which is after that. So the popup maps at GTK's
    // default 200x200 and shrinks afterwards, having been placed as 200x200.
    //
    // That matters because [popupAnchorsForBar] returns edge-*centred* anchors:
    // a wrong width offsets the popup by half the error, and a 128-wide menu
    // placed as though it were 200 lands 36px to the side of its button.
    //
    // This was invisible while every call site passed `BoxConstraints.tightFor`.
    // A post-frame callback runs after the frame that laid the content out but
    // before it is presented — the last moment the size can reach GTK.
    final contentKey = GlobalKey();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (thisController!.isDestroyed) return;
      final size = contentKey.currentContext?.size;
      if (size == null) return;
      gtkWindow.resize(size.width.ceil(), size.height.ceil());
      // The same measurement answers the panel's other question: how much of
      // its inner rim this card's mouth covers, so it can leave that stretch
      // unpainted. It has to be here rather than at open, because the mouth is
      // as wide as the card and the card has only just laid out.
      if (attachEdge != null &&
          panelView != null &&
          panelSize != null &&
          // Still this host's open popup: one closed inside the frame it opened
          // in has already cleared its break, and re-publishing here would leave
          // a gap in the bar with nothing left to close it.
          _popupController == thisController) {
        _publishRimBreak(
          view: panelView,
          panel: panelSize,
          window: size,
          anchor: anchorRect,
          edge: attachEdge,
          insets: surfaceInsets,
          flare: theme.popupAttachRadius,
        );
      }
    });
    // The root's registry, reached the way any descendant reaches it. A popup
    // opened from inside another popup's content finds the same one, because that
    // content is built under the root manager too.
    _registry = WindowRegistry.of(context);
    // Registered before the surface maps, so whatever this displaces is already
    // on its way out. The parent comes from the context: null in a panel, and the
    // enclosing popup's handle when a popup opens from inside another's content.
    final handle = _handle = PopupCoordinator.instance.open(
      owner: owner,
      parent: TransientScope.maybeOf(context),
      policy: policy,
      onDismiss: closePopup,
    );
    // The content is laid out directly under the popup's View, so the
    // ConstrainedBox at the bottom of this tree is what gives a sized-to-content
    // window its size: tight constraints make the content fill the popup exactly,
    // loose ones are floored at [kMinPopupConstraints].
    _entry = WindowEntry(
      controller: _popupController!,
      builder: (_) => TransientScope(
        handle: handle,
        // Inside the TransientScope and above everything the call site built,
        // because it is the card — three or four levels down, in a view of its
        // own — that reads it. Absent entirely for a floating popup, so nothing
        // outside a bar pays an element for this.
        child: _maybeAttached(
          attachEdge,
          // A card on its way out accepts nothing. Its surface stays mapped for
          // the length of the exit and the Listener below sits above the
          // animation, so without this a click on a fading popup would run
          // `dismissFromPointerDown` under a handle the coordinator has already
          // forgotten — dismissing everything *else* open, including a popup the
          // same gesture may have just opened. The Listener subtree is passed
          // through as `child`, so the flip costs one rebuild here.
          ValueListenableBuilder<bool>(
            valueListenable: closing,
            // `subtree` rather than `child`: the call site's own `child`
            // parameter is still in scope down at the ConstrainedBox, and two
            // different widgets under one name in one expression is a trap.
            builder: (context, isClosing, subtree) =>
                IgnorePointer(ignoring: isClosing, child: subtree),
            // The popup renders into its own FlutterView, so the panel's
            // [PopupDismissArea] never sees a click that lands in here — hence
            // this Listener, which spares this popup's chain and dismisses
            // everything else.
            //
            // It also covers the shadow's margin, because the shell has no
            // input-region support and the margin is part of this surface: a
            // click there neither dismisses the popup nor reaches what is
            // underneath. Same class of problem [setPanelMargin] documents, and
            // the reason the margin is kept to the shadow's actual reach rather
            // than padded generously.
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: (event) => PopupCoordinator.instance
                  .dismissFromPointerDown(event, within: handle),
              // Keyed so the post-frame callback above can measure what the
              // content actually laid out to and hand that size to GTK.
              //
              // The shadow margin goes *outside* the ConstrainedBox, which is
              // the whole trick: a BoxShadow paints past its box and the
              // surface clips at its edge, so the window has to be the card
              // plus the shadow's reach. Padding the inside instead would
              // shrink the content — and the popups that pin a width by
              // passing minWidth == maxWidth (the app directory's list and
              // flyout, the sound slider, which has no intrinsic length) would
              // silently narrow rather than the window widening.
              //
              // Rounded up to whole pixels around all of it, because a
              // sized-to-content view the engine is handed at a fraction of a
              // pixel is one it stops drawing — see [wholePixelPopupSize].
              child: PopupWholePixelBox(
                key: contentKey,
                window: windowConstraints,
                child: Padding(
                  padding: surfaceInsets,
                  // The one place a popup's animation is spelled. It used to be
                  // the call site's job — fifteen of them wrapped their own card
                  // in `PopupBounceIn` — which made it something a new popup
                  // could forget, and left no way at all to play an exit: the
                  // host is what knows the popup is closing, and the card is
                  // what can animate. Inside the padding, so the card travels
                  // within the margin the shadow already claimed rather than
                  // against the surface's clip; outside the ConstrainedBox, so
                  // the transform cannot reach the size the window was mapped
                  // at.
                  child: PopupTransition(
                    effect: resolvedEffect,
                    duration: resolvedDuration,
                    edge: barAnchor,
                    closing: closing,
                    onClosed: () => _finishOutgoing(thisController!),
                    // Every popup is a panel's menu or the desktop's, so it
                    // keeps the arrow whatever the call site's content asks for.
                    child: DesktopCursor(
                      child: ConstrainedBox(
                        constraints: constraints,
                        child: child,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    _registry!.register(_entry!);
    setState(() {});
  }

  /// Closes the current popup, if any.
  ///
  /// Under an animated `popup_animation` this *starts* the close rather than
  /// completing it. The host lets go of the popup here and now — `isPopupOpen`
  /// answers false immediately, so the several call sites that close one popup
  /// and open another in the same gesture still work — while the window itself
  /// stays mapped, playing the entrance backwards, until its [PopupTransition]
  /// reports that it has finished. Only then is the [WindowEntry]
  /// dropped, the native window destroyed, and the opener's `onClosed` called;
  /// see [_ClosingPopup], which owns all of that, and [_dropOutgoing] for the
  /// one case in which `onClosed` is *not* owed. The coordinator handle is the
  /// exception to the deferral and is released here and now — [_ClosingPopup]
  /// says why.
  ///
  /// With [PopupEffect.none] — and whenever the window is already gone, which
  /// is how a popup closed by focus moving to another window gets here — every
  /// one of those happens synchronously, exactly as it did before there was an
  /// exit animation at all.
  void closePopup() {
    final ctrl = _popupController;
    if (ctrl == null) return;
    // Synchronously, before anything else in this turn: several call sites
    // close one popup and open another in the same gesture, and a clear that
    // ran after the new one had published would take its break away again.
    final rimPanel = _rimBreakPanel;
    if (rimPanel != null) {
      _rimBreakPanel = null;
      PanelRimBreaks.instance.clear(rimPanel);
    }
    final record = _ClosingPopup(
      controller: ctrl,
      registry: _registry,
      entry: _entry!,
      onClosed: _onClosed,
      closing: _closing!,
      timeout: _exitTimeout,
      // Travels with the record, which gives it back when the exit is over —
      // [_ClosingPopup.keyboardLender] says why not here.
      keyboardLender: _keyboardLender,
      onFinished: _dropOutgoing,
    );
    final animate = _exitAnimates;
    _keyboardLender = null;
    // Released now rather than at the end of the exit: see [_ClosingPopup].
    PopupCoordinator.instance.close(_handle);
    _popupController = null;
    _registry = null;
    _entry = null;
    _handle = null;
    _onClosed = null;
    _closing = null;
    _exitAnimates = false;
    _exitTimeout = _popupExitTimeout(ShellDurations.popupOut);
    _outgoing.add(record);
    // Before the teardown, so a host that rebuilds on `isPopupOpen` has already
    // dropped its pressed state by the time `onClosed` runs.
    if (_canRebuild) setState(() {});
    if (animate) {
      record.beginExit();
    } else {
      record.finish();
    }
  }

  /// Completes the exit of whichever outgoing popup owns [controller].
  void _finishOutgoing(PopupWindowController controller) {
    for (final record in List<_ClosingPopup>.from(_outgoing)) {
      if (identical(record.controller, controller)) record.finish();
    }
  }

  void _dropOutgoing(_ClosingPopup record) {
    _outgoing.remove(record);
    if (_canRebuild) setState(() {});
    // `onClosed` fires once per open — at the end of the exit rather than at
    // its start, because "closed" is what it has always meant — but never over
    // a popup this host has opened since. Every caller uses it to put back
    // state the *open* menu was holding (the desktop's Open-with `GAppInfo`
    // handlers, the app directory's hold on its category flyout), and both of
    // those are single fields shared by whatever menu is current. A close
    // followed by a re-open in the same gesture is the shape both of them are
    // built around, so answering for the outgoing menu after its successor has
    // arrived would release the *successor's* handlers and close the flyout it
    // is sitting in. The successor's own `onClosed` is what answers for it.
    if (_popupController == null) record.onClosed?.call();
  }

  @override
  void dispose() {
    // Normally already handed to a [_ClosingPopup] by [closePopup], and given
    // back below with the rest of what that record owes; this covers the host
    // disposed with its popup still open, so a monitor unplugged mid-menu cannot
    // leave a surface holding focus.
    returnSurfaceKeyboard(_keyboardLender);
    _keyboardLender = null;
    // Modules close their popup from their own `dispose`, which runs before this:
    // what is left is a card animating out on behalf of a host that no longer
    // exists. Finish it now rather than leaving a timer and a registered window
    // behind — a deterministic teardown is worth more than the last few frames.
    for (final record in List<_ClosingPopup>.from(_outgoing)) {
      record.finish();
    }
    // Belt and braces: a host torn down without its module having closed its
    // popup would otherwise leave a gap in that panel's rim with nothing left
    // to close it.
    final rimPanel = _rimBreakPanel;
    if (rimPanel != null) {
      _rimBreakPanel = null;
      PanelRimBreaks.instance.clear(rimPanel);
    }
    super.dispose();
  }
}

/// Mixin for [State] classes that own a single full layer-shell window (a panel,
/// overlay, or dialog) whose surface they configure themselves.
///
/// The module creates the [LayershellWindowController] with its own layer/anchor
/// parameters and hands it to [openLayerWindow]; this mixin owns the
/// [WindowRegistry] registration and teardown.
mixin LayerShellHost<T extends StatefulWidget> on State<T> {
  LayershellWindowController? _lsController;
  WindowRegistry? _lsRegistry;
  WindowEntry? _lsEntry;
  TransientHandle? _lsHandle;

  /// Whether a layer-shell window is currently open.
  bool get isLayerWindowOpen => _lsController != null;

  /// Registers [controller] (already created by the caller with its
  /// layer/anchor params) into the root's [WindowRegistry], rendering [child].
  ///
  /// If a window is already open this is a no-op — call [closeLayerWindow]
  /// first.
  /// [onDismissRequested] is what the [PopupCoordinator] calls when something
  /// else needs this window gone. Windows with an exit animation pass the
  /// callback that *starts* it — the coordinator must never call
  /// [closeLayerWindow] itself, or a panel that should slide out would vanish.
  void openLayerWindow(
    BuildContext context, {
    required LayershellWindowController controller,
    required Widget child,
    TransientPolicy policy = TransientPolicy.menu,
    VoidCallback? onDismissRequested,
  }) {
    if (isLayerWindowOpen) return;
    _lsController = controller;
    _lsRegistry = WindowRegistry.of(context);
    _lsHandle = PopupCoordinator.instance.open(
      owner: this,
      parent: TransientScope.maybeOf(context),
      policy: policy,
      onDismiss: onDismissRequested ?? closeLayerWindow,
    );
    _lsEntry = WindowEntry(controller: controller, builder: (_) => child);
    _lsRegistry!.register(_lsEntry!);
    setState(() {});
  }

  /// Unregisters and destroys the current layer-shell window, if any.
  void closeLayerWindow() {
    PopupCoordinator.instance.close(_lsHandle);
    _lsHandle = null;
    if (_lsEntry != null) {
      _lsRegistry?.unregister(_lsEntry!);
      _lsEntry = null;
    }
    _lsRegistry = null;
    final ctrl = _lsController;
    _lsController = null;
    // Never synchronously: the view is still mounted in this very turn, so
    // destroying here is the abort [WindowTeardown] documents, with none of the
    // frame of grace the popup path at least had.
    if (ctrl != null) destroyWindowWhenDetached(ctrl);
    if (_canRebuild) setState(() {});
  }
}

/// Text label rendered inside a hover tooltip popup.
///
/// Popup content is built in its own window, outside the panel's [ThemeScope],
/// so callers must wrap this in a `ThemeProvider` — which is also what keeps a
/// tooltip still on screen in step with a theme change.
class TooltipLabel extends StatelessWidget {
  const TooltipLabel({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    return Directionality(
      textDirection: TextDirection.ltr,
      // The background is the theme's, at the alpha the theme chose. This used to
      // force .withAlpha(100) on top of it, which under a translucent theme
      // compounded into the least legible surface in the shell.
      child: PopupCard(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Center(
          child: Text(
            text,
            style: TextStyle(color: theme.popupForeground, fontSize: 12),
          ),
        ),
      ),
    );
  }
}
