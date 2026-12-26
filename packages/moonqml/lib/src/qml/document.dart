/// A QML document as written: its imports and its tree of object
/// definitions, with every binding's JavaScript already parsed.
///
/// Nothing here knows what a `Rectangle` is. Types are resolved, and objects
/// made, when a component is instantiated (`engine/creator.dart`).
library;

import '../js/ast.dart';
import '../js/lexer.dart';
import '../js/parser.dart';

class QmlImport {
  QmlImport({this.module, this.path, this.qualifier, required this.line});

  /// `QtQuick.Layouts`, or null for a path import.
  final String? module;

  /// `"components"` or `"util.js"`, or null for a module import.
  final String? path;

  /// The name after `as`.
  final String? qualifier;
  final int line;
}

sealed class BindingValue {}

class ScriptValue extends BindingValue {
  ScriptValue(this.statement);
  final Stmt statement;

  /// The expression, where the binding is just one.
  Expr? get expression {
    final s = statement;
    return s is ExprStmt ? s.expression : null;
  }
}

class ObjectValue extends BindingValue {
  ObjectValue(this.object);
  final ObjectDef object;
}

class ListValue extends BindingValue {
  ListValue(this.objects);
  final List<ObjectDef> objects;
}

class PropertyDecl {
  PropertyDecl({
    required this.name,
    required this.type,
    required this.line,
    this.isDefault = false,
    this.isRequired = false,
    this.isReadonly = false,
    this.value,
  });

  final String name;

  /// As written: `int`, `var`, `alias`, `list<Item>`, `Rectangle`.
  final String type;
  final int line;
  final bool isDefault;
  final bool isRequired;
  final bool isReadonly;
  final BindingValue? value;

  bool get isAlias => type == 'alias';
}

class BindingDef {
  BindingDef(this.path, this.value, this.line);

  /// `anchors.left` is `['anchors', 'left']`; `Layout.fillWidth` is
  /// `['Layout', 'fillWidth']`.
  final List<String> path;
  final BindingValue value;
  final int line;
}

class SignalDecl {
  SignalDecl(this.name, this.parameters);
  final String name;
  final List<String> parameters;
}

/// `NumberAnimation on x { … }`.
class ValueSourceDef {
  ValueSourceDef(this.object, this.target);
  final ObjectDef object;
  final List<String> target;
}

class ObjectDef {
  ObjectDef(this.typeName, this.line);

  final String typeName;
  final int line;
  late QmlDocument document;
  String? id;
  final List<PropertyDecl> properties = [];
  final List<BindingDef> bindings = [];
  final List<SignalDecl> signals = [];
  final List<FunctionNode> functions = [];
  final List<ObjectDef> children = [];
  final List<ValueSourceDef> valueSources = [];
  final Map<String, Map<String, int>> enums = {};

  /// `required name` — an inherited property that must be given.
  final List<String> requiredNames = [];
}

class QmlDocument {
  QmlDocument(this.path);

  /// The file the document was read from.
  final String path;
  final List<QmlImport> imports = [];
  final Set<String> pragmas = {};
  late ObjectDef root;
  final Map<String, ObjectDef> inlineComponents = {};

  bool get isSingleton => pragmas.contains('Singleton');

  String get directory {
    final slash = path.lastIndexOf('/');
    return slash <= 0 ? (slash == 0 ? '/' : '.') : path.substring(0, slash);
  }

  /// The component's name: the file's, without `.qml`.
  String get name {
    final file = path.substring(path.lastIndexOf('/') + 1);
    return file.endsWith('.qml') ? file.substring(0, file.length - 4) : file;
  }
}

class QmlSyntaxError implements Exception {
  QmlSyntaxError(this.message, this.path, this.line);
  final String message;
  final String path;
  final int line;

  @override
  String toString() => '$path:$line: $message';
}

bool _isUpper(String s) {
  if (s.isEmpty) return false;
  final c = s.codeUnitAt(0);
  return c >= 0x41 && c <= 0x5a;
}

const _modifiers = {'default', 'required', 'readonly'};

class QmlParser {
  QmlParser(String source, this.path)
      : _js = JsParser(Lexer(source).tokenize()),
        _document = QmlDocument(path);

  final String path;
  final JsParser _js;
  final QmlDocument _document;

  Token get _peek => _js.peek;

  static QmlDocument parse(String source, String path) {
    try {
      return QmlParser(source, path)._parseDocument();
    } on JsSyntaxError catch (e) {
      throw QmlSyntaxError(e.message, path, e.line);
    }
  }

  QmlDocument _parseDocument() {
    while (true) {
      if (_js.eatPunct(';')) continue;
      if (_peek.isIdent('pragma') && _js.peekAt(1).type == Tok.ident) {
        _js.next();
        _document.pragmas.add(_js.expectIdent());
        if (_js.eatPunct(':')) {
          do {
            _js.skipTypeName();
          } while (_js.eatPunct(','));
        }
      } else if (_peek.isIdent('import') &&
          (_js.peekAt(1).type == Tok.ident ||
              _js.peekAt(1).type == Tok.string)) {
        _import();
      } else {
        break;
      }
    }
    final token = _peek;
    final typeName = _dottedName();
    _document.root = _object(typeName, token);
    while (_js.eatPunct(';')) {}
    if (!_js.atEnd) _js.fail('Unexpected $_peek after the root object');
    return _document;
  }

  void _import() {
    final start = _js.next();
    String? module;
    String? importPath;
    if (_peek.type == Tok.string) {
      importPath = _js.next().value as String;
    } else {
      module = _dottedName();
    }
    // A version, which nothing here distinguishes: `2.15`, `6.5.1`, `auto`.
    while (!_peek.newlineBefore &&
        (_peek.type == Tok.number ||
            _peek.isPunct('.') ||
            _peek.isIdent('auto'))) {
      _js.next();
    }
    String? qualifier;
    if (_peek.isIdent('as') && !_peek.newlineBefore) {
      _js.next();
      qualifier = _js.expectIdent();
    }
    _js.eatPunct(';');
    _document.imports.add(QmlImport(
        module: module,
        path: importPath,
        qualifier: qualifier,
        line: start.line));
  }

  String _dottedName() {
    final out = StringBuffer(_js.expectIdent());
    while (_peek.isPunct('.') && _js.peekAt(1).type == Tok.ident) {
      _js.next();
      out.write('.${_js.next().text}');
    }
    return out.toString();
  }

  /// How many tokens the dotted name at [offset] spans, or 0 for none.
  int _dottedSpan(int offset) {
    if (_js.peekAt(offset).type != Tok.ident) return 0;
    var n = 1;
    while (_js.peekAt(offset + n).isPunct('.') &&
        _js.peekAt(offset + n + 1).type == Tok.ident) {
      n += 2;
    }
    return n;
  }

  /// Whether an object definition starts [offset] tokens ahead:
  /// `Type {` or `Module.Type {`.
  bool _objectAhead(int offset) {
    final span = _dottedSpan(offset);
    if (span == 0) return false;
    if (!_isUpper(_js.peekAt(offset + span - 1).text)) return false;
    return _js.peekAt(offset + span).isPunct('{');
  }

  ObjectDef _object(String typeName, Token at) {
    final def = ObjectDef(typeName, at.line)..document = _document;
    _js.expectPunct('{');
    _members(def, const []);
    return def;
  }

  /// The members up to the closing brace, which is consumed. [prefix] is the
  /// grouped property being filled: `anchors { … }`.
  void _members(ObjectDef def, List<String> prefix) {
    while (true) {
      if (_js.eatPunct(';')) continue;
      if (_js.eatPunct('}')) return;
      if (_js.atEnd) _js.fail("Expected '}'");
      _member(def, prefix);
    }
  }

  void _member(ObjectDef def, List<String> prefix) {
    final token = _peek;
    if (token.isPunct('@')) {
      // An annotation: `@Deprecated { … }`.
      _js.next();
      _dottedName();
      if (_js.eatPunct('{')) _skipBraces();
      return;
    }
    if (token.type != Tok.ident) _js.fail('Unexpected $token');
    final after = _js.peekAt(1);

    if (prefix.isEmpty) {
      if (token.text == 'id' && after.isPunct(':')) {
        _js.pos += 2;
        def.id = _js.expectIdent();
        _js.eatPunct(';');
        return;
      }
      if (token.text == 'function' && after.type == Tok.ident) {
        _js.next();
        final name = _js.expectIdent();
        def.functions.add(_js.parseFunctionRest(name, token));
        return;
      }
      if (token.text == 'signal' &&
          after.type == Tok.ident &&
          !after.newlineBefore) {
        _signal(def);
        return;
      }
      if (token.text == 'enum' &&
          after.type == Tok.ident &&
          _js.peekAt(2).isPunct('{')) {
        _enum(def);
        return;
      }
      if (token.text == 'component' &&
          after.type == Tok.ident &&
          _js.peekAt(2).isPunct(':')) {
        _js.next();
        final name = _js.expectIdent();
        _js.expectPunct(':');
        final typeToken = _peek;
        _document.inlineComponents[name] =
            _object(_dottedName(), typeToken);
        return;
      }
      // `required name` names an inherited property.
      if (token.text == 'required' &&
          after.type == Tok.ident &&
          !_modifiers.contains(after.text) &&
          after.text != 'property' &&
          !_js.peekAt(2).isPunct(':') &&
          !_js.peekAt(2).isPunct('.') &&
          !_js.peekAt(2).isPunct('{')) {
        _js.next();
        def.requiredNames.add(_js.expectIdent());
        _js.eatPunct(';');
        return;
      }
      var offset = 0;
      while (_modifiers.contains(_js.peekAt(offset).text) &&
          _js.peekAt(offset).type == Tok.ident &&
          _js.peekAt(offset + 1).type == Tok.ident &&
          (_modifiers.contains(_js.peekAt(offset + 1).text) ||
              _js.peekAt(offset + 1).text == 'property')) {
        offset++;
      }
      final keyword = _js.peekAt(offset);
      if (keyword.isIdent('property') &&
          _js.peekAt(offset + 1).type == Tok.ident) {
        _property(def, offset);
        return;
      }
    }

    final name = _dottedName();
    final path = [...prefix, ...name.split('.')];
    if (_js.eatPunct(':')) {
      def.bindings.add(BindingDef(path, _value(), token.line));
      return;
    }
    if (_peek.isPunct('{')) {
      if (_isUpper(path.last) && prefix.isEmpty) {
        def.children.add(_object(name, token));
      } else {
        _js.next();
        _members(def, path);
      }
      return;
    }
    if (_peek.isIdent('on') && prefix.isEmpty && _isUpper(path.last)) {
      _js.next();
      final target = _dottedName().split('.');
      def.valueSources.add(ValueSourceDef(_object(name, token), target));
      return;
    }
    _js.fail('Unexpected $_peek');
  }

  void _skipBraces() {
    var depth = 1;
    while (depth > 0) {
      if (_js.atEnd) _js.fail("Expected '}'");
      final t = _js.next();
      if (t.isPunct('{')) depth++;
      if (t.isPunct('}')) depth--;
    }
  }

  void _property(ObjectDef def, int modifierCount) {
    final start = _peek;
    var isDefault = false, isRequired = false, isReadonly = false;
    for (var i = 0; i < modifierCount; i++) {
      switch (_js.next().text) {
        case 'default':
          isDefault = true;
        case 'required':
          isRequired = true;
        case 'readonly':
          isReadonly = true;
      }
    }
    _js.next(); // property
    final type = _js.skipTypeName();
    final name = _js.expectIdent();
    BindingValue? value;
    if (_js.eatPunct(':')) {
      value = _value();
    } else {
      _js.eatPunct(';');
    }
    def.properties.add(PropertyDecl(
      name: name,
      type: type,
      line: start.line,
      isDefault: isDefault,
      isRequired: isRequired,
      isReadonly: isReadonly,
      value: value,
    ));
  }

  void _signal(ObjectDef def) {
    _js.next();
    final name = _js.expectIdent();
    final parameters = <String>[];
    if (_js.eatPunct('(')) {
      while (!_js.eatPunct(')')) {
        // `type name` or `name: type`.
        final first = _js.skipTypeName();
        if (_js.eatPunct(':')) {
          _js.skipTypeName();
          parameters.add(first);
        } else {
          parameters.add(_js.expectIdent());
        }
        if (!_peek.isPunct(')')) _js.expectPunct(',');
      }
    }
    _js.eatPunct(';');
    def.signals.add(SignalDecl(name, parameters));
  }

  void _enum(ObjectDef def) {
    _js.next();
    final name = _js.expectIdent();
    _js.expectPunct('{');
    final values = <String, int>{};
    var next = 0;
    while (!_js.eatPunct('}')) {
      final key = _js.expectIdent();
      if (_js.eatPunct('=')) {
        final negative = _js.eatPunct('-');
        final token = _js.next();
        if (token.type != Tok.number) _js.fail('Expected a number', token);
        next = (token.value as num).toInt() * (negative ? -1 : 1);
      }
      values[key] = next++;
      if (!_peek.isPunct('}')) _js.expectPunct(',');
    }
    def.enums[name] = values;
  }

  BindingValue _value() {
    final token = _peek;
    if (token.isPunct('[') && _objectAhead(1)) {
      _js.next();
      final objects = <ObjectDef>[];
      while (!_js.eatPunct(']')) {
        final at = _peek;
        objects.add(_object(_dottedName(), at));
        if (!_peek.isPunct(']')) _js.expectPunct(',');
      }
      _js.eatPunct(';');
      return ListValue(objects);
    }
    if (token.type == Tok.ident && _objectAhead(0)) {
      final object = _object(_dottedName(), token);
      _js.eatPunct(';');
      return ObjectValue(object);
    }
    return ScriptValue(_js.parseBindingStatement());
  }
}
