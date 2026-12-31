/// A surface's **input region**: the part of it that takes the pointer.
///
/// The shell went a long way without one, and the rule that followed —
/// "a surface swallows every click inside it, so never draw an inset inside a
/// full-size surface" — shaped the margin, the popup shadow's arithmetic and
/// the badges. That rule still holds for every surface that does not opt in
/// here. What this adds is the one exception decoration needs: a bar whose
/// leaves hang over the windows beneath it grows its surface by the overhang
/// and hands the overhang back to the windows, so the leaves are paint and the
/// clicks under them land where they were aimed.
///
/// GTK3 does the Wayland half itself: `gtk_widget_input_shape_combine_region`
/// on the toplevel records the shape on the widget (so a re-realize keeps it)
/// and on its `GdkWindow`, and GDK's Wayland backend sends it as
/// `wl_surface.set_input_region` with the next commit. A layer-shell window is
/// never client-side-decorated, so nothing in GTK replaces it afterwards.
/// Flutter's view draws into a subsurface, which takes no pointer of its own.
///
/// **A shape does not survive the view being added to its window**, so it is
/// put back when it is. The view has no `GdkWindow` of its own and answers with
/// its toplevel's, and `gtk_widget_realize` writes every widget's input shape
/// — the view's being none — onto the `GdkWindow` it answers with. `layer_shell`
/// adds the view a microtask after the window is made, already mapped, so a
/// shape set as a bar was created was gone before its first paint: a shell
/// *started* on a theme with an overhang swallowed every click under it, and
/// only a theme switch, which sets the shape again, handed the strip back.
library;

import 'dart:ffi' as ffi;
import 'dart:ui' show Rect, Size;

import 'package:ffi/ffi.dart';

import 'package:moonswing_core/native/ffi_util.dart';

/// `cairo_rectangle_int_t`.
final class _CairoRectangleInt extends ffi.Struct {
  @ffi.Int32()
  external int x;
  @ffi.Int32()
  external int y;
  @ffi.Int32()
  external int width;
  @ffi.Int32()
  external int height;
}

typedef _RegionCreateC = ffi.Pointer<ffi.Void> Function(
    ffi.Pointer<_CairoRectangleInt>);
typedef _RegionDestroyC = ffi.Void Function(ffi.Pointer<ffi.Void>);
typedef _CombineC = ffi.Void Function(
    ffi.Pointer<ffi.Void> widget, ffi.Pointer<ffi.Void> region);
typedef _CombineDart = void Function(
    ffi.Pointer<ffi.Void> widget, ffi.Pointer<ffi.Void> region);

typedef _GetDataC = ffi.Pointer<ffi.Void> Function(
    ffi.Pointer<ffi.Void> object, ffi.Pointer<Utf8> key);
typedef _SetDataFullC = ffi.Void Function(
    ffi.Pointer<ffi.Void> object,
    ffi.Pointer<Utf8> key,
    ffi.Pointer<ffi.Void> data,
    ffi.Pointer<ffi.Void> destroy);
typedef _SetDataFullDart = void Function(
    ffi.Pointer<ffi.Void> object,
    ffi.Pointer<Utf8> key,
    ffi.Pointer<ffi.Void> data,
    ffi.Pointer<ffi.Void> destroy);
typedef _AddedC = ffi.Void Function(ffi.Pointer<ffi.Void> container,
    ffi.Pointer<ffi.Void> child, ffi.Pointer<ffi.Void> data);

// Resolved lazily, from the running process: cairo and GTK are linked in by
// the embedder. Under flutter_tester neither is, and the first touch throws —
// which [setInputRegion] turns into `false`.
final _regionCreate =
    processLibrary.lookupFunction<_RegionCreateC, _RegionCreateC>(
        'cairo_region_create_rectangle');

/// `cairo_region_destroy`, as the address GLib is handed to free one with.
final ffi.Pointer<ffi.Void> _regionDestroy = processLibrary
    .lookup<ffi.NativeFunction<_RegionDestroyC>>('cairo_region_destroy')
    .cast();

final _combine = processLibrary.lookupFunction<_CombineC, _CombineDart>(
    'gtk_widget_input_shape_combine_region');

final _getData = processLibrary
    .lookupFunction<_GetDataC, _GetDataC>('g_object_get_data');
final _setDataFull =
    processLibrary.lookupFunction<_SetDataFullC, _SetDataFullDart>(
        'g_object_set_data_full');

// Allocated once and never freed: every window is asked by the same names.
final _regionKey = 'moonswing-input-region'.toNativeUtf8();
final _watchedKey = 'moonswing-input-region-watched'.toNativeUtf8();
final _addSignal = 'add'.toNativeUtf8();

/// One callback for every window, for the life of the process. GTK calls it on
/// the thread Dart runs on.
final _onAdded = ffi.NativeCallable<_AddedC>.isolateLocal(_reapply);

/// Puts a window's region back once a child has been added to it: `add` runs
/// GTK's own handler, which realizes the child, before this one.
void _reapply(ffi.Pointer<ffi.Void> window, ffi.Pointer<ffi.Void> child,
    ffi.Pointer<ffi.Void> data) {
  final region = _getData(window, _regionKey);
  if (region.address != 0) _combine(window, region);
}

/// Keeps [region] on [gtkWindow] for [_reapply], freed when it is replaced or
/// the window goes; null forgets the last one.
void _remember(ffi.Pointer<ffi.Void> gtkWindow, ffi.Pointer<ffi.Void> region) {
  if (region.address == 0) {
    _setDataFull(gtkWindow, _regionKey, ffi.nullptr, ffi.nullptr);
    return;
  }
  _setDataFull(gtkWindow, _regionKey, region, _regionDestroy);
  if (_getData(gtkWindow, _watchedKey).address != 0) return;
  gSignalConnectData(gtkWindow, _addSignal, _onAdded.nativeFunction.cast(),
      ffi.nullptr, ffi.nullptr, 0);
  _setDataFull(gtkWindow, _watchedKey, gtkWindow, ffi.nullptr);
}

/// Limits the GTK toplevel [gtkWindow]'s input to [rect], in surface-local
/// logical pixels — or gives it the whole surface back when [rect] is null.
///
/// Answers whether the region was set. False means the platform could not be
/// asked at all (a test binary, a GTK without the symbol), and a caller that
/// grew its surface on the strength of a region must then not grow it: an
/// overhang that took the pointer would swallow every click beneath it.
bool setInputRegion(ffi.Pointer<ffi.Void> gtkWindow, Rect? rect) {
  if (gtkWindow.address == 0) return false;
  try {
    if (rect == null) {
      _remember(gtkWindow, ffi.nullptr);
      _combine(gtkWindow, ffi.nullptr);
      return true;
    }
    final r = calloc<_CairoRectangleInt>();
    try {
      r.ref
        ..x = rect.left.floor()
        ..y = rect.top.floor()
        ..width = rect.width.ceil()
        ..height = rect.height.ceil();
      final region = _regionCreate(r);
      if (region.address == 0) return false;
      _combine(gtkWindow, region);
      _remember(gtkWindow, region);
      return true;
    } finally {
      calloc.free(r);
    }
  } catch (_) {
    return false;
  }
}

/// Wider than any output: the length of a bar along its own axis is the
/// compositor's to decide (it stretches between two anchored edges), so the
/// region is given a length nothing can exceed and the surface clips it.
const double _kUnbounded = 32768.0;

/// The part of a bar's surface that is the bar: [thickness] deep against the
/// screen edge it is [anchor]ed to, leaving the [reach] beyond it to whatever
/// is underneath.
///
/// The bar sits against the screen edge and the overhang points into the
/// screen, so a top bar takes the top of its surface and a bottom bar the
/// bottom — which is where a bottom bar's [reach] has to be skipped.
Rect panelInputRect({
  required String anchor,
  required double thickness,
  required double reach,
}) =>
    switch (anchor) {
      'bottom' => Rect.fromLTWH(0, reach, _kUnbounded, thickness),
      'left' => Rect.fromLTWH(0, 0, thickness, _kUnbounded),
      'right' => Rect.fromLTWH(reach, 0, thickness, _kUnbounded),
      _ => Rect.fromLTWH(0, 0, _kUnbounded, thickness),
    };

/// Where the bar sits inside a surface of [surface] size: [panelInputRect]
/// clipped to the surface, which is what the panel lays its modules out in.
Rect panelBarRect({
  required Size surface,
  required String anchor,
  required double thickness,
}) {
  final t = thickness.clamp(0.0, switch (anchor) {
    'left' || 'right' => surface.width,
    _ => surface.height,
  });
  return switch (anchor) {
    'bottom' => Rect.fromLTWH(0, surface.height - t, surface.width, t),
    'left' => Rect.fromLTWH(0, 0, t, surface.height),
    'right' => Rect.fromLTWH(surface.width - t, 0, t, surface.height),
    _ => Rect.fromLTWH(0, 0, surface.width, t),
  };
}
