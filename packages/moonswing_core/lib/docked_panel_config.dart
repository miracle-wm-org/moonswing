// The configuration half of a docked panel: which edge, how wide, and how it
// flies in — read by the panels' `[modules.*]` configs, and edited in Settings.

import 'package:flutter/foundation.dart';
import 'package:moonswing_host/config_reader.dart';
import 'package:moonswing_core/theme/overlay_effect.dart';

/// Which edge of the output a docked panel is against.
enum DockSide {
  left,
  right;

  /// The config spelling, for the settings row and the round trip.
  String get configName => name;

  /// [raw] as a side, or [fallback] for anything that is not one — a typo
  /// costs the key, never the table.
  static DockSide parse(String? raw, {DockSide fallback = DockSide.left}) =>
      switch (raw?.trim().toLowerCase()) {
        'left' => DockSide.left,
        'right' => DockSide.right,
        _ => fallback,
      };
}

/// The narrowest a docked panel may be configured: room for a line of text on a
/// card. Shared so the two panels' `width` keys clamp alike.
const int kDockedPanelMinWidth = 240;

/// The widest: a typo must not hand the whole output to a panel.
const int kDockedPanelMaxWidth = 1200;

/// How a docked panel arrives — and, reversed, how it leaves.
///
/// The flyout used to be one decision: a slide out of the docked edge on an
/// `easeOutCubic`, 180ms in and 150 out (now 150 in and three quarters of
/// that out, by default). This names that decision and hands
/// it to `[modules.notifications]` and `[modules.clipboard]`, each its own, the
/// way `overlay_animation` did for the full-screen overlays.
///
/// Every effect is anchored on the docked edge, and that is the one rule this
/// table keeps however it is configured: anything moving the panel *inwards*
/// past its resting place — an overshoot on a slide, a scale about the
/// centre — opens a strip between the panel and the screen edge, through which
/// the wallpaper shows down the full height of the output.
enum DockedPanelEffect {
  /// Nothing: the panel is simply there, and simply gone. No controller and no
  /// ticker, as `OverlayEffect.none` is.
  none('none', 'None', 'The panel appears and disappears with no animation.'),

  /// Out of the docked edge and back into it. The default, and what both
  /// panels did before the key existed.
  slide('slide', 'Slide',
      'The panel slides out of the edge of the screen it is docked against. '
          'The default.'),

  /// Opacity alone, in place.
  fade('fade', 'Fade', 'The panel fades in where it stands, and back out.'),

  /// A wipe from the docked edge: the panel stays put and is uncovered, a
  /// strip at a time, from the screen edge inwards.
  reveal('reveal', 'Reveal',
      'The panel stays where it is and is uncovered from the screen edge '
          'inwards.'),

  /// A horizontal scale about the docked edge: the panel unrolls out of it.
  stretch('stretch', 'Stretch',
      'The panel grows out of the screen edge, squeezed at first and '
          'stretching to its full width.');

  const DockedPanelEffect(this.slug, this.label, this.description);

  /// How `animation` spells this effect in `config.toml`.
  final String slug;

  /// The settings UI's name for it.
  final String label;

  /// One sentence for the settings UI's dropdown.
  final String description;

  /// Whether this effect moves anything — as opposed to [fade] and [none],
  /// which `animation_travel` and `animation_fade` say nothing about.
  bool get moves => this == slide || this == reveal || this == stretch;

  /// The effect [slug] names, or null if this build has no such effect — the
  /// caller holds the fallback, so a typo costs the key.
  static DockedPanelEffect? fromSlug(String? slug) {
    final wanted = slug?.trim().toLowerCase();
    for (final effect in DockedPanelEffect.values) {
      if (effect.slug == wanted) return effect;
    }
    return null;
  }
}

/// How long a docked panel takes to arrive, in milliseconds, when its module
/// names no `animation_duration`.
const int kDockedPanelEnterMs = 150;

/// The longest `animation_duration` may be: a panel taking longer than this to
/// arrive is in the way of the thing it was opened for.
const int kDockedPanelMaxDurationMs = 2000;

/// What fraction of the entrance the exit takes when no `animation_exit_ratio`
/// is given. An exit is the user being done, and does not need the entrance's
/// pace — three quarters, a popup's proportion.
const double kDockedPanelExitRatio = 0.75;

/// The `animation*` keys of a docked panel's `[modules.*]` table, typed.
///
/// Read when the panel's window is created and snapshotted by [DockedPanel]
/// as it mounts, as `side` and `width` are: an edit applies to the next panel,
/// never to one halfway through arriving.
@immutable
class DockedPanelAnimation {
  const DockedPanelAnimation({
    this.effect = DockedPanelEffect.slide,
    this.curve = OverlayCurve.easeOut,
    this.durationMs = kDockedPanelEnterMs,
    this.exitRatio = kDockedPanelExitRatio,
    this.travel = 1.0,
    this.fade = false,
  });

  /// `animation`: what moves.
  final DockedPanelEffect effect;

  /// `animation_curve`: how it is paced — the overlays' table, so the same
  /// word means the same easing on either. The exit plays it backwards.
  final OverlayCurve curve;

  /// `animation_duration`: the entrance, in milliseconds. Zero is [none].
  final int durationMs;

  /// `animation_exit_ratio`: the exit as a proportion of the entrance — a
  /// ratio, never a second duration, so the two cannot drift apart.
  final double exitRatio;

  /// `animation_travel`: how much of the panel's width the movement covers,
  /// from 0.05 to 1. 1 is all the way off the screen (or, for [reveal] and
  /// [stretch], from nothing); less starts the panel part of the way in, and
  /// reads best with [fade] on, since it otherwise appears with a jump.
  final double travel;

  /// `animation_fade`: whether a moving effect fades as well.
  final bool fade;

  /// Whether anything is drawn between shut and open. When not, the panel
  /// builds no controller and is gone on the turn it is closed.
  bool get animates => effect != DockedPanelEffect.none && durationMs > 0;

  Duration get enter => Duration(milliseconds: durationMs);

  Duration get exit => Duration(milliseconds: (durationMs * exitRatio).round());

  /// Reads the `animation*` keys out of a module's table. Every one degrades
  /// on its own: an unknown effect or curve costs that key, an out-of-range
  /// number is clamped.
  factory DockedPanelAnimation.fromMap(Map<String, dynamic>? map) {
    const defaults = DockedPanelAnimation();
    if (map == null) return defaults;
    return DockedPanelAnimation(
      effect: DockedPanelEffect.fromSlug(map.stringOrNull('animation')) ??
          defaults.effect,
      curve: OverlayCurve.fromSlug(
            map.stringOrNull('animation_curve')?.trim().toLowerCase(),
          ) ??
          defaults.curve,
      durationMs: map.intOr(
        'animation_duration',
        defaults.durationMs,
        min: 0,
        max: kDockedPanelMaxDurationMs,
      ),
      exitRatio: map.doubleOr(
        'animation_exit_ratio',
        defaults.exitRatio,
        min: 0.0,
        max: 2.0,
      ),
      travel: map.doubleOr(
        'animation_travel',
        defaults.travel,
        min: 0.05,
        max: 1.0,
      ),
      fade: map.boolOr('animation_fade', defaults.fade),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DockedPanelAnimation &&
          other.effect == effect &&
          other.curve == curve &&
          other.durationMs == durationMs &&
          other.exitRatio == exitRatio &&
          other.travel == travel &&
          other.fade == fade;

  @override
  int get hashCode =>
      Object.hash(effect, curve, durationMs, exitRatio, travel, fade);
}
