// Renders every glyph of the winter pack onto one sheet, for looking at —
// the only way to see a drawn glyph without a compositor. Not a test of
// anything: skipped unless WINTER_SHEET names the PNG to write.
//
//   WINTER_SHEET=/tmp/sheet.png flutter test test/winter_icon_sheet_test.dart
//   WINTER_ONLY=bell,close ...   # only these glyphs
//   WINTER_FONT=/path/to/a.ttf   # legible labels (the test font is boxes)
//
// Each cell: the glyph large, then at 16px and 24px in the foreground colour,
// at 16px in an accent, and on a light ground in a dark ink and in error red.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:moonswing_core/icons/glyph_art_painter.dart';
import 'package:moonswing_core/icons/pack_glyph.dart';
import 'package:moonswing_core/icons/packs/winter.dart';
import 'package:moonswing_core/icons/shell_glyph.dart';

void main() {
  final out = Platform.environment['WINTER_SHEET'];
  test('contact sheet', () async {
    final font = Platform.environment['WINTER_FONT'];
    if (font != null) {
      final loader = FontLoader('Sheet')
        ..addFont(Future.value(File(font).readAsBytesSync().buffer.asByteData()));
      await loader.load();
    }
    final only = Platform.environment['WINTER_ONLY']?.split(',').toSet();
    final glyphs = [
      for (final g in ShellGlyph.values)
        if (winterGlyph(g) != null && (only == null || only.contains(g.name)))
          g,
    ];
    const cols = 10;
    const big = 96.0, small = 16.0, cellW = 128.0, cellH = 150.0;
    final rows = (glyphs.length / cols).ceil();
    final w = cols * cellW, h = rows * cellH;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = const Color(0xFF14233A));
    for (var i = 0; i < glyphs.length; i++) {
      final g = glyphs[i];
      final x = (i % cols) * cellW, y = (i ~/ cols) * cellH;
      // A light half, so snow-on-white is seen for what it is.
      canvas.drawRect(Rect.fromLTWH(x + 84, y + 104, 40, 24), Paint()..color = const Color(0xFFE9EEF5));
      final art = (winterGlyph(g) as DrawnGlyph).art;
      canvas.drawRect(Rect.fromLTWH(x + 16, y + 4, big, big),
          Paint()..color = const Color(0x18FFFFFF));
      paintGlyphArt(canvas, Rect.fromLTWH(x + 16, y + 4, big, big), art, const Color(0xFFEAF4FF));
      paintGlyphArt(canvas, Rect.fromLTWH(x + 8, y + 108, small, small), art, const Color(0xFFEAF4FF));
      paintGlyphArt(canvas, Rect.fromLTWH(x + 32, y + 104, 24, 24), art, const Color(0xFFEAF4FF));
      paintGlyphArt(canvas, Rect.fromLTWH(x + 60, y + 108, small, small), art, const Color(0xFF7FB6FF));
      paintGlyphArt(canvas, Rect.fromLTWH(x + 88, y + 108, small, small), art, const Color(0xFF1B2A44));
      paintGlyphArt(canvas, Rect.fromLTWH(x + 106, y + 108, small, small), art, const Color(0xFFE5484D));
      final tp = TextPainter(
        text: TextSpan(text: g.name, style: TextStyle(fontFamily: font == null ? null : 'Sheet', fontSize: 11, color: const Color(0xFFB8C7DD))),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: cellW - 4);
      tp.paint(canvas, Offset(x + 4, y + 132));
    }
    final image = await recorder.endRecording().toImage(w.round(), h.round());
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File(out!).writeAsBytesSync(bytes!.buffer.asUint8List());
  }, skip: out == null);
}
