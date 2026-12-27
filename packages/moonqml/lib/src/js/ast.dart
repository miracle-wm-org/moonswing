/// The JavaScript syntax tree, which is also the interpreter: every node
/// evaluates itself.
///
/// A tree walker rather than a compiler, because what it runs is small — a
/// binding is an expression, a handler a few statements — and is run from a
/// reactive engine that already decides *when*. Control flow is a returned
/// [Completion], never an exception; only a JavaScript `throw` is one
/// ([JsError]).
library;

import 'builtins.dart';
import 'values.dart';

/// What a name resolves through between a script's own variables and the
/// globals: a QML scope.
abstract class ScopeResolver {
  /// The value, or [notFound].
  Object? lookup(String name);

  /// Whether the name was this scope's to assign.
  bool assign(String name, Object? value);
}

const Object notFound = _NotFound();

class _NotFound {
  const _NotFound();
}

class Env {
  Env(this.parent);

  final Env? parent;
  Map<String, Object?>? vars;
  bool isFunction = false;
  bool hasThis = false;
  Object? thisVal;
  ScopeResolver? resolver;

  void declare(String name, Object? value) => (vars ??= {})[name] = value;

  Env get functionEnv {
    var e = this;
    while (!e.isFunction && e.parent != null) {
      e = e.parent!;
    }
    return e;
  }

  Object? lookup(String name) {
    for (Env? e = this; e != null; e = e.parent) {
      final vars = e.vars;
      if (vars != null) {
        final value = vars[name];
        if (value != null || vars.containsKey(name)) return value;
      }
      final resolver = e.resolver;
      if (resolver != null) {
        final value = resolver.lookup(name);
        if (!identical(value, notFound)) return value;
      }
    }
    return notFound;
  }

  bool assign(String name, Object? value) {
    for (Env? e = this; e != null; e = e.parent) {
      final vars = e.vars;
      if (vars != null && vars.containsKey(name)) {
        vars[name] = value;
        return true;
      }
      final resolver = e.resolver;
      if (resolver != null && resolver.assign(name, value)) return true;
    }
    return false;
  }

  /// `this`: the nearest function's, and past a function called with none,
  /// the scope's own.
  Object? get thisValue {
    for (Env? e = this; e != null; e = e.parent) {
      if (e.hasThis && !isNullish(e.thisVal)) return e.thisVal;
    }
    return undefined;
  }
}

class Completion {
  const Completion(this.kind, [this.value, this.label]);
  final int kind;
  final Object? value;
  final String? label;

  static const int kBreak = 1, kContinue = 2, kReturn = 3;
  static const Completion brk = Completion(kBreak);
  static const Completion cont = Completion(kContinue);
}

/// The value of the last expression statement run: what a QML binding written
/// as a block without a `return` evaluates to.
Object? completionValue = undefined;

abstract class Node {
  int line = 0;
}

abstract class Expr extends Node {
  Object? eval(Env env);
}

abstract class Stmt extends Node {
  Completion? exec(Env env);

  /// The names this statement declares with `var`, for hoisting.
  void collectVars(List<String> out) {}
}

/// Marks the short-circuit of an optional chain on its way out.
const Object _chainBreak = _NotFound();

// ---------------------------------------------------------------------------
// Expressions
// ---------------------------------------------------------------------------

class Literal extends Expr {
  Literal(this.value);
  final Object? value;

  @override
  Object? eval(Env env) => value;
}

class Identifier extends Expr {
  Identifier(this.name);
  final String name;

  @override
  Object? eval(Env env) {
    final value = env.lookup(name);
    if (identical(value, notFound)) {
      throw JsError.reference('$name is not defined')..line = line;
    }
    return value;
  }

  void assign(Env env, Object? value) {
    if (!env.assign(name, value)) {
      throw JsError.reference('$name is not defined')..line = line;
    }
  }
}

class ThisExpr extends Expr {
  @override
  Object? eval(Env env) => env.thisValue;
}

class Spread extends Expr {
  Spread(this.argument);
  final Expr argument;

  @override
  Object? eval(Env env) => argument.eval(env);
}

class ArrayLit extends Expr {
  ArrayLit(this.elements);
  final List<Expr?> elements;

  @override
  Object? eval(Env env) {
    final out = <Object?>[];
    for (final element in elements) {
      if (element == null) {
        out.add(undefined);
      } else if (element is Spread) {
        out.addAll(iterate(element.argument.eval(env)));
      } else {
        out.add(element.eval(env));
      }
    }
    return out;
  }
}

class ObjectProp {
  ObjectProp(this.key, this.value,
      {this.computed, this.spread = false, this.shorthand = false});
  final String? key;
  final Expr? computed;
  final Expr value;
  final bool spread;
  final bool shorthand;
}

class ObjectLit extends Expr {
  ObjectLit(this.props);
  final List<ObjectProp> props;

  @override
  Object? eval(Env env) {
    final out = <String, Object?>{};
    for (final prop in props) {
      if (prop.spread) {
        final source = prop.value.eval(env);
        if (source is Map) {
          for (final e in source.entries) {
            out[toStr(e.key)] = e.value;
          }
        } else if (!isNullish(source)) {
          for (final key in keysOf(source)) {
            out[key] = getIndex(source, key);
          }
        }
      } else {
        final key = prop.computed != null
            ? toKey(prop.computed!.eval(env))
            : prop.key!;
        out[key] = prop.value.eval(env);
      }
    }
    return out;
  }
}

class TemplateLit extends Expr {
  TemplateLit(this.strings, this.expressions);
  final List<String> strings;
  final List<Expr> expressions;

  @override
  Object? eval(Env env) {
    final out = StringBuffer(strings[0]);
    for (var i = 0; i < expressions.length; i++) {
      out.write(toStr(expressions[i].eval(env)));
      out.write(strings[i + 1]);
    }
    return out.toString();
  }
}

class RegexLit extends Expr {
  RegexLit(this.pattern, this.flags);
  final String pattern;
  final String flags;

  @override
  Object? eval(Env env) => JsRegExp(pattern, flags);
}

class Param {
  Param(this.target, {this.defaultValue, this.rest = false});
  final Expr target;
  final Expr? defaultValue;
  final bool rest;
}

class FunctionNode {
  FunctionNode({
    required this.name,
    required this.params,
    this.body,
    this.exprBody,
    this.isArrow = false,
    this.line = 0,
  }) : simpleParams = params.every((p) =>
            p.target is Identifier && p.defaultValue == null && !p.rest);

  final String name;
  final List<Param> params;
  final List<Stmt>? body;
  final Expr? exprBody;
  final bool isArrow;
  final bool simpleParams;
  final int line;
  bool usesArguments = false;

  List<String>? _hoisted;
  List<String> get hoisted {
    var hoisted = _hoisted;
    if (hoisted == null) {
      hoisted = <String>[];
      for (final stmt in body ?? const <Stmt>[]) {
        stmt.collectVars(hoisted);
      }
      _hoisted = hoisted;
    }
    return hoisted;
  }

  List<FunctionDecl>? _functions;
  List<FunctionDecl> get functions =>
      _functions ??= [...?body?.whereType<FunctionDecl>()];
}

class FunctionExpr extends Expr {
  FunctionExpr(this.node);
  final FunctionNode node;

  @override
  Object? eval(Env env) => JsClosure(node, env);
}

int _callDepth = 0;
const int _maxCallDepth = 400;

class JsClosure extends JsFunction {
  JsClosure(this.node, this.env);
  final FunctionNode node;
  final Env env;

  @override
  String get name => node.name;

  @override
  Object? call(Object? thisArg, List<Object?> args) {
    if (++_callDepth > _maxCallDepth) {
      _callDepth--;
      throw JsError.range('Maximum call stack size exceeded');
    }
    try {
      final e = Env(env)..isFunction = true;
      if (!node.isArrow) {
        e.hasThis = true;
        e.thisVal = thisArg;
      }
      final params = node.params;
      if (node.simpleParams) {
        final vars = e.vars = <String, Object?>{};
        for (var i = 0; i < params.length; i++) {
          vars[(params[i].target as Identifier).name] =
              i < args.length ? args[i] : undefined;
        }
      } else {
        e.vars = <String, Object?>{};
        for (var i = 0; i < params.length; i++) {
          final param = params[i];
          if (param.rest) {
            bindPattern(param.target,
                i < args.length ? args.sublist(i) : <Object?>[], e, e);
            break;
          }
          var value = i < args.length ? args[i] : undefined;
          if (identical(value, undefined) && param.defaultValue != null) {
            value = param.defaultValue!.eval(e);
          }
          bindPattern(param.target, value, e, e);
        }
      }
      if (node.usesArguments && !node.isArrow) e.vars!['arguments'] = args;
      final exprBody = node.exprBody;
      if (exprBody != null) return exprBody.eval(e);
      final vars = e.vars!;
      for (final name in node.hoisted) {
        if (!vars.containsKey(name)) vars[name] = undefined;
      }
      for (final fn in node.functions) {
        vars[fn.node.name] = JsClosure(fn.node, e);
      }
      final completion = execStatements(node.body!, e);
      if (completion != null && completion.kind == Completion.kReturn) {
        return completion.value;
      }
      return undefined;
    } finally {
      _callDepth--;
    }
  }
}

/// Binds [value] to a pattern: a name, or an array or object of them.
/// [declareIn] is where a name is declared; null assigns to existing ones.
void bindPattern(Expr pattern, Object? value, Env env, Env? declareIn) {
  if (pattern is Identifier) {
    if (declareIn != null) {
      declareIn.declare(pattern.name, value);
    } else {
      pattern.assign(env, value);
    }
  } else if (pattern is Assign && pattern.op == '=') {
    if (identical(value, undefined)) value = pattern.value.eval(env);
    bindPattern(pattern.target, value, env, declareIn);
  } else if (pattern is ArrayLit) {
    final items = iterate(value).toList();
    for (var i = 0; i < pattern.elements.length; i++) {
      final element = pattern.elements[i];
      if (element == null) continue;
      if (element is Spread) {
        bindPattern(element.argument,
            i < items.length ? items.sublist(i) : <Object?>[], env, declareIn);
        break;
      }
      bindPattern(
          element, i < items.length ? items[i] : undefined, env, declareIn);
    }
  } else if (pattern is ObjectLit) {
    if (isNullish(value)) {
      throw JsError.type('Cannot destructure ${toStr(value)}');
    }
    final used = <String>{};
    for (final prop in pattern.props) {
      if (prop.spread) {
        final rest = <String, Object?>{};
        for (final key in keysOf(value)) {
          if (!used.contains(key)) rest[key] = getIndex(value, key);
        }
        bindPattern(prop.value, rest, env, declareIn);
      } else {
        final key = prop.computed != null
            ? toKey(prop.computed!.eval(env))
            : prop.key!;
        used.add(key);
        bindPattern(prop.value, getMember(value, key), env, declareIn);
      }
    }
  } else if (pattern is Member && declareIn == null) {
    setMember(pattern.object.eval(env), pattern.name, value);
  } else if (pattern is Index && declareIn == null) {
    setIndex(pattern.object.eval(env), pattern.index.eval(env), value);
  } else {
    throw JsError(JsErrorObject('SyntaxError', 'Invalid assignment target'))
      ..line = pattern.line;
  }
}

class Unary extends Expr {
  Unary(this.op, this.argument);
  final String op;
  final Expr argument;

  @override
  Object? eval(Env env) {
    switch (op) {
      case '!':
        return !toBool(argument.eval(env));
      case '-':
        return -toNum(argument.eval(env));
      case '+':
        return toNum(argument.eval(env));
      case '~':
        return ~toInt32(argument.eval(env));
      case 'typeof':
        final arg = argument;
        if (arg is Identifier) {
          final value = env.lookup(arg.name);
          return identical(value, notFound) ? 'undefined' : typeOf(value);
        }
        return typeOf(arg.eval(env));
      case 'void':
        argument.eval(env);
        return undefined;
      case 'delete':
        final arg = argument;
        if (arg is Member) {
          return deleteMember(arg.object.eval(env), arg.name);
        }
        if (arg is Index) {
          return deleteMember(arg.object.eval(env), arg.index.eval(env));
        }
        return true;
    }
    throw JsError.plain('Unknown operator $op');
  }
}

class Update extends Expr {
  Update(this.op, this.prefix, this.target);
  final String op;
  final bool prefix;
  final Expr target;

  @override
  Object? eval(Env env) {
    final delta = op == '++' ? 1 : -1;
    final target = this.target;
    num old;
    if (target is Identifier) {
      old = toNum(target.eval(env));
      target.assign(env, old + delta);
    } else if (target is Member) {
      final object = target.object.eval(env);
      old = toNum(getMember(object, target.name));
      setMember(object, target.name, old + delta);
    } else if (target is Index) {
      final object = target.object.eval(env);
      final key = target.index.eval(env);
      old = toNum(getIndex(object, key));
      setIndex(object, key, old + delta);
    } else {
      throw JsError(JsErrorObject('SyntaxError', 'Invalid update target'))
        ..line = line;
    }
    return prefix ? old + delta : old;
  }
}

Object? binaryOp(String op, Object? a, Object? b) {
  switch (op) {
    case '+':
      return jsAdd(a, b);
    case '-':
      return toNum(a) - toNum(b);
    case '*':
      return toNum(a) * toNum(b);
    case '/':
      final x = toNum(a), y = toNum(b);
      // Dart throws on an integer division by zero where it would be `~/`;
      // `/` is always a double's, and 0/0 is NaN as JavaScript has it.
      final result = x / y;
      if (x is int && y is int && y != 0 && x % y == 0) return x ~/ y;
      return result;
    case '%':
      final x = toNum(a), y = toNum(b);
      if (y == 0) return double.nan;
      return x.remainder(y);
    case '**':
      return _pow(toNum(a), toNum(b));
    case '==':
      return looseEquals(a, b);
    case '!=':
      return !looseEquals(a, b);
    case '===':
      return strictEquals(a, b);
    case '!==':
      return !strictEquals(a, b);
    case '<':
      return jsLess(a, b) ?? false;
    case '>':
      return jsLess(b, a) ?? false;
    case '<=':
      final r = jsLess(b, a);
      return r == null ? false : !r;
    case '>=':
      final r = jsLess(a, b);
      return r == null ? false : !r;
    case '&':
      return toInt32(a) & toInt32(b);
    case '|':
      return toInt32(a) | toInt32(b);
    case '^':
      return toInt32(a) ^ toInt32(b);
    case '<<':
      return (toInt32(a) << (toUint32(b) & 31)).toSigned(32);
    case '>>':
      return toInt32(a) >> (toUint32(b) & 31);
    case '>>>':
      return toUint32(a) >> (toUint32(b) & 31);
    case 'instanceof':
      return instanceOf(a, b);
    case 'in':
      return hasProperty(b, a);
  }
  throw JsError.plain('Unknown operator $op');
}

num _pow(num a, num b) {
  if (a is int && b is int && b >= 0) {
    var result = 1;
    var overflow = false;
    for (var i = 0; i < b; i++) {
      final next = result * a;
      if (a != 0 && next ~/ a != result) {
        overflow = true;
        break;
      }
      result = next;
    }
    if (!overflow) return result;
  }
  return mathPow(a, b);
}

class Binary extends Expr {
  Binary(this.op, this.left, this.right);
  final String op;
  final Expr left;
  final Expr right;

  @override
  Object? eval(Env env) => binaryOp(op, left.eval(env), right.eval(env));
}

class Logical extends Expr {
  Logical(this.op, this.left, this.right);
  final String op;
  final Expr left;
  final Expr right;

  @override
  Object? eval(Env env) {
    final l = left.eval(env);
    switch (op) {
      case '&&':
        return toBool(l) ? right.eval(env) : l;
      case '||':
        return toBool(l) ? l : right.eval(env);
      default:
        return isNullish(l) ? right.eval(env) : l;
    }
  }
}

class Conditional extends Expr {
  Conditional(this.test, this.consequent, this.alternate);
  final Expr test;
  final Expr consequent;
  final Expr alternate;

  @override
  Object? eval(Env env) =>
      toBool(test.eval(env)) ? consequent.eval(env) : alternate.eval(env);
}

class Assign extends Expr {
  Assign(this.op, this.target, this.value);
  final String op;
  final Expr target;
  final Expr value;

  Object? _combine(Object? Function() current, Env env) {
    switch (op) {
      case '=':
        return value.eval(env);
      case '&&=':
        final c = current();
        return toBool(c) ? value.eval(env) : _keep(c);
      case '||=':
        final c = current();
        return toBool(c) ? _keep(c) : value.eval(env);
      case '??=':
        final c = current();
        return isNullish(c) ? value.eval(env) : _keep(c);
      default:
        final c = current();
        return binaryOp(op.substring(0, op.length - 1), c, value.eval(env));
    }
  }

  /// A logical assignment that short-circuits assigns nothing.
  Object? _keep(Object? current) => _Kept(current);

  @override
  Object? eval(Env env) {
    final target = this.target;
    if (target is Identifier) {
      final v = _combine(() => target.eval(env), env);
      if (v is _Kept) return v.value;
      target.assign(env, v);
      return v;
    }
    if (target is Member) {
      final object = target.object.eval(env);
      final v = _combine(() => getMember(object, target.name), env);
      if (v is _Kept) return v.value;
      setMember(object, target.name, v);
      return v;
    }
    if (target is Index) {
      final object = target.object.eval(env);
      final key = target.index.eval(env);
      final v = _combine(() => getIndex(object, key), env);
      if (v is _Kept) return v.value;
      setIndex(object, key, v);
      return v;
    }
    if (op == '=' && (target is ArrayLit || target is ObjectLit)) {
      final v = value.eval(env);
      bindPattern(target, v, env, null);
      return v;
    }
    throw JsError(JsErrorObject('SyntaxError', 'Invalid assignment target'))
      ..line = line;
  }
}

class _Kept {
  _Kept(this.value);
  final Object? value;
}

class Member extends Expr {
  Member(this.object, this.name, {this.optional = false});
  final Expr object;
  final String name;
  final bool optional;

  @override
  Object? eval(Env env) {
    final o = object.eval(env);
    if (identical(o, _chainBreak)) return o;
    if (optional && isNullish(o)) return _chainBreak;
    if (isNullish(o)) {
      throw JsError.type(
          "Cannot read property '$name' of ${toStr(o)}")
        ..line = line;
    }
    return getMember(o, name);
  }
}

class Index extends Expr {
  Index(this.object, this.index, {this.optional = false});
  final Expr object;
  final Expr index;
  final bool optional;

  @override
  Object? eval(Env env) {
    final o = object.eval(env);
    if (identical(o, _chainBreak)) return o;
    if (optional && isNullish(o)) return _chainBreak;
    final key = index.eval(env);
    if (isNullish(o)) {
      throw JsError.type(
          "Cannot read property '${toStr(key)}' of ${toStr(o)}")
        ..line = line;
    }
    return getIndex(o, key);
  }
}

List<Object?> evalArguments(List<Expr> args, Env env) {
  if (args.isEmpty) return const [];
  final out = <Object?>[];
  for (final arg in args) {
    if (arg is Spread) {
      out.addAll(iterate(arg.argument.eval(env)));
    } else {
      out.add(arg.eval(env));
    }
  }
  return out;
}

class Call extends Expr {
  Call(this.callee, this.args, {this.optional = false});
  final Expr callee;
  final List<Expr> args;
  final bool optional;

  @override
  Object? eval(Env env) {
    final callee = this.callee;
    if (callee is Member) {
      final o = callee.object.eval(env);
      if (identical(o, _chainBreak)) return o;
      if (isNullish(o)) {
        if (callee.optional) return _chainBreak;
        throw JsError.type(
            "Cannot call method '${callee.name}' of ${toStr(o)}")
          ..line = line;
      }
      if (optional) {
        final fn = getMember(o, callee.name);
        if (isNullish(fn)) return _chainBreak;
        return callFunction(fn, o, evalArguments(args, env), callee.name);
      }
      try {
        return callMember(o, callee.name, evalArguments(args, env));
      } on JsError catch (e) {
        e.line ??= line;
        rethrow;
      }
    }
    if (callee is Index) {
      final o = callee.object.eval(env);
      if (identical(o, _chainBreak)) return o;
      if (isNullish(o)) {
        if (callee.optional) return _chainBreak;
        throw JsError.type('Cannot call a method of ${toStr(o)}')..line = line;
      }
      final key = callee.index.eval(env);
      final fn = getIndex(o, key);
      if (optional && isNullish(fn)) return _chainBreak;
      return callFunction(fn, o, evalArguments(args, env), toStr(key));
    }
    final fn = callee.eval(env);
    if (identical(fn, _chainBreak)) return fn;
    if (optional && isNullish(fn)) return _chainBreak;
    if (fn is! JsFunction) {
      final what = callee is Identifier ? callee.name : 'expression';
      throw JsError.type('$what is not a function')..line = line;
    }
    return fn.call(undefined, evalArguments(args, env));
  }
}

class NewExpr extends Expr {
  NewExpr(this.callee, this.args);
  final Expr callee;
  final List<Expr> args;

  @override
  Object? eval(Env env) {
    final ctor = callee.eval(env);
    final arguments = evalArguments(args, env);
    if (ctor is JsConstructor) return ctor.construct(arguments);
    if (ctor is JsFunction) return ctor.construct(arguments);
    throw JsError.type('${toStr(ctor)} is not a constructor')..line = line;
  }
}

class OptionalChain extends Expr {
  OptionalChain(this.expression);
  final Expr expression;

  @override
  Object? eval(Env env) {
    final value = expression.eval(env);
    return identical(value, _chainBreak) ? undefined : value;
  }
}

class Sequence extends Expr {
  Sequence(this.expressions);
  final List<Expr> expressions;

  @override
  Object? eval(Env env) {
    Object? value = undefined;
    for (final e in expressions) {
      value = e.eval(env);
    }
    return value;
  }
}

// ---------------------------------------------------------------------------
// Statements
// ---------------------------------------------------------------------------

Completion? execStatements(List<Stmt> statements, Env env) {
  for (final statement in statements) {
    try {
      final completion = statement.exec(env);
      if (completion != null) return completion;
    } on JsError catch (e) {
      e.line ??= statement.line;
      rethrow;
    }
  }
  return null;
}

class ExprStmt extends Stmt {
  ExprStmt(this.expression);
  final Expr expression;

  @override
  Completion? exec(Env env) {
    completionValue = expression.eval(env);
    return null;
  }
}

class VarDeclarator {
  VarDeclarator(this.target, this.init);
  final Expr target;
  final Expr? init;
}

class VarDecl extends Stmt {
  VarDecl(this.kind, this.declarations);
  final String kind;
  final List<VarDeclarator> declarations;

  @override
  Completion? exec(Env env) {
    final scope = kind == 'var' ? env.functionEnv : env;
    for (final d in declarations) {
      if (d.init == null) {
        final target = d.target;
        if (kind == 'var' &&
            target is Identifier &&
            (scope.vars?.containsKey(target.name) ?? false)) {
          continue;
        }
        bindPattern(d.target, undefined, env, scope);
      } else {
        bindPattern(d.target, d.init!.eval(env), env, scope);
      }
    }
    return null;
  }

  @override
  void collectVars(List<String> out) {
    if (kind != 'var') return;
    for (final d in declarations) {
      _patternNames(d.target, out);
    }
  }
}

void _patternNames(Expr pattern, List<String> out) {
  if (pattern is Identifier) {
    out.add(pattern.name);
  } else if (pattern is Assign) {
    _patternNames(pattern.target, out);
  } else if (pattern is Spread) {
    _patternNames(pattern.argument, out);
  } else if (pattern is ArrayLit) {
    for (final e in pattern.elements) {
      if (e != null) _patternNames(e, out);
    }
  } else if (pattern is ObjectLit) {
    for (final p in pattern.props) {
      _patternNames(p.value, out);
    }
  }
}

class FunctionDecl extends Stmt {
  FunctionDecl(this.node);
  final FunctionNode node;

  /// Declared when its block is entered, not when reached.
  @override
  Completion? exec(Env env) => null;
}

class Block extends Stmt {
  Block(this.body)
      : _functions = [...body.whereType<FunctionDecl>()],
        _scoped = body.any((s) =>
            s is FunctionDecl || (s is VarDecl && s.kind != 'var'));
  final List<Stmt> body;
  final List<FunctionDecl> _functions;
  final bool _scoped;

  @override
  Completion? exec(Env env) {
    if (_scoped) {
      env = Env(env);
      for (final fn in _functions) {
        env.declare(fn.node.name, JsClosure(fn.node, env));
      }
    }
    return execStatements(body, env);
  }

  @override
  void collectVars(List<String> out) {
    for (final s in body) {
      s.collectVars(out);
    }
  }
}

class EmptyStmt extends Stmt {
  @override
  Completion? exec(Env env) => null;
}

class IfStmt extends Stmt {
  IfStmt(this.test, this.consequent, this.alternate);
  final Expr test;
  final Stmt consequent;
  final Stmt? alternate;

  @override
  Completion? exec(Env env) {
    if (toBool(test.eval(env))) return consequent.exec(env);
    return alternate?.exec(env);
  }

  @override
  void collectVars(List<String> out) {
    consequent.collectVars(out);
    alternate?.collectVars(out);
  }
}

abstract class LoopStmt extends Stmt {
  String? label;

  /// What a body's completion means for the loop: null to go on, [_exit] to
  /// leave it normally, or the completion to pass up.
  Completion? after(Completion? c) {
    if (c == null) return null;
    if (c.kind == Completion.kBreak) {
      return c.label == null || c.label == label ? _exit : c;
    }
    if (c.kind == Completion.kContinue) {
      return c.label == null || c.label == label ? null : c;
    }
    return c;
  }

  static const Completion _exit = Completion(0);
}

class ForStmt extends LoopStmt {
  ForStmt(this.init, this.test, this.update, this.body);
  final Stmt? init;
  final Expr? test;
  final Expr? update;
  final Stmt body;

  @override
  Completion? exec(Env env) {
    final init = this.init;
    final perIteration = init is VarDecl && init.kind != 'var';
    var scope = perIteration ? Env(env) : env;
    init?.exec(scope);
    while (true) {
      if (test != null && !toBool(test!.eval(scope))) break;
      final c = after(body.exec(scope));
      if (c != null) return identical(c, LoopStmt._exit) ? null : c;
      if (perIteration) {
        // A closure made in the body keeps this iteration's variables.
        final next = Env(env)..vars = Map.of(scope.vars ?? const {});
        scope = next;
      }
      update?.eval(scope);
    }
    return null;
  }

  @override
  void collectVars(List<String> out) {
    init?.collectVars(out);
    body.collectVars(out);
  }
}

class ForInStmt extends LoopStmt {
  ForInStmt(this.kind, this.target, this.iterable, this.body,
      {required this.isOf});

  /// `var`, `let`, `const`, or null for an existing target.
  final String? kind;
  final Expr target;
  final Expr iterable;
  final Stmt body;
  final bool isOf;

  @override
  Completion? exec(Env env) {
    final source = iterable.eval(env);
    final Iterable<Object?> items;
    if (isOf) {
      items = iterate(source);
    } else {
      items = isNullish(source) ? const [] : keysOf(source).toList();
    }
    for (final item in List<Object?>.of(items)) {
      Env scope = env;
      if (kind == null) {
        bindPattern(target, item, env, null);
      } else if (kind == 'var') {
        bindPattern(target, item, env, env.functionEnv);
      } else {
        scope = Env(env);
        bindPattern(target, item, scope, scope);
      }
      final c = after(body.exec(scope));
      if (c != null) return identical(c, LoopStmt._exit) ? null : c;
    }
    return null;
  }

  @override
  void collectVars(List<String> out) {
    if (kind == 'var') _patternNames(target, out);
    body.collectVars(out);
  }
}

class WhileStmt extends LoopStmt {
  WhileStmt(this.test, this.body, {this.doWhile = false});
  final Expr test;
  final Stmt body;
  final bool doWhile;

  @override
  Completion? exec(Env env) {
    if (doWhile) {
      do {
        final c = after(body.exec(env));
        if (c != null) return identical(c, LoopStmt._exit) ? null : c;
      } while (toBool(test.eval(env)));
    } else {
      while (toBool(test.eval(env))) {
        final c = after(body.exec(env));
        if (c != null) return identical(c, LoopStmt._exit) ? null : c;
      }
    }
    return null;
  }

  @override
  void collectVars(List<String> out) => body.collectVars(out);
}

class ReturnStmt extends Stmt {
  ReturnStmt(this.argument);
  final Expr? argument;

  @override
  Completion? exec(Env env) =>
      Completion(Completion.kReturn, argument?.eval(env) ?? undefined);
}

class BreakStmt extends Stmt {
  BreakStmt(this.label);
  final String? label;

  @override
  Completion? exec(Env env) =>
      label == null ? Completion.brk : Completion(Completion.kBreak, null, label);
}

class ContinueStmt extends Stmt {
  ContinueStmt(this.label);
  final String? label;

  @override
  Completion? exec(Env env) => label == null
      ? Completion.cont
      : Completion(Completion.kContinue, null, label);
}

class LabeledStmt extends Stmt {
  LabeledStmt(this.label, this.body) {
    final body = this.body;
    if (body is LoopStmt) body.label = label;
  }
  final String label;
  final Stmt body;

  @override
  Completion? exec(Env env) {
    final c = body.exec(env);
    if (c != null && c.kind == Completion.kBreak && c.label == label) {
      return null;
    }
    return c;
  }

  @override
  void collectVars(List<String> out) => body.collectVars(out);
}

class ThrowStmt extends Stmt {
  ThrowStmt(this.argument);
  final Expr argument;

  @override
  Completion? exec(Env env) => throw JsError(argument.eval(env))..line = line;
}

class TryStmt extends Stmt {
  TryStmt(this.block, this.param, this.handler, this.finalizer);
  final Block block;
  final Expr? param;
  final Block? handler;
  final Block? finalizer;

  @override
  Completion? exec(Env env) {
    Completion? result;
    try {
      try {
        result = block.exec(env);
      } catch (error) {
        final handler = this.handler;
        if (handler == null) rethrow;
        final scope = Env(env);
        if (param != null) {
          bindPattern(param!, errorValue(error), scope, scope);
        }
        result = handler.exec(scope);
      }
    } finally {
      final c = finalizer?.exec(env);
      // A completion out of `finally` replaces whatever was in flight.
      // ignore: control_flow_in_finally
      if (c != null) return c;
    }
    return result;
  }

  @override
  void collectVars(List<String> out) {
    block.collectVars(out);
    handler?.collectVars(out);
    finalizer?.collectVars(out);
  }
}

/// What a `catch` clause sees of anything thrown — a script's own value, or a
/// Dart failure as an `Error`.
Object? errorValue(Object error) {
  if (error is JsError) return error.value;
  if (error is StackOverflowError) {
    return JsErrorObject('RangeError', 'Maximum call stack size exceeded');
  }
  return JsErrorObject('Error', error.toString());
}

class SwitchCase {
  SwitchCase(this.test, this.body);
  final Expr? test;
  final List<Stmt> body;
}

class SwitchStmt extends Stmt {
  SwitchStmt(this.discriminant, this.cases);
  final Expr discriminant;
  final List<SwitchCase> cases;

  @override
  Completion? exec(Env env) {
    final value = discriminant.eval(env);
    final scope = Env(env);
    var start = -1;
    for (var i = 0; i < cases.length; i++) {
      final test = cases[i].test;
      if (test != null && strictEquals(value, test.eval(scope))) {
        start = i;
        break;
      }
    }
    if (start < 0) start = cases.indexWhere((c) => c.test == null);
    if (start < 0) return null;
    for (var i = start; i < cases.length; i++) {
      final c = execStatements(cases[i].body, scope);
      if (c != null) {
        if (c.kind == Completion.kBreak && c.label == null) return null;
        return c;
      }
    }
    return null;
  }

  @override
  void collectVars(List<String> out) {
    for (final c in cases) {
      for (final s in c.body) {
        s.collectVars(out);
      }
    }
  }
}

/// A whole script: a `.js` file, or a snippet under test.
class Program {
  Program(this.body);
  final List<Stmt> body;

  /// Runs the script in [env], which its top-level declarations land in.
  Object? run(Env env) {
    final hoisted = <String>[];
    for (final s in body) {
      s.collectVars(hoisted);
    }
    for (final name in hoisted) {
      if (!(env.vars?.containsKey(name) ?? false)) env.declare(name, undefined);
    }
    for (final fn in body.whereType<FunctionDecl>()) {
      env.declare(fn.node.name, JsClosure(fn.node, env));
    }
    completionValue = undefined;
    final c = execStatements(body, env);
    if (c != null && c.kind == Completion.kReturn) return c.value;
    return completionValue;
  }
}
