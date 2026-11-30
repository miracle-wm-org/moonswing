import 'package:flutter/widgets.dart';
import 'package:moonswing/miracle_manager.dart';
import 'package:wayland/wayland.dart';

import 'package:moonswing_core/shared_scopes.dart';

export 'package:moonswing_core/shared_scopes.dart';

/// Provides the shell's [MiracleManager] to the widget subtree.
///
/// The manager — not the connection — is scoped, because the connection can come
/// and go at runtime. Consumers read `manager.connection` and listen to the
/// manager for changes; the scope itself is stable.
class MiracleScope extends InheritedWidget {
  const MiracleScope({
    super.key,
    required this.manager,
    required super.child,
  });

  final MiracleManager manager;

  static MiracleManager of(BuildContext context) =>
      requireScope<MiracleScope>(context, 'MiracleScope').manager;

  static MiracleManager? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MiracleScope>()?.manager;

  /// [maybeOf] without registering a dependency, for a callback outside build.
  /// The manager is stable for the life of the shell, so there is nothing to
  /// be rebuilt for.
  static MiracleManager? readOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<MiracleScope>()?.manager;

  @override
  bool updateShouldNotify(MiracleScope old) => manager != old.manager;
}

/// Provides bar information — specifically the side the bar is anchored to —
/// to the widget subtree.
class BarScope extends InheritedWidget {
  const BarScope({
    super.key,
    required this.anchor,
    this.thickness,
    required super.child,
  });

  /// The side of the screen this bar is anchored to.
  /// One of: `'top'`, `'bottom'`, `'left'`, `'right'`.
  final String anchor;

  /// How deep the bar itself is, or null for "the whole surface".
  ///
  /// The surface is deeper than the bar when the theme hangs foliage past it
  /// (`panel_overhang`), and a popup has to open at the bar's edge rather than
  /// the surface's — see `barAnchorRect`.
  final double? thickness;

  /// [thickness] for the bar behind [context], or null. Registers no
  /// dependency: the depth is startup geometry and never changes for a bar.
  static double? thicknessOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<BarScope>()?.thickness;

  /// The anchor itself — every caller wants the value, not the widget.
  static String of(BuildContext context) =>
      requireScope<BarScope>(context, 'BarScope').anchor;

  static String? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<BarScope>()?.anchor;

  /// Whether the bar behind [context] runs down a side of the screen — the
  /// one question a module's layout asks of the anchor. False outside a bar.
  static bool isVerticalOf(BuildContext context) {
    final anchor = maybeOf(context);
    return anchor == 'left' || anchor == 'right';
  }

  @override
  bool updateShouldNotify(BarScope old) =>
      anchor != old.anchor || thickness != old.thickness;
}

/// Provides [WaylandOutput] for the display this bar is rendered on.
class DisplayScope extends InheritedWidget {
  const DisplayScope({
    super.key,
    required this.output,
    required super.child,
  });

  /// The output this bar is on, or null while the shell is still enumerating
  /// them.
  ///
  /// Nullable because output enumeration is no longer awaited before the first
  /// frame: a bar paints as soon as its geometry is known and learns which
  /// display it is on a moment later. Consumers show a loader for that moment
  /// rather than an empty row that then pops full.
  final WaylandOutput? output;

  /// Deliberately `maybeOf`-shaped: null means "not known yet" as much as
  /// "no scope", and every consumer already renders that state.
  static WaylandOutput? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DisplayScope>()?.output;

  @override
  bool updateShouldNotify(DisplayScope old) => output?.name != old.output?.name;
}
