/// Sending what is queued on a layer surface, now.
library;

import 'dart:ffi' as ffi;

import 'package:layer_shell/layer_shell.dart';

import 'package:moonswing/wayland_ffi/wl_ffi.dart';
import 'package:moonswing_core/native/ffi_util.dart';

typedef _PointerOf = ffi.Pointer<ffi.Void> Function(ffi.Pointer<ffi.Void>);

final _PointerOf _gtkWidgetGetWindow = processLibrary
    .lookupFunction<_PointerOf, _PointerOf>('gtk_widget_get_window');
final _PointerOf _gdkWaylandWindowGetWlSurface = processLibrary
    .lookupFunction<_PointerOf, _PointerOf>(
        'gdk_wayland_window_get_wl_surface');

/// Commits [controller]'s surface, so that a layer-shell change made to it — a
/// margin, an anchor, its keyboard mode — reaches the compositor.
///
/// Never [LayershellWindowController.tryForceCommit] on its own: that is a
/// function of gtk-layer-shell 0.9, and the snap's is core22's 0.7, where it
/// does nothing and leaves the change for the next frame. There may be none.
/// Flutter draws into a subsurface, so its frames commit that and not the layer
/// surface, and a change left on it waits until something resizes the window.
void commitSurface(LayershellWindowController controller) {
  if (controller.isDestroyed || controller.tryForceCommit()) return;
  final window = _gtkWidgetGetWindow(controller.windowHandle);
  if (window.address == 0) return;
  final surface = _gdkWaylandWindowGetWlSurface(window);
  if (surface.address == 0) return;
  final wl = WlFfi.instance;
  // `wl_surface.commit`, opcode 6, which takes nothing.
  wl.proxyMarshalArrayFlags(
      surface, 6, ffi.nullptr, wl.proxyGetVersion(surface), 0, ffi.nullptr);
}
