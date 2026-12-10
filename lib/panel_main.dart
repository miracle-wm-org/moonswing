/// A bar: one `[panels.<name>]` laid out on its native window.
///
/// The root (`main.dart`) owns the window — its anchor, layer, margins and
/// reach — and builds this into it; everything drawn inside is here: the three
/// sections and their modules (each in its right-click menu, reorderable by
/// drag, a Miracle-only one dropped on another compositor), the islands, the
/// bar's background, rim and corners, what grows on it, and the fillet where it
/// meets another bar.
library;

import 'package:flutter/widgets.dart';
import 'package:moonswing/bar_module_drag.dart';
import 'package:moonswing/context_menus.dart';
import 'package:moonswing/decor/panel_decor.dart';
import 'package:moonswing/native/input_region.dart' show panelBarRect;
import 'package:moonswing/panel_layout_edit.dart' show reorderPanelSlot;
import 'package:moonswing/panel_rim.dart';
import 'package:moonswing/panel_section.dart';
import 'package:moonswing/scopes.dart';
import 'package:moonswing_core/config.dart';
import 'package:moonswing_core/config_store.dart';
import 'package:moonswing_core/module.dart';
import 'package:moonswing_core/panel_background.dart';
import 'package:moonswing_core/panel_join.dart';
import 'package:moonswing_core/theme/surface_material.dart';

/// Merges live-updatable panel fields (module layout, horizontal padding) onto
/// the window geometry (anchor/height/layer) the panel's native window was built
/// with, which cannot change without recreating it. Falls back to [built] for a
/// panel whose window is on its way out.
PanelConfig effectivePanel(PanelConfig built, PanelConfig? live) {
  if (live == null) return built;
  return PanelConfig(
    name: built.name,
    height: built.height,
    anchor: built.anchor,
    layer: built.layer,
    paddingHorizontal: live.paddingHorizontal,
    layout: live.layout,
  );
}

class PanelMain extends StatefulWidget {
  const PanelMain({
    super.key,
    required this.panelConfig,
    required this.anchor,
    this.joins = PanelJoins.none,
    this.screenSize,
  });

  final PanelConfig panelConfig;
  final String anchor;

  /// The bars this one meets at its ends, for `panel_join_radius`.
  final PanelJoins joins;

  /// The size of the screen the bar is on, or null when it cannot be asked:
  /// how the bar tells whether it stops short of a corner, and so whether the
  /// fillet there is its to paint ([panelJoinOwnership]).
  final Size? Function()? screenSize;

  @override
  State<PanelMain> createState() => _PanelMainState();
}

class _PanelMainState extends State<PanelMain> {
  /// What the pointer does on the bar, for [PanelFoliage]: leaves rustle as it
  /// arrives, snow comes loose wherever it goes.
  final BarStir _stir = BarStir();

  @override
  void dispose() {
    _stir.dispose();
    super.dispose();
  }

  Widget _buildModule(String name, {required String slot, required int index}) {
    final module = Module.lookup(name);
    if (module == null) return const SizedBox.shrink();
    // Module options are pushed imperatively and read out of `builder` at build
    // time, so nothing about this widget's inputs says they moved —
    // [Module.configChanges] is what does. Listening per module keeps a
    // `[modules.clock]` edit off every other module in the bar.
    //
    // Inside the module's right-click menu, which every module has: its quick
    // settings and the way to the page that configures it (`context_menus.dart`).
    return ModuleMenuRegion(
      moduleKey: name,
      panelName: widget.panelConfig.name,
      // Its place in the layout, for the menu's "Remove from panel" and "Add
      // module…": the index into the config's list, not into what was built,
      // which may have dropped a Miracle-only module.
      slot: slot,
      index: index,
      child: ListenableBuilder(
        listenable: Module.configChanges,
        builder: (context, _) => module.builder(context),
      ),
    );
  }

  Widget _buildSection(String slot, List<String> modules) {
    if (modules.isEmpty) return const SizedBox.shrink();
    final all = [for (var i = 0; i < modules.length; i++) i];

    // A Miracle-only module is dropped outright on another compositor, so it
    // costs neither a control that cannot work nor the gap beside it. The
    // manager settles that once — from the environment, or from the first
    // connect when only an i3-compatible socket was on offer — so a section
    // holding one listens for it; one that holds none listens to nothing.
    final miracle = MiracleScope.maybeOf(context);
    if (miracle != null &&
        modules.any((m) => Module.lookup(m)?.requiresMiracle ?? false)) {
      return ListenableBuilder(
        listenable: miracle,
        builder: (context, _) => _buildModules(
          slot,
          modules,
          miracle.unsupported
              ? [
                  for (final i in all)
                    if (!(Module.lookup(modules[i])?.requiresMiracle ?? false))
                      i,
                ]
              : all,
        ),
      );
    }
    return _buildModules(slot, modules, all);
  }

  /// [slot]'s [modules] as built: those at [shown], ascending indices into
  /// [modules].
  Widget _buildModules(String slot, List<String> modules, List<int> shown) {
    if (shown.isEmpty) return const SizedBox.shrink();

    final bool vertical = widget.anchor == 'left' || widget.anchor == 'right';
    // A module named twice in one section is two modules; the count keeps
    // their keys apart.
    final seen = <String, int>{};
    final ids = [
      for (final i in shown)
        '${modules[i]}#${seen.update(modules[i], (n) => n + 1, ifAbsent: () => 0)}',
    ];
    final store = _layoutStore();
    // Not a Row with a spacer between each pair: a module with nothing to show
    // on this machine (no battery, no backlight, an empty tray) builds an empty
    // box, and must cost the bar no gap either. [BarModuleRow], under the
    // section, decides the gaps from what each module measured. A module
    // dragged along the section is dropped into a new place in it, written
    // once, on the drop (`bar_module_drag.dart`).
    return ReorderableBarSection(
      axis: vertical ? Axis.vertical : Axis.horizontal,
      gap: 8,
      ids: ids,
      onReorder: store == null
          ? null
          : (order) => reorderPanelSlot(
              store,
              panel: widget.panelConfig.name,
              slot: slot,
              built: modules,
              shown: shown,
              order: order,
            ),
      children: [
        for (final i in shown) _buildModule(modules[i], slot: slot, index: i),
      ],
    );
  }

  /// The store a drop is written to, or null where there is none — a widget
  /// test that pumps a bar — and the section then does not drag.
  static ConfigStore? _layoutStore() {
    try {
      return ConfigStore.instance;
    } on StateError {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final layout = widget.panelConfig.layout;

    final bool vertical =
        widget.panelConfig.anchor == 'left' ||
        widget.panelConfig.anchor == 'right';

    final theme = ThemeScope.of(context);
    // Each section on an island of its own under `panel_sections`, drawn
    // tightly round what it holds, and nothing at all when it holds nothing.
    // Always wrapped, whatever the theme, so turning islands on or off moves
    // no module to a new depth.
    final islands = PanelSection.themeFor(theme);
    Widget section(String slot, List<String> modules) => PanelSection(
      axis: vertical ? Axis.vertical : Axis.horizontal,
      theme: islands,
      anchor: widget.panelConfig.anchor,
      child: _buildSection(slot, modules),
    );

    final stackChildren = <Widget>[
      if (layout.left.isNotEmpty)
        Align(
          alignment: vertical ? Alignment.topCenter : Alignment.centerLeft,
          child: section('left', layout.left),
        ),
      if (layout.center.isNotEmpty)
        Align(
          alignment: Alignment.center,
          child: section('center', layout.center),
        ),
      if (layout.right.isNotEmpty)
        Align(
          alignment: vertical ? Alignment.bottomCenter : Alignment.centerRight,
          child: section('right', layout.right),
        ),
    ];
    final double pad = widget.panelConfig.paddingHorizontal.toDouble();

    // Across the bar's depth the sections stop short of the rim, and a little
    // past it, so a fill that takes the whole depth (`BarFill`) does not run
    // over the line around the bar — see [panelContentInset]. An island's own
    // rim and gap are the section's to keep ([panelModuleInset]).
    final double inset = panelContentInset(theme);
    // A right-click on the bar where no module is opens the bar's own menu;
    // each module's region is deeper and wins on its own box.
    final Widget content = PanelMenuRegion(
      panelName: widget.panelConfig.name,
      child: Padding(
        padding: vertical
            ? EdgeInsets.fromLTRB(inset, pad, inset, pad)
            : EdgeInsets.fromLTRB(pad, inset, pad, inset),
        child: Stack(children: stackChildren),
      ),
    );
    // A rimmed bar that attaches its popups paints its own rim, because that
    // rim has to be left out across the mouth of an open menu and a `Border`
    // cannot have a gap in it. The popup is placed *below* the panel and can
    // never cover the line itself; see `panel_rim.dart`. The panel is named by
    // its own FlutterView, which is what both ends resolve to the same object:
    // the panel's tree is in it, and `PopupHost.openPopup` runs from a module's
    // context inside that same tree. `panelWithRim` paints it as a *foreground*
    // painter over the bar's own content, which is what keeps the modules
    // clickable — a `CustomPaint` laid over them as a background painter is
    // opaque to hits.
    final anchor = widget.panelConfig.anchor;
    final thickness = widget.panelConfig.height.toDouble();
    final joins = widget.joins;
    final paintsOwnRim = panelPaintsOwnRim(theme, anchor: anchor, joins: joins);
    final radius = panelCornerRadius(
      anchor: anchor,
      theme: theme,
      joins: joins,
    );
    final view = View.maybeOf(context);

    return BarScope(
      anchor: anchor,
      // The bar's own depth, which is less than the surface's when the theme
      // hangs foliage past it — what a popup is anchored to.
      thickness: thickness,
      child: DefaultTextStyle(
        style: TextStyle(
          fontFamily: theme.fontFamily,
          fontSize: 12,
          color: theme.foreground,
        ),
        child: Directionality(
          textDirection: TextDirection.ltr,
          // Always a Stack, whatever the theme: the bar is one child and the
          // foliage over it another, and a structure that came and went with
          // the theme would move the modules to a new depth.
          child: LayoutBuilder(
            builder: (context, constraints) {
              // Laid out to the depth the theme reaches, not the surface's:
              // across a switch that grows the reach, the surface grows a few
              // frames before the theme arrives (see `PanelReachSequencer`),
              // and a bar laid out by the surface would regrow its foliage in
              // the very frame the engine is waiting on.
              final reach = panelBarRect(
                surface: constraints.biggest,
                anchor: anchor,
                thickness: thickness + theme.panelReach,
              );
              final bar = panelBarRect(
                surface: reach.size,
                anchor: anchor,
                thickness: thickness,
              ).shift(reach.topLeft);
              // The quarter round where this bar meets another, in the strip
              // past it; nothing on a theme without one, or a lone bar.
              final join = panelJoinLayer(
                theme: theme,
                anchor: anchor,
                thickness: thickness,
                joins: joins,
                surface: constraints.biggest,
                screenSize: widget.screenSize,
              );
              final snowed = theme.panelFoliage == FoliageStyle.snow;
              // Where along the bar a pointer is: the bar and the surface it
              // sits in share that axis and its origin.
              double along(Offset local) =>
                  isVerticalAnchor(anchor) ? local.dy : local.dx;
              return Stack(
                fit: StackFit.expand,
                children: [
                  ?join,
                  Positioned.fromRect(
                    rect: bar,
                    // The pointer arriving on the bar stirs its leaves; a
                    // listener only, never a target. Where the bar carries
                    // snow, so does every inch it then travels and every
                    // press — callbacks a theme without snow never pays for.
                    child: MouseRegion(
                      opaque: false,
                      onEnter: (event) =>
                          _stir.touch(BarTouch.enter, along(event.localPosition)),
                      onHover: snowed
                          ? (event) => _stir.touch(
                              BarTouch.move, along(event.localPosition))
                          : null,
                      child: Listener(
                        // Translucent: it hears a press anywhere on the bar and
                        // takes none — the modules' own recognizers never
                        // know it is there. Present on every theme, so a
                        // switch never moves the modules to a new depth.
                        behavior: HitTestBehavior.translucent,
                        onPointerDown: snowed
                            ? (event) => _stir.touch(
                                BarTouch.press, along(event.localPosition))
                            : null,
                      // DecoratedBox, not Container: Container applies the
                      // decoration's padding — the border's thickness — to its
                      // child, silently insetting every module and changing
                      // what padding_horizontal means.
                      child: DecoratedBox(
                        decoration: panelBackgroundDecoration(
                          anchor: anchor,
                          theme: theme,
                          includeRim: !paintsOwnRim,
                          joins: joins,
                        ),
                        // The material, caps, carve and roots, under the
                        // modules; nothing at all on a plain theme.
                        child: PanelSurfaceDecor(
                          theme: theme,
                          anchor: anchor,
                          radius: radius,
                          panel: view,
                          // Clip and rim come and go with the theme; the
                          // frame keeps the modules mounted across that, or a
                          // switch disposes every one — and the clock's
                          // settings overlay with it.
                          child: PanelContentFrame(
                            theme: theme,
                            anchor: anchor,
                            panel: view,
                            content: content,
                            joins: joins,
                          ),
                        ),
                      ),
                      ),
                    ),
                  ),
                  // What grows off the bar — or lies on it — over it and over
                  // the overhang.
                  Positioned.fromRect(
                    rect: reach,
                    child: PanelFoliage(
                      theme: theme,
                      anchor: anchor,
                      thickness: thickness,
                      panel: view,
                      stir: _stir,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
