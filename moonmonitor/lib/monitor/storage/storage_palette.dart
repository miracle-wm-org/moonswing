// The colours the Storage page tells things apart by.
//
// The rest of the monitor draws in the theme's accent — one series, one
// colour. Here colour is *identity*: eight folders in a ring, seven kinds of
// file in a bar, each of which has to stay apart from its neighbours for
// somebody who does not see red and green apart, on a dark surface and a
// light one. An accent rotated around the hue wheel does not promise that,
// so these are a fixed categorical set, chosen in an order whose neighbours
// were checked for separation under the three colour-vision deficiencies,
// with a step of each hue for dark surfaces and one for light.
//
// Text is never drawn in them: a name or a figure is in the theme's
// foreground, with a swatch of the colour beside it.

import 'package:flutter/widgets.dart';
import 'package:moonswing_host/moonswing_host.dart';

import 'package:moonmonitor/storage/file_category.dart';

const List<Color> _dark = [
  Color(0xFF338CED), // blue
  Color(0xFFE76624), // orange
  Color(0xFF00A888), // aqua
  Color(0xFFD28E05), // yellow
  Color(0xFFE24D8B), // magenta
  Color(0xFF0AAC23), // green
  Color(0xFF9887EF), // violet
  Color(0xFFEB6263), // red
];

const List<Color> _light = [
  Color(0xFF257DE0),
  Color(0xFFF47230),
  Color(0xFF00B894),
  Color(0xFFF2A600),
  Color(0xFFEE7FAC),
  Color(0xFF008A17),
  Color(0xFF6A4CE2),
  Color(0xFFEC4647),
];

/// How many things at one level get a colour of their own. Past it they are
/// drawn in [StoragePalette.neutral]: a ninth hue would only be one that
/// cannot be told from the other eight.
const int kStorageSlots = 8;

@immutable
class StoragePalette {
  const StoragePalette._({
    required this.slots,
    required this.neutral,
    required this.surface,
    required this.track,
  });

  /// The palette for surfaces drawn in [style]: the dark steps on a dark
  /// card, the light ones on a light one.
  factory StoragePalette.of(MoonswingStyle style) {
    final surface = Color.alphaBlend(style.controlSurface, style.opaqueFill);
    final dark = surface.computeLuminance() < 0.4;
    return StoragePalette._(
      slots: dark ? _dark : _light,
      neutral: Color.alphaBlend(
        style.popupForeground.withValues(alpha: dark ? 0.30 : 0.34),
        surface,
      ),
      surface: surface,
      track: Color.alphaBlend(
        style.popupForeground.withValues(alpha: 0.09),
        surface,
      ),
    );
  }

  final List<Color> slots;

  /// What has no colour of its own: small things lumped together, and
  /// whatever comes after the eighth.
  final Color neutral;

  /// The card the marks sit on — what separates two touching marks is a gap
  /// of this, never an outline.
  final Color surface;

  /// The empty part of a bar.
  final Color track;

  /// The colour of [slot]; a negative one is [neutral].
  Color slot(int slot) => slot < 0 ? neutral : slots[slot % kStorageSlots];

  /// A ring's colour: the slot's own at the first ring, stepping towards the
  /// surface with each ring out, so a folder's contents read as a paler
  /// shade of the folder.
  Color ring(int slot, int depth) {
    final base = this.slot(slot);
    if (depth <= 1) return base;
    final t = const [0.0, 0.0, 0.24, 0.42, 0.56, 0.66][depth.clamp(0, 5)];
    return Color.lerp(base, surface, t)!;
  }

  /// A file kind's colour: its place in the fixed order, so Videos is the
  /// same colour whatever else a scan found.
  Color category(FileCategory category) =>
      category == FileCategory.other ? neutral : slots[category.index];

  @override
  bool operator ==(Object other) =>
      other is StoragePalette &&
      identical(other.slots, slots) &&
      other.neutral == neutral &&
      other.surface == surface &&
      other.track == track;

  @override
  int get hashCode =>
      Object.hash(identityHashCode(slots), neutral, surface, track);
}
