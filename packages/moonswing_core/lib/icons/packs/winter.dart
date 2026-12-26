/// Winter: the shell's own pack, drawn rather than set from a font.
///
/// Every glyph is a few paths on a 24-unit grid (`glyph_art.dart`), and every
/// one is dressed for December without being allowed to stop meaning what it
/// means. The set has a small vocabulary, so it reads as one hand:
///
///  * **A line that is only a line is a candy cane** — the cross, the plus,
///    the tick, every arrow's shaft, every chevron, the arcs of undo and
///    refresh. An arrow*head* is left plain, because stripes muddy a corner at
///    the sizes a bar draws it.
///  * **A round thing is a bauble**: a ring with a gilt cap and a loop, and
///    whatever it carries — a tick, an `i`, a play triangle — hung inside.
///  * **A square thing is a present**: a box with a bow on its lid.
///  * **Whatever already has a silhouette keeps it** and takes one trimming: a
///    sprig of holly, a gold star, snow lying on its top edge, a red ribbon.
///    A person is a snowman, a hand a mitten, a house a cabin under snow,
///    headphones are earmuffs and the globe is a snow globe.
///
/// **The body of every glyph is [InkTone.main]**, the colour its call site
/// passed, so "active", "muted" and "error" read as they do under a font. The
/// trimmings are small and never carry the meaning alone — snow on a white
/// icon simply thickens it — and pairs that differ only by *state* (a ring
/// and a filled ring, five batteries, four volumes) differ in main ink or in
/// a count, never in a tint.
///
/// Brands are null: a logo is its owner's drawing, and the default pack has
/// them. No font is named here and nothing is an asset; `test/
/// winter_icons_test.dart` walks every path for syntax and bounds, and
/// `test/winter_icon_sheet_test.dart` renders the lot to look at.
library;

import 'package:moonswing_core/icons/glyph_art.dart';
import 'package:moonswing_core/icons/pack_glyph.dart';
import 'package:moonswing_core/icons/shell_glyph.dart';

/// [glyph] in the winter pack, or null to fall back.
DrawnGlyph? winterGlyph(ShellGlyph glyph) => switch (glyph) {
  // Actions.
  ShellGlyph.close => const DrawnGlyph(_close),
  ShellGlyph.add => const DrawnGlyph(_add),
  ShellGlyph.remove => const DrawnGlyph(_remove),
  ShellGlyph.check => const DrawnGlyph(_check),
  ShellGlyph.checkDouble => const DrawnGlyph(_checkDouble),
  ShellGlyph.search => const DrawnGlyph(_search),
  ShellGlyph.searchDollar => const DrawnGlyph(_searchDollar),
  ShellGlyph.edit => const DrawnGlyph(_edit),
  ShellGlyph.copy => const DrawnGlyph(_copy),
  ShellGlyph.cut => const DrawnGlyph(_cut),
  ShellGlyph.duplicate => const DrawnGlyph(_duplicate),
  ShellGlyph.trash => const DrawnGlyph(_trash),
  ShellGlyph.trashCan => const DrawnGlyph(_trashCan),
  ShellGlyph.save => const DrawnGlyph(_save),
  ShellGlyph.refresh => const DrawnGlyph(_refresh),
  ShellGlyph.rotate => const DrawnGlyph(_rotate),
  ShellGlyph.rotateRight => const DrawnGlyph(_rotateRight),
  ShellGlyph.undo => const DrawnGlyph(_undo),
  ShellGlyph.redo => const DrawnGlyph(_redo),
  ShellGlyph.repeat => const DrawnGlyph(_repeat),
  ShellGlyph.swap => const DrawnGlyph(_swap),
  ShellGlyph.externalLink => const DrawnGlyph(_externalLink),
  ShellGlyph.logOut => const DrawnGlyph(_logOut),
  ShellGlyph.enter => const DrawnGlyph(_enter),
  ShellGlyph.backspace => const DrawnGlyph(_backspace),
  ShellGlyph.link => const DrawnGlyph(_link),
  ShellGlyph.pin => const DrawnGlyph(_pin),
  ShellGlyph.tag => const DrawnGlyph(_tag),
  ShellGlyph.ban => const DrawnGlyph(_ban),
  ShellGlyph.dragHandle => const DrawnGlyph(_dragHandle),
  ShellGlyph.crop => const DrawnGlyph(_crop),
  ShellGlyph.compress => const DrawnGlyph(_compress),
  ShellGlyph.maximize => const DrawnGlyph(_maximize),
  ShellGlyph.upload => const DrawnGlyph(_upload),
  ShellGlyph.equals => const DrawnGlyph(_equals),
  ShellGlyph.function => const DrawnGlyph(_function),
  ShellGlyph.calculator => const DrawnGlyph(_calculator),
  // Arrows and chevrons.
  ShellGlyph.arrowUp => const DrawnGlyph(_arrowUp),
  ShellGlyph.arrowDown => const DrawnGlyph(_arrowDown),
  ShellGlyph.arrowLeft => const DrawnGlyph(_arrowLeft),
  ShellGlyph.arrowRight => const DrawnGlyph(_arrowRight),
  ShellGlyph.chevronUp => const DrawnGlyph(_chevronUp),
  ShellGlyph.chevronDown => const DrawnGlyph(_chevronDown),
  ShellGlyph.chevronLeft => const DrawnGlyph(_chevronLeft),
  ShellGlyph.chevronRight => const DrawnGlyph(_chevronRight),
  ShellGlyph.caretUp => const DrawnGlyph(_caretUp),
  ShellGlyph.caretDown => const DrawnGlyph(_caretDown),
  ShellGlyph.expandLess => const DrawnGlyph(_chevronUp),
  ShellGlyph.expandMore => const DrawnGlyph(_chevronDown),
  ShellGlyph.moonRise => const DrawnGlyph(_moonRise),
  ShellGlyph.moonSet => const DrawnGlyph(_moonSet),
  ShellGlyph.autorenew => const DrawnGlyph(_autorenew),
  // Status and feedback.
  ShellGlyph.warning => const DrawnGlyph(_warning),
  ShellGlyph.info => const DrawnGlyph(_info),
  ShellGlyph.help => const DrawnGlyph(_help),
  ShellGlyph.question => const DrawnGlyph(_question),
  ShellGlyph.circleCheck => const DrawnGlyph(_circleCheck),
  ShellGlyph.circle => const DrawnGlyph(_circle),
  ShellGlyph.circleFilled => const DrawnGlyph(_circleFilled),
  ShellGlyph.circleDot => const DrawnGlyph(_circleDot),
  ShellGlyph.circleDotFilled => const DrawnGlyph(_circleDotFilled),
  ShellGlyph.square => const DrawnGlyph(_square),
  ShellGlyph.squareFilled => const DrawnGlyph(_squareFilled),
  ShellGlyph.squareCheck => const DrawnGlyph(_squareCheck),
  ShellGlyph.skull => const DrawnGlyph(_skull),
  ShellGlyph.hand => const DrawnGlyph(_hand),
  ShellGlyph.smile => const DrawnGlyph(_smile),
  ShellGlyph.rocket => const DrawnGlyph(_rocket),
  ShellGlyph.magic => const DrawnGlyph(_magic),
  ShellGlyph.bullhorn => const DrawnGlyph(_bullhorn),
  ShellGlyph.universalAccess => const DrawnGlyph(_universalAccess),
  // Notifications and messages.
  ShellGlyph.bell => const DrawnGlyph(_bell),
  ShellGlyph.bellSlash => const DrawnGlyph(_bellSlash),
  ShellGlyph.inbox => const DrawnGlyph(_inbox),
  ShellGlyph.comments => const DrawnGlyph(_comments),
  ShellGlyph.rss => const DrawnGlyph(_rss),
  ShellGlyph.newspaper => const DrawnGlyph(_newspaper),
  // Playback, capture and sound.
  ShellGlyph.play => const DrawnGlyph(_play),
  ShellGlyph.pause => const DrawnGlyph(_pause),
  ShellGlyph.stop => const DrawnGlyph(_stop),
  ShellGlyph.circlePlay => const DrawnGlyph(_circlePlay),
  ShellGlyph.skipBack => const DrawnGlyph(_skipBack),
  ShellGlyph.skipForward => const DrawnGlyph(_skipForward),
  ShellGlyph.music => const DrawnGlyph(_music),
  ShellGlyph.headphones => const DrawnGlyph(_headphones),
  ShellGlyph.film => const DrawnGlyph(_film),
  ShellGlyph.video => const DrawnGlyph(_video),
  ShellGlyph.camera => const DrawnGlyph(_camera),
  ShellGlyph.image => const DrawnGlyph(_image),
  ShellGlyph.microphone => const DrawnGlyph(_microphone),
  ShellGlyph.microphoneSlash => const DrawnGlyph(_microphoneSlash),
  ShellGlyph.volumeHigh => const DrawnGlyph(_volumeHigh),
  ShellGlyph.volumeLow => const DrawnGlyph(_volumeLow),
  ShellGlyph.volumeOff => const DrawnGlyph(_volumeOff),
  ShellGlyph.volumeMuted => const DrawnGlyph(_volumeMuted),
  // Files and folders.
  ShellGlyph.file => const DrawnGlyph(_file),
  ShellGlyph.fileText => const DrawnGlyph(_fileText),
  ShellGlyph.fileAudio => const DrawnGlyph(_fileAudio),
  ShellGlyph.fileVideo => const DrawnGlyph(_fileVideo),
  ShellGlyph.fileImage => const DrawnGlyph(_fileImage),
  ShellGlyph.fileCode => const DrawnGlyph(_fileCode),
  ShellGlyph.fileArchive => const DrawnGlyph(_fileArchive),
  ShellGlyph.filePdf => const DrawnGlyph(_filePdf),
  ShellGlyph.folder => const DrawnGlyph(_folder),
  ShellGlyph.folderFilled => const DrawnGlyph(_folderFilled),
  ShellGlyph.folderOpen => const DrawnGlyph(_folderOpen),
  ShellGlyph.home => const DrawnGlyph(_home),
  ShellGlyph.clipboard => const DrawnGlyph(_clipboard),
  ShellGlyph.noteSticky => const DrawnGlyph(_noteSticky),
  ShellGlyph.eye => const DrawnGlyph(_eye),
  ShellGlyph.eyeSlash => const DrawnGlyph(_eyeSlash),
  // Calendars, clocks and timers.
  ShellGlyph.calendar => const DrawnGlyph(_calendar),
  ShellGlyph.calendarDays => const DrawnGlyph(_calendarDays),
  ShellGlyph.calendarDay => const DrawnGlyph(_calendarDay),
  ShellGlyph.calendarCheck => const DrawnGlyph(_calendarCheck),
  ShellGlyph.clock => const DrawnGlyph(_clock),
  ShellGlyph.stopwatch => const DrawnGlyph(_stopwatch),
  ShellGlyph.hourglass => const DrawnGlyph(_hourglass),
  ShellGlyph.schedule => const DrawnGlyph(_schedule),
  // The machine.
  ShellGlyph.power => const DrawnGlyph(_power),
  ShellGlyph.lock => const DrawnGlyph(_lock),
  ShellGlyph.key => const DrawnGlyph(_key),
  ShellGlyph.keyboard => const DrawnGlyph(_keyboard),
  ShellGlyph.mouse => const DrawnGlyph(_mouse),
  ShellGlyph.display => const DrawnGlyph(_display),
  ShellGlyph.microchip => const DrawnGlyph(_microchip),
  ShellGlyph.memory => const DrawnGlyph(_memory),
  ShellGlyph.server => const DrawnGlyph(_server),
  ShellGlyph.gauge => const DrawnGlyph(_gauge),
  ShellGlyph.terminal => const DrawnGlyph(_terminal),
  ShellGlyph.plug => const DrawnGlyph(_plug),
  ShellGlyph.batteryFull => const DrawnGlyph(_batteryFull),
  ShellGlyph.batteryThreeQuarters => const DrawnGlyph(_batteryThreeQuarters),
  ShellGlyph.batteryHalf => const DrawnGlyph(_batteryHalf),
  ShellGlyph.batteryQuarter => const DrawnGlyph(_batteryQuarter),
  ShellGlyph.batteryEmpty => const DrawnGlyph(_batteryEmpty),
  ShellGlyph.wifi => const DrawnGlyph(_wifi),
  ShellGlyph.ethernet => const DrawnGlyph(_ethernet),
  ShellGlyph.bluetooth => const DrawnGlyph(_bluetooth),
  ShellGlyph.temperatureLow => const DrawnGlyph(_temperatureLow),
  ShellGlyph.temperatureHalf => const DrawnGlyph(_temperatureHalf),
  ShellGlyph.temperatureHigh => const DrawnGlyph(_temperatureHigh),
  // Settings, layout and chrome.
  ShellGlyph.settings => const DrawnGlyph(_settings),
  ShellGlyph.sliders => const DrawnGlyph(_sliders),
  ShellGlyph.palette => const DrawnGlyph(_palette),
  ShellGlyph.puzzle => const DrawnGlyph(_puzzle),
  ShellGlyph.layers => const DrawnGlyph(_layers),
  ShellGlyph.shapes => const DrawnGlyph(_shapes),
  ShellGlyph.grid => const DrawnGlyph(_grid),
  ShellGlyph.gridLarge => const DrawnGlyph(_gridLarge),
  ShellGlyph.borderAll => const DrawnGlyph(_borderAll),
  ShellGlyph.columns => const DrawnGlyph(_columns),
  ShellGlyph.alignLeft => const DrawnGlyph(_alignLeft),
  ShellGlyph.textHeight => const DrawnGlyph(_textHeight),
  ShellGlyph.language => const DrawnGlyph(_language),
  ShellGlyph.listUl => const DrawnGlyph(_listUl),
  ShellGlyph.listCheck => const DrawnGlyph(_listCheck),
  ShellGlyph.chartLine => const DrawnGlyph(_chartLine),
  ShellGlyph.user => const DrawnGlyph(_user),
  ShellGlyph.userPlus => const DrawnGlyph(_userPlus),
  ShellGlyph.userGear => const DrawnGlyph(_userGear),
  ShellGlyph.sun => const DrawnGlyph(_sun),
  ShellGlyph.moon => const DrawnGlyph(_moon),
  ShellGlyph.cloudSun => const DrawnGlyph(_cloudSun),
  ShellGlyph.location => const DrawnGlyph(_location),
  // Version control.
  ShellGlyph.pullRequest => const DrawnGlyph(_pullRequest),
  ShellGlyph.merge => const DrawnGlyph(_merge),
  ShellGlyph.commit => const DrawnGlyph(_commit),
  ShellGlyph.code => const DrawnGlyph(_code),
  // The sky cards.
  ShellGlyph.tides => const DrawnGlyph(_tides),
  ShellGlyph.nightLight => const DrawnGlyph(_nightLight),
  ShellGlyph.stargazing => const DrawnGlyph(_stargazing),
  ShellGlyph.eclipse => const DrawnGlyph(_eclipse),
  ShellGlyph.distance => const DrawnGlyph(_distance),
  ShellGlyph.placeMarker => const DrawnGlyph(_placeMarker),
  ShellGlyph.myLocation => const DrawnGlyph(_myLocation),
  // Brands: the owner's drawing, which the default pack has.
  ShellGlyph.github => null,
  ShellGlyph.gitlab => null,
  ShellGlyph.linux => null,
  ShellGlyph.googleDrive => null,
};

// ---------------------------------------------------------------------------
// Motifs: drawn once about the origin, pinned to a glyph by position.
// ---------------------------------------------------------------------------

/// A unit disc; scaled to a radius.
const _dotD = 'M-1 0a1 1 0 1 0 2 0a1 1 0 1 0-2 0z';

/// Two holly leaves spreading up and out from the origin, where the berry is.
const _hollyD =
    'M0 0c-1-1.9-3.2-2.3-4.6-1.1 1 1.8 3 2.3 4.6 1.1z'
    'M0 0c1-1.9 3.2-2.3 4.6-1.1-1 1.8-3 2.3-4.6 1.1z';

/// A five-pointed star, three units from centre to tip.
const _starD =
    'M0-3 .73-1.01 2.85-.93 1.19.39 1.76 2.43 0 1.25-1.76 2.43-1.19.39'
    '-2.85-.93-.73-1.01z';

/// A six-armed snowflake, three units from centre to tip.
const _flakeD = 'M0-3V3M-2.6-1.5 2.6 1.5M2.6-1.5-2.6 1.5';

/// A ribbon bow, its knot at the origin and a loop to either side.
const _bowD =
    'M0 0c-1.2-2.4-3.8-2.6-4-.7-.2 1.7 2.4 1.7 4 .7z'
    'M0 0c1.2-2.4 3.8-2.6 4-.7.2 1.7-2.4 1.7-4 .7z';

/// A mound of snow eight units wide, lying on the line y = 0.
const _capD =
    'M-4 0c-.4-1.7 1-2.6 2.3-2.1.7-1.3 2.7-1.3 3.4-.1 1.5-.5 2.7.7 2.3 2.2z';

/// A disc of radius [r] at ([x], [y]).
class _Dot extends Ink {
  const _Dot(double x, double y, double r, {super.tone})
    : super.fill(_dotD, dx: x, dy: y, scale: r);
}

/// A ring of radius [r] at ([x], [y]), its line [w] thick.
class _Ring extends Ink {
  const _Ring(double x, double y, double r, {double w = 2.0})
    : super(_dotD, width: w / r, dx: x, dy: y, scale: r);
}

/// A berry.
class _Berry extends Ink {
  const _Berry(double x, double y, {double r = 1.1})
    : super.fill(_dotD, tone: InkTone.berry, dx: x, dy: y, scale: r);
}

/// Two holly leaves about ([x], [y]); the berry is a [_Berry] laid over them.
class _Holly extends Ink {
  const _Holly(double x, double y, {double s = 1.0, super.turn})
    : super.fill(_hollyD, tone: InkTone.holly, dx: x, dy: y, scale: s);
}

/// A gold star at ([x], [y]).
class _Star extends Ink {
  const _Star(double x, double y, {double s = 1.0})
    : super.fill(_starD, tone: InkTone.gold, dx: x, dy: y, scale: s);
}

/// A small snowflake at ([x], [y]), its arms [w] thick whatever its size.
class _Flake extends Ink {
  const _Flake(
    double x,
    double y, {
    double s = 1.0,
    double w = 1.4,
    super.tone = InkTone.ice,
  }) : super(_flakeD, width: w / s, dx: x, dy: y, scale: s);
}

/// A ribbon bow knotted at ([x], [y]).
class _Bow extends Ink {
  const _Bow(double x, double y, {double s = 1.0})
    : super.fill(_bowD, tone: InkTone.berry, dx: x, dy: y, scale: s);
}

/// Snow lying on a top edge at ([x], [y]), `8 * s` units wide.
class _Snow extends Ink {
  const _Snow(double x, double y, {double s = 1.0})
    : super.fill(_capD, tone: InkTone.snow, dx: x, dy: y, scale: s);
}

// A bauble: the ring every round glyph is, with its cap and loop.
const _bauble = _Ring(12, 13.5, 7.5);
const _baubleCap = Ink.fill('M10.3 3.9h3.4v2.4h-3.4z', tone: InkTone.gold);
const _baubleLoop = Ink('M12 3.9V2.4', width: 1.5);

// A present: the box every square glyph is, and the bow on its lid.
const _boxD =
    'M5.5 8.5h13a1.5 1.5 0 0 1 1.5 1.5v9a1.5 1.5 0 0 1-1.5 1.5h-13'
    'A1.5 1.5 0 0 1 4 19v-9a1.5 1.5 0 0 1 1.5-1.5z';
const _box = Ink(_boxD);
const _boxBow = _Bow(12, 8.3);
const _boxKnot = _Berry(12, 8.1, r: 1.0);

// A sheet of paper with a turned corner, and the wax seal every file carries.
const _sheet = Ink(
  'M6.5 3.5h7l5 5V19a1.5 1.5 0 0 1-1.5 1.5H6.5A1.5 1.5 0 0 1 5 19V5'
  'a1.5 1.5 0 0 1 1.5-1.5z',
);
const _sheetFold = Ink('M13.5 3.5v5h5');
const _seal = _Berry(8.6, 7.6, r: 1.3);

// The slash through a struck-out glyph.
const _slash = Ink.candy('M4.5 4 19.5 20.5', width: 2.2);

// ---------------------------------------------------------------------------
// Actions
// ---------------------------------------------------------------------------

const _close = GlyphArt([Ink.candy('M6 6 18 18'), Ink.candy('M18 6 6 18')]);

const _add = GlyphArt([Ink.candy('M12 4.5V19.5'), Ink.candy('M4.5 12H19.5')]);

const _remove = GlyphArt([Ink.candy('M4.5 12H19.5')]);

const _check = GlyphArt([Ink.candy('M4.5 12.5 9.5 17.5 19.5 6.5')]);

const _checkDouble = GlyphArt([
  Ink.candy('M2.5 12.5 7 17 15.5 7.5', width: 2.2),
  Ink.candy('M12.5 15.8 13.8 17 21.5 8.5', width: 2.2),
]);

const _lens = _Ring(10.5, 10.5, 6.5);
const _lensHandle = Ink.candy('M15.6 15.6 20.5 20.5');

const _search = GlyphArt([_lens, _lensHandle, _Flake(10.5, 10.5, s: 1.05)]);

const _searchDollar = GlyphArt([_lens, _lensHandle, _Star(10.5, 10.6, s: 1.2)]);

const _edit = GlyphArt([
  Ink.candy('M9 15 18 6', width: 3.2),
  Ink.fill('M3.8 20.2 5.4 14.9 9.1 18.6z'),
]);

const _copy = GlyphArt([
  Ink('M8.5 4h9a2 2 0 0 1 2 2v10'),
  Ink('M6 8h7a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2v-8a2 2 0 0 1 2-2z'),
  _Holly(9.5, 14.8, s: 0.8),
  _Berry(9.5, 14.6),
]);

const _duplicate = GlyphArt([
  Ink('M8.5 4h9a2 2 0 0 1 2 2v10'),
  Ink.fill(
    'M6 7.5h7a2.5 2.5 0 0 1 2.5 2.5v8a2.5 2.5 0 0 1-2.5 2.5H6'
    'A2.5 2.5 0 0 1 3.5 18v-8A2.5 2.5 0 0 1 6 7.5z',
  ),
  _Holly(9.5, 14.8, s: 0.8),
  _Berry(9.5, 14.6),
]);

const _cut = GlyphArt([
  Ink('M13.5 12H21.5', tone: InkTone.berry, width: 1.8),
  _Ring(6, 7, 2.6),
  _Ring(6, 17, 2.6),
  Ink('M8.2 8.6 19.5 17.5M8.2 15.4 19.5 6.5'),
]);

const _binBody = Ink('M6 8.5 7 19a2 2 0 0 0 2 1.8h6a2 2 0 0 0 2-1.8l1-10.5');
const _binLid = Ink('M4 8.5h16');

const _trash = GlyphArt([_binBody, _binLid, _Snow(12, 7.6, s: 1.35)]);

const _trashCan = GlyphArt([
  _binBody,
  _binLid,
  Ink('M10 12v5M14 12v5', width: 1.6),
  _Snow(12, 7.6, s: 1.35),
]);

const _save = GlyphArt([
  Ink('M5 4h11l4 4v11a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1V5a1 1 0 0 1 1-1z'),
  Ink('M8 4v4.5h7V4', width: 1.8),
  _Flake(12, 14.8, s: 1.05),
]);

// The two arcs of a refresh, and their heads.
const _spinTop = Ink.candy('M4.2 10.3A8 8 0 0 1 19.5 9.2', width: 2.2);
const _spinTopHead = Ink('M19.8 4.6v4.8H15');
const _spinBottom = Ink.candy('M19.8 13.7A8 8 0 0 1 4.5 14.8', width: 2.2);
const _spinBottomHead = Ink('M4.2 19.4v-4.8H9');

const _refresh = GlyphArt([
  _spinTop,
  _spinTopHead,
  _spinBottom,
  _spinBottomHead,
]);

const _rotate = GlyphArt([
  _spinTop,
  _spinTopHead,
  _spinBottom,
  _spinBottomHead,
  _Flake(12, 12, s: 0.8),
]);

const _autorenew = GlyphArt([
  _spinTop,
  _spinTopHead,
  _spinBottom,
  _spinBottomHead,
  _Star(12, 12.1, s: 0.85),
]);

const _rotateRight = GlyphArt([
  Ink.candy('M20 12.5a8 8 0 1 1-8-8c2.2 0 4.3.9 5.8 2.4L19.5 8.6', width: 2.2),
  Ink('M19.8 4v4.8H15'),
]);

const _undo = GlyphArt([
  Ink.candy('M5 9h9.5a5.5 5.5 0 0 1 0 11H10', width: 2.2),
  Ink('M9 4.5 4.5 9 9 13.5'),
]);

const _redo = GlyphArt([
  Ink.candy('M19 9H9.5a5.5 5.5 0 0 0 0 11H14', width: 2.2),
  Ink('M15 4.5 19.5 9 15 13.5'),
]);

const _repeat = GlyphArt([
  Ink.candy('M4 11.5V9.5a3 3 0 0 1 3-3h12.5', width: 2.2),
  Ink('M16.5 3 20 6.5 16.5 10'),
  Ink.candy('M20 12.5v2a3 3 0 0 1-3 3H4.5', width: 2.2),
  Ink('M7.5 21 4 17.5 7.5 14'),
]);

const _swap = GlyphArt([
  Ink.candy('M4 8h15', width: 2.2),
  Ink('M15.5 4.5 19.5 8 15.5 11.5'),
  Ink.candy('M20 16H5', width: 2.2),
  Ink('M8.5 12.5 4.5 16 8.5 19.5'),
]);

const _externalLink = GlyphArt([
  Ink('M18 13.5V18a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h4.5'),
  Ink.candy('M11 13 19.5 4.5', width: 2.2),
  Ink('M14 4h6v6'),
]);

const _logOut = GlyphArt([
  Ink('M10 4H6a2 2 0 0 0-2 2v12a2 2 0 0 0 2 2h4'),
  Ink.candy('M10 12h10', width: 2.2),
  Ink('M16.5 8 20.5 12 16.5 16'),
]);

const _enter = GlyphArt([
  Ink.candy('M19 5v7a3 3 0 0 1-3 3H6', width: 2.2),
  Ink('M10 10.5 5.5 15 10 19.5'),
]);

const _backspace = GlyphArt([
  Ink('M9 5h10a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H9l-6-7z'),
  Ink.candy('M11.5 9.5 16.5 14.5', width: 2.0),
  Ink.candy('M16.5 9.5 11.5 14.5', width: 2.0),
]);

/// One link of a paper chain, lying along x about the origin.
const _linkD = 'M-5 0a5 3.3 0 1 0 10 0a5 3.3 0 1 0-10 0z';

const _link = GlyphArt([
  Ink.candy(_linkD, width: 2.2, dx: 15.2, dy: 9.6, turn: -38),
  Ink(_linkD, dx: 8.8, dy: 14.4, turn: -38),
]);

const _pin = GlyphArt([
  Ink('M9 5h6l-1 5.5 3 3.5H7l3-3.5z'),
  Ink('M12 14v7'),
  _Holly(12, 5.2, s: 0.8),
  _Berry(12, 5),
]);

const _tag = GlyphArt([
  Ink(
    'M4 5.5v5.9a2 2 0 0 0 .6 1.4l7.6 7.6a2 2 0 0 0 2.8 0l5.4-5.4'
    'a2 2 0 0 0 0-2.8L12.8 4.6a2 2 0 0 0-1.4-.6H5.5A1.5 1.5 0 0 0 4 5.5z',
  ),
  _Berry(8, 8, r: 1.3),
  _Star(13.6, 13.6, s: 0.95),
]);

const _ban = GlyphArt([
  _Ring(12, 12, 8),
  Ink.candy('M6.5 6.5 17.5 17.5', width: 2.2),
]);

const _dragHandle = GlyphArt([
  _Dot(9, 5.5, 1.7),
  _Dot(15, 5.5, 1.7),
  _Dot(9, 12, 1.7, tone: InkTone.berry),
  _Dot(15, 12, 1.7, tone: InkTone.holly),
  _Dot(9, 18.5, 1.7),
  _Dot(15, 18.5, 1.7),
]);

const _crop = GlyphArt([
  Ink('M6.5 2.5V15.5a2 2 0 0 0 2 2h13'),
  Ink('M2.5 6.5H15.5a2 2 0 0 1 2 2v13'),
  _Star(12, 12.1, s: 0.8),
]);

const _compress = GlyphArt([
  Ink('M9 3.5V9H3.5M15 3.5V9h5.5M9 20.5V15H3.5M15 20.5V15h5.5'),
  _Flake(12, 12, s: 0.75),
]);

const _maximize = GlyphArt([
  Ink(
    'M5.5 6.5h13a2 2 0 0 1 2 2v9.5a2 2 0 0 1-2 2h-13a2 2 0 0 1-2-2V8.5'
    'a2 2 0 0 1 2-2z',
  ),
  Ink('M3.5 11h17', width: 1.8),
  _Snow(12, 6.4, s: 1.5),
]);

const _upload = GlyphArt([
  Ink('M7 18a4.5 4.5 0 0 1-.6-8.96A6 6 0 0 1 18 10.5a3.8 3.8 0 0 1-.8 7.5'),
  Ink.candy('M12 21v-8', width: 2.2),
  Ink('M8.7 15.3 12 12 15.3 15.3'),
]);

const _equals = GlyphArt([Ink.candy('M5 9h14'), Ink.candy('M5 15h14')]);

/// A root sign, its bar the candy, over an x.
const _function = GlyphArt([
  Ink('M3 13.5h2.6L8.6 20 12 5'),
  Ink.candy('M12 5h9'),
  Ink('M14 11.5 19.5 18M19.5 11.5 14 18', width: 1.8),
]);

const _calculator = GlyphArt([
  Ink(
    'M7 3h10a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2z',
  ),
  Ink('M8.8 7.5h6.4'),
  Ink('M9 12.5h.1M9 16.7h.1M12 12.5h.1M12 16.7h.1M15 12.5v4.2', width: 2.2),
  _Holly(17.6, 4.4, s: 0.7),
  _Berry(17.6, 4.2, r: 1.0),
]);

// ---------------------------------------------------------------------------
// Arrows and chevrons
// ---------------------------------------------------------------------------

const _arrowUp = GlyphArt([
  Ink.candy('M12 20V5.5'),
  Ink('M6.5 10.5 12 4.5 17.5 10.5', width: 2.4),
]);

const _arrowDown = GlyphArt([
  Ink.candy('M12 4V18.5'),
  Ink('M6.5 13.5 12 19.5 17.5 13.5', width: 2.4),
]);

const _arrowLeft = GlyphArt([
  Ink.candy('M20 12H5.5'),
  Ink('M10.5 6.5 4.5 12 10.5 17.5', width: 2.4),
]);

const _arrowRight = GlyphArt([
  Ink.candy('M4 12H18.5'),
  Ink('M13.5 6.5 19.5 12 13.5 17.5', width: 2.4),
]);

const _chevronUp = GlyphArt([Ink.candy('M5.5 15.5 12 8.5 18.5 15.5')]);

const _chevronDown = GlyphArt([Ink.candy('M5.5 8.5 12 15.5 18.5 8.5')]);

const _chevronLeft = GlyphArt([Ink.candy('M15.5 5.5 8.5 12 15.5 18.5')]);

const _chevronRight = GlyphArt([Ink.candy('M8.5 5.5 15.5 12 8.5 18.5')]);

// A fir points up and an icicle points down.
const _caretUp = GlyphArt([
  Ink.fill('M12 4 17 10.5h-2.2L19 16.5H5l4.2-6H7z'),
  Ink.fill('M10.8 16.5h2.4v3h-2.4z'),
  _Star(12, 4.6, s: 0.6),
]);

const _caretDown = GlyphArt([
  Ink.fill('M5.5 7.5h13L12 19z'),
  Ink('M5.5 7.3h13', tone: InkTone.snow, width: 2.4),
]);

/// A small crescent, for beside an arrow.
const _crescentSmallD = 'M10.6 13.2a5 5 0 1 0 2.4 8.2 4.3 4.3 0 0 1-2.4-8.2z';

const _moonRise = GlyphArt([
  Ink.fill(_crescentSmallD, dx: -2.5, dy: -0.2),
  Ink.candy('M17 20V6.5', width: 2.2),
  Ink('M12.8 9.8 17 5.5 21.2 9.8'),
]);

const _moonSet = GlyphArt([
  Ink.fill(_crescentSmallD, dx: -2.5, dy: -10.4),
  Ink.candy('M17 4V17.5', width: 2.2),
  Ink('M12.8 14.2 17 18.5 21.2 14.2'),
]);

// ---------------------------------------------------------------------------
// Status and feedback
// ---------------------------------------------------------------------------

const _warning = GlyphArt([
  Ink(
    'M10.3 5.4 2.9 18a2 2 0 0 0 1.7 3h14.8a2 2 0 0 0 1.7-3L13.7 5.4'
    'a2 2 0 0 0-3.4 0z',
  ),
  Ink('M12 10.5v4'),
  _Dot(12, 17.8, 1.2),
  _Snow(12, 5.6, s: 0.7),
]);

const _info = GlyphArt([
  _bauble,
  _baubleCap,
  _baubleLoop,
  _Dot(12, 10, 1.2),
  Ink('M12 13.2v4.3'),
]);

const _help = GlyphArt([
  _bauble,
  _baubleCap,
  _baubleLoop,
  Ink('M9.7 11.6a2.4 2.4 0 1 1 3.6 2c-.9.5-1.3 1-1.3 1.8'),
  _Dot(12, 18, 1.15),
]);

const _question = GlyphArt([
  Ink.candy('M7.5 8.3a4.5 4.5 0 1 1 6.9 3.8c-1.6 1-2.4 2-2.4 3.6', width: 2.4),
  _Dot(12, 19.8, 1.5),
]);

const _circleCheck = GlyphArt([
  _bauble,
  _baubleCap,
  _baubleLoop,
  Ink('M8.4 13.7 11 16.3 15.7 11'),
]);

const _circle = GlyphArt([
  _bauble,
  _baubleCap,
  _baubleLoop,
  Ink('M8.3 12.2a4 4 0 0 1 2.6-2.9', tone: InkTone.ice, width: 1.5),
]);

const _circleFilled = GlyphArt([
  _Dot(12, 13.5, 8.5),
  _baubleCap,
  _baubleLoop,
  Ink('M8 12.2a4.4 4.4 0 0 1 2.9-3.2', tone: InkTone.ice, width: 1.5),
]);

const _circleDot = GlyphArt([
  _bauble,
  _baubleCap,
  _baubleLoop,
  _Dot(12, 13.5, 2.4),
]);

const _circleDotFilled = GlyphArt([
  _Ring(12, 13.5, 6.9, w: 3.4),
  _baubleCap,
  _baubleLoop,
  _Dot(12, 13.5, 3.3),
]);

const _square = GlyphArt([_box, _boxBow, _boxKnot]);

const _squareFilled = GlyphArt([
  Ink.fill(_boxD),
  _box,
  Ink('M12 9v11M4.5 14.5h15', tone: InkTone.berry, width: 1.7),
  _boxBow,
  _boxKnot,
]);

const _squareCheck = GlyphArt([
  _box,
  Ink('M8 14.3 10.9 17.2 16.2 11.4'),
  _boxBow,
  _boxKnot,
]);

const _skull = GlyphArt([
  Ink('M6 14a6 6 0 0 1 12 0c0 1.9-.8 3.3-2 4.2V21H8v-2.8c-1.2-.9-2-2.3-2-4.2z'),
  _Dot(9.7, 14.2, 1.4),
  _Dot(14.3, 14.2, 1.4),
  Ink('M11 21v-1.6M13 21v-1.6', width: 1.4),
  // A Santa hat: the cone, its fur brim and its bobble.
  Ink.fill(
    'M6.2 9.6C6.8 6 9.4 3.4 12.6 3.6c2.9.2 5.2 2.2 6.4 5.4-1.4-1-2.7-1.3-3.8-1'
    ' 1 .5 1.7 1.1 2.2 1.9z',
    tone: InkTone.berry,
  ),
  Ink('M6.3 10h11.4', tone: InkTone.snow, width: 2.2),
  _Dot(19.6, 9.4, 1.4, tone: InkTone.snow),
]);

const _hand = GlyphArt([
  Ink(
    'M8 18.5v-2.2C6.4 15 5.5 13.2 5.5 11V7.5a4 4 0 0 1 4-4h1a4 4 0 0 1 4 4'
    'v3.1l1.5-1.4a1.9 1.9 0 0 1 2.7 2.7L15.5 15.4v3.1',
  ),
  Ink('M7.5 19.8h8.5', tone: InkTone.snow, width: 3),
  Ink('M7.5 19.8h8.5', width: 1.2, dy: 1.6),
  _Flake(10, 10, s: 0.8),
]);

const _smile = GlyphArt([
  _Ring(12, 12, 8.5),
  _Dot(9, 9.8, 1.25),
  _Dot(15, 9.8, 1.25),
  Ink('M8 14.6c1 1.8 2.4 2.7 4 2.7s3-.9 4-2.7', width: 1.8),
  Ink.fill('M11.4 11.2 15.6 12.6 11.4 13.6z', tone: InkTone.gold),
]);

const _rocket = GlyphArt([
  Ink('M12 2.8c3 2.3 4.5 5.6 4.5 9.2v4.5h-9V12c0-3.6 1.5-6.9 4.5-9.2z'),
  Ink('M7.5 12.5 4.5 16v3.5l3-1.5M16.5 12.5l3 3.5v3.5l-3-1.5'),
  Ink('M7.8 12h8.4', tone: InkTone.berry, width: 1.8),
  _Dot(12, 8.2, 1.4, tone: InkTone.gold),
  Ink(
    'M10.3 18.8c0 1.4 1.7 2.8 1.7 2.8s1.7-1.4 1.7-2.8',
    tone: InkTone.gold,
    width: 1.6,
  ),
]);

const _magic = GlyphArt([
  Ink.candy('M4.5 19.5 13.5 10.5'),
  _Star(17, 7, s: 1.5),
  Ink('M7 4.3v3.4M5.3 6h3.4M19.5 14.3v3.4M17.8 16h3.4', width: 1.5),
]);

const _bullhorn = GlyphArt([
  Ink('M4 10.5v3.5a1 1 0 0 0 1 1h2.5l9.5 4.5v-14.5L7.5 9.5H5a1 1 0 0 0-1 1z'),
  Ink('M7.5 15.5 8.5 20h2.3l-.7-3.3'),
  Ink('M19.8 9.8a4 4 0 0 1 0 5', width: 1.8),
  _Holly(10.5, 8.4, s: 0.75, turn: -25),
  _Berry(10.5, 8.2, r: 1.0),
]);

// A gingerbread man, arms out.
const _universalAccess = GlyphArt([
  _Dot(12, 5.2, 2.8),
  Ink('M5 10.5h14M12 10.5v5M12 15.5 8.3 21M12 15.5 15.7 21', width: 3.2),
  _Berry(12, 11.4, r: 0.95),
  _Berry(12, 14.3, r: 0.95),
  Ink('M10.9 5.9c.6.6 1.6.6 2.2 0', tone: InkTone.snow, width: 0.9),
]);

// ---------------------------------------------------------------------------
// Notifications and messages
// ---------------------------------------------------------------------------

const _bellBody = Ink('M6 16.5V11a6 6 0 0 1 12 0v5.5l1.5 2h-15z');
const _bellClapper = Ink.fill(
  'M10.2 20.2a1.9 1.9 0 0 0 3.6 0z',
  tone: InkTone.gold,
);
const _bellHolly = _Holly(12, 5.3, s: 1.05);
const _bellBerry = _Berry(12, 5, r: 1.3);

const _bell = GlyphArt([_bellBody, _bellClapper, _bellHolly, _bellBerry]);

const _bellSlash = GlyphArt([
  _bellBody,
  _bellClapper,
  _bellHolly,
  _bellBerry,
  _slash,
]);

const _inbox = GlyphArt([
  Ink(
    'M3.5 13 6.6 5.6a1 1 0 0 1 .9-.6h9a1 1 0 0 1 .9.6L20.5 13v5'
    'a1.5 1.5 0 0 1-1.5 1.5H5A1.5 1.5 0 0 1 3.5 18z',
  ),
  Ink('M3.5 13H8l1.2 2.5h5.6L16 13h4.5'),
  _Star(12, 9, s: 0.9),
]);

const _comments = GlyphArt([
  Ink('M10 7.5V6a2 2 0 0 1 2-2h6.5a2 2 0 0 1 2 2v4.5a2 2 0 0 1-2 2H18'),
  Ink(
    'M5.5 8h7.5a2 2 0 0 1 2 2v4.5a2 2 0 0 1-2 2H9.5L6 19.6v-3.1h-.5'
    'a2 2 0 0 1-2-2V10a2 2 0 0 1 2-2z',
  ),
  _Flake(9.2, 12.3, s: 0.75),
]);

const _rss = GlyphArt([
  Ink('M4.5 11.5a8.5 8.5 0 0 1 8.5 8.5'),
  Ink('M4.5 4.5a15.5 15.5 0 0 1 15.5 15.5'),
  _Star(6.2, 18, s: 0.95),
]);

const _newspaper = GlyphArt([
  Ink('M5 5h12v13a2 2 0 0 0 2 2H7a2 2 0 0 1-2-2z'),
  Ink('M17 9.5h3v8.5a1.5 1.5 0 0 1-3 0'),
  Ink('M8 13h6M8 16.5h4', width: 1.7),
  _Holly(11, 10, s: 0.7),
  _Berry(11, 9.8, r: 1.0),
]);

// ---------------------------------------------------------------------------
// Playback, capture and sound
// ---------------------------------------------------------------------------

const _playD =
    'M7 5v14a1 1 0 0 0 1.5.86l11.5-7a1 1 0 0 0 0-1.72l-11.5-7A1 1 0 0 0 7 5z';

const _play = GlyphArt([
  Ink.fill(_playD),
  _Holly(7.6, 5.6, s: 0.8, turn: -20),
  _Berry(7.6, 5.4),
]);

const _pause = GlyphArt([
  Ink.candy('M8 6v12', width: 3.6),
  Ink.candy('M16 6v12', width: 3.6),
]);

const _stop = GlyphArt([
  Ink.fill(
    'M7 5h10a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2z',
  ),
  _Holly(6.6, 6.4, s: 0.8, turn: -20),
  _Berry(6.6, 6.2),
]);

const _circlePlay = GlyphArt([
  _bauble,
  _baubleCap,
  _baubleLoop,
  Ink.fill(
    'M10 10.2v6.6a.6.6 0 0 0 .9.5l5.4-3.3a.6.6 0 0 0 0-1l-5.4-3.3a.6.6 0 0'
    ' 0-.9.5z',
  ),
]);

const _skipBack = GlyphArt([
  Ink.candy('M6 5.5v13', width: 2.6),
  Ink.fill(
    'M19.5 5.8v12.4a.9.9 0 0 1-1.4.7L9.6 12.7a.9.9 0 0 1'
    ' 0-1.4l8.5-6.2a.9.9 0 0 1 1.4.7z',
  ),
]);

const _skipForward = GlyphArt([
  Ink.candy('M18 5.5v13', width: 2.6),
  Ink.fill(
    'M4.5 5.8v12.4a.9.9 0 0 0 1.4.7l8.5-6.2a.9.9 0 0 0 0-1.4L5.9 5.1a.9.9'
    ' 0 0 0-1.4.7z',
  ),
]);

const _music = GlyphArt([
  Ink('M9 18V7l10-2v11'),
  _Dot(6.5, 18, 2.6),
  _Dot(16.5, 16, 2.6),
  _Holly(14, 5.3, s: 0.75, turn: -11),
  _Berry(14, 5.1, r: 1.0),
]);

const _headphones = GlyphArt([
  Ink.candy('M4.8 14v-2a7.2 7.2 0 0 1 14.4 0v2', width: 2.2),
  _Dot(5.6, 16.8, 3.3),
  _Dot(18.4, 16.8, 3.3),
  _Dot(5.6, 16.8, 1.3, tone: InkTone.snow),
  _Dot(18.4, 16.8, 1.3, tone: InkTone.snow),
]);

const _film = GlyphArt([
  Ink(
    'M6 4h12a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2z',
  ),
  Ink('M8 4v16M16 4v16', width: 1.6),
  Ink('M4 9.3h4M4 14.7h4M16 9.3h4M16 14.7h4', width: 1.6),
  _Star(12, 12.1, s: 0.95),
]);

const _video = GlyphArt([
  Ink(
    'M5 8h8.5a2 2 0 0 1 2 2v6a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-6a2 2 0 0 1 2-2z',
  ),
  Ink('M15.5 11.5 21 8.5v9l-5.5-3'),
  _Snow(9.2, 7.8, s: 1.0),
  _Berry(6.4, 11.2),
]);

const _camera = GlyphArt([
  Ink(
    'M4 9a1.5 1.5 0 0 1 1.5-1.5H8L9.5 5h5L16 7.5h2.5A1.5 1.5 0 0 1 20 9v9'
    'a1.5 1.5 0 0 1-1.5 1.5h-13A1.5 1.5 0 0 1 4 18z',
  ),
  _Ring(12, 13.3, 3.4, w: 1.8),
  _Star(12, 13.4, s: 0.6),
]);

const _image = GlyphArt([
  Ink(
    'M5.5 4.5h13a2 2 0 0 1 2 2v11a2 2 0 0 1-2 2h-13a2 2 0 0 1-2-2v-11'
    'a2 2 0 0 1 2-2z',
  ),
  Ink('M3.8 17 9 11l4 4.6 2.5-2.6 4.7 4.6', width: 1.8),
  Ink.fill('M7.3 13 9 11l1.7 2-1.7.8z', tone: InkTone.snow),
  _Dot(16, 8.6, 1.6, tone: InkTone.gold),
]);

const _micBody = Ink('M9 8a3 3 0 0 1 6 0v3.8a3 3 0 0 1-6 0z');
const _micYoke = Ink('M5.5 11.8a6.5 6.5 0 0 0 13 0');
const _micStand = Ink('M12 18.3V21.3');
const _micSnow = _Snow(12, 6.2, s: 0.8);

const _microphone = GlyphArt([_micBody, _micYoke, _micStand, _micSnow]);

const _microphoneSlash = GlyphArt([
  _micBody,
  _micYoke,
  _micStand,
  _micSnow,
  _slash,
]);

const _speaker = Ink.fill(
  'M3.5 10a1 1 0 0 1 1-1h2.7l3.7-3.3a.7.7 0 0 1 1.1.5v11.6'
  'a.7.7 0 0 1-1.1.5L7.2 15H4.5a1 1 0 0 1-1-1z',
);
const _speakerHolly = _Holly(6.2, 7.6, s: 0.7, turn: -20);
const _speakerBerry = _Berry(6.2, 7.4, r: 1.0);

const _volumeHigh = GlyphArt([
  _speaker,
  _speakerHolly,
  _speakerBerry,
  Ink('M15 9a4.2 4.2 0 0 1 0 6'),
  Ink('M17.8 6.2a8.2 8.2 0 0 1 0 11.6'),
]);

const _volumeLow = GlyphArt([
  _speaker,
  _speakerHolly,
  _speakerBerry,
  Ink('M15 9a4.2 4.2 0 0 1 0 6'),
]);

const _volumeOff = GlyphArt([_speaker, _speakerHolly, _speakerBerry]);

const _volumeMuted = GlyphArt([
  _speaker,
  _speakerHolly,
  _speakerBerry,
  Ink.candy('M15.5 9.5 20.5 14.5', width: 2.0),
  Ink.candy('M20.5 9.5 15.5 14.5', width: 2.0),
]);

// ---------------------------------------------------------------------------
// Files and folders
// ---------------------------------------------------------------------------

const _file = GlyphArt([
  _sheet,
  _sheetFold,
  _Holly(11.5, 15.6, s: 0.85),
  _Berry(11.5, 15.4),
]);

const _fileText = GlyphArt([
  _sheet,
  _sheetFold,
  _seal,
  Ink('M8.5 12.5h7M8.5 16.5h5', width: 1.8),
]);

const _fileAudio = GlyphArt([
  _sheet,
  _sheetFold,
  _seal,
  Ink('M10.3 16.6v-5l4.2-.9v4.6', width: 1.6),
  _Dot(9.1, 16.7, 1.5),
  _Dot(13.3, 15.4, 1.5),
]);

const _fileVideo = GlyphArt([
  _sheet,
  _sheetFold,
  _seal,
  Ink.fill(
    'M9.6 11.6v5.3a.5.5 0 0 0 .8.4l4.2-2.6a.5.5 0 0 0 0-.9l-4.2-2.6a.5.5 0'
    ' 0 0-.8.4z',
  ),
]);

const _fileImage = GlyphArt([
  _sheet,
  _sheetFold,
  _seal,
  Ink('M7.8 17.3 10.8 13.2 13 15.8 14.4 14.4 16.4 17.3', width: 1.6),
  _Dot(14.4, 11.4, 1.1, tone: InkTone.gold),
]);

const _fileCode = GlyphArt([
  _sheet,
  _sheetFold,
  _seal,
  Ink('M10.3 12 8 14.5 10.3 17M13.7 12 16 14.5 13.7 17', width: 1.7),
]);

const _fileArchive = GlyphArt([
  _sheet,
  _sheetFold,
  Ink.candy('M10 4.5V14', width: 2.0),
  Ink('M8.6 14.5h2.8v3H8.6z', width: 1.5),
]);

const _filePdf = GlyphArt([
  _sheet,
  _sheetFold,
  _seal,
  Ink('M8 15.3h8', tone: InkTone.berry, width: 3.6),
  Ink('M8.5 11.5h7', width: 1.8),
]);

const _folderD =
    'M3.5 7a2 2 0 0 1 2-2h3.6l2.2 2.5h7.2a2 2 0 0 1 2 2V18a2 2 0 0 1-2 2h-13'
    'a2 2 0 0 1-2-2z';

const _folder = GlyphArt([
  Ink(_folderD),
  _Bow(12, 14, s: 0.95),
  _Berry(12, 13.8, r: 1.0),
]);

const _folderFilled = GlyphArt([
  Ink.fill(_folderD),
  Ink(_folderD),
  Ink('M12 8v12', tone: InkTone.berry, width: 1.6),
  _Bow(12, 14, s: 0.95),
  _Berry(12, 13.8, r: 1.0),
]);

const _folderOpen = GlyphArt([
  Ink('M4 17V7a2 2 0 0 1 2-2h3.2l2.2 2.5H17a2 2 0 0 1 2 2V11'),
  Ink(
    'M4.3 19.5 6.6 12.4a1.5 1.5 0 0 1 1.4-1H20a1 1 0 0 1 1 1.3l-2 6'
    'a1.5 1.5 0 0 1-1.4 1H4.5',
  ),
  _Bow(13, 15.8, s: 0.75),
  _Berry(13, 15.6, r: 0.9),
]);

const _home = GlyphArt([
  Ink('M16.5 8V4.8h2.3V10', width: 1.8),
  Ink('M5.5 11.5V20h13v-8.5'),
  Ink('M10 20v-5h4v5', width: 1.8),
  Ink('M3 12.6 12 5.2 21 12.6', width: 2.2),
  Ink('M5.6 9 12 3.8 18.4 9', tone: InkTone.snow, width: 2.0),
]);

const _clipboard = GlyphArt([
  Ink(
    'M8 6H6.5A1.5 1.5 0 0 0 5 7.5v11.5a1.5 1.5 0 0 0 1.5 1.5h11'
    'a1.5 1.5 0 0 0 1.5-1.5V7.5A1.5 1.5 0 0 0 17.5 6H16',
  ),
  Ink('M9 4.8h6v2.7H9z'),
  Ink('M8.5 12.5h7M8.5 16.5h5', width: 1.8),
  _Holly(12, 5.2, s: 0.7),
  _Berry(12, 5, r: 1.0),
]);

const _noteSticky = GlyphArt([
  Ink('M4.5 4.5h15V14L14 19.5H4.5z'),
  Ink('M19.5 14H14v5.5'),
  _Star(10, 10.2, s: 1.05),
]);

const _eyeD =
    'M2.5 12S6 5.5 12 5.5 21.5 12 21.5 12 18 18.5 12 18.5 2.5 12 2.5 12z';

const _eye = GlyphArt([Ink(_eyeD), _Flake(12, 12, w: 1.6, tone: InkTone.main)]);

const _eyeSlash = GlyphArt([
  Ink(_eyeD),
  _Flake(12, 12, w: 1.6, tone: InkTone.main),
  _slash,
]);

// ---------------------------------------------------------------------------
// Calendars, clocks and timers
// ---------------------------------------------------------------------------

const _calFrame = Ink(
  'M5 5.5h14A1.5 1.5 0 0 1 20.5 7v12a1.5 1.5 0 0 1-1.5 1.5H5'
  'A1.5 1.5 0 0 1 3.5 19V7A1.5 1.5 0 0 1 5 5.5z',
);
const _calRings = Ink('M8 3.3v4M16 3.3v4');
const _calHead = Ink('M3.5 10.3h17', width: 1.8);

const _calendar = GlyphArt([
  _calFrame,
  _calRings,
  _calHead,
  _Star(12, 15.5, s: 1.2),
]);

const _calendarDays = GlyphArt([
  _calFrame,
  _calRings,
  _calHead,
  _Dot(8, 13.7, 1.2),
  _Dot(12, 13.7, 1.2),
  _Dot(16, 13.7, 1.2),
  _Dot(8, 17.2, 1.2),
  _Dot(12, 17.2, 1.2),
  _Dot(16, 17.2, 1.3, tone: InkTone.berry),
]);

const _calendarDay = GlyphArt([
  _calFrame,
  _calRings,
  _calHead,
  Ink.fill('M7 12.7h5v5H7z'),
  _Star(16, 15.2, s: 0.7),
]);

const _calendarCheck = GlyphArt([
  _calFrame,
  _calRings,
  _calHead,
  Ink('M8.5 15.2 11 17.7 15.6 12.7'),
]);

const _clockFace = _Ring(12, 13.2, 7.4);
const _clockHands = Ink('M12 9.2v4.2l2.8 1.8');

const _clock = GlyphArt([
  _clockFace,
  _clockHands,
  _Holly(12, 5.8, s: 0.85),
  _Berry(12, 5.6),
]);

const _schedule = GlyphArt([_clockFace, _clockHands, _Star(12, 5.4, s: 0.95)]);

const _stopwatch = GlyphArt([
  _Ring(12, 13.8, 7),
  Ink('M9.8 2.8h4.4M12 2.8v3.8M18.3 7.3l1.2-1.2'),
  Ink.candy('M12 13.8 15 10.4', width: 2.0),
  _Berry(12, 13.8, r: 1.2),
]);

const _hourglass = GlyphArt([
  Ink('M6.5 3.5h11M6.5 20.5h11'),
  Ink('M7.8 3.5v2.6c0 2.1 1.2 3.6 4.2 5.9 3-2.3 4.2-3.8 4.2-5.9V3.5'),
  Ink('M7.8 20.5v-2.6c0-2.1 1.2-3.6 4.2-5.9 3 2.3 4.2 3.8 4.2 5.9v2.6'),
  Ink.fill('M9 19.6c.5-1.9 1.7-2.8 3-2.8s2.5.9 3 2.8z', tone: InkTone.ice),
  _Dot(12, 14.6, 0.8, tone: InkTone.ice),
  Ink.fill(
    'M9.6 6.3h4.8c-.4 1.2-1.2 2.1-2.4 3-1.2-.9-2-1.8-2.4-3z',
    tone: InkTone.ice,
  ),
]);

// ---------------------------------------------------------------------------
// The machine
// ---------------------------------------------------------------------------

const _power = GlyphArt([
  Ink('M7.3 7a7.5 7.5 0 1 0 9.4 0'),
  Ink.candy('M12 3.5v8.5'),
]);

const _lock = GlyphArt([
  Ink('M8 11V8a4 4 0 0 1 8 0v3'),
  Ink(
    'M6.5 11h11a1.5 1.5 0 0 1 1.5 1.5V19a1.5 1.5 0 0 1-1.5 1.5h-11'
    'A1.5 1.5 0 0 1 5 19v-6.5A1.5 1.5 0 0 1 6.5 11z',
  ),
  _Star(12, 15.9, s: 0.95),
  _Snow(12, 4.9, s: 0.62),
]);

const _key = GlyphArt([
  _Ring(7.6, 16.4, 4.1),
  Ink('M10.6 13.4 20 4M16.2 7.8l2.6 2.6M18.6 5.4l1.9 1.9'),
  _Star(7.6, 16.5, s: 0.75),
]);

const _keyboard = GlyphArt([
  Ink(
    'M4.5 7h15a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2h-15a2 2 0 0 1-2-2V9'
    'a2 2 0 0 1 2-2z',
  ),
  Ink('M6.5 11h.1M10.2 11h.1M13.8 11h.1M17.5 11h.1', width: 1.8),
  Ink('M8 15.2h8', width: 1.8),
  _Snow(8.5, 6.9, s: 0.95),
]);

const _mouse = GlyphArt([
  Ink('M6.5 9.5a5.5 5.5 0 0 1 11 0v5a5.5 5.5 0 0 1-11 0z'),
  Ink('M12 7.5v3.2', tone: InkTone.berry, width: 2.2),
  Ink('M6.5 12.5h11', width: 1.5),
]);

const _display = GlyphArt([
  Ink(
    'M4.5 5h15A1.5 1.5 0 0 1 21 6.5v8a1.5 1.5 0 0 1-1.5 1.5h-15'
    'A1.5 1.5 0 0 1 3 14.5v-8A1.5 1.5 0 0 1 4.5 5z',
  ),
  Ink('M12 16v3.8M8 20h8'),
  _Flake(12, 10.5, s: 1.0),
  _Snow(7.5, 4.9, s: 0.8),
]);

const _microchip = GlyphArt([
  Ink(
    'M8 6.5h8A1.5 1.5 0 0 1 17.5 8v8a1.5 1.5 0 0 1-1.5 1.5H8A1.5 1.5 0 0 1'
    ' 6.5 16V8A1.5 1.5 0 0 1 8 6.5z',
  ),
  Ink(
    'M9.5 3.5v3M14.5 3.5v3M9.5 17.5v3M14.5 17.5v3M3.5 9.5h3M3.5 14.5h3'
    'M17.5 9.5h3M17.5 14.5h3',
    width: 1.7,
  ),
  _Flake(12, 12, s: 0.85),
]);

const _memory = GlyphArt([
  Ink('M2.8 8.5h18.4v7.5H2.8z'),
  Ink('M7 11v2.5M10.3 11v2.5M13.7 11v2.5M17 11v2.5', width: 1.8),
  Ink('M5.5 16v2.8M9.8 16v2.8M14.2 16v2.8M18.5 16v2.8', width: 1.6),
  _Snow(12, 8.4, s: 1.2),
]);

const _server = GlyphArt([
  Ink(
    'M5 4h14a1.5 1.5 0 0 1 1.5 1.5v3.5a1.5 1.5 0 0 1-1.5 1.5H5A1.5 1.5 0 0'
    ' 1 3.5 9V5.5A1.5 1.5 0 0 1 5 4z',
  ),
  Ink(
    'M5 13.5h14a1.5 1.5 0 0 1 1.5 1.5v3.5a1.5 1.5 0 0 1-1.5 1.5H5A1.5 1.5'
    ' 0 0 1 3.5 18.5V15A1.5 1.5 0 0 1 5 13.5z',
  ),
  _Berry(7.2, 7.25, r: 1.2),
  _Dot(7.2, 16.75, 1.2, tone: InkTone.holly),
  Ink('M11.5 7.25h5.5M11.5 16.75h5.5', width: 1.7),
]);

const _gauge = GlyphArt([
  Ink('M4.6 17.5a8.5 8.5 0 1 1 14.8 0'),
  Ink.candy('M12 14.5 16 9', width: 2.0),
  _Dot(12, 14.5, 1.5),
  Ink('M7 20.5h10', width: 1.8),
]);

const _terminal = GlyphArt([
  Ink(
    'M5 5h14a2 2 0 0 1 2 2v10.5a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V7'
    'a2 2 0 0 1 2-2z',
  ),
  Ink('M7 10 10 12.5 7 15M12.5 15.5h4.5'),
  _Snow(15.5, 4.9, s: 0.9),
]);

const _plug = GlyphArt([
  Ink('M9 3.5v5M15 3.5v5'),
  Ink('M6.5 8.5h11v3a5.5 5.5 0 0 1-11 0z'),
  Ink.candy('M12 17v4.5', width: 2.2),
  _Star(12, 12.2, s: 0.8),
]);

const _batteryBody = Ink(
  'M4.5 7.5h13a2 2 0 0 1 2 2v5a2 2 0 0 1-2 2h-13a2 2 0 0 1-2-2v-5'
  'a2 2 0 0 1 2-2z',
);
const _batteryNub = Ink('M22 10.5v3');
const _charge1 = Ink.fill('M5 10h2.4v4H5z', tone: InkTone.berry);
const _charge2 = Ink.fill('M8.2 10h2.4v4H8.2z', tone: InkTone.berry);
const _charge3 = Ink.fill('M11.4 10h2.4v4h-2.4z', tone: InkTone.berry);
const _charge4 = Ink.fill('M14.6 10H17v4h-2.4z', tone: InkTone.berry);

const _batteryFull = GlyphArt([
  _batteryBody,
  _batteryNub,
  _charge1,
  _charge2,
  _charge3,
  _charge4,
]);

const _batteryThreeQuarters = GlyphArt([
  _batteryBody,
  _batteryNub,
  _charge1,
  _charge2,
  _charge3,
]);

const _batteryHalf = GlyphArt([_batteryBody, _batteryNub, _charge1, _charge2]);

const _batteryQuarter = GlyphArt([_batteryBody, _batteryNub, _charge1]);

const _batteryEmpty = GlyphArt([
  _batteryBody,
  _batteryNub,
  _Flake(11, 12, s: 0.7, w: 1.3),
]);

const _wifi = GlyphArt([
  Ink('M3.5 10.5a12 12 0 0 1 17 0'),
  Ink('M7 14.2a7.1 7.1 0 0 1 10 0'),
  _Star(12, 18.3, s: 1.0),
]);

const _ethernet = GlyphArt([
  Ink('M4 19.5V10h3V7.5h2.5V5h5v2.5H17V10h3v9.5z'),
  Ink('M9 19.5v-3.2M12 19.5v-3.2M15 19.5v-3.2', width: 1.6),
  _Snow(12, 4.9, s: 0.7),
]);

const _bluetooth = GlyphArt([
  Ink('M7 7.5 17 16.5 12 21M12 3 17 7.5 7 16.5'),
  Ink.candy('M12 3.2v17.6', width: 2.2),
]);

const _thermoTube = Ink('M10 5a2 2 0 0 1 4 0v8.6a4.2 4.2 0 1 1-4 0z');
const _thermoBulb = _Berry(12, 17.2, r: 2.1);

const _temperatureLow = GlyphArt([
  _thermoTube,
  _thermoBulb,
  _Flake(19, 7, s: 0.8),
]);

const _temperatureHalf = GlyphArt([
  _thermoTube,
  _thermoBulb,
  Ink('M12 16v-5', tone: InkTone.berry, width: 1.8),
]);

const _temperatureHigh = GlyphArt([
  _thermoTube,
  _thermoBulb,
  Ink('M12 16V5.8', tone: InkTone.berry, width: 1.8),
  Ink('M17.5 6h3M17.5 10h2', width: 1.6),
]);

// ---------------------------------------------------------------------------
// Settings, layout and chrome
// ---------------------------------------------------------------------------

/// One arm of the settings snowflake, pointing up from the grid's centre.
const _armD = 'M0-3.4V-9.4M-2.1-8.2 0-6.1 2.1-8.2';

const _settings = GlyphArt([
  Ink(_armD, width: 1.8, dx: 12, dy: 12),
  Ink(_armD, width: 1.8, dx: 12, dy: 12, turn: 60),
  Ink(_armD, width: 1.8, dx: 12, dy: 12, turn: 120),
  Ink(_armD, width: 1.8, dx: 12, dy: 12, turn: 180),
  Ink(_armD, width: 1.8, dx: 12, dy: 12, turn: 240),
  Ink(_armD, width: 1.8, dx: 12, dy: 12, turn: 300),
  _Ring(12, 12, 3.1, w: 1.9),
]);

const _sliders = GlyphArt([
  Ink('M6 4v16M12 4v16M18 4v16', width: 1.8),
  _Dot(6, 15, 2.6),
  _Dot(12, 8, 2.6),
  _Dot(18, 13, 2.6),
  _Berry(6, 15, r: 1.2),
  _Dot(12, 8, 1.2, tone: InkTone.gold),
  _Dot(18, 13, 1.2, tone: InkTone.holly),
]);

const _palette = GlyphArt([
  Ink(
    'M12 3.5a8.5 8.5 0 1 0 0 17c1.3 0 2-.9 2-1.9 0-.6-.3-1-.6-1.5'
    '-.3-.4-.5-.8-.5-1.3 0-1 .8-1.8 1.8-1.8H17a3.5 3.5 0 0 0 3.5-3.5'
    'c0-3.9-3.8-7-8.5-7z',
  ),
  _Berry(8, 9.6, r: 1.35),
  _Dot(12, 7.4, 1.35, tone: InkTone.gold),
  _Dot(16, 9.6, 1.35, tone: InkTone.holly),
  _Dot(7.6, 13.8, 1.35, tone: InkTone.ice),
]);

const _puzzle = GlyphArt([
  Ink(
    'M5 9.5h4a2.2 2.2 0 1 1 3 0h4v4a2.2 2.2 0 1 1 0 3v4H5z',
    dx: -0.4,
    dy: -0.6,
  ),
  _Holly(10.1, 14.8, s: 0.75),
  _Berry(10.1, 14.6, r: 1.0),
]);

const _layers = GlyphArt([
  Ink.fill('M12 3.5 20.5 8 12 12.5 3.5 8z', tone: InkTone.ice),
  Ink('M12 3.5 20.5 8 12 12.5 3.5 8z'),
  Ink('M3.5 12 12 16.5 20.5 12'),
  Ink('M3.5 16 12 20.5 20.5 16'),
]);

const _shapes = GlyphArt([
  Ink('M7.5 3.8 11.6 11H3.4z'),
  Ink('M13.5 13.5h7v7h-7z'),
  _Ring(7.2, 17, 3.6),
  _Star(17, 7, s: 1.25),
]);

const _grid = GlyphArt([
  Ink.fill('M4 7.5h4.4v4H4zM9.8 7.5h4.4v4H9.8zM15.6 7.5H20v4h-4.4z'),
  Ink.fill('M4 12.6h4.4v4H4zM15.6 12.6H20v4h-4.4z'),
  Ink.fill('M9.8 12.6h4.4v4H9.8z', tone: InkTone.berry),
  Ink.fill('M4 17.7h4.4v4H4zM9.8 17.7h4.4v4H9.8zM15.6 17.7H20v4h-4.4z'),
  _Bow(12, 5.6, s: 0.85),
  _Berry(12, 5.4, r: 0.9),
]);

const _gridLarge = GlyphArt([
  Ink(
    'M4.5 8h6v5.5h-6zM13.5 8h6v5.5h-6zM4.5 15.5h6V21h-6zM13.5 15.5h6V21h-6z',
    width: 1.9,
  ),
  _Bow(12, 5.8, s: 0.85),
  _Berry(12, 5.6, r: 0.9),
]);

const _borderAll = GlyphArt([
  _box,
  Ink('M12 8.5v12M4 14.5h16', width: 1.8),
  _boxBow,
  _boxKnot,
]);

const _columns = GlyphArt([
  _box,
  Ink('M12 8.5v12', width: 1.8),
  _boxBow,
  _boxKnot,
]);

const _alignLeft = GlyphArt([
  Ink.candy('M4 5.5h16', width: 2.2),
  Ink.candy('M4 10h10', width: 2.2),
  Ink.candy('M4 14.5h16', width: 2.2),
  Ink.candy('M4 19h8', width: 2.2),
]);

const _textHeight = GlyphArt([
  Ink('M3.5 6h10M8.5 6v13', width: 2.4),
  Ink.candy('M18.5 6.5v11', width: 2.2),
  Ink('M16 8.3 18.5 5.5 21 8.3M16 15.7 18.5 18.5 21 15.7', width: 1.8),
]);

// A snow globe.
const _language = GlyphArt([
  _Ring(12, 10.3, 7),
  Ink.fill('M7.2 20.8h9.6l-1-3.6H8.2z'),
  Ink.fill('M12 5.8 14.6 9.6h-1.3l2 3.2H8.7l2-3.2H9.4z', tone: InkTone.holly),
  Ink('M12 12.8v1.8', tone: InkTone.holly, width: 1.5),
  _Dot(8.3, 8.2, 0.8, tone: InkTone.ice),
  _Dot(16, 8.8, 0.8, tone: InkTone.ice),
  _Dot(8.6, 12.4, 0.8, tone: InkTone.ice),
]);

const _listUl = GlyphArt([
  Ink('M9.5 6.5h10.5M9.5 12h10.5M9.5 17.5h10.5'),
  _Berry(5, 6.5, r: 1.6),
  _Dot(5, 12, 1.6, tone: InkTone.gold),
  _Dot(5, 17.5, 1.6, tone: InkTone.holly),
]);

const _listCheck = GlyphArt([
  Ink('M10.5 6.5H20M10.5 12.3H20M10.5 18H20'),
  Ink('M3.3 6.6 4.9 8.2 7.6 4.9M3.3 12.4 4.9 14 7.6 10.7', width: 1.8),
  _Berry(5.4, 18, r: 1.4),
]);

const _chartLine = GlyphArt([
  Ink('M4 4v15.8h16.5'),
  Ink.candy('M7.5 15.5 11.5 11 14.5 13.5 18.6 8.2', width: 2.0),
  _Star(19.3, 6.6, s: 0.9),
]);

// A snowman: hat, head, scarf, body.
const _snowHat = Ink.fill('M10.3 1.6h3.4v2.6h1.5v1.4H8.8V4.2h1.5z');
const _snowHead = _Ring(12, 8.2, 2.9, w: 1.9);
const _snowBody = _Ring(12, 16.6, 4.8, w: 2.0);
const _snowScarf = Ink(
  'M9.4 11.3h5.2M14 11.5v2.6',
  tone: InkTone.berry,
  width: 1.8,
);
const _snowNose = Ink.fill('M12 7.8l2.7.8-2.7.7z', tone: InkTone.gold);

const _user = GlyphArt([
  _snowHat,
  _snowHead,
  _snowBody,
  _snowScarf,
  _snowNose,
  _Dot(12, 15.4, 0.9),
  _Dot(12, 18.2, 0.9),
]);

// The snowman a little to the left and smaller, for what is added to him.
const _snowHatL = Ink.fill(
  'M10.3 1.6h3.4v2.6h1.5v1.4H8.8V4.2h1.5z',
  dx: -1.8,
  dy: 3.6,
  scale: 0.85,
);
const _snowHeadL = _Ring(8.4, 10.6, 2.5, w: 1.9);
const _snowBodyL = _Ring(8.4, 17.4, 3.9, w: 2.0);
const _snowScarfL = Ink(
  'M6.2 13.2h4.4M10.2 13.4v2',
  tone: InkTone.berry,
  width: 1.7,
);

const _userPlus = GlyphArt([
  _snowHatL,
  _snowHeadL,
  _snowBodyL,
  _snowScarfL,
  Ink.candy('M18 4.5v7', width: 2.2),
  Ink.candy('M14.5 8h7', width: 2.2),
]);

const _userGear = GlyphArt([
  _snowHatL,
  _snowHeadL,
  _snowBodyL,
  _snowScarfL,
  _Flake(18, 8, s: 1.25, w: 1.6, tone: InkTone.main),
]);

const _sun = GlyphArt([
  Ink(
    'M12 2.5v2.7M12 18.8v2.7M2.5 12h2.7M18.8 12h2.7M5.3 5.3l1.9 1.9'
    'M16.8 16.8l1.9 1.9M5.3 18.7l1.9-1.9M16.8 7.2l1.9-1.9',
  ),
  _Ring(12, 12, 4.1),
  _Dot(12, 12, 2.2, tone: InkTone.gold),
]);

const _crescentD = 'M19.5 14.6A8 8 0 1 1 9.4 4.5a6.3 6.3 0 0 0 10.1 10.1z';

const _moon = GlyphArt([Ink(_crescentD), _Star(17.6, 6.6, s: 1.05)]);

const _cloudD =
    'M7 16.3a3.9 3.9 0 0 1-.4-7.78A5.5 5.5 0 0 1 17.2 9.6'
    ' 3.4 3.4 0 0 1 17 16.3z';

const _cloudSun = GlyphArt([
  _Dot(17.8, 6.4, 2.6, tone: InkTone.gold),
  Ink.fill(_cloudD, tone: InkTone.snow),
  Ink(_cloudD),
  _Dot(8, 19.6, 1.0, tone: InkTone.ice),
  _Dot(12, 21, 1.0, tone: InkTone.ice),
  _Dot(16, 19.6, 1.0, tone: InkTone.ice),
]);

const _pinD =
    'M12 21.5s-6.5-6-6.5-11.2a6.5 6.5 0 0 1 13 0C18.5 15.5 12 21.5 12 21.5z';

const _location = GlyphArt([Ink(_pinD), _Star(12, 10.4, s: 1.0)]);

// ---------------------------------------------------------------------------
// Version control
// ---------------------------------------------------------------------------

const _pullRequest = GlyphArt([
  Ink('M6 9v6'),
  Ink('M18 15v-5a3 3 0 0 0-3-3h-2.5'),
  Ink('M14.7 4.3 12 7 14.7 9.7'),
  _Berry(6, 6, r: 2.0),
  _Ring(6, 6, 2.6, w: 1.8),
  _Dot(6, 18, 2.0, tone: InkTone.holly),
  _Ring(6, 18, 2.6, w: 1.8),
  _Dot(18, 18, 2.0, tone: InkTone.gold),
  _Ring(18, 18, 2.6, w: 1.8),
]);

const _merge = GlyphArt([
  Ink('M6 9v12'),
  Ink('M6 9a9 9 0 0 0 9 9'),
  _Berry(6, 6, r: 2.0),
  _Ring(6, 6, 2.6, w: 1.8),
  _Dot(18, 18, 2.0, tone: InkTone.gold),
  _Ring(18, 18, 2.6, w: 1.8),
]);

const _commit = GlyphArt([
  Ink('M2.5 12h5.4M16.1 12h5.4'),
  _Berry(12, 12, r: 3.2),
  _Ring(12, 12, 4.1),
]);

const _code = GlyphArt([
  Ink.candy('M8 6.5 2.8 12 8 17.5', width: 2.2),
  Ink.candy('M16 6.5 21.2 12 16 17.5', width: 2.2),
  Ink('M13.8 4.5 10.2 19.5', width: 1.9),
]);

// ---------------------------------------------------------------------------
// The sky cards
// ---------------------------------------------------------------------------

const _tides = GlyphArt([
  Ink('M3 11.5c2-2.2 4-2.2 6 0s4 2.2 6 0 4-2.2 6 0'),
  Ink('M3 17.5c2-2.2 4-2.2 6 0s4 2.2 6 0 4-2.2 6 0'),
  _Flake(12, 5.2, s: 0.9),
]);

const _nightLight = GlyphArt([
  Ink(_crescentD),
  _Star(16.8, 5.6, s: 0.8),
  _Star(13.2, 9.6, s: 0.55),
]);

const _stargazing = GlyphArt([
  Ink(_starD, width: 0.72, dx: 11.5, dy: 13.2, scale: 2.75),
  _Star(19.3, 5, s: 0.75),
]);

// The sun, and the moon across it.
const _eclipse = GlyphArt([
  _Dot(9.8, 10, 5.4, tone: InkTone.gold),
  _Ring(9.8, 10, 6.2),
  _Dot(14.6, 14.4, 5.9),
]);

const _distance = GlyphArt([
  Ink('M2.8 8.5h18.4v7.5H2.8z'),
  Ink('M6.5 8.5v3M13.8 8.5v3', width: 1.7),
  Ink('M10.2 8.5v4.4M17.5 8.5v4.4', tone: InkTone.berry, width: 1.7),
]);

const _placeMarker = GlyphArt([Ink(_pinD), _Berry(12, 10.3, r: 2.3)]);

const _myLocation = GlyphArt([
  _Ring(12, 12, 6),
  Ink('M12 2.5v3.5M12 18v3.5M2.5 12H6M18 12h3.5'),
  _Star(12, 12.1, s: 0.8),
]);
