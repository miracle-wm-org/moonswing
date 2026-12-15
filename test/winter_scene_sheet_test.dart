// Renders the winter theme's moving parts as stills, for looking at — the
// snow on each bar, at several moments. Not a test of
// anything: skipped unless WINTER_SCENES names the directory to write PNGs to.
//
//   WINTER_SCENES=/tmp/winter flutter test test/winter_scene_sheet_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:moonswing/decor/snow.dart';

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
}
