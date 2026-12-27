/// The QtQuick.Controls a bar's widgets are written with: `Button`,
/// `Slider`, `Switch`, `CheckBox`, `ProgressBar`.
///
/// Each is a `MouseArea` with a look of its own, drawn from the host's text
/// and accent colours ([QuickSettings]) — so an unstyled control matches what
/// is around the view — and each takes a `background` and a `contentItem`
/// (a `handle`, for a slider) in place of the part it would draw, which is
/// how a themed configuration styles one.
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import '../engine/core.dart';
import '../engine/creator.dart';
import '../engine/value_types.dart';
import '../js/values.dart';
import 'item.dart';
import 'mouse.dart';
import 'visual.dart';

abstract class QuickControl extends MouseArea {
  QuickControl(super.engine) {
    hoverEnabled.store(true);
    props['hovered'] = containsMouse;
    props['down'] = pressedProp;
    background =
        define('background', null, kind: PropKind.object, onChanged: _partsChanged);
    contentItem = define('contentItem', null,
        kind: PropKind.object, onChanged: _partsChanged);
    for (final name in const [
      'padding', 'leftPadding', 'rightPadding', 'topPadding', 'bottomPadding', //
      'horizontalPadding', 'verticalPadding', 'spacing',
    ]) {
      define(name, 0.0, kind: PropKind.real);
    }
    props['padding']!.store(6.0);
    props['spacing']!.store(6.0);
    font = QuickFont(engine);
    define('font', font, kind: PropKind.object, readOnly: true);
    define('palette', DynamicObject(engine), kind: PropKind.object, readOnly: true);
    define('focusPolicy', 0, kind: PropKind.integer);
    define('hoverEnabledByDefault', true, kind: PropKind.boolean);
    define('wheelEnabled', false, kind: PropKind.boolean);
    define('display', 0, kind: PropKind.integer);
    define('icon', DynamicObject(engine), kind: PropKind.object, readOnly: true);
    _arrange = Reaction(engine, () {
      if (!isDestroyed) arrange();
    })
      ..start();
  }

  late final Prop background, contentItem;
  late final QuickFont font;
  late final Reaction _arrange;
  final Set<QuickItem> _placed = {};

  double pad(String side) {
    final p = props[side]!;
    if (p.isSet) return p.number;
    final axis = side == 'leftPadding' || side == 'rightPadding'
        ? props['horizontalPadding']!
        : props['verticalPadding']!;
    return axis.isSet ? axis.number : props['padding']!.number;
  }

  /// A part given by the document takes the place of the one that was
  /// there: the old one is no longer shown in the control.
  void _partsChanged() {
    final wanted = <QuickItem>{
      for (final part in parts)
        if (part.peek is QuickItem) part.peek as QuickItem,
    };
    for (final old in _placed.difference(wanted).toList()) {
      _placed.remove(old);
      if (!old.isDestroyed && identical(old.parentItem, this)) {
        old.setParentItem(null);
      }
    }
    for (final item in wanted) {
      if (_placed.add(item)) {
        adopt(item);
        item.setParentItem(this);
      }
    }
    _arrange.invalidate();
  }

  /// The properties that hold an item the control shows.
  List<Prop> get parts => [background, contentItem];

  QColor get textColor => QuickSettings.of(engine).textColor.value as QColor;
  QColor get accentColor => QuickSettings.of(engine).accentColor.value as QColor;

  /// Sizes the control around its content and puts its parts in place.
  void arrange() {
    final l = pad('leftPadding'), r = pad('rightPadding');
    final t = pad('topPadding'), b = pad('bottomPadding');
    final content = contentItem.value;
    final bg = background.value;
    var w = 0.0, h = 0.0;
    if (content is QuickItem) {
      w = content.implicitWidth.number + l + r;
      h = content.implicitHeight.number + t + b;
    }
    if (bg is QuickItem) {
      w = math.max(w, bg.implicitWidth.number);
      h = math.max(h, bg.implicitHeight.number);
    }
    implicitWidth.store(w);
    implicitHeight.store(h);
    if (bg is QuickItem) {
      bg.z.store(-1.0);
      bg.x.store(0.0);
      bg.y.store(0.0);
      bg.setControlledWidth(width.number);
      bg.setControlledHeight(height.number);
    }
    if (content is QuickItem) {
      content.x.store(l);
      content.y.store(t);
      content.setControlledWidth(math.max(0.0, width.number - l - r));
      content.setControlledHeight(math.max(0.0, height.number - t - b));
    }
  }

  @override
  void onDestroy() {
    _arrange.dispose();
    font.destroy();
    super.onDestroy();
  }
}

/// A font's settings carried from one [QuickFont] to another.
void _copyFont(QuickFont from, QuickFont to) {
  for (final name in const [
    'family', 'pixelSize', 'pointSize', 'bold', 'italic', 'weight', //
    'underline', 'strikeout', 'letterSpacing', 'capitalization',
  ]) {
    final source = from.props[name]!;
    if (source.isSet) {
      to.props[name]!
        ..isSet = true
        ..store(source.value);
    } else {
      source.value;
    }
  }
}

class QuickButton extends QuickControl {
  QuickButton(super.engine) {
    text = define('text', '', kind: PropKind.string);
    flat = define('flat', false, kind: PropKind.boolean);
    highlighted = define('highlighted', false, kind: PropKind.boolean);
    checkable = define('checkable', false, kind: PropKind.boolean);
    checked = define('checked', false, kind: PropKind.boolean);
    define('autoRepeat', false, kind: PropKind.boolean);
    define('autoExclusive', false, kind: PropKind.boolean);
    toggled = signal('toggled');
    clicked.listen((_) {
      if (checkable.peekFlag) {
        checked.store(!checked.peekFlag);
        toggled.emit();
      }
    });
    method('toggle', (_) {
      checked.store(!checked.peekFlag);
      return undefined;
    });
    method('click', (_) {
      clicked.emit();
      return undefined;
    });
    // The parts a document replaces, as items: the plate and the label.
    _plate = QuickRectangle(engine)..radius.store(4.0);
    _label = QuickText(engine)
      ..horizontalAlignment.store(4)
      ..verticalAlignment.store(0x80);
    background.store(_plate);
    contentItem.store(_label);
    _style = Reaction(engine, () {
      if (isDestroyed) return;
      _label.text.store(text.text);
      _copyFont(font, _label.font);
      final fg = textColor;
      final on = highlighted.flag || checked.flag;
      final enabledNow = enabled.flag;
      final alpha = !enabledNow
          ? 0.05
          : (pressedProp.flag
              ? 0.30
              : (containsMouse.flag ? 0.20 : (flat.flag ? 0.0 : 0.10)));
      _plate.color.store(on
          ? accentColor.withAlpha(pressedProp.flag ? 0.8 : 1.0)
          : fg.withAlpha(alpha));
      _label.opacity.store(enabledNow ? 1.0 : 0.5);
    })
      ..start();
  }

  late final Prop text, flat, highlighted, checkable, checked;
  late final QmlSignal toggled;
  late final QuickRectangle _plate;
  late final QuickText _label;
  late final Reaction _style;

  @override
  void onDestroy() {
    _style.dispose();
    super.onDestroy();
  }
}

/// `Switch` and `CheckBox`: a mark that is on or off, and a label beside it.
class QuickToggle extends QuickControl {
  QuickToggle(super.engine, {required this.isSwitch}) {
    text = define('text', '', kind: PropKind.string);
    checked = define('checked', false, kind: PropKind.boolean, onChanged: update);
    define('checkState', 0, kind: PropKind.integer);
    define('tristate', false, kind: PropKind.boolean);
    progress = define('position', 0.0, kind: PropKind.real, readOnly: true);
    props['visualPosition'] = progress;
    toggled = signal('toggled');
    clicked.listen((_) {
      checked.store(!checked.peekFlag);
      toggled.emit();
    });
    method('toggle', (_) {
      checked.store(!checked.peekFlag);
      return undefined;
    });
    _label = QuickText(engine)..verticalAlignment.store(0x80);
    contentItem.store(_label);
    _style = Reaction(engine, () {
      if (isDestroyed) return;
      _label.text.store(text.text);
      _copyFont(font, _label.font);
      progress.store(checked.flag ? 1.0 : 0.0);
      props['checkState']!.store(checked.flag ? 2 : 0);
      textColor;
      accentColor;
      containsMouse.value;
      update();
    })
      ..start();
  }

  final bool isSwitch;
  late final Prop text, checked, progress;
  late final QmlSignal toggled;
  late final QuickText _label;
  late final Reaction _style;

  /// The mark's box: a switch is twice as wide as it is tall.
  static const double _markHeight = 16;
  double get _markWidth => isSwitch ? 30 : _markHeight;

  @override
  void arrange() {
    final label = contentItem.value;
    final gap = props['spacing']!.number;
    final hasLabel = label is QuickItem && label.implicitWidth.number > 0;
    final labelW = label is QuickItem ? label.implicitWidth.number : 0.0;
    final labelH = label is QuickItem ? label.implicitHeight.number : 0.0;
    implicitWidth.store(_markWidth + (hasLabel ? gap + labelW : 0));
    implicitHeight.store(math.max(_markHeight, labelH));
    if (label is QuickItem) {
      label.x.store(_markWidth + gap);
      label.y.store(0.0);
      label.setControlledWidth(math.max(0.0, width.number - _markWidth - gap));
      label.setControlledHeight(height.number);
    }
    final bg = background.value;
    if (bg is QuickItem) {
      bg.z.store(-1.0);
      bg.setControlledWidth(width.number);
      bg.setControlledHeight(height.number);
    }
  }

  @override
  void paint(ui.Canvas canvas, double alpha) {
    final on = checked.peekFlag;
    final fg = QuickSettings.of(engine).textColor.peek as QColor;
    final accent = QuickSettings.of(engine).accentColor.peek as QColor;
    final top = (height.peekNumber - _markHeight) / 2;
    final box = ui.Rect.fromLTWH(0, top, _markWidth, _markHeight);
    final dim = enabled.peekFlag ? 1.0 : 0.5;
    final fill = ui.Paint()
      ..isAntiAlias = true
      ..color = toUiColor(on ? accent : fg.withAlpha(fg.a * 0.25), alpha * dim);
    if (isSwitch) {
      canvas.drawRRect(
          ui.RRect.fromRectAndRadius(box, const ui.Radius.circular(_markHeight / 2)),
          fill);
      final knob = _markHeight - 4;
      final x = 2 + (on ? _markWidth - knob - 4 : 0);
      canvas.drawCircle(ui.Offset(x + knob / 2, top + _markHeight / 2), knob / 2,
          ui.Paint()
            ..isAntiAlias = true
            ..color = toUiColor(on ? QColor.white : fg, alpha * dim));
    } else {
      canvas.drawRRect(
          ui.RRect.fromRectAndRadius(box, const ui.Radius.circular(3)), fill);
      if (on) {
        final tick = ui.Path()
          ..moveTo(box.left + 3.5, box.top + 8.5)
          ..lineTo(box.left + 6.8, box.top + 11.5)
          ..lineTo(box.left + 12.5, box.top + 4.8);
        canvas.drawPath(
            tick,
            ui.Paint()
              ..isAntiAlias = true
              ..style = ui.PaintingStyle.stroke
              ..strokeWidth = 1.8
              ..strokeCap = ui.StrokeCap.round
              ..color = toUiColor(QColor.white, alpha * dim));
      }
    }
  }

  @override
  void onDestroy() {
    _style.dispose();
    super.onDestroy();
  }
}

class QuickSlider extends QuickControl {
  QuickSlider(super.engine) {
    from = define('from', 0.0, kind: PropKind.real, onChanged: _sync);
    to = define('to', 1.0, kind: PropKind.real, onChanged: _sync);
    value = define('value', 0.0, kind: PropKind.real, onChanged: _sync);
    stepSize = define('stepSize', 0.0, kind: PropKind.real);
    orientation = define('orientation', 1, kind: PropKind.integer);
    define('live', true, kind: PropKind.boolean);
    define('snapMode', 0, kind: PropKind.integer);
    define('touchDragThreshold', 0.0, kind: PropKind.real);
    progress = define('position', 0.0, kind: PropKind.real, readOnly: true);
    props['visualPosition'] = progress;
    final horizontal =
        define('horizontal', true, kind: PropKind.boolean, readOnly: true);
    final vertical =
        define('vertical', false, kind: PropKind.boolean, readOnly: true);
    handle = define('handle', null, kind: PropKind.object, onChanged: _partsChanged);
    movedSignal = signal('moved');
    method('increase', (_) {
      _step(1);
      return undefined;
    });
    method('decrease', (_) {
      _step(-1);
      return undefined;
    });
    method('valueAt', (args) => _valueAt(toDouble(args.isEmpty ? 0 : args[0])));
    props['padding']!.store(0.0);
    _style = Reaction(engine, () {
      if (isDestroyed) return;
      final h = orientation.integer == 1;
      horizontal.store(h);
      vertical.store(!h);
      textColor;
      accentColor;
      containsMouse.value;
      update();
    })
      ..start();
  }

  late final Prop from, to, value, stepSize, orientation, progress, handle;
  late final QmlSignal movedSignal;
  late final Reaction _style;

  static const double _thickness = 20;
  static const double _knob = 12;

  bool get _horizontal => orientation.peekNumber.toInt() == 1;

  @override
  List<Prop> get parts => [background, contentItem, handle];

  /// Following the pointer is the whole of a slider.
  @override
  bool get tracksMotion => true;

  @override
  bool get wantsWheel => true;

  void _sync() {
    final a = from.peekNumber, b = to.peekNumber;
    final p = a == b ? 0.0 : ((value.peekNumber - a) / (b - a)).clamp(0.0, 1.0);
    progress.store(p.toDouble());
    update();
  }

  double _valueAt(double p) {
    final a = from.peekNumber, b = to.peekNumber;
    var v = a + p.clamp(0.0, 1.0) * (b - a);
    final step = stepSize.peekNumber;
    if (step > 0) v = a + ((v - a) / step).round() * step;
    return v.clamp(math.min(a, b), math.max(a, b)).toDouble();
  }

  /// Sets the value as the user's hand does: the binding a document put on
  /// it stays, so the slider still follows what it is a view of.
  void _move(double v) {
    if (v == value.peekNumber) return;
    value.store(v);
    movedSignal.emit();
  }

  void _step(int direction) {
    final a = from.peekNumber, b = to.peekNumber;
    final step = stepSize.peekNumber > 0 ? stepSize.peekNumber : (b - a) / 10;
    _move((value.peekNumber + direction * step)
        .clamp(math.min(a, b), math.max(a, b))
        .toDouble());
  }

  void _follow(ui.Offset local) {
    final travel = (_horizontal ? width.peekNumber : height.peekNumber) - _knob;
    if (travel <= 0) return;
    final along = _horizontal
        ? local.dx - _knob / 2
        : height.peekNumber - local.dy - _knob / 2;
    _move(_valueAt(along / travel));
  }

  @override
  void pressed(PointerInfo info) {
    super.pressed(info);
    _follow(info.local);
  }

  @override
  void moved(PointerInfo info) {
    super.moved(info);
    if (pressedProp.peekFlag) _follow(info.local);
  }

  @override
  bool wheel(PointerInfo info, double dx, double dy) {
    if (dy != 0) _step(dy > 0 ? 1 : -1);
    return true;
  }

  @override
  void arrange() {
    final h = orientation.integer == 1;
    implicitWidth.store(h ? 200.0 : _thickness);
    implicitHeight.store(h ? _thickness : 200.0);
    final bg = background.value;
    if (bg is QuickItem) {
      // A track of its own thickness, centred across the slider.
      final across = h ? bg.implicitHeight.number : bg.implicitWidth.number;
      bg.z.store(-1.0);
      if (h) {
        bg.setControlledWidth(width.number);
        if (across > 0) bg.setControlledHeight(across);
        bg.x.store(0.0);
        bg.y.store((height.number - bg.height.number) / 2);
      } else {
        bg.setControlledHeight(height.number);
        if (across > 0) bg.setControlledWidth(across);
        bg.y.store(0.0);
        bg.x.store((width.number - bg.width.number) / 2);
      }
    }
    final knob = handle.value;
    if (knob is QuickItem) {
      final p = progress.number;
      if (h) {
        knob.x.store(p * (width.number - knob.width.number));
        knob.y.store((height.number - knob.height.number) / 2);
      } else {
        knob.y.store((1 - p) * (height.number - knob.height.number));
        knob.x.store((width.number - knob.width.number) / 2);
      }
    }
  }

  @override
  void paint(ui.Canvas canvas, double alpha) {
    final w = width.peekNumber, h = height.peekNumber;
    final fg = QuickSettings.of(engine).textColor.peek as QColor;
    final accent = QuickSettings.of(engine).accentColor.peek as QColor;
    final p = progress.peekNumber;
    final dim = enabled.peekFlag ? 1.0 : 0.5;
    final horizontal = _horizontal;
    const track = 4.0;
    final paint = ui.Paint()..isAntiAlias = true;
    if (background.peek == null) {
      final full = horizontal
          ? ui.Rect.fromLTWH(_knob / 2, (h - track) / 2, w - _knob, track)
          : ui.Rect.fromLTWH((w - track) / 2, _knob / 2, track, h - _knob);
      const round = ui.Radius.circular(track / 2);
      canvas.drawRRect(ui.RRect.fromRectAndRadius(full, round),
          paint..color = toUiColor(fg.withAlpha(fg.a * 0.25), alpha * dim));
      final done = horizontal
          ? ui.Rect.fromLTWH(full.left, full.top, full.width * p, track)
          : ui.Rect.fromLTWH(full.left, full.bottom - full.height * p, track,
              full.height * p);
      canvas.drawRRect(ui.RRect.fromRectAndRadius(done, round),
          paint..color = toUiColor(accent, alpha * dim));
    }
    if (handle.peek == null) {
      final centre = horizontal
          ? ui.Offset(_knob / 2 + (w - _knob) * p, h / 2)
          : ui.Offset(w / 2, h - _knob / 2 - (h - _knob) * p);
      canvas.drawCircle(centre, _knob / 2,
          paint..color = toUiColor(fg.withAlpha(1), alpha * dim));
    }
  }

  @override
  void onDestroy() {
    _style.dispose();
    super.onDestroy();
  }
}

class QuickProgressBar extends QuickItem {
  QuickProgressBar(super.engine) {
    from = define('from', 0.0, kind: PropKind.real, onChanged: _sync);
    to = define('to', 1.0, kind: PropKind.real, onChanged: _sync);
    value = define('value', 0.0, kind: PropKind.real, onChanged: _sync);
    define('indeterminate', false, kind: PropKind.boolean);
    progress = define('position', 0.0, kind: PropKind.real, readOnly: true);
    props['visualPosition'] = progress;
    define('background', null, kind: PropKind.object);
    define('contentItem', null, kind: PropKind.object);
    implicitWidth.store(200.0);
    implicitHeight.store(6.0);
    _style = Reaction(engine, () {
      QuickSettings.of(engine).textColor.value;
      QuickSettings.of(engine).accentColor.value;
      update();
    })
      ..start();
  }

  late final Prop from, to, value, progress;
  late final Reaction _style;

  void _sync() {
    final a = from.peekNumber, b = to.peekNumber;
    progress.store(
        a == b ? 0.0 : ((value.peekNumber - a) / (b - a)).clamp(0.0, 1.0).toDouble());
    update();
  }

  @override
  void paint(ui.Canvas canvas, double alpha) {
    final w = width.peekNumber, h = height.peekNumber;
    if (w <= 0 || h <= 0) return;
    final fg = QuickSettings.of(engine).textColor.peek as QColor;
    final accent = QuickSettings.of(engine).accentColor.peek as QColor;
    final round = ui.Radius.circular(h / 2);
    final paint = ui.Paint()..isAntiAlias = true;
    canvas.drawRRect(
        ui.RRect.fromRectAndRadius(ui.Rect.fromLTWH(0, 0, w, h), round),
        paint..color = toUiColor(fg.withAlpha(fg.a * 0.25), alpha));
    canvas.drawRRect(
        ui.RRect.fromRectAndRadius(
            ui.Rect.fromLTWH(0, 0, w * progress.peekNumber, h), round),
        paint..color = toUiColor(accent, alpha));
  }

  @override
  void onDestroy() {
    _style.dispose();
    super.onDestroy();
  }
}
