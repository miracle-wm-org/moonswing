// The services an account can be linked to, drawn in their own colours — for
// every Moonswing app, so the shell's Settings › Accounts, Moonlab and the
// Code tab show one GitHub and one GitLab.
//
// Everything else in Moonswing is painted in the theme's palette, and these
// deliberately are not: a sign-in row is where the user checks *whose* page the
// browser is about to open, and a provider's mark in its own colours is how
// every other sign-in they have ever seen says so. Each sits on a tile of its
// own so it reads on any theme, light or dark, without the theme choosing it.
//
// Arithmetic and font glyphs rather than image assets: nothing in Moonswing
// resolves paths relative to the bundle. Google's G is four arcs and a bar;
// GitHub's mark is Font Awesome's, under every icon pack — a theme chooses the
// shell's look, not somebody else's logo — and so are GitLab's tanuki and
// CalDAV's calendar, to match it. CalDAV is an open protocol with no brand of
// its own, so its tile is a plain calendar in a neutral slate.

import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

/// A service an account can be linked to.
enum AccountBrand {
  google('Google'),
  github('GitHub'),
  gitlab('GitLab'),
  caldav('CalDAV');

  const AccountBrand(this.label);

  /// The service's own name, spelled its own way.
  final String label;
}

/// Google's brand colours.
abstract final class GoogleColors {
  static const Color blue = Color(0xFF4285F4);
  static const Color red = Color(0xFFEA4335);
  static const Color yellow = Color(0xFFFBBC05);
  static const Color green = Color(0xFF34A853);

  /// The hairline round the white tile, so it holds its edge on a light theme.
  static const Color outline = Color(0xFFDADCE0);

  /// The sign-in button's label and border, from Google's own button.
  static const Color buttonText = Color(0xFF1F1F1F);
  static const Color buttonBorder = Color(0xFF747775);
  static const Color buttonHover = Color(0xFFF2F2F2);
}

/// GitHub's brand colours.
abstract final class GithubColors {
  /// The dark of GitHub's own header, behind the white mark.
  static const Color canvas = Color(0xFF24292F);
  static const Color mark = Color(0xFFFFFFFF);

  /// The button's hover, a step lighter than [canvas].
  static const Color canvasHover = Color(0xFF32383F);

  /// A hairline round the dark tile, so it holds its edge on a dark theme.
  static const Color outline = Color(0x2EFFFFFF);
}

/// GitLab's brand colours: the tanuki's orange on the charcoal of GitLab's own
/// dark surfaces.
abstract final class GitlabColors {
  static const Color canvas = Color(0xFF171321);
  static const Color mark = Color(0xFFFC6D26);
  static const Color outline = Color(0x2EFFFFFF);
}

/// The CalDAV tile's colours: not a brand, a neutral that reads on any theme.
abstract final class CalDavColors {
  static const Color canvas = Color(0xFF3D5A6C);
  static const Color mark = Color(0xFFFFFFFF);
  static const Color outline = Color(0x2EFFFFFF);
}

/// [brand]'s mark on its own tile, [size] pixels square.
class BrandMark extends StatelessWidget {
  const BrandMark(this.brand, {super.key, this.size = 36});

  final AccountBrand brand;
  final double size;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(size * 0.26);
    return switch (brand) {
      AccountBrand.google => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: const Color(0xFFFFFFFF),
          borderRadius: radius,
          border: Border.all(color: GoogleColors.outline),
        ),
        alignment: Alignment.center,
        child: GoogleG(size: size * 0.58),
      ),
      AccountBrand.github => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: GithubColors.canvas,
          borderRadius: radius,
          border: Border.all(color: GithubColors.outline),
        ),
        alignment: Alignment.center,
        child: FaIcon(
          FontAwesomeIcons.github,
          size: size * 0.62,
          color: GithubColors.mark,
        ),
      ),
      AccountBrand.gitlab => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: GitlabColors.canvas,
          borderRadius: radius,
          border: Border.all(color: GitlabColors.outline),
        ),
        alignment: Alignment.center,
        child: FaIcon(
          FontAwesomeIcons.gitlab,
          size: size * 0.6,
          color: GitlabColors.mark,
        ),
      ),
      AccountBrand.caldav => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: CalDavColors.canvas,
          borderRadius: radius,
          border: Border.all(color: CalDavColors.outline),
        ),
        alignment: Alignment.center,
        child: FaIcon(
          FontAwesomeIcons.calendarCheck,
          size: size * 0.5,
          color: CalDavColors.mark,
        ),
      ),
    };
  }
}

/// [brand]'s logo alone, in [color] — no tile — for a row or a chip that says
/// which service a line came from. Font Awesome's under every theme, as
/// [BrandMark]'s is.
class BrandLogo extends StatelessWidget {
  const BrandLogo(this.brand, {super.key, required this.size, this.color});

  final AccountBrand brand;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => switch (brand) {
    AccountBrand.google => GoogleG(size: size),
    AccountBrand.github => FaIcon(
      FontAwesomeIcons.github,
      size: size,
      color: color,
    ),
    AccountBrand.gitlab => FaIcon(
      FontAwesomeIcons.gitlab,
      size: size,
      color: color,
    ),
    AccountBrand.caldav => FaIcon(
      FontAwesomeIcons.calendarCheck,
      size: size,
      color: color,
    ),
  };
}

/// Google's four-colour G, with no tile — for a button or a row that already
/// has a light surface behind it.
class GoogleG extends StatelessWidget {
  const GoogleG({super.key, this.size = 18});

  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: const CustomPaint(painter: _GooglePainter()),
  );
}

/// Four arcs round the centre and the blue bar into it.
///
/// Angles run clockwise from three o'clock, as [Canvas.drawArc]'s do, and the
/// gap between the red arc's end and the blue arc's start is the G's mouth.
class _GooglePainter extends CustomPainter {
  const _GooglePainter();

  static const double _deg = math.pi / 180;

  /// Each colour's arc: where it starts and how far it sweeps, in degrees.
  static const List<(Color, double, double)> _arcs = [
    (GoogleColors.blue, 0, 45),
    (GoogleColors.green, 45, 90),
    (GoogleColors.yellow, 135, 80),
    (GoogleColors.red, 215, 100),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final side = math.min(size.width, size.height);
    final stroke = side * 0.22;
    final center = size.center(Offset.zero);
    final radius = side / 2 - stroke / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..isAntiAlias = true;
    for (final (color, start, sweep) in _arcs) {
      // A hair of overlap, so antialiasing leaves no seam between colours.
      canvas.drawArc(
        rect,
        start * _deg,
        (sweep + 1) * _deg,
        false,
        paint..color = color,
      );
    }
    // The bar: from just left of centre out to the ring's outer edge.
    canvas.drawRect(
      Rect.fromLTRB(
        center.dx - stroke * 0.05,
        center.dy - stroke / 2,
        center.dx + side / 2,
        center.dy + stroke / 2,
      ),
      Paint()..color = GoogleColors.blue,
    );
  }

  /// A decoration: a `painter:` otherwise counts every point as a hit.
  @override
  bool? hitTest(Offset position) => false;

  @override
  bool shouldRepaint(_GooglePainter oldDelegate) => false;
}
