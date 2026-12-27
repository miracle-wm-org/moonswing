/// The `Qt` object and the other names every QML document has in scope:
/// `Qt.rgba`, `Qt.formatDateTime`, the `Qt.AlignLeft` family, `qsTr`.
library;

import 'dart:convert';

import '../js/builtins.dart';
import '../js/date_format.dart';
import '../js/values.dart';
import 'core.dart';
import 'engine.dart';
import 'value_types.dart';

/// Qt's enumerators, as `Qt.Name`.
const Map<String, int> kQtEnums = {
  // Alignment
  'AlignLeft': 0x1, 'AlignRight': 0x2, 'AlignHCenter': 0x4, //
  'AlignJustify': 0x8, 'AlignTop': 0x20, 'AlignBottom': 0x40,
  'AlignVCenter': 0x80, 'AlignBaseline': 0x100, 'AlignCenter': 0x84,
  'AlignAbsolute': 0x10, 'AlignLeading': 0x1, 'AlignTrailing': 0x2,
  // Mouse buttons
  'NoButton': 0, 'LeftButton': 1, 'RightButton': 2, 'MiddleButton': 4,
  'MidButton': 4, 'BackButton': 8, 'ForwardButton': 16,
  'AllButtons': 0x07ffffff,
  // Keyboard modifiers
  'NoModifier': 0, 'ShiftModifier': 0x02000000, 'ControlModifier': 0x04000000,
  'AltModifier': 0x08000000, 'MetaModifier': 0x10000000,
  'KeypadModifier': 0x20000000,
  // Orientation and direction
  'Horizontal': 1, 'Vertical': 2, 'LeftToRight': 0, 'RightToLeft': 1,
  'LayoutDirectionAuto': 2,
  // Text
  'PlainText': 0, 'RichText': 1, 'AutoText': 2, 'MarkdownText': 3,
  'StyledText': 4,
  'ElideLeft': 0, 'ElideRight': 1, 'ElideMiddle': 2, 'ElideNone': 3,
  // Cursors
  'ArrowCursor': 0, 'UpArrowCursor': 1, 'CrossCursor': 2, 'WaitCursor': 3,
  'IBeamCursor': 4, 'SizeVerCursor': 5, 'SizeHorCursor': 6,
  'SizeBDiagCursor': 7, 'SizeFDiagCursor': 8, 'SizeAllCursor': 9,
  'BlankCursor': 10, 'SplitVCursor': 11, 'SplitHCursor': 12,
  'PointingHandCursor': 13, 'ForbiddenCursor': 14, 'WhatsThisCursor': 15,
  'BusyCursor': 16, 'OpenHandCursor': 17, 'ClosedHandCursor': 18,
  'DragCopyCursor': 19, 'DragMoveCursor': 20, 'DragLinkCursor': 21,
  // Window and item flags documents name but nothing here acts on
  'Window': 1, 'Dialog': 3, 'Popup': 9, 'Tool': 11, 'ToolTip': 13,
  'FramelessWindowHint': 0x800, 'WindowStaysOnTopHint': 0x40000,
  'WindowStaysOnBottomHint': 0x4000000, 'WindowDoesNotAcceptFocus': 0x200000,
  'NonModal': 0, 'WindowModal': 1, 'ApplicationModal': 2,
  // Focus
  'NoFocus': 0, 'TabFocus': 1, 'ClickFocus': 2, 'StrongFocus': 11,
  'WheelFocus': 15,
  // Misc
  'transparent': 19, 'Checked': 2, 'Unchecked': 0, 'PartiallyChecked': 1,
  'KeepAspectRatio': 1, 'IgnoreAspectRatio': 0, 'KeepAspectRatioByExpanding': 2,
  'UTC': 1, 'LocalTime': 0,
  'ISODate': 1, 'TextDate': 0, 'RFC2822Date': 8,
  'ApplicationActive': 4, 'ApplicationInactive': 2, 'ApplicationSuspended': 0,
  'ApplicationHidden': 1,
  'AscendingOrder': 0, 'DescendingOrder': 1,
  'CaseInsensitive': 0, 'CaseSensitive': 1,
  // Keys
  'Key_Escape': 0x01000000, 'Key_Tab': 0x01000001, 'Key_Backtab': 0x01000002,
  'Key_Backspace': 0x01000003, 'Key_Return': 0x01000004,
  'Key_Enter': 0x01000005, 'Key_Insert': 0x01000006, 'Key_Delete': 0x01000007,
  'Key_Home': 0x01000010, 'Key_End': 0x01000011, 'Key_Left': 0x01000012,
  'Key_Up': 0x01000013, 'Key_Right': 0x01000014, 'Key_Down': 0x01000015,
  'Key_PageUp': 0x01000016, 'Key_PageDown': 0x01000017, 'Key_Space': 0x20,
};

double _unit(Object? v, [double fallback = 1]) =>
    identical(v, undefined) ? fallback : toDouble(v).clamp(0.0, 1.0);

Object? _a(List<Object?> args, int i) => i < args.length ? args[i] : undefined;

DateTime? _dateOf(Object? v) {
  if (v is JsDate) return v.time;
  if (v is num) return DateTime.fromMillisecondsSinceEpoch(v.toInt());
  if (v is String) return parseDate(v);
  return null;
}

String _formatDate(List<Object?> args, String fallback) {
  final time = _dateOf(_a(args, 0));
  if (time == null) return '';
  // (date, format) or (date, locale, format).
  final format = args.skip(1).whereType<String>().firstOrNull;
  return formatQtDateTime(time, format ?? fallback);
}

class _QtObject extends JsHost {
  _QtObject(this.engine) {
    _members = {
      'rgba': _fn((a) => QColor(
          _unit(_a(a, 0), 0), _unit(_a(a, 1), 0), _unit(_a(a, 2), 0), _unit(_a(a, 3)))),
      'hsla': _fn((a) => QColor.fromHsl(
          toDouble(_a(a, 0)), _unit(_a(a, 1), 0), _unit(_a(a, 2), 0), _unit(_a(a, 3)))),
      'hsva': _fn((a) => QColor.fromHsv(
          toDouble(_a(a, 0)), _unit(_a(a, 1), 0), _unit(_a(a, 2), 0), _unit(_a(a, 3)))),
      'color': _fn((a) => QColor.from(_a(a, 0)) ?? QColor.black),
      'lighter': _fn((a) => (QColor.from(_a(a, 0)) ?? QColor.black)
          .lighter(a.length > 1 ? toDouble(a[1]) : 1.5)),
      'darker': _fn((a) => (QColor.from(_a(a, 0)) ?? QColor.black)
          .darker(a.length > 1 ? toDouble(a[1]) : 2.0)),
      'alpha': _fn((a) =>
          (QColor.from(_a(a, 0)) ?? QColor.black).withAlpha(_unit(_a(a, 1)))),
      'tint': _fn((a) {
        final base = QColor.from(_a(a, 0)) ?? QColor.black;
        final tint = QColor.from(_a(a, 1)) ?? QColor.transparent;
        final t = tint.a;
        return QColor(base.r * (1 - t) + tint.r * t,
            base.g * (1 - t) + tint.g * t, base.b * (1 - t) + tint.b * t, base.a);
      }),
      'colorEqual': _fn((a) =>
          QColor.from(_a(a, 0))?.argb == QColor.from(_a(a, 1))?.argb),
      'point': _fn((a) => QValue.point(toNum(_a(a, 0)), toNum(_a(a, 1)))),
      'size': _fn((a) => QValue.size(toNum(_a(a, 0)), toNum(_a(a, 1)))),
      'rect': _fn((a) => QValue.rect(
          toNum(_a(a, 0)), toNum(_a(a, 1)), toNum(_a(a, 2)), toNum(_a(a, 3)))),
      'vector2d': _fn((a) => QValue.point(toNum(_a(a, 0)), toNum(_a(a, 1)))),
      'font': _fn((a) => _a(a, 0)),
      'formatDateTime': _fn((a) => _formatDate(a, 'ddd MMM d hh:mm:ss yyyy')),
      'formatDate': _fn((a) => _formatDate(a, 'ddd MMM d yyyy')),
      'formatTime': _fn((a) => _formatDate(a, 'hh:mm:ss')),
      'locale': _fn((a) => _locale),
      'resolvedUrl': _fn((a) => toStr(_a(a, 0))),
      'url': _fn((a) => toStr(_a(a, 0))),
      'openUrlExternally': _fn((a) {
        final open = engine.openUrl;
        if (open == null) return false;
        open(toStr(_a(a, 0)));
        return true;
      }),
      'quit': _fn((a) {
        engine.onQuit?.call();
        return undefined;
      }),
      'exit': _fn((a) {
        engine.onQuit?.call();
        return undefined;
      }),
      'callLater': _fn((a) {
        final fn = _a(a, 0);
        if (fn is JsFunction) {
          final rest = a.sublist(1);
          engine.later(() => fn.call(undefined, rest));
        }
        return undefined;
      }),
      'binding': _fn((a) {
        final fn = _a(a, 0);
        if (fn is! JsFunction) throw JsError.type('Qt.binding needs a function');
        return QtBindingMarker(fn);
      }),
      'isQtObject': _fn((a) => _a(a, 0) is QmlObject),
      'createComponent': _fn((a) {
        return engine.loadComponent(toStr(_a(a, 0)));
      }),
      'createQmlObject': _fn((a) {
        final parent = _a(a, 1);
        final component = engine.componentFromSource(toStr(_a(a, 0)),
            path: a.length > 2 ? toStr(a[2]) : '/inline.qml');
        return component.create(parent: parent is QmlObject ? parent : null);
      }),
      'btoa': _fn((a) => base64Encode(utf8.encode(toStr(_a(a, 0))))),
      'atob': _fn((a) => utf8.decode(base64Decode(toStr(_a(a, 0))),
          allowMalformed: true)),
      'platform': <String, Object?>{'os': 'linux', 'pluginName': 'wayland'},
      'application': <String, Object?>{
        'name': 'moonqml',
        'state': 4,
        'active': true,
        'layoutDirection': 0,
        'arguments': <Object?>[],
        'font': <String, Object?>{'family': 'sans-serif', 'pixelSize': 13},
      },
      'styleHints': <String, Object?>{
        'mouseDoubleClickInterval': 400,
        'mousePressAndHoldInterval': 800,
        'colorScheme': 2,
      },
      'inputMethod': <String, Object?>{'visible': false},
    };
  }

  final QmlEngine engine;
  late final Map<String, Object?> _members;

  static NativeFunction _fn(Object? Function(List<Object?> args) body) =>
      NativeFunction('', (_, args) => body(args));

  static final Map<String, Object?> _locale = {
    'name': 'en_US',
    'nativeLanguageName': 'English',
    'decimalPoint': '.',
    'groupSeparator': ',',
    'amText': 'AM',
    'pmText': 'PM',
    'firstDayOfWeek': 0,
    'ShortFormat': 1,
    'LongFormat': 0,
    'NarrowFormat': 2,
    'dayName': NativeFunction('dayName', (_, args) {
      final day = toInt(args.isEmpty ? 0 : args[0]) % 7;
      final name = kDayNames[(day + 6) % 7];
      final short = args.length > 1 && toInt(args[1]) != 0;
      return short ? name.substring(0, 3) : name;
    }),
    'monthName': NativeFunction('monthName', (_, args) {
      final name = kMonthNames[toInt(args.isEmpty ? 0 : args[0]) % 12];
      final short = args.length > 1 && toInt(args[1]) != 0;
      return short ? name.substring(0, 3) : name;
    }),
  };

  @override
  Object? getMember(String name) {
    final member = _members[name];
    if (member != null) return member;
    return kQtEnums[name] ?? undefined;
  }

  @override
  Iterable<String> get memberNames => _members.keys;

  @override
  String toString() => '[object Qt]';
}

void installQtGlobal(QmlEngine engine) {
  final globals = engine.globalEnv.vars!;
  globals['Qt'] = _QtObject(engine);
  NativeFunction passthrough(String name) =>
      NativeFunction(name, (_, args) => args.isEmpty ? '' : toStr(args[0]));
  for (final name in const ['qsTr', 'qsTranslate', 'qsTrId', 'QT_TR_NOOP']) {
    globals[name] = passthrough(name);
  }
  globals['qsTranslate'] = NativeFunction(
      'qsTranslate', (_, args) => args.length > 1 ? toStr(args[1]) : '');
  globals['print'] = (globals['console'] as JsHost).getMember('log');
  globals['gc'] = NativeFunction('gc', (_, _) => undefined);
}
