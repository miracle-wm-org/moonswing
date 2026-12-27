/// Property access, calls and the standard library: what a script can do
/// with a value.
///
/// Methods of the primitive types are dispatched by name in [callMember], so
/// `text.split(',')` allocates no bound function; reading one without calling
/// it ([getMember]) binds it then.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'date_format.dart';
import 'values.dart';

num mathPow(num a, num b) => math.pow(a, b);

// ---------------------------------------------------------------------------
// Member access
// ---------------------------------------------------------------------------

Object? getMember(Object? o, String name) {
  if (o is JsHost) return o.getMember(name);
  if (o is Map) {
    final value = o[name];
    if (value != null || o.containsKey(name)) return value;
    if (_objectMethods.contains(name)) return _bound(o, name);
    return undefined;
  }
  if (o is List) {
    if (name == 'length') return o.length;
    if (_arrayMethods.contains(name)) return _bound(o, name);
    final index = int.tryParse(name);
    if (index != null) return index >= 0 && index < o.length ? o[index] : undefined;
    return undefined;
  }
  if (o is String) {
    if (name == 'length') return o.length;
    if (_stringMethods.contains(name)) return _bound(o, name);
    final index = int.tryParse(name);
    if (index != null) return index >= 0 && index < o.length ? o[index] : undefined;
    return undefined;
  }
  if (o is num) {
    if (_numberMethods.contains(name)) return _bound(o, name);
    return undefined;
  }
  if (o is bool) {
    if (name == 'toString' || name == 'valueOf') return _bound(o, name);
    return undefined;
  }
  if (isNullish(o)) {
    throw JsError.type("Cannot read property '$name' of ${toStr(o)}");
  }
  return undefined;
}

Object? _listMember(List<Object?> items, String name) => getMember(items, name);

NativeFunction _bound(Object? self, String name) =>
    NativeFunction(name, (_, args) => callMember(self, name, args));

void setMember(Object? o, String name, Object? value) {
  if (o is JsHost) {
    if (!o.setMember(name, value)) {
      throw JsError.type('Cannot assign to property "$name" of $o');
    }
  } else if (o is Map) {
    o[name] = value;
  } else if (o is List) {
    if (name == 'length') {
      final length = toInt(value);
      if (length < o.length) {
        o.length = length;
      } else {
        while (o.length < length) {
          o.add(undefined);
        }
      }
    } else {
      final index = int.tryParse(name);
      if (index != null) _setListIndex(o, index, value);
    }
  } else if (isNullish(o)) {
    throw JsError.type("Cannot set property '$name' of ${toStr(o)}");
  }
}

void _setListIndex(List<Object?> list, int index, Object? value) {
  if (index < 0) return;
  while (list.length <= index) {
    list.add(undefined);
  }
  list[index] = value;
}

Object? getIndex(Object? o, Object? key) {
  if (key is num) {
    if (o is List) {
      final i = key.toInt();
      return key == i && i >= 0 && i < o.length ? o[i] : undefined;
    }
    if (o is String) {
      final i = key.toInt();
      return key == i && i >= 0 && i < o.length ? o[i] : undefined;
    }
    if (o is JsIndexed) {
      final i = key.toInt();
      return key == i && i >= 0 && i < o.length ? o.at(i) : undefined;
    }
  }
  return getMember(o, toKey(key));
}

void setIndex(Object? o, Object? key, Object? value) {
  if (key is num && o is List) {
    _setListIndex(o, key.toInt(), value);
    return;
  }
  setMember(o, toKey(key), value);
}

bool deleteMember(Object? o, Object? key) {
  if (o is Map) {
    o.remove(toKey(key));
    return true;
  }
  if (o is List && key is num) {
    final i = key.toInt();
    if (i >= 0 && i < o.length) o[i] = undefined;
    return true;
  }
  return false;
}

/// `key in o`.
bool hasProperty(Object? o, Object? key) {
  if (o is Map) return o.containsKey(toKey(key));
  if (o is List) {
    final n = toNum(key);
    return n >= 0 && n < o.length;
  }
  if (o is JsHost) return o.hasMember(toKey(key));
  throw JsError.type("Cannot use 'in' operator on ${toStr(o)}");
}

Iterable<String> keysOf(Object? o) {
  if (o is Map) return o.keys.map(toStr);
  if (o is List) return Iterable.generate(o.length, (i) => '$i');
  if (o is String) return Iterable.generate(o.length, (i) => '$i');
  if (o is JsHost) return o.memberNames;
  return const [];
}

/// What `for…of` and a spread walk.
Iterable<Object?> iterate(Object? v) {
  if (v is List) return v;
  if (v is String) return v.runes.map(String.fromCharCode);
  if (v is JsMap) return v.map.entries.map((e) => <Object?>[e.key, e.value]);
  if (v is JsSet) return v.set;
  if (v is JsIndexed) {
    return Iterable.generate(v.length, v.at);
  }
  if (v is Iterable) return v;
  throw JsError.type('${toStr(v)} is not iterable');
}

bool instanceOf(Object? value, Object? ctor) {
  if (ctor is JsConstructor) return ctor.hasInstance(value);
  if (ctor is JsFunction) return false;
  throw JsError.type('Right-hand side of instanceof is not callable');
}

Object? callFunction(Object? fn, Object? thisArg, List<Object?> args,
    [String what = 'value']) {
  if (fn is JsFunction) return fn.call(thisArg, args);
  throw JsError.type('$what is not a function');
}

Object? _arg(List<Object?> args, int i) => i < args.length ? args[i] : undefined;

Object? callMember(Object? o, String name, List<Object?> args) {
  if (o is JsHost) return o.callMember(name, args);
  if (o is String) return _stringMethod(o, name, args);
  if (o is List) return _arrayMethod(o, name, args);
  if (o is Map) {
    final member = o[name];
    if (member is JsFunction) return member.call(o, args);
    switch (name) {
      case 'hasOwnProperty':
        return o.containsKey(toKey(_arg(args, 0)));
      case 'toString':
      case 'toLocaleString':
        return '[object Object]';
      case 'valueOf':
        return o;
    }
    throw JsError.type("Property '$name' of object is not a function");
  }
  if (o is num) return _numberMethod(o, name, args);
  if (o is bool) {
    if (name == 'toString') return toStr(o);
    if (name == 'valueOf') return o;
  }
  if (isNullish(o)) {
    throw JsError.type("Cannot call method '$name' of ${toStr(o)}");
  }
  throw JsError.type("Property '$name' of ${toStr(o)} is not a function");
}

const _objectMethods = {'hasOwnProperty', 'toString', 'valueOf', 'toLocaleString'};

// ---------------------------------------------------------------------------
// Strings
// ---------------------------------------------------------------------------

const _stringMethods = {
  'charAt', 'charCodeAt', 'codePointAt', 'indexOf', 'lastIndexOf', 'includes', //
  'startsWith', 'endsWith', 'slice', 'substring', 'substr', 'toUpperCase',
  'toLowerCase', 'toLocaleUpperCase', 'toLocaleLowerCase', 'trim',
  'trimStart', 'trimEnd', 'trimLeft', 'trimRight', 'padStart', 'padEnd',
  'repeat', 'split', 'replace', 'replaceAll', 'match', 'matchAll', 'search',
  'concat', 'localeCompare', 'at', 'toString', 'valueOf', 'normalize', 'arg',
};

int _clampIndex(Object? v, int length, int fallback) {
  if (identical(v, undefined)) return fallback;
  final n = toNum(v);
  if (n.isNaN) return 0;
  final i = n.isInfinite ? (n > 0 ? length : -length) : n.truncate();
  return i < 0 ? math.max(0, length + i) : math.min(i, length);
}

Object? _stringMethod(String s, String name, List<Object?> args) {
  final a0 = _arg(args, 0);
  switch (name) {
    case 'charAt':
      final i = toInt(a0);
      return i >= 0 && i < s.length ? s[i] : '';
    case 'charCodeAt':
      final i = toInt(a0);
      return i >= 0 && i < s.length ? s.codeUnitAt(i) : double.nan;
    case 'codePointAt':
      final i = toInt(a0);
      if (i < 0 || i >= s.length) return undefined;
      return s.substring(i).runes.first;
    case 'at':
      var i = toInt(a0);
      if (i < 0) i += s.length;
      return i >= 0 && i < s.length ? s[i] : undefined;
    case 'indexOf':
      return s.indexOf(toStr(a0), _clampIndex(_arg(args, 1), s.length, 0));
    case 'lastIndexOf':
      final from = args.length > 1 ? toInt(args[1]).clamp(0, s.length) : null;
      return s.lastIndexOf(toStr(a0), from);
    case 'includes':
      if (a0 is JsRegExp) throw JsError.type('includes takes a string');
      return s.contains(toStr(a0), _clampIndex(_arg(args, 1), s.length, 0));
    case 'startsWith':
      return s.startsWith(toStr(a0), _clampIndex(_arg(args, 1), s.length, 0));
    case 'endsWith':
      final end = _clampIndex(_arg(args, 1), s.length, s.length);
      return s.substring(0, end).endsWith(toStr(a0));
    case 'slice':
      final start = _clampIndex(a0, s.length, 0);
      final end = _clampIndex(_arg(args, 1), s.length, s.length);
      return start < end ? s.substring(start, end) : '';
    case 'substring':
      int bound(Object? v, int fallback) {
        if (identical(v, undefined)) return fallback;
        final n = toNum(v);
        if (n.isNaN) return 0;
        return n.clamp(0, s.length).toInt();
      }
      var start = bound(a0, 0);
      var end = bound(_arg(args, 1), s.length);
      if (start > end) (start, end) = (end, start);
      return s.substring(start, end);
    case 'substr':
      final start = _clampIndex(a0, s.length, 0);
      final length = args.length > 1 ? toInt(args[1]) : s.length - start;
      if (length <= 0) return '';
      return s.substring(start, math.min(s.length, start + length));
    case 'toUpperCase':
    case 'toLocaleUpperCase':
      return s.toUpperCase();
    case 'toLowerCase':
    case 'toLocaleLowerCase':
      return s.toLowerCase();
    case 'trim':
      return s.trim();
    case 'trimStart':
    case 'trimLeft':
      return s.trimLeft();
    case 'trimEnd':
    case 'trimRight':
      return s.trimRight();
    case 'padStart':
    case 'padEnd':
      final width = toInt(a0);
      final pad = args.length > 1 ? toStr(args[1]) : ' ';
      if (width <= s.length || pad.isEmpty) return s;
      final fill = (pad * ((width - s.length) ~/ pad.length + 1))
          .substring(0, width - s.length);
      return name == 'padStart' ? fill + s : s + fill;
    case 'repeat':
      final count = toInt(a0);
      if (count < 0) throw JsError.range('Invalid count value');
      return s * count;
    case 'concat':
      return s + args.map(toStr).join();
    case 'localeCompare':
      return s.compareTo(toStr(a0)).sign;
    case 'toString':
    case 'valueOf':
    case 'normalize':
      return s;
    case 'split':
      return _split(s, a0, _arg(args, 1));
    case 'replace':
      return _replace(s, a0, _arg(args, 1), all: false);
    case 'replaceAll':
      return _replace(s, a0, _arg(args, 1), all: true);
    case 'match':
      final re = a0 is JsRegExp ? a0 : JsRegExp(toStr(a0), '');
      if (!re.global) return re.exec(s);
      final all = re.regExp.allMatches(s).map<Object?>((m) => m[0]).toList();
      return all.isEmpty ? null : all;
    case 'matchAll':
      final re = a0 is JsRegExp ? a0 : JsRegExp(toStr(a0), 'g');
      return <Object?>[for (final m in re.regExp.allMatches(s)) _matchArray(m, s)];
    case 'search':
      final re = a0 is JsRegExp ? a0 : JsRegExp(toStr(a0), '');
      return re.regExp.firstMatch(s)?.start ?? -1;
    case 'arg':
      // Qt's `"%1 of %2".arg(a)`: the lowest-numbered marker is replaced.
      int? lowest;
      for (final m in RegExp(r'%(\d{1,2})').allMatches(s)) {
        final n = int.parse(m[1]!);
        if (lowest == null || n < lowest) lowest = n;
      }
      if (lowest == null) return s;
      return s.replaceAll(RegExp('%0?$lowest(?!\\d)'), toStr(a0));
  }
  throw JsError.type("Property '$name' of string is not a function");
}

JsMatch _matchArray(RegExpMatch m, String input) {
  return JsMatch([for (var i = 0; i <= m.groupCount; i++) m[i] ?? undefined],
      m.start, input, {
    for (final name in m.groupNames) name: m.namedGroup(name) ?? undefined,
  });
}

/// A match: its array, with the `index`, `input` and `groups` a regular
/// expression's result carries beside it.
class JsMatch extends JsHost implements JsIndexed {
  JsMatch(this.items, this.index, this.input, this.groups);
  final List<Object?> items;
  final int index;
  final String input;
  final Map<String, Object?> groups;

  @override
  int get length => items.length;

  @override
  Object? at(int index) => items[index];

  @override
  Object? getMember(String name) => switch (name) {
        'index' => index,
        'input' => input,
        'groups' => groups.isEmpty ? undefined : groups,
        _ => _listMember(items, name),
      };

  @override
  Object? callMember(String name, List<Object?> args) =>
      _arrayMethod(items, name, args);

  @override
  Iterable<String> get memberNames =>
      Iterable.generate(items.length, (i) => '$i');

  @override
  String toString() => toStr(items);
}

List<Object?> _split(String s, Object? separator, Object? limitArg) {
  final limit = identical(limitArg, undefined) ? -1 : toInt(limitArg);
  List<Object?> out;
  if (identical(separator, undefined)) {
    out = [s];
  } else if (separator is JsRegExp) {
    out = <Object?>[];
    var last = 0;
    for (final m in separator.regExp.allMatches(s)) {
      if (m.end == m.start && (m.start == 0 || m.start == s.length)) continue;
      out.add(s.substring(last, m.start));
      for (var i = 1; i <= m.groupCount; i++) {
        out.add(m[i] ?? undefined);
      }
      last = m.end;
    }
    out.add(s.substring(last));
  } else {
    final sep = toStr(separator);
    out = sep.isEmpty ? s.split('') : s.split(sep);
  }
  if (limit >= 0 && out.length > limit) out = out.sublist(0, limit);
  return List<Object?>.of(out);
}

String _expandReplacement(String template, RegExpMatch m, String input) {
  if (!template.contains(r'$')) return template;
  final out = StringBuffer();
  for (var i = 0; i < template.length; i++) {
    final c = template[i];
    if (c != r'$' || i + 1 >= template.length) {
      out.write(c);
      continue;
    }
    final n = template[i + 1];
    if (n == r'$') {
      out.write(r'$');
      i++;
    } else if (n == '&') {
      out.write(m[0]);
      i++;
    } else if (n == '`') {
      out.write(input.substring(0, m.start));
      i++;
    } else if (n == "'") {
      out.write(input.substring(m.end));
      i++;
    } else if (n == '<') {
      final end = template.indexOf('>', i);
      if (end < 0) {
        out.write(c);
        continue;
      }
      final name = template.substring(i + 2, end);
      if (m.groupNames.contains(name)) out.write(m.namedGroup(name) ?? '');
      i = end;
    } else if (RegExp(r'\d').hasMatch(n)) {
      var digits = n;
      if (i + 2 < template.length &&
          RegExp(r'\d').hasMatch(template[i + 2]) &&
          int.parse(n + template[i + 2]) <= m.groupCount) {
        digits = n + template[i + 2];
      }
      final group = int.parse(digits);
      if (group >= 1 && group <= m.groupCount) {
        out.write(m[group] ?? '');
        i += digits.length;
      } else {
        out.write(c);
      }
    } else {
      out.write(c);
    }
  }
  return out.toString();
}

String _replace(String s, Object? pattern, Object? replacement,
    {required bool all}) {
  if (pattern is JsRegExp) {
    final matches = pattern.global || all
        ? pattern.regExp.allMatches(s).toList()
        : [?pattern.regExp.firstMatch(s)];
    if (matches.isEmpty) return s;
    final out = StringBuffer();
    var last = 0;
    for (final m in matches) {
      out.write(s.substring(last, m.start));
      if (replacement is JsFunction) {
        out.write(toStr(replacement.call(undefined, [
          for (var i = 0; i <= m.groupCount; i++) m[i] ?? undefined,
          m.start,
          s,
        ])));
      } else {
        out.write(_expandReplacement(toStr(replacement), m, s));
      }
      last = m.end;
    }
    out.write(s.substring(last));
    return out.toString();
  }
  final needle = toStr(pattern);
  String substitute(int at) => replacement is JsFunction
      ? toStr(replacement.call(undefined, [needle, at, s]))
      : toStr(replacement).replaceAll(r'$&', needle).replaceAll(r'$$', r'$');
  if (!all) {
    final at = s.indexOf(needle);
    if (at < 0) return s;
    return s.substring(0, at) + substitute(at) + s.substring(at + needle.length);
  }
  if (needle.isEmpty) return s;
  final out = StringBuffer();
  var last = 0;
  while (true) {
    final at = s.indexOf(needle, last);
    if (at < 0) break;
    out.write(s.substring(last, at));
    out.write(substitute(at));
    last = at + needle.length;
  }
  out.write(s.substring(last));
  return out.toString();
}

// ---------------------------------------------------------------------------
// Numbers
// ---------------------------------------------------------------------------

const _numberMethods = {
  'toFixed', 'toString', 'toPrecision', 'toLocaleString', 'valueOf', //
  'toExponential',
};

Object? _numberMethod(num n, String name, List<Object?> args) {
  switch (name) {
    case 'toFixed':
      final digits = toInt(_arg(args, 0)).clamp(0, 100);
      if (n.isNaN || n.isInfinite) return numToStr(n);
      return n.toStringAsFixed(digits);
    case 'toPrecision':
      if (args.isEmpty || identical(args[0], undefined)) return numToStr(n);
      return n.toStringAsPrecision(toInt(args[0]).clamp(1, 100));
    case 'toExponential':
      return n.toStringAsExponential(
          args.isEmpty ? null : toInt(args[0]).clamp(0, 100));
    case 'toString':
      final radix = args.isEmpty || identical(args[0], undefined)
          ? 10
          : toInt(args[0]);
      if (radix == 10) return numToStr(n);
      if (n == n.truncate()) return n.truncate().toRadixString(radix);
      return numToStr(n);
    case 'toLocaleString':
      return _groupThousands(n);
    case 'valueOf':
      return n;
  }
  throw JsError.type("Property '$name' of number is not a function");
}

String _groupThousands(num n) {
  final text = numToStr(n);
  final match = RegExp(r'^(-?)(\d+)(\..*)?$').firstMatch(text);
  if (match == null) return text;
  var whole = match[2]!;
  final out = StringBuffer();
  while (whole.length > 3) {
    out.write(',${whole.substring(whole.length - 3)}');
    whole = whole.substring(0, whole.length - 3);
  }
  final groups = out.toString();
  // The groups were collected from the right.
  final ordered = RegExp(r',\d{3}')
      .allMatches(groups)
      .map((m) => m[0]!)
      .toList()
      .reversed
      .join();
  return '${match[1]}$whole$ordered${match[3] ?? ''}';
}

// ---------------------------------------------------------------------------
// Arrays
// ---------------------------------------------------------------------------

const _arrayMethods = {
  'push', 'pop', 'shift', 'unshift', 'slice', 'splice', 'concat', 'join', //
  'reverse', 'indexOf', 'lastIndexOf', 'includes', 'find', 'findIndex',
  'findLast', 'findLastIndex', 'filter', 'map', 'forEach', 'reduce',
  'reduceRight', 'some', 'every', 'sort', 'flat', 'flatMap', 'fill', 'keys',
  'values', 'entries', 'at', 'toString', 'toSorted', 'toReversed',
};

JsFunction _callback(Object? v, String method) {
  if (v is JsFunction) return v;
  throw JsError.type('${toStr(v)} is not a function');
}

void _stableSort(List<Object?> list, int Function(Object?, Object?) compare) {
  if (list.length < 2) return;
  final mid = list.length >> 1;
  final left = list.sublist(0, mid);
  final right = list.sublist(mid);
  _stableSort(left, compare);
  _stableSort(right, compare);
  var i = 0, j = 0, k = 0;
  while (i < left.length && j < right.length) {
    list[k++] = compare(left[i], right[j]) <= 0 ? left[i++] : right[j++];
  }
  while (i < left.length) {
    list[k++] = left[i++];
  }
  while (j < right.length) {
    list[k++] = right[j++];
  }
}

void _sort(List<Object?> list, Object? comparator) {
  int compare(Object? a, Object? b) {
    if (identical(a, undefined)) return identical(b, undefined) ? 0 : 1;
    if (identical(b, undefined)) return -1;
    if (comparator is JsFunction) {
      final r = toNum(comparator.call(undefined, [a, b]));
      return r.isNaN ? 0 : (r < 0 ? -1 : (r > 0 ? 1 : 0));
    }
    return toStr(a).compareTo(toStr(b));
  }

  _stableSort(list, compare);
}

void _flatten(List<Object?> from, int depth, List<Object?> out) {
  for (final item in from) {
    if (item is List && depth > 0) {
      _flatten(item, depth - 1, out);
    } else {
      out.add(item);
    }
  }
}

Object? _arrayMethod(List<Object?> a, String name, List<Object?> args) {
  final a0 = _arg(args, 0);
  switch (name) {
    case 'push':
      a.addAll(args);
      return a.length;
    case 'pop':
      return a.isEmpty ? undefined : a.removeLast();
    case 'shift':
      return a.isEmpty ? undefined : a.removeAt(0);
    case 'unshift':
      a.insertAll(0, args);
      return a.length;
    case 'slice':
      final start = _clampIndex(a0, a.length, 0);
      final end = _clampIndex(_arg(args, 1), a.length, a.length);
      return start < end ? a.sublist(start, end) : <Object?>[];
    case 'splice':
      final start = _clampIndex(a0, a.length, 0);
      final count = args.length < 2
          ? a.length - start
          : toInt(args[1]).clamp(0, a.length - start);
      final removed = a.sublist(start, start + count);
      a.replaceRange(start, start + count, args.length > 2 ? args.sublist(2) : const []);
      return removed;
    case 'concat':
      final out = List<Object?>.of(a);
      for (final arg in args) {
        if (arg is List) {
          out.addAll(arg);
        } else {
          out.add(arg);
        }
      }
      return out;
    case 'join':
      final sep = identical(a0, undefined) ? ',' : toStr(a0);
      return a.map((e) => isNullish(e) ? '' : toStr(e)).join(sep);
    case 'toString':
      return toStr(a);
    case 'reverse':
      final reversed = a.reversed.toList();
      a.setAll(0, reversed);
      return a;
    case 'toReversed':
      return a.reversed.toList();
    case 'indexOf':
      for (var i = _clampIndex(_arg(args, 1), a.length, 0); i < a.length; i++) {
        if (strictEquals(a[i], a0)) return i;
      }
      return -1;
    case 'lastIndexOf':
      for (var i = a.length - 1; i >= 0; i--) {
        if (strictEquals(a[i], a0)) return i;
      }
      return -1;
    case 'includes':
      for (final e in a) {
        if (strictEquals(e, a0) || (e is num && a0 is num && e.isNaN && a0.isNaN)) {
          return true;
        }
      }
      return false;
    case 'at':
      var i = toInt(a0);
      if (i < 0) i += a.length;
      return i >= 0 && i < a.length ? a[i] : undefined;
    case 'find':
    case 'findIndex':
      final fn = _callback(a0, name);
      for (var i = 0; i < a.length; i++) {
        if (toBool(fn.call(undefined, [a[i], i, a]))) {
          return name == 'find' ? a[i] : i;
        }
      }
      return name == 'find' ? undefined : -1;
    case 'findLast':
    case 'findLastIndex':
      final fn = _callback(a0, name);
      for (var i = a.length - 1; i >= 0; i--) {
        if (toBool(fn.call(undefined, [a[i], i, a]))) {
          return name == 'findLast' ? a[i] : i;
        }
      }
      return name == 'findLast' ? undefined : -1;
    case 'filter':
      final fn = _callback(a0, name);
      final out = <Object?>[];
      for (var i = 0; i < a.length; i++) {
        if (toBool(fn.call(undefined, [a[i], i, a]))) out.add(a[i]);
      }
      return out;
    case 'map':
      final fn = _callback(a0, name);
      final out = <Object?>[];
      for (var i = 0; i < a.length; i++) {
        out.add(fn.call(undefined, [a[i], i, a]));
      }
      return out;
    case 'forEach':
      final fn = _callback(a0, name);
      for (var i = 0; i < a.length; i++) {
        fn.call(undefined, [a[i], i, a]);
      }
      return undefined;
    case 'some':
      final fn = _callback(a0, name);
      for (var i = 0; i < a.length; i++) {
        if (toBool(fn.call(undefined, [a[i], i, a]))) return true;
      }
      return false;
    case 'every':
      final fn = _callback(a0, name);
      for (var i = 0; i < a.length; i++) {
        if (!toBool(fn.call(undefined, [a[i], i, a]))) return false;
      }
      return true;
    case 'reduce':
    case 'reduceRight':
      final fn = _callback(a0, name);
      final order = name == 'reduce'
          ? [for (var i = 0; i < a.length; i++) i]
          : [for (var i = a.length - 1; i >= 0; i--) i];
      var k = 0;
      Object? acc;
      if (args.length > 1) {
        acc = args[1];
      } else {
        if (a.isEmpty) {
          throw JsError.type('Reduce of empty array with no initial value');
        }
        acc = a[order[k++]];
      }
      for (; k < order.length; k++) {
        acc = fn.call(undefined, [acc, a[order[k]], order[k], a]);
      }
      return acc;
    case 'sort':
      _sort(a, a0);
      return a;
    case 'toSorted':
      final copy = List<Object?>.of(a);
      _sort(copy, a0);
      return copy;
    case 'flat':
      final out = <Object?>[];
      _flatten(a, identical(a0, undefined) ? 1 : toInt(a0), out);
      return out;
    case 'flatMap':
      final fn = _callback(a0, name);
      final out = <Object?>[];
      for (var i = 0; i < a.length; i++) {
        final r = fn.call(undefined, [a[i], i, a]);
        if (r is List) {
          out.addAll(r);
        } else {
          out.add(r);
        }
      }
      return out;
    case 'fill':
      final start = _clampIndex(_arg(args, 1), a.length, 0);
      final end = _clampIndex(_arg(args, 2), a.length, a.length);
      for (var i = start; i < end; i++) {
        a[i] = a0;
      }
      return a;
    case 'keys':
      return <Object?>[for (var i = 0; i < a.length; i++) i];
    case 'values':
      return List<Object?>.of(a);
    case 'entries':
      return <Object?>[
        for (var i = 0; i < a.length; i++) <Object?>[i, a[i]],
      ];
  }
  throw JsError.type("Property '$name' of array is not a function");
}

// ---------------------------------------------------------------------------
// RegExp
// ---------------------------------------------------------------------------

class JsRegExp extends JsHost {
  JsRegExp(this.source, this.flags) : regExp = _compile(source, flags);

  static RegExp _compile(String source, String flags) {
    try {
      return RegExp(source,
          caseSensitive: !flags.contains('i'),
          multiLine: flags.contains('m'),
          dotAll: flags.contains('s'),
          unicode: flags.contains('u'));
    } on FormatException catch (e) {
      throw JsError(JsErrorObject(
          'SyntaxError', 'Invalid regular expression: ${e.message}'));
    }
  }

  final String source;
  final String flags;
  final RegExp regExp;
  int lastIndex = 0;

  bool get global => flags.contains('g');
  bool get sticky => flags.contains('y');

  Object? exec(String input) {
    if (!global && !sticky) {
      final m = regExp.firstMatch(input);
      return m == null ? null : _matchArray(m, input);
    }
    if (lastIndex > input.length) {
      lastIndex = 0;
      return null;
    }
    RegExpMatch? match;
    for (final m in regExp.allMatches(input, lastIndex)) {
      match = m;
      break;
    }
    if (match == null || (sticky && match.start != lastIndex)) {
      lastIndex = 0;
      return null;
    }
    lastIndex = match.end == match.start ? match.end + 1 : match.end;
    return _matchArray(match, input);
  }

  @override
  Object? getMember(String name) => switch (name) {
        'source' => source,
        'flags' => flags,
        'global' => global,
        'ignoreCase' => flags.contains('i'),
        'multiline' => flags.contains('m'),
        'lastIndex' => lastIndex,
        'test' || 'exec' || 'toString' => _bound(this, name),
        _ => undefined,
      };

  @override
  bool setMember(String name, Object? value) {
    if (name == 'lastIndex') {
      lastIndex = toInt(value);
      return true;
    }
    return false;
  }

  @override
  Object? callMember(String name, List<Object?> args) {
    switch (name) {
      case 'test':
        return exec(toStr(_arg(args, 0))) != null;
      case 'exec':
        return exec(toStr(_arg(args, 0)));
      case 'toString':
        return toString();
    }
    throw JsError.type("Property '$name' of RegExp is not a function");
  }

  @override
  String toString() => '/$source/$flags';
}

// ---------------------------------------------------------------------------
// Date
// ---------------------------------------------------------------------------

class JsDate extends JsHost implements JsValueOf, JsPrefersString {
  JsDate(this.time);
  JsDate.now() : time = DateTime.now();
  JsDate.invalid() : time = null;

  /// Local time, or null for an invalid date.
  DateTime? time;

  @override
  num valueOf() => time?.millisecondsSinceEpoch ?? double.nan;

  static const _getters = {
    'getTime', 'valueOf', 'getFullYear', 'getMonth', 'getDate', 'getDay', //
    'getHours', 'getMinutes', 'getSeconds', 'getMilliseconds',
    'getTimezoneOffset', 'getUTCFullYear', 'getUTCMonth', 'getUTCDate',
    'getUTCDay', 'getUTCHours', 'getUTCMinutes', 'getUTCSeconds',
    'getUTCMilliseconds', 'setTime', 'setFullYear', 'setMonth', 'setDate',
    'setHours', 'setMinutes', 'setSeconds', 'setMilliseconds', 'toISOString',
    'toJSON', 'toString', 'toDateString', 'toTimeString', 'toLocaleString',
    'toLocaleDateString', 'toLocaleTimeString', 'toUTCString', 'getYear',
  };

  @override
  Object? getMember(String name) =>
      _getters.contains(name) ? _bound(this, name) : undefined;

  DateTime _rebuild(DateTime t,
          {int? year,
          int? month,
          int? day,
          int? hour,
          int? minute,
          int? second,
          int? ms}) =>
      DateTime(year ?? t.year, month ?? t.month, day ?? t.day, hour ?? t.hour,
          minute ?? t.minute, second ?? t.second, ms ?? t.millisecond);

  @override
  Object? callMember(String name, List<Object?> args) {
    final t = time;
    if (name == 'setTime') {
      final n = toNum(_arg(args, 0));
      time = n.isNaN ? null : DateTime.fromMillisecondsSinceEpoch(n.toInt());
      return valueOf();
    }
    if (t == null) {
      if (name.startsWith('to')) {
        if (name == 'toISOString') throw JsError.range('Invalid time value');
        return 'Invalid Date';
      }
      return double.nan;
    }
    int? a(int i) => i < args.length ? toInt(args[i]) : null;
    final u = t.toUtc();
    switch (name) {
      case 'getTime':
      case 'valueOf':
        return t.millisecondsSinceEpoch;
      case 'getFullYear':
        return t.year;
      case 'getYear':
        return t.year - 1900;
      case 'getMonth':
        return t.month - 1;
      case 'getDate':
        return t.day;
      case 'getDay':
        return t.weekday % 7;
      case 'getHours':
        return t.hour;
      case 'getMinutes':
        return t.minute;
      case 'getSeconds':
        return t.second;
      case 'getMilliseconds':
        return t.millisecond;
      case 'getTimezoneOffset':
        return -t.timeZoneOffset.inMinutes;
      case 'getUTCFullYear':
        return u.year;
      case 'getUTCMonth':
        return u.month - 1;
      case 'getUTCDate':
        return u.day;
      case 'getUTCDay':
        return u.weekday % 7;
      case 'getUTCHours':
        return u.hour;
      case 'getUTCMinutes':
        return u.minute;
      case 'getUTCSeconds':
        return u.second;
      case 'getUTCMilliseconds':
        return u.millisecond;
      case 'setFullYear':
        time = _rebuild(t,
            year: a(0), month: a(1) == null ? null : a(1)! + 1, day: a(2));
      case 'setMonth':
        time = _rebuild(t, month: (a(0) ?? 0) + 1, day: a(1));
      case 'setDate':
        time = _rebuild(t, day: a(0));
      case 'setHours':
        time =
            _rebuild(t, hour: a(0), minute: a(1), second: a(2), ms: a(3));
      case 'setMinutes':
        time = _rebuild(t, minute: a(0), second: a(1), ms: a(2));
      case 'setSeconds':
        time = _rebuild(t, second: a(0), ms: a(1));
      case 'setMilliseconds':
        time = _rebuild(t, ms: a(0));
      case 'toISOString':
      case 'toJSON':
        return u.toIso8601String().replaceFirst(RegExp(r'(\.\d{3})\d*Z$'), r'$1Z');
      case 'toString':
        return toString();
      case 'toUTCString':
        return formatQtDateTime(u, "ddd, dd MMM yyyy HH:mm:ss 'GMT'");
      case 'toDateString':
        return formatQtDateTime(t, 'ddd MMM dd yyyy');
      case 'toTimeString':
        return formatQtDateTime(t, 'HH:mm:ss');
      case 'toLocaleString':
      case 'toLocaleDateString':
      case 'toLocaleTimeString':
        // Qt's form: (locale, format string | format enum).
        final format = _arg(args, 1);
        if (format is String) return formatQtDateTime(t, format);
        if (format is Map) return formatWithOptions(t, format, name);
        if (_arg(args, 0) is Map) {
          return formatWithOptions(t, _arg(args, 0) as Map, name);
        }
        final short = format is num && format == 1 || format is num && format == 2;
        return switch (name) {
          'toLocaleDateString' =>
            formatQtDateTime(t, short ? 'M/d/yy' : 'dddd, MMMM d, yyyy'),
          'toLocaleTimeString' =>
            formatQtDateTime(t, short ? 'h:mm AP' : 'h:mm:ss AP'),
          _ => formatQtDateTime(
              t, short ? 'M/d/yy h:mm AP' : 'dddd, MMMM d, yyyy h:mm:ss AP'),
        };
      default:
        throw JsError.type("Property '$name' of Date is not a function");
    }
    return valueOf();
  }

  @override
  String toString() => time == null
      ? 'Invalid Date'
      : formatQtDateTime(time!, 'ddd MMM dd yyyy HH:mm:ss');
}

DateTime? parseDate(String text) {
  final t = text.trim();
  final iso = DateTime.tryParse(t);
  if (iso != null) return iso.toLocal();
  // "Dec 25, 2026 10:00:00", "25 Dec 2026", "Fri Dec 25 2026 10:00:00".
  final m = RegExp(
          r'^(?:[A-Za-z]{3,},?\s+)?(?:([A-Za-z]{3,})\s+(\d{1,2})|(\d{1,2})\s+([A-Za-z]{3,})),?\s+(\d{4})(?:\s+(\d{1,2}):(\d{2})(?::(\d{2}))?)?')
      .firstMatch(t);
  if (m == null) return null;
  final monthName = (m[1] ?? m[4])!.toLowerCase();
  final month = kMonthNames.indexWhere(
      (name) => name.toLowerCase().startsWith(monthName.substring(0, 3)));
  if (month < 0) return null;
  return DateTime(
      int.parse(m[5]!),
      month + 1,
      int.parse((m[2] ?? m[3])!),
      int.parse(m[6] ?? '0'),
      int.parse(m[7] ?? '0'),
      int.parse(m[8] ?? '0'));
}

class _DateConstructor extends JsFunction implements JsConstructor {
  @override
  String get name => 'Date';

  @override
  Object? call(Object? thisArg, List<Object?> args) => JsDate.now().toString();

  @override
  Object? construct(List<Object?> args) {
    if (args.isEmpty) return JsDate.now();
    if (args.length == 1) {
      final a = args[0];
      if (a is JsDate) return JsDate(a.time);
      if (a is String) {
        final parsed = parseDate(a);
        return parsed == null ? JsDate.invalid() : JsDate(parsed);
      }
      final n = toNum(a);
      if (n.isNaN || n.isInfinite) return JsDate.invalid();
      return JsDate(DateTime.fromMillisecondsSinceEpoch(n.toInt()));
    }
    int a(int i, int fallback) =>
        i < args.length ? toInt(args[i], fallback) : fallback;
    return JsDate(DateTime(
        a(0, 1970), a(1, 0) + 1, a(2, 1), a(3, 0), a(4, 0), a(5, 0), a(6, 0)));
  }

  @override
  bool hasInstance(Object? value) => value is JsDate;

  @override
  Object? getMember(String name) => switch (name) {
        'now' || 'parse' || 'UTC' => _bound(this, name),
        _ => super.getMember(name),
      };

  @override
  Object? callMember(String name, List<Object?> args) {
    switch (name) {
      case 'now':
        return DateTime.now().millisecondsSinceEpoch;
      case 'parse':
        return parseDate(toStr(_arg(args, 0)))?.millisecondsSinceEpoch ??
            double.nan;
      case 'UTC':
        int a(int i, int fallback) =>
            i < args.length ? toInt(args[i], fallback) : fallback;
        return DateTime.utc(a(0, 1970), a(1, 0) + 1, a(2, 1), a(3, 0), a(4, 0),
                a(5, 0), a(6, 0))
            .millisecondsSinceEpoch;
    }
    return super.callMember(name, args);
  }
}

// ---------------------------------------------------------------------------
// Map and Set
// ---------------------------------------------------------------------------

/// A key as `Map` and `Set` compare it: numbers by value, whichever of
/// Dart's two kinds holds them.
Object? _collectionKey(Object? key) =>
    key is double && key == key.truncateToDouble() && key.isFinite
        ? key.toInt()
        : key;

class JsMap extends JsHost {
  final Map<Object?, Object?> map = {};

  @override
  Object? getMember(String name) => switch (name) {
        'size' => map.length,
        'get' ||
        'set' ||
        'has' ||
        'delete' ||
        'clear' ||
        'forEach' ||
        'keys' ||
        'values' ||
        'entries' =>
          _bound(this, name),
        _ => undefined,
      };

  @override
  Object? callMember(String name, List<Object?> args) {
    final key = _collectionKey(_arg(args, 0));
    switch (name) {
      case 'get':
        return map.containsKey(key) ? map[key] : undefined;
      case 'set':
        map[key] = _arg(args, 1);
        return this;
      case 'has':
        return map.containsKey(key);
      case 'delete':
        final had = map.containsKey(key);
        map.remove(key);
        return had;
      case 'clear':
        map.clear();
        return undefined;
      case 'forEach':
        final fn = _callback(_arg(args, 0), name);
        for (final e in Map.of(map).entries) {
          fn.call(undefined, [e.value, e.key, this]);
        }
        return undefined;
      case 'keys':
        return List<Object?>.of(map.keys);
      case 'values':
        return List<Object?>.of(map.values);
      case 'entries':
        return <Object?>[
          for (final e in map.entries) <Object?>[e.key, e.value],
        ];
    }
    throw JsError.type("Property '$name' of Map is not a function");
  }

  @override
  String toString() => '[object Map]';
}

class JsSet extends JsHost {
  final Set<Object?> set = {};

  @override
  Object? getMember(String name) => switch (name) {
        'size' => set.length,
        'add' ||
        'has' ||
        'delete' ||
        'clear' ||
        'forEach' ||
        'values' ||
        'keys' =>
          _bound(this, name),
        _ => undefined,
      };

  @override
  Object? callMember(String name, List<Object?> args) {
    final key = _collectionKey(_arg(args, 0));
    switch (name) {
      case 'add':
        set.add(key);
        return this;
      case 'has':
        return set.contains(key);
      case 'delete':
        return set.remove(key);
      case 'clear':
        set.clear();
        return undefined;
      case 'forEach':
        final fn = _callback(_arg(args, 0), name);
        for (final e in List.of(set)) {
          fn.call(undefined, [e, e, this]);
        }
        return undefined;
      case 'values':
      case 'keys':
        return List<Object?>.of(set);
    }
    throw JsError.type("Property '$name' of Set is not a function");
  }

  @override
  String toString() => '[object Set]';
}

// ---------------------------------------------------------------------------
// Globals
// ---------------------------------------------------------------------------

/// A global namespace or constructor answered by a table of functions.
class JsNamespace extends JsFunction implements JsConstructor {
  JsNamespace(this.name,
      {Map<String, Object?> members = const {},
      Object? Function(List<Object?> args)? call,
      Object? Function(List<Object?> args)? construct,
      bool Function(Object? value)? isInstance})
      : _members = members,
        _call = call,
        _construct = construct,
        _isInstance = isInstance;

  @override
  final String name;
  final Map<String, Object?> _members;
  final Object? Function(List<Object?> args)? _call;
  final Object? Function(List<Object?> args)? _construct;
  final bool Function(Object? value)? _isInstance;

  @override
  String get jsTypeOf => _call != null || _construct != null ? 'function' : 'object';

  @override
  Object? call(Object? thisArg, List<Object?> args) {
    final fn = _call ?? _construct;
    if (fn == null) throw JsError.type('$name is not a function');
    return fn(args);
  }

  @override
  Object? construct(List<Object?> args) {
    final fn = _construct ?? _call;
    if (fn == null) throw JsError.type('$name is not a constructor');
    return fn(args);
  }

  @override
  bool hasInstance(Object? value) => _isInstance?.call(value) ?? false;

  @override
  Object? getMember(String name) {
    final member = _members[name];
    if (member != null || _members.containsKey(name)) return member;
    return super.getMember(name);
  }

  @override
  Iterable<String> get memberNames => _members.keys;

  @override
  String toString() => '[object $name]';
}

NativeFunction _fn(String name, Object? Function(List<Object?> args) body) =>
    NativeFunction(name, (_, args) => body(args));

final _random = math.Random();

JsNamespace _mathNamespace() {
  NativeFunction f1(String name, num Function(num) body) =>
      _fn(name, (args) => body(toNum(_arg(args, 0))));
  num whole(num v) => v.isFinite ? v.toInt() : v;
  return JsNamespace('Math', members: {
    'PI': math.pi,
    'E': math.e,
    'LN2': math.ln2,
    'LN10': math.ln10,
    'LOG2E': math.log2e,
    'LOG10E': math.log10e,
    'SQRT2': math.sqrt2,
    'SQRT1_2': math.sqrt1_2,
    'abs': f1('abs', (v) => v.abs()),
    'floor': f1('floor', (v) => v.isFinite ? v.floor() : v),
    'ceil': f1('ceil', (v) => v.isFinite ? v.ceil() : v),
    // JavaScript rounds a half towards positive infinity.
    'round': f1('round', (v) => v.isFinite ? (v + 0.5).floor() : v),
    'trunc': f1('trunc', whole),
    'sign': f1('sign', (v) => v.isNaN ? v : v.sign),
    'sqrt': f1('sqrt', (v) => math.sqrt(v)),
    'cbrt': f1('cbrt',
        (v) => v < 0 ? -math.pow(-v, 1 / 3) : math.pow(v, 1 / 3)),
    'sin': f1('sin', (v) => math.sin(v)),
    'cos': f1('cos', (v) => math.cos(v)),
    'tan': f1('tan', (v) => math.tan(v)),
    'asin': f1('asin', (v) => math.asin(v)),
    'acos': f1('acos', (v) => math.acos(v)),
    'atan': f1('atan', (v) => math.atan(v)),
    'exp': f1('exp', (v) => math.exp(v)),
    'log': f1('log', (v) => math.log(v)),
    'log2': f1('log2', (v) => math.log(v) / math.ln2),
    'log10': f1('log10', (v) => math.log(v) / math.ln10),
    'atan2': _fn('atan2',
        (args) => math.atan2(toNum(_arg(args, 0)), toNum(_arg(args, 1)))),
    'pow': _fn(
        'pow', (args) => math.pow(toNum(_arg(args, 0)), toNum(_arg(args, 1)))),
    'hypot': _fn('hypot', (args) {
      var sum = 0.0;
      for (final a in args) {
        final n = toNum(a);
        sum += n * n;
      }
      return math.sqrt(sum);
    }),
    'random': _fn('random', (args) => _random.nextDouble()),
    'max': _fn('max', (args) {
      num result = double.negativeInfinity;
      for (final a in args) {
        final n = toNum(a);
        if (n.isNaN) return double.nan;
        if (n > result) result = n;
      }
      return result;
    }),
    'min': _fn('min', (args) {
      num result = double.infinity;
      for (final a in args) {
        final n = toNum(a);
        if (n.isNaN) return double.nan;
        if (n < result) result = n;
      }
      return result;
    }),
  });
}

/// A value as JSON, or null where it has none (`undefined`, a function).
String? jsonStringify(Object? value, {String indent = ''}) {
  final out = StringBuffer();
  bool write(Object? v, String currentIndent) {
    if (v is JsDate) v = v.callMember('toJSON', const []);
    if (v is JsHost && v is! JsFunction) {
      final toJson = v.getMember('toJSON');
      if (toJson is JsFunction) v = toJson.call(v, const []);
    }
    if (v == null) {
      out.write('null');
    } else if (v is bool) {
      out.write(v);
    } else if (v is num) {
      out.write(v.isFinite ? numToStr(v) : 'null');
    } else if (v is String) {
      out.write(jsonEncode(v));
    } else if (v is List || v is JsIndexed) {
      final items = v is List ? v : iterate(v).toList();
      if (items.isEmpty) {
        out.write('[]');
        return true;
      }
      final inner = currentIndent + indent;
      out.write('[');
      for (var i = 0; i < items.length; i++) {
        if (i > 0) out.write(',');
        if (indent.isNotEmpty) out.write('\n$inner');
        if (!write(items[i], inner)) out.write('null');
      }
      if (indent.isNotEmpty) out.write('\n$currentIndent');
      out.write(']');
    } else if (v is Map || (v is JsHost && v is! JsFunction)) {
      final keys = v is Map ? v.keys.map(toStr).toList() : keysOf(v).toList();
      final inner = currentIndent + indent;
      out.write('{');
      var first = true;
      for (final key in keys) {
        final member = v is Map ? v[key] : getMember(v, key);
        if (identical(member, undefined) || member is JsFunction) continue;
        if (!first) out.write(',');
        first = false;
        if (indent.isNotEmpty) out.write('\n$inner');
        out.write(jsonEncode(key));
        out.write(indent.isEmpty ? ':' : ': ');
        write(member, inner);
      }
      if (!first && indent.isNotEmpty) out.write('\n$currentIndent');
      out.write('}');
    } else {
      return false;
    }
    return true;
  }

  return write(value, '') ? out.toString() : null;
}

/// How `console.log` shows a value.
String inspect(Object? v) {
  if (v is String) return v;
  if (v is Map || v is List) return jsonStringify(v) ?? toStr(v);
  return toStr(v);
}

typedef ConsoleSink = void Function(String level, String message);

Map<String, Object?> _objectAssign(List<Object?> args) {
  final target = _arg(args, 0);
  for (final source in args.skip(1)) {
    if (isNullish(source)) continue;
    for (final key in keysOf(source)) {
      setMember(target, key, getIndex(source, key));
    }
  }
  return target is Map<String, Object?> ? target : <String, Object?>{};
}

/// The global scope every script runs under.
Map<String, Object?> createGlobals({ConsoleSink? console}) {
  void log(String level, List<Object?> args) {
    final message = args.map(inspect).join(' ');
    if (console != null) {
      console(level, message);
    } else {
      // ignore: avoid_print
      print(message);
    }
  }

  JsNamespace errorType(String name) => JsNamespace(name,
      call: (args) =>
          JsErrorObject(name, args.isEmpty ? '' : toStr(args[0])),
      isInstance: (v) =>
          v is JsErrorObject && (name == 'Error' || v.name == name));

  return {
    'undefined': undefined,
    'NaN': double.nan,
    'Infinity': double.infinity,
    'Math': _mathNamespace(),
    'JSON': JsNamespace('JSON', members: {
      'parse': _fn('parse', (args) {
        try {
          return toJs(jsonDecode(toStr(_arg(args, 0))));
        } on FormatException catch (e) {
          throw JsError(JsErrorObject('SyntaxError', 'JSON.parse: ${e.message}'));
        }
      }),
      'stringify': _fn('stringify', (args) {
        final space = _arg(args, 2);
        final indent = space is num
            ? ' ' * space.toInt().clamp(0, 10)
            : (space is String ? space : '');
        return jsonStringify(_arg(args, 0), indent: indent) ?? undefined;
      }),
    }),
    'Object': JsNamespace('Object',
        call: (args) => isNullish(_arg(args, 0)) ? <String, Object?>{} : args[0],
        isInstance: (v) => v is Map || v is List || v is JsHost,
        members: {
          'keys': _fn('keys', (args) => <Object?>[...keysOf(_arg(args, 0))]),
          'values': _fn('values', (args) {
            final o = _arg(args, 0);
            return <Object?>[for (final k in keysOf(o)) getIndex(o, k)];
          }),
          'entries': _fn('entries', (args) {
            final o = _arg(args, 0);
            return <Object?>[
              for (final k in keysOf(o)) <Object?>[k, getIndex(o, k)],
            ];
          }),
          'assign': _fn('assign', (args) {
            _objectAssign(args);
            return _arg(args, 0);
          }),
          'fromEntries': _fn('fromEntries', (args) {
            final out = <String, Object?>{};
            for (final entry in iterate(_arg(args, 0))) {
              out[toKey(getIndex(entry, 0))] = getIndex(entry, 1);
            }
            return out;
          }),
          'freeze': _fn('freeze', (args) => _arg(args, 0)),
          'seal': _fn('seal', (args) => _arg(args, 0)),
          'isFrozen': _fn('isFrozen', (args) => false),
          'create': _fn('create', (args) {
            final proto = _arg(args, 0);
            return proto is Map
                ? <String, Object?>{
                    for (final e in proto.entries) toStr(e.key): e.value,
                  }
                : <String, Object?>{};
          }),
          'getOwnPropertyNames': _fn('getOwnPropertyNames',
              (args) => <Object?>[...keysOf(_arg(args, 0))]),
          'defineProperty': _fn('defineProperty', (args) {
            final descriptor = _arg(args, 2);
            if (descriptor is Map && descriptor.containsKey('value')) {
              setMember(_arg(args, 0), toKey(_arg(args, 1)), descriptor['value']);
            }
            return _arg(args, 0);
          }),
        }),
    'Array': JsNamespace('Array',
        call: (args) {
          if (args.length == 1 && args[0] is num) {
            return List<Object?>.filled(toInt(args[0]).clamp(0, 1 << 24), undefined,
                growable: true);
          }
          return List<Object?>.of(args);
        },
        isInstance: (v) => v is List,
        members: {
          'isArray': _fn('isArray', (args) => _arg(args, 0) is List),
          'of': _fn('of', (args) => List<Object?>.of(args)),
          'from': _fn('from', (args) {
            final source = _arg(args, 0);
            final List<Object?> items;
            if (source is Map && source['length'] is num) {
              items = List<Object?>.generate(
                  toInt(source['length']), (i) => source['$i'] ?? undefined);
            } else if (isNullish(source)) {
              items = [];
            } else {
              items = List<Object?>.of(iterate(source));
            }
            final fn = _arg(args, 1);
            if (fn is JsFunction) {
              return <Object?>[
                for (var i = 0; i < items.length; i++)
                  fn.call(undefined, [items[i], i]),
              ];
            }
            return items;
          }),
        }),
    'String': JsNamespace('String',
        call: (args) => args.isEmpty ? '' : toStr(args[0]),
        isInstance: (v) => false,
        members: {
          'fromCharCode': _fn('fromCharCode',
              (args) => String.fromCharCodes(args.map((a) => toInt(a) & 0xffff))),
          'fromCodePoint': _fn('fromCodePoint',
              (args) => String.fromCharCodes(args.map((a) => toInt(a)))),
        }),
    'Number': JsNamespace('Number',
        call: (args) => args.isEmpty ? 0 : toNum(args[0]),
        isInstance: (v) => false,
        members: {
          'MAX_SAFE_INTEGER': 9007199254740991,
          'MIN_SAFE_INTEGER': -9007199254740991,
          'MAX_VALUE': double.maxFinite,
          'MIN_VALUE': double.minPositive,
          'EPSILON': 2.220446049250313e-16,
          'POSITIVE_INFINITY': double.infinity,
          'NEGATIVE_INFINITY': double.negativeInfinity,
          'NaN': double.nan,
          'isInteger': _fn('isInteger', (args) {
            final v = _arg(args, 0);
            return v is num && v.isFinite && v == v.truncate();
          }),
          'isSafeInteger': _fn('isSafeInteger', (args) {
            final v = _arg(args, 0);
            return v is num &&
                v.isFinite &&
                v == v.truncate() &&
                v.abs() <= 9007199254740991;
          }),
          'isFinite': _fn('isFinite', (args) {
            final v = _arg(args, 0);
            return v is num && v.isFinite;
          }),
          'isNaN': _fn('isNaN', (args) {
            final v = _arg(args, 0);
            return v is num && v.isNaN;
          }),
          'parseFloat': _fn('parseFloat', (args) => _parseFloat(args)),
          'parseInt': _fn('parseInt', (args) => _parseInt(args)),
        }),
    'Boolean': JsNamespace('Boolean',
        call: (args) => toBool(_arg(args, 0)), isInstance: (v) => false),
    'Date': _DateConstructor(),
    'RegExp': JsNamespace('RegExp',
        call: (args) {
          final pattern = _arg(args, 0);
          final flags = _arg(args, 1);
          if (pattern is JsRegExp) {
            return JsRegExp(pattern.source,
                identical(flags, undefined) ? pattern.flags : toStr(flags));
          }
          return JsRegExp(identical(pattern, undefined) ? '(?:)' : toStr(pattern),
              identical(flags, undefined) ? '' : toStr(flags));
        },
        isInstance: (v) => v is JsRegExp),
    'Map': JsNamespace('Map',
        construct: (args) {
          final map = JsMap();
          final source = _arg(args, 0);
          if (!isNullish(source)) {
            for (final entry in iterate(source)) {
              map.map[_collectionKey(getIndex(entry, 0))] = getIndex(entry, 1);
            }
          }
          return map;
        },
        isInstance: (v) => v is JsMap),
    'Set': JsNamespace('Set',
        construct: (args) {
          final set = JsSet();
          final source = _arg(args, 0);
          if (!isNullish(source)) {
            set.set.addAll(iterate(source).map(_collectionKey));
          }
          return set;
        },
        isInstance: (v) => v is JsSet),
    'Error': errorType('Error'),
    'TypeError': errorType('TypeError'),
    'RangeError': errorType('RangeError'),
    'ReferenceError': errorType('ReferenceError'),
    'SyntaxError': errorType('SyntaxError'),
    'EvalError': errorType('EvalError'),
    'parseInt': _fn('parseInt', _parseInt),
    'parseFloat': _fn('parseFloat', _parseFloat),
    'isNaN': _fn('isNaN', (args) => toNum(_arg(args, 0)).isNaN),
    'isFinite': _fn('isFinite', (args) => toNum(_arg(args, 0)).isFinite),
    'encodeURIComponent': _fn('encodeURIComponent',
        (args) => Uri.encodeComponent(toStr(_arg(args, 0)))),
    'decodeURIComponent': _fn('decodeURIComponent', (args) {
      try {
        return Uri.decodeComponent(toStr(_arg(args, 0)));
      } on ArgumentError {
        throw JsError(JsErrorObject('URIError', 'URI malformed'));
      }
    }),
    'encodeURI': _fn('encodeURI', (args) => Uri.encodeFull(toStr(_arg(args, 0)))),
    'decodeURI': _fn('decodeURI', (args) => Uri.decodeFull(toStr(_arg(args, 0)))),
    'console': JsNamespace('console', members: {
      for (final level in const ['log', 'debug', 'info', 'warn', 'error', 'trace'])
        level: _fn(level, (args) {
          log(level, args);
          return undefined;
        }),
      'assert': _fn('assert', (args) {
        if (!toBool(_arg(args, 0))) log('error', ['Assertion failed', ...args.skip(1)]);
        return undefined;
      }),
      'time': _fn('time', (args) => undefined),
      'timeEnd': _fn('timeEnd', (args) => undefined),
    }),
  };
}

Object? _parseInt(List<Object?> args) {
  var text = toStr(_arg(args, 0)).trim();
  var radix = args.length > 1 && !identical(args[1], undefined) ? toInt(args[1]) : 10;
  var sign = 1;
  if (text.startsWith('-')) {
    sign = -1;
    text = text.substring(1);
  } else if (text.startsWith('+')) {
    text = text.substring(1);
  }
  if ((radix == 16 || args.length < 2 || radix == 0) &&
      (text.startsWith('0x') || text.startsWith('0X'))) {
    text = text.substring(2);
    radix = 16;
  }
  if (radix == 0) radix = 10;
  if (radix < 2 || radix > 36) return double.nan;
  var end = 0;
  while (end < text.length) {
    final digit = int.tryParse(text[end], radix: radix);
    if (digit == null) break;
    end++;
  }
  if (end == 0) return double.nan;
  final value = int.tryParse(text.substring(0, end), radix: radix);
  if (value == null) {
    return sign * double.parse(text.substring(0, end));
  }
  return sign * value;
}

Object? _parseFloat(List<Object?> args) {
  final text = toStr(_arg(args, 0)).trim();
  final m = RegExp(r'^[+-]?(?:Infinity|(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?)')
      .firstMatch(text);
  if (m == null) return double.nan;
  final s = m[0]!;
  if (s.endsWith('Infinity')) {
    return s.startsWith('-') ? double.negativeInfinity : double.infinity;
  }
  return int.tryParse(s) ?? double.tryParse(s) ?? double.nan;
}
