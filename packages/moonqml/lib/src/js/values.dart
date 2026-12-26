/// How JavaScript values are held in Dart, and the conversions between them.
///
/// Values are Dart's own wherever one fits, so nothing is wrapped on the way
/// in or out of a script: `null` is null, a boolean a `bool`, a number a `num`
/// (an `int` or a `double`, told apart nowhere — every operator reads both), a
/// string a `String`, an array a `List<Object?>`, a plain object a
/// `Map<String, Object?>`. `undefined` is the one sentinel, [undefined].
/// Everything else a script can hold — a function, a date, a QML object, a
/// colour — is a [JsHost] or a [JsFunction].
library;

/// JavaScript's `undefined`.
const Object undefined = _Undefined();

class _Undefined {
  const _Undefined();

  @override
  String toString() => 'undefined';
}

bool isNullish(Object? v) => v == null || identical(v, undefined);

/// An object whose members are answered by Dart code.
abstract class JsHost {
  const JsHost();

  /// The member's value, or [undefined] where there is none.
  Object? getMember(String name);

  /// Sets a member; false where it cannot be set.
  bool setMember(String name, Object? value) => false;

  bool hasMember(String name) => !identical(getMember(name), undefined);

  /// What `Object.keys` and `for…in` see.
  Iterable<String> get memberNames => const [];

  /// Calls a member as a method. The default reads it and calls the function
  /// it holds; a host with many methods answers here instead, so a call
  /// allocates no bound function.
  Object? callMember(String name, List<Object?> args) {
    final member = getMember(name);
    if (member is JsFunction) return member.call(this, args);
    throw JsError.type("Property '$name' of object $this is not a function");
  }

  /// `typeof`.
  String get jsTypeOf => 'object';
}

/// A host that is indexed by number: a model, a list of objects.
abstract class JsIndexed {
  int get length;
  Object? at(int index);
}

/// A host that can be called with `new`.
abstract class JsConstructor {
  Object? construct(List<Object?> args);

  /// `value instanceof this`.
  bool hasInstance(Object? value);
}

/// Anything callable.
abstract class JsFunction extends JsHost {
  String get name;

  Object? call(Object? thisArg, List<Object?> args);

  @override
  String get jsTypeOf => 'function';

  /// Properties set on the function itself — `prototype`, a namespace.
  Map<String, Object?>? properties;

  /// `new this(...)`: a plain object carrying the prototype's members, handed
  /// to the function as `this`.
  Object? construct(List<Object?> args) {
    final self = <String, Object?>{};
    final proto = properties?['prototype'];
    if (proto is Map<String, Object?>) self.addAll(proto);
    final result = call(self, args);
    return result is Map || result is JsHost || result is List ? result : self;
  }

  @override
  Object? getMember(String name) {
    switch (name) {
      case 'name':
        return this.name;
      case 'call':
        return NativeFunction('call', (thisArg, args) {
          return call(args.isEmpty ? undefined : args[0],
              args.length > 1 ? args.sublist(1) : const []);
        });
      case 'apply':
        return NativeFunction('apply', (thisArg, args) {
          final list = args.length > 1 && args[1] is List
              ? List<Object?>.of(args[1] as List)
              : const <Object?>[];
          return call(args.isEmpty ? undefined : args[0], list);
        });
      case 'bind':
        return NativeFunction('bind', (thisArg, args) {
          final boundThis = args.isEmpty ? undefined : args[0];
          final bound = args.length > 1 ? args.sublist(1) : const <Object?>[];
          return NativeFunction(
              this.name, (_, more) => call(boundThis, [...bound, ...more]));
        });
      case 'prototype':
        return (properties ??= {}).putIfAbsent('prototype', () => <String, Object?>{});
    }
    final props = properties;
    if (props != null && props.containsKey(name)) return props[name];
    return undefined;
  }

  @override
  bool setMember(String name, Object? value) {
    (properties ??= {})[name] = value;
    return true;
  }

  @override
  String toString() => 'function $name() { [code] }';
}

typedef NativeCall = Object? Function(Object? thisArg, List<Object?> args);

class NativeFunction extends JsFunction {
  NativeFunction(this.name, this._call);

  @override
  final String name;
  final NativeCall _call;

  @override
  Object? call(Object? thisArg, List<Object?> args) => _call(thisArg, args);
}

/// A JavaScript `Error`.
class JsErrorObject extends JsHost {
  JsErrorObject(this.name, this.message);

  String name;
  String message;
  final Map<String, Object?> extra = {};

  @override
  Object? getMember(String name) => switch (name) {
        'name' => this.name,
        'message' => message,
        'stack' => '',
        'toString' => NativeFunction('toString', (_, _) => toString()),
        _ => extra.containsKey(name) ? extra[name] : undefined,
      };

  @override
  bool setMember(String name, Object? value) {
    switch (name) {
      case 'name':
        this.name = toStr(value);
      case 'message':
        message = toStr(value);
      default:
        extra[name] = value;
    }
    return true;
  }

  @override
  String toString() => message.isEmpty ? name : '$name: $message';
}

/// A thrown JavaScript value, carried through Dart as an exception.
class JsError implements Exception {
  JsError(this.value);

  factory JsError.type(String message) =>
      JsError(JsErrorObject('TypeError', message));
  factory JsError.reference(String message) =>
      JsError(JsErrorObject('ReferenceError', message));
  factory JsError.range(String message) =>
      JsError(JsErrorObject('RangeError', message));
  factory JsError.plain(String message) =>
      JsError(JsErrorObject('Error', message));

  final Object? value;

  /// The line the error was raised on, where the interpreter knows it.
  int? line;

  @override
  String toString() => toStr(value);
}

// ---------------------------------------------------------------------------
// Conversions
// ---------------------------------------------------------------------------

bool toBool(Object? v) {
  if (v is bool) return v;
  if (v == null || identical(v, undefined)) return false;
  if (v is num) return v != 0 && !v.isNaN;
  if (v is String) return v.isNotEmpty;
  return true;
}

num toNum(Object? v) {
  if (v is num) return v;
  if (v == null) return 0;
  if (identical(v, undefined)) return double.nan;
  if (v is bool) return v ? 1 : 0;
  if (v is String) return stringToNumber(v);
  if (v is JsValueOf) return v.valueOf();
  if (v is List) {
    if (v.isEmpty) return 0;
    if (v.length == 1) return toNum(v[0]);
    return double.nan;
  }
  return double.nan;
}

/// A host with a number behind it: a date.
abstract class JsValueOf {
  num valueOf();
}

num stringToNumber(String s) {
  final t = s.trim();
  if (t.isEmpty) return 0;
  if (t.startsWith('0x') || t.startsWith('0X')) {
    return int.tryParse(t.substring(2), radix: 16) ?? double.nan;
  }
  if (t.startsWith('0b') || t.startsWith('0B')) {
    return int.tryParse(t.substring(2), radix: 2) ?? double.nan;
  }
  if (t.startsWith('0o') || t.startsWith('0O')) {
    return int.tryParse(t.substring(2), radix: 8) ?? double.nan;
  }
  if (t == 'Infinity' || t == '+Infinity') return double.infinity;
  if (t == '-Infinity') return double.negativeInfinity;
  return int.tryParse(t) ?? double.tryParse(t) ?? double.nan;
}

int toInt32(Object? v) {
  final n = toNum(v);
  if (n is int) return n.toSigned(32);
  if (n.isNaN || n.isInfinite) return 0;
  return n.truncate().toSigned(32);
}

int toUint32(Object? v) {
  final n = toNum(v);
  if (n is int) return n.toUnsigned(32);
  if (n.isNaN || n.isInfinite) return 0;
  return n.truncate().toUnsigned(32);
}

/// A whole number out of a value, for an index or a count; [fallback] where
/// it is not a finite number.
int toInt(Object? v, [int fallback = 0]) {
  final n = toNum(v);
  if (n is int) return n;
  if (n.isNaN) return fallback;
  if (n.isInfinite) return n > 0 ? 0x7fffffffffff : -0x7fffffffffff;
  return n.truncate();
}

double toDouble(Object? v, [double fallback = 0]) {
  final n = toNum(v);
  if (n.isNaN) return fallback;
  return n.toDouble();
}

String numToStr(num n) {
  if (n is int) return n.toString();
  if (n.isNaN) return 'NaN';
  if (n.isInfinite) return n > 0 ? 'Infinity' : '-Infinity';
  if (n == n.truncateToDouble() && n.abs() < 1e21) {
    return n.truncate().toString();
  }
  return n.toString();
}

String toStr(Object? v) {
  if (v is String) return v;
  if (v == null) return 'null';
  if (v is num) return numToStr(v);
  if (v is bool) return v ? 'true' : 'false';
  if (v is List) {
    return v.map((e) => isNullish(e) ? '' : toStr(e)).join(',');
  }
  if (v is Map) return '[object Object]';
  return v.toString();
}

String typeOf(Object? v) {
  if (identical(v, undefined)) return 'undefined';
  if (v == null) return 'object';
  if (v is bool) return 'boolean';
  if (v is num) return 'number';
  if (v is String) return 'string';
  if (v is JsHost) return v.jsTypeOf;
  return 'object';
}

bool strictEquals(Object? a, Object? b) {
  if (a is num && b is num) return a == b;
  if (a is String && b is String) return a == b;
  if (a is bool && b is bool) return a == b;
  if (a is JsStrictEquals) return a.strictEquals(b);
  return identical(a, b);
}

/// A host compared by value under `===`: a colour, a point.
abstract class JsStrictEquals {
  bool strictEquals(Object? other);
}

bool looseEquals(Object? a, Object? b) {
  if (isNullish(a)) return isNullish(b);
  if (isNullish(b)) return false;
  if (a is num && b is num) return a == b;
  if (a is String && b is String) return a == b;
  if (a is bool) return looseEquals(a ? 1 : 0, b);
  if (b is bool) return looseEquals(a, b ? 1 : 0);
  if (a is num && b is String) return a == stringToNumber(b);
  if (a is String && b is num) return stringToNumber(a) == b;
  if (a is JsLooseEquals) return a.looseEquals(b);
  if (b is JsLooseEquals) return b.looseEquals(a);
  if ((a is String || a is num) && (b is List || b is JsValueOf)) {
    return looseEquals(a, a is num ? toNum(b) : toStr(b));
  }
  if ((b is String || b is num) && (a is List || a is JsValueOf)) {
    return looseEquals(b is num ? toNum(a) : toStr(a), b);
  }
  return strictEquals(a, b);
}

/// A host that equals a primitive under `==`: a colour and its name, a url
/// and its string.
abstract class JsLooseEquals {
  bool looseEquals(Object? other);
}

/// `a + b`.
Object? jsAdd(Object? a, Object? b) {
  if (a is num && b is num) return a + b;
  if (a is String) return a + toStr(_primitive(b));
  if (b is String) return toStr(_primitive(a)) + b;
  final pa = _primitive(a);
  final pb = _primitive(b);
  if (pa is String || pb is String) return toStr(pa) + toStr(pb);
  return toNum(pa) + toNum(pb);
}

Object? _primitive(Object? v) {
  if (v == null || v is num || v is String || v is bool) return v;
  if (identical(v, undefined)) return v;
  if (v is JsValueOf && v is! JsPrefersString) return v.valueOf();
  return toStr(v);
}

/// A host that concatenates as its string even though it has a number
/// behind it: a date.
abstract class JsPrefersString {}

/// `a < b`, or null where either side is NaN.
bool? jsLess(Object? a, Object? b) {
  if (a is num && b is num) {
    if (a.isNaN || b.isNaN) return null;
    return a < b;
  }
  if (a is String && b is String) return a.compareTo(b) < 0;
  final na = toNum(a), nb = toNum(b);
  if (na.isNaN || nb.isNaN) return null;
  return na < nb;
}

/// The name a value is a property key under.
String toKey(Object? v) => v is String ? v : toStr(v);

/// A Dart value as a script should see it: a foreign `Map` or `List` is
/// copied into the shapes scripts hold, everything else passes.
Object? toJs(Object? v) {
  if (v is Map<String, Object?> || v is List<Object?>) return v;
  if (v is Map) {
    return <String, Object?>{
      for (final e in v.entries) toStr(e.key): toJs(e.value),
    };
  }
  if (v is Iterable) return <Object?>[for (final e in v) toJs(e)];
  return v;
}
