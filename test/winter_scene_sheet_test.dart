// Renders the winter theme's moving parts as stills, for looking at — the
// snow on each bar and the ice on a window, at several moments. Not a test of
// anything: skipped unless WINTER_SCENES names the directory to write PNGs to.
//
//   WINTER_SCENES=/tmp/winter flutter test test/winter_scene_sheet_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:moonswing/decor/snow.dart';
import 'package:moonswing/window_decor/frost.dart';
import 'package:moonswing/window_decor/window_boxes.dart';

Future<void> _write(String path, Size size, void Function(Canvas) paint,
    {double scale = 2}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(scale);
  paint(canvas);
  final image = await recorder
      .endRecording()
      .toImage((size.width * scale).round(), (size.height * scale).round());
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  File(path).writeAsBytesSync(bytes!.buffer.asUint8List());
}

void _backdrop(Canvas canvas, Size size) {
  canvas.drawRect(
    Offset.zero & size,
    Paint()
      ..shader = ui.Gradient.linear(Offset.zero, Offset(0, size.height),
          const [Color(0xFF0B1730), Color(0xFF244A72)]),
  );
}

void main() {
  final out = Platform.environment['WINTER_SCENES'];
  const snow = Color(0xFFFFFFFF);
  const shade = Color(0xFF9CC8F0);

  test('snow on the bars', () async {
    Directory(out!).createSync(recursive: true);
    // A top bar: at rest, mid-fall after a press, and filling back in.
    for (final (name, anchor, size, thickness) in [
      ('top', 'top', const Size(900, 32 + 90), 32.0),
      ('bottom', 'bottom', const Size(900, 44 + 60), 44.0),
      ('left', 'left', const Size(32 + 60, 420), 32.0),
    ]) {
      final ground =
          snowGround(anchor: anchor, surface: size, thickness: thickness);
      final field = SnowField(layDrift(ground, seed: anchor.hashCode),
          seed: anchor.hashCode);
      final vertical = anchor == 'left';
      final moments = <(String, double)>[('rest', 0)];
      await _write('$out/snow-$name-rest.png', size, (c) {
        _backdrop(c, size);
        c.drawRect(ground.column, Paint()..color = const Color(0x330B1D33));
        paintSnowDrift(c, field, 0, snow: snow, shade: shade);
      });
      field.stir(vertical ? 200 : 300, 1.0, 1.0);
      field.stir(vertical ? 215 : 560, 0.4, 1.05);
      for (final (label, t) in [
        ('fall-a', 1.12),
        ('fall-b', 1.3),
        ('fall-c', 1.6),
        ('settle', 5.5),
      ]) {
        moments.add((label, t));
        await _write('$out/snow-$name-$label.png', size, (c) {
          _backdrop(c, size);
          c.drawRect(ground.column, Paint()..color = const Color(0x330B1D33));
          paintSnowDrift(c, field, t, snow: snow, shade: shade);
          paintSnowParticles(c, field, t, snow: snow);
        });
      }
    }
  }, skip: out == null);

  test('ice on the windows', () async {
    Directory(out!).createSync(recursive: true);
    const size = Size(1280, 720);
    const ice = Color(0xCCDDF1FF);
    // Two tiled windows and one floating over the seam between them.
    const left = WindowBox(
        id: 1, rect: Rect.fromLTWH(10, 42, 625, 668), output: 'A');
    const right = WindowBox(
        id: 2, rect: Rect.fromLTWH(645, 42, 625, 668), output: 'A');
    const float = WindowBox(
        id: 3,
        rect: Rect.fromLTWH(420, 180, 440, 300),
        output: 'A',
        floating: true);
    void windows(Canvas c, List<WindowBox> boxes) {
      _backdrop(c, size);
      for (final box in boxes) {
        c.drawRect(
          box.rect,
          Paint()
            ..color = box.floating
                ? const Color(0xFF2B3140)
                : const Color(0xFF1B1F2A),
        );
        c.drawRect(
          box.rect,
          Paint()
            ..style = PaintingStyle.stroke
            ..color = const Color(0xFF55607A),
        );
      }
    }

    final field = FrostField(reach: 56, growth: 45);
    field.update(const [left, right, float], 0);
    for (final t in [2.0, 8.0, 20.0, 45.0]) {
      await _write('$out/ice-${t.round()}s.png', size, (c) {
        windows(c, const [left, right, float]);
        field.paint(c, t, color: ice);
      });
    }
    // The floating window is dragged away at 46s.
    const moved = WindowBox(
        id: 3,
        rect: Rect.fromLTWH(700, 320, 440, 300),
        output: 'A',
        floating: true);
    field.update(const [left, right, moved], 46);
    for (final (label, t) in [('a', 46.1), ('b', 46.3), ('c', 46.6)]) {
      await _write('$out/ice-shatter-$label.png', size, (c) {
        windows(c, const [left, right, moved]);
        field.paint(c, t, color: ice);
        field.paintShards(c, t, color: ice);
      });
    }
    // A close look at one corner, fully grown.
    final plan = planFrost(const Size(700, 500), reach: 56, seed: 7);
    await _write('$out/ice-corner.png', const Size(260, 200), (c) {
      c.drawRect(const Rect.fromLTWH(0, 0, 260, 200),
          Paint()..color = const Color(0xFF1B1F2A));
      paintFrost(c, plan, 1, color: ice);
    }, scale: 4);
  }, skip: out == null);
}
