import 'dart:async';

import 'package:flutter/widgets.dart';

import 'package:moonswing_core/theme/theme_config.dart';

/// Keeps a theme switch that moves the panels' reach (`panel_overhang`) from
/// resizing a bar's surface and restyling it in the same frame.
///
/// The engine holds a resized view back until a frame of the new size arrives,
/// and gives up waiting after 100ms (`kRenderTimeoutMicroseconds` in
/// `fl_view_renderer_subsurface.cc`, the renderer every view gets on Wayland).
/// Past that the window takes its new size around the last frame it has:
/// switching Glassy for Forest grew a 32px bar's surface to 96px, and the first
/// Forest frame (its material, its foliage grown from nothing) took longer than
/// the wait. The engine this was written against stretched that frame over the
/// window and it *tiled* — for a moment, three Glassy bars stacked down the
/// screen. Today's presents it at its own size at the top of the surface, which
/// on a bottom bar still puts the old bar where the bar is not. So the two
/// halves are never one frame:
///
/// - **Growing**, the surface grows first, under the theme the panels already
///   show — a frame that costs no more than the one before it, at the new size,
///   is what the engine waits for — and the panels are restyled only once every
///   one of them has laid out at the new depth.
/// - **Shrinking**, the panels are restyled first, at the size they have, and
///   the surface shrinks once that frame is out.
///
/// Either way the frame that changes a surface's size draws what the frame
/// before it drew. Every other change (a colour, a font) reaches [shown] at
/// once, so a colour-picker drag restyles the bars as live as everything else.
///
/// And either way, once the views have laid out at the depth committed (or
/// [maxFrames] have passed), [settle] is called: the root re-sends each
/// surface's size to the compositor, so whatever a configure crossing the
/// resize on the wire left it believing is put right — see `settlePanelSize`.
///
/// The probes and the frame wait are injected so the order is a plain widget
/// test (`test/panel_reach_test.dart`).
class PanelReachSequencer {
  PanelReachSequencer({
    required ThemeConfig initial,
    required this.target,
    required this.commit,
    required this.reached,
    void Function()? settle,
    Future<void> Function()? nextFrame,
    int Function(ThemeConfig theme)? reachOf,
    this.maxFrames = 30,
  }) : shown = ValueNotifier(initial),
       _reachOf = reachOf ?? _foliageReach,
       _committed = (reachOf ?? _foliageReach)(initial),
       settle = settle ?? _nothing,
       _nextFrame = nextFrame ?? _scheduleFrame;

  static int _foliageReach(ThemeConfig theme) => theme.panelReach;

  /// How far past the bar a theme's surfaces reach. The foliage's overhang by
  /// default; the root adds room for a `panel_join_radius` fillet while any two
  /// bars meet (`panelSurfaceReach`), which can move without the theme moving —
  /// a bar added beside another — so [update] is called for that too.
  final int Function(ThemeConfig theme) _reachOf;

  /// The theme the panels render — what their `ThemeProvider` listens to.
  final ValueNotifier<ThemeConfig> shown;

  /// The theme being switched to: the store's.
  final ThemeConfig Function() target;

  /// Commits a reach to every panel surface.
  ///
  /// A shrink calls this from a post-frame callback, which can be running
  /// inside the embedder's wait for a bar's resized frame (`wait_for_frame`),
  /// so it may only
  /// *ask* for the new size — `setPanelReach` queues it, and GTK's next frame
  /// sends it — never commit anything itself.
  final void Function(int reach) commit;

  /// Whether every panel's view has laid out at the depth last committed.
  final bool Function() reached;

  /// Called once a committed reach has been laid out, or given up on.
  final void Function() settle;

  static void _nothing() {}

  /// Frames to wait for the compositor to resize the surfaces before
  /// restyling anyway. A compositor that never configures the new size would
  /// otherwise leave the bars on the old theme for good, which is worse than
  /// the glitch this exists to prevent.
  final int maxFrames;

  final Future<void> Function() _nextFrame;

  /// The reach the panel surfaces were last given.
  int get committed => _committed;
  int _committed;

  bool _running = false;
  bool _dirty = false;
  bool _disposed = false;

  /// Moves the panels toward [target], in whichever order its reach needs.
  ///
  /// Called on every theme change; a call while a resize is under way is
  /// folded into it, and whatever the store holds once it lands is applied.
  void update() {
    if (_disposed) return;
    if (_running) {
      _dirty = true;
      return;
    }
    unawaited(_run());
  }

  Future<void> _run() async {
    _running = true;
    try {
      do {
        _dirty = false;
        final theme = target();
        final wanted = _reachOf(theme);
        if (wanted > _committed) {
          _committed = wanted;
          commit(_committed);
          // Checked after each frame, so the frame the probe saw at the new
          // depth was laid out under the old theme; the restyle is the next.
          if (!await _awaitReached()) return;
          // Round again for the restyle, against whatever the store holds now.
          _dirty = true;
          continue;
        }
        shown.value = theme;
        if (wanted < _committed) {
          await _nextFrame();
          if (_disposed) return;
          // No less than the store now wants either: a switch back during the
          // wait regrows the surface on the next round, and needs no shrink
          // first.
          final keep = _reachOf(target());
          final reach = keep > wanted ? keep : wanted;
          if (reach < _committed) {
            _committed = reach;
            commit(_committed);
            if (!await _awaitReached()) return;
          }
        }
      } while (_dirty && !_disposed);
    } finally {
      _running = false;
    }
  }

  /// Waits, a frame at a time, for the views to lay out at the depth just
  /// committed — at most [maxFrames] — then [settle]s. False once disposed.
  Future<bool> _awaitReached() async {
    for (var frames = 0; frames < maxFrames; frames++) {
      await _nextFrame();
      if (_disposed) return false;
      if (reached()) break;
    }
    settle();
    return true;
  }

  void dispose() {
    _disposed = true;
    shown.dispose();
  }
}

/// Requests a frame and completes once it has been laid out and painted.
///
/// `addPostFrameCallback` does not request a frame of its own, and a shell with
/// nothing animating produces none — `WindowTeardown`'s rule.
Future<void> _scheduleFrame() {
  final done = Completer<void>();
  final binding = WidgetsBinding.instance;
  binding.addPostFrameCallback((_) => done.complete());
  binding.scheduleFrame();
  return done.future;
}
