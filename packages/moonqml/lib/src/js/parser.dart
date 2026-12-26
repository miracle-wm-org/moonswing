/// The JavaScript parser: tokens to the tree in `ast.dart`.
///
/// It covers what QML documents are written in — ES2020 expressions and
/// statements, without classes, generators or `async`. Those are refused with
/// a syntax error that names them rather than mis-parsed.
library;

import 'ast.dart';
import 'lexer.dart';

const _assignOps = {
  '=', '+=', '-=', '*=', '/=', '%=', '**=', '<<=', '>>=', '>>>=', '&=', '|=', //
  '^=', '&&=', '||=', '??=',
};

const _binaryPrecedence = <String, int>{
  '??': 1,
  '||': 2,
  '&&': 3,
  '|': 4,
  '^': 5,
  '&': 6,
  '==': 7,
  '!=': 7,
  '===': 7,
  '!==': 7,
  '<': 8,
  '>': 8,
  '<=': 8,
  '>=': 8,
  'instanceof': 8,
  'in': 8,
  '<<': 9,
  '>>': 9,
  '>>>': 9,
  '+': 10,
  '-': 10,
  '*': 11,
  '/': 11,
  '%': 11,
  '**': 12,
};

/// Words that cannot begin an expression statement as an identifier.
const _reserved = {
  'var', 'function', 'if', 'for', 'while', 'do', 'return', 'break', //
  'continue', 'switch', 'throw', 'try', 'const', 'class', 'new', 'delete',
  'typeof', 'void', 'this', 'null', 'true', 'false', 'in', 'instanceof',
  'else', 'case', 'default', 'catch', 'finally', 'with', 'debugger',
};

class JsParser {
  JsParser(this.tokens, [this.pos = 0]);

  factory JsParser.source(String source) =>
      JsParser(Lexer(source).tokenize());

  final List<Token> tokens;
  int pos;

  /// Whether `in` is an operator here; off in a `for` header's first clause.
  bool _allowIn = true;

  /// One entry per function being parsed that has its own `arguments`.
  final List<List<bool>> _functionStack = [];

  Token get peek => tokens[pos];
  Token peekAt(int offset) =>
      tokens[(pos + offset).clamp(0, tokens.length - 1)];
  Token next() => tokens[pos < tokens.length - 1 ? pos++ : pos];

  bool atPunct(String p) => peek.isPunct(p);
  bool atIdent(String name) => peek.isIdent(name);
  bool get atEnd => peek.type == Tok.eof;

  bool eatPunct(String p) {
    if (peek.isPunct(p)) {
      pos++;
      return true;
    }
    return false;
  }

  bool eatIdent(String name) {
    if (peek.isIdent(name)) {
      pos++;
      return true;
    }
    return false;
  }

  Never fail(String message, [Token? at]) =>
      throw JsSyntaxError(message, (at ?? peek).line);

  void expectPunct(String p) {
    if (!eatPunct(p)) fail("Expected '$p' but found $peek");
  }

  String expectIdent() {
    final token = peek;
    if (token.type != Tok.ident) fail('Expected an identifier but found $token');
    pos++;
    return token.text;
  }

  /// A statement's end: a semicolon, or where one is inserted.
  void consumeSemicolon() {
    if (eatPunct(';')) return;
    if (peek.isPunct('}') || atEnd || peek.newlineBefore) return;
    fail('Unexpected $peek');
  }

  T _at<T extends Node>(T node, Token token) => node..line = token.line;

  // -------------------------------------------------------------------------
  // Programs and statements
  // -------------------------------------------------------------------------

  Program parseProgram() {
    final body = <Stmt>[];
    while (!atEnd) {
      body.add(parseStatement());
    }
    return Program(body);
  }

  /// The value of a QML binding: one statement, where a leading `function`
  /// or an object literal is an expression rather than a declaration or a
  /// block.
  Stmt parseBindingStatement() {
    final token = peek;
    if (token.isIdent('function') || _looksLikeObjectLiteral()) {
      final expression = parseExpression();
      consumeSemicolon();
      return _at(ExprStmt(expression), token);
    }
    return parseStatement();
  }

  bool _looksLikeObjectLiteral() {
    if (!peek.isPunct('{')) return false;
    final a = peekAt(1), b = peekAt(2);
    if (a.isPunct('}')) return true;
    if (a.isPunct('...')) return true;
    if ((a.type == Tok.string || a.type == Tok.number || a.type == Tok.ident) &&
        b.isPunct(':')) {
      return true;
    }
    return false;
  }

  Stmt parseStatement() {
    final token = peek;
    if (token.type == Tok.punct) {
      if (token.text == '{') return parseBlock();
      if (token.text == ';') {
        pos++;
        return _at(EmptyStmt(), token);
      }
    }
    if (token.type == Tok.ident) {
      switch (token.text) {
        case 'var':
        case 'const':
          return _varStatement();
        case 'let':
          final after = peekAt(1);
          if (after.type == Tok.ident ||
              after.isPunct('[') ||
              after.isPunct('{')) {
            return _varStatement();
          }
        case 'function':
          pos++;
          final name = expectIdent();
          return _at(FunctionDecl(parseFunctionRest(name, token)), token);
        case 'if':
          pos++;
          expectPunct('(');
          final test = parseExpression();
          expectPunct(')');
          final consequent = parseStatement();
          final alternate = eatIdent('else') ? parseStatement() : null;
          return _at(IfStmt(test, consequent, alternate), token);
        case 'for':
          return _forStatement();
        case 'while':
          pos++;
          expectPunct('(');
          final test = parseExpression();
          expectPunct(')');
          return _at(WhileStmt(test, parseStatement()), token);
        case 'do':
          pos++;
          final body = parseStatement();
          if (!eatIdent('while')) fail("Expected 'while'");
          expectPunct('(');
          final test = parseExpression();
          expectPunct(')');
          eatPunct(';');
          return _at(WhileStmt(test, body, doWhile: true), token);
        case 'return':
          pos++;
          Expr? argument;
          if (!peek.isPunct(';') &&
              !peek.isPunct('}') &&
              !atEnd &&
              !peek.newlineBefore) {
            argument = parseExpression();
          }
          consumeSemicolon();
          return _at(ReturnStmt(argument), token);
        case 'break':
        case 'continue':
          pos++;
          String? label;
          if (peek.type == Tok.ident && !peek.newlineBefore) {
            label = next().text;
          }
          consumeSemicolon();
          return _at(
              token.text == 'break' ? BreakStmt(label) : ContinueStmt(label),
              token);
        case 'throw':
          pos++;
          final argument = parseExpression();
          consumeSemicolon();
          return _at(ThrowStmt(argument), token);
        case 'try':
          return _tryStatement();
        case 'switch':
          return _switchStatement();
        case 'debugger':
          pos++;
          consumeSemicolon();
          return _at(EmptyStmt(), token);
        case 'class':
          fail('Classes are not supported');
        case 'async':
          if (peekAt(1).isIdent('function')) {
            fail('Async functions are not supported');
          }
        case 'import':
        case 'export':
          fail('JavaScript modules are not supported');
      }
      if (peekAt(1).isPunct(':') && !_reserved.contains(token.text)) {
        pos += 2;
        return _at(LabeledStmt(token.text, parseStatement()), token);
      }
    }
    final expression = parseExpression();
    consumeSemicolon();
    return _at(ExprStmt(expression), token);
  }

  Block parseBlock() {
    final token = peek;
    expectPunct('{');
    final body = <Stmt>[];
    while (!peek.isPunct('}')) {
      if (atEnd) fail("Expected '}'");
      body.add(parseStatement());
    }
    pos++;
    return _at(Block(body), token);
  }

  VarDecl _varDeclarations() {
    final token = next();
    final declarations = <VarDeclarator>[];
    do {
      final target = _bindingTarget();
      Expr? init;
      if (eatPunct('=')) init = parseAssignment();
      declarations.add(VarDeclarator(target, init));
    } while (eatPunct(','));
    return _at(VarDecl(token.text, declarations), token);
  }

  Stmt _varStatement() {
    final decl = _varDeclarations();
    consumeSemicolon();
    return decl;
  }

  /// A name or a destructuring pattern, with any type annotation skipped.
  Expr _bindingTarget() {
    final token = peek;
    Expr target;
    if (token.isPunct('[') || token.isPunct('{')) {
      target = _primary();
    } else {
      target = _at(Identifier(expectIdent()), token);
    }
    _skipTypeAnnotation();
    return target;
  }

  /// `: Type`, as QML's functions annotate their parameters and results.
  void _skipTypeAnnotation() {
    if (!peek.isPunct(':')) return;
    pos++;
    skipTypeName();
  }

  /// `Type`, `Module.Type` or `list<Type>`.
  String skipTypeName() {
    final out = StringBuffer(expectIdent());
    while (peek.isPunct('.') && peekAt(1).type == Tok.ident) {
      pos++;
      out.write('.${next().text}');
    }
    if (eatPunct('<')) {
      out.write('<${skipTypeName()}>');
      expectPunct('>');
    }
    return out.toString();
  }

  Stmt _forStatement() {
    final token = next();
    expectPunct('(');
    Stmt? init;
    if (!peek.isPunct(';')) {
      final first = peek;
      final isDecl = first.isIdent('var') ||
          first.isIdent('const') ||
          (first.isIdent('let') && !peekAt(1).isIdent('in') && !peekAt(1).isIdent('of'));
      if (isDecl) {
        _allowIn = false;
        final VarDecl decl;
        try {
          decl = _varDeclarations();
        } finally {
          _allowIn = true;
        }
        if (peek.isIdent('of') || peek.isIdent('in')) {
          final isOf = next().text == 'of';
          final iterable = isOf ? parseAssignment() : parseExpression();
          expectPunct(')');
          return _at(
              ForInStmt(decl.kind, decl.declarations.single.target, iterable,
                  parseStatement(),
                  isOf: isOf),
              token);
        }
        init = decl;
      } else {
        _allowIn = false;
        final Expr expression;
        try {
          expression = parseExpression();
        } finally {
          _allowIn = true;
        }
        if (peek.isIdent('of') || peek.isIdent('in')) {
          final isOf = next().text == 'of';
          final iterable = isOf ? parseAssignment() : parseExpression();
          expectPunct(')');
          return _at(
              ForInStmt(null, expression, iterable, parseStatement(),
                  isOf: isOf),
              token);
        }
        init = _at(ExprStmt(expression), first);
      }
    }
    expectPunct(';');
    final test = peek.isPunct(';') ? null : parseExpression();
    expectPunct(';');
    final update = peek.isPunct(')') ? null : parseExpression();
    expectPunct(')');
    return _at(ForStmt(init, test, update, parseStatement()), token);
  }

  Stmt _tryStatement() {
    final token = next();
    final block = parseBlock();
    Expr? param;
    Block? handler;
    Block? finalizer;
    if (eatIdent('catch')) {
      if (eatPunct('(')) {
        param = _bindingTarget();
        expectPunct(')');
      }
      handler = parseBlock();
    }
    if (eatIdent('finally')) finalizer = parseBlock();
    if (handler == null && finalizer == null) {
      fail("Expected 'catch' or 'finally'");
    }
    return _at(TryStmt(block, param, handler, finalizer), token);
  }

  Stmt _switchStatement() {
    final token = next();
    expectPunct('(');
    final discriminant = parseExpression();
    expectPunct(')');
    expectPunct('{');
    final cases = <SwitchCase>[];
    while (!eatPunct('}')) {
      Expr? test;
      if (eatIdent('case')) {
        test = parseExpression();
      } else if (!eatIdent('default')) {
        fail("Expected 'case' or 'default'");
      }
      expectPunct(':');
      final body = <Stmt>[];
      while (!peek.isIdent('case') &&
          !peek.isIdent('default') &&
          !peek.isPunct('}')) {
        if (atEnd) fail("Expected '}'");
        body.add(parseStatement());
      }
      cases.add(SwitchCase(test, body));
    }
    return _at(SwitchStmt(discriminant, cases), token);
  }

  // -------------------------------------------------------------------------
  // Functions
  // -------------------------------------------------------------------------

  /// Parameters and body, from the `(` on.
  FunctionNode parseFunctionRest(String name, Token at) {
    final params = _parameters();
    _skipTypeAnnotation();
    final uses = [false];
    _functionStack.add(uses);
    final List<Stmt> body;
    final savedIn = _allowIn;
    _allowIn = true;
    try {
      body = parseBlock().body;
    } finally {
      _functionStack.removeLast();
      _allowIn = savedIn;
    }
    return FunctionNode(name: name, params: params, body: body, line: at.line)
      ..usesArguments = uses[0];
  }

  List<Param> _parameters() {
    expectPunct('(');
    final params = <Param>[];
    while (!eatPunct(')')) {
      if (eatPunct('...')) {
        params.add(Param(_bindingTarget(), rest: true));
      } else {
        final target = _bindingTarget();
        Expr? defaultValue;
        if (eatPunct('=')) defaultValue = parseAssignment();
        params.add(Param(target, defaultValue: defaultValue));
      }
      if (!peek.isPunct(')')) expectPunct(',');
    }
    return params;
  }

  FunctionNode _arrowBody(List<Param> params, Token at) {
    expectPunct('=>');
    if (peek.isPunct('{')) {
      final savedIn = _allowIn;
      _allowIn = true;
      try {
        return FunctionNode(
            name: '',
            params: params,
            body: parseBlock().body,
            isArrow: true,
            line: at.line);
      } finally {
        _allowIn = savedIn;
      }
    }
    return FunctionNode(
        name: '',
        params: params,
        exprBody: parseAssignment(),
        isArrow: true,
        line: at.line);
  }

  /// Whether the `(` at [pos] opens an arrow function's parameters: its
  /// matching `)` is followed by `=>`.
  bool _arrowAhead() {
    var depth = 0;
    for (var i = pos; i < tokens.length; i++) {
      final t = tokens[i];
      if (t.type == Tok.eof) return false;
      if (t.type != Tok.punct) continue;
      switch (t.text) {
        case '(':
        case '[':
        case '{':
          depth++;
        case ')':
        case ']':
        case '}':
          depth--;
          if (depth == 0) {
            var after = tokens[i + 1];
            // `(a: int): string => …`
            if (after.isPunct(':')) {
              var j = i + 2;
              while (tokens[j].type == Tok.ident ||
                  tokens[j].isPunct('.') ||
                  tokens[j].isPunct('<') ||
                  tokens[j].isPunct('>')) {
                j++;
              }
              after = tokens[j];
              return after.isPunct('=>') && _typedArrow(i);
            }
            return after.isPunct('=>');
          }
      }
    }
    return false;
  }

  /// A `): T =>` is an arrow's result type only where the parenthesis is not
  /// a conditional's middle operand — `a ? (b) : c => d` is not written, so
  /// this only has to rule out the common `x ? (y) : z`.
  bool _typedArrow(int close) => !tokens[close + 2].newlineBefore;

  // -------------------------------------------------------------------------
  // Expressions
  // -------------------------------------------------------------------------

  Expr parseExpression() {
    final token = peek;
    final first = parseAssignment();
    if (!peek.isPunct(',')) return first;
    final list = [first];
    while (eatPunct(',')) {
      list.add(parseAssignment());
    }
    return _at(Sequence(list), token);
  }

  Expr parseAssignment() {
    final token = peek;
    if (token.type == Tok.ident) {
      if (token.text == 'async' &&
          (peekAt(1).isIdent('function') ||
              (peekAt(1).isPunct('(') && !peekAt(1).newlineBefore) ||
              (peekAt(1).type == Tok.ident && peekAt(2).isPunct('=>')))) {
        // `async` is also a plain name, so only a function after it is refused.
        if (peekAt(1).isIdent('function') || peekAt(2).isPunct('=>')) {
          fail('Async functions are not supported');
        }
      }
      if (peekAt(1).isPunct('=>') && !_reserved.contains(token.text)) {
        pos++;
        final param = Param(_at(Identifier(token.text), token));
        return _at(FunctionExpr(_arrowBody([param], token)), token);
      }
    } else if (token.isPunct('(') && _arrowAhead()) {
      final params = _parameters();
      _skipTypeAnnotation();
      return _at(FunctionExpr(_arrowBody(params, token)), token);
    }
    final left = _conditional();
    final op = peek;
    if (op.type == Tok.punct && _assignOps.contains(op.text)) {
      if (left is! Identifier &&
          left is! Member &&
          left is! Index &&
          !(op.text == '=' && (left is ArrayLit || left is ObjectLit))) {
        fail('Invalid assignment target', op);
      }
      pos++;
      return _at(Assign(op.text, left, parseAssignment()), op);
    }
    return left;
  }

  Expr _conditional() {
    final test = _binary(0);
    if (!peek.isPunct('?')) return test;
    final token = next();
    final savedIn = _allowIn;
    _allowIn = true;
    final consequent = parseAssignment();
    _allowIn = savedIn;
    expectPunct(':');
    final alternate = parseAssignment();
    return _at(Conditional(test, consequent, alternate), token);
  }

  int _precedenceOf(Token t) {
    if (t.type == Tok.punct) return _binaryPrecedence[t.text] ?? -1;
    if (t.type == Tok.ident) {
      if (t.text == 'instanceof') return 8;
      if (t.text == 'in' && _allowIn) return 8;
    }
    return -1;
  }

  Expr _binary(int minPrecedence) {
    var left = _unary();
    while (true) {
      final op = peek;
      final precedence = _precedenceOf(op);
      if (precedence < 0 || precedence < minPrecedence) return left;
      pos++;
      // `**` binds to the right; everything else to the left.
      final right = _binary(op.text == '**' ? precedence : precedence + 1);
      left = _at(
          op.text == '&&' || op.text == '||' || op.text == '??'
              ? Logical(op.text, left, right)
              : Binary(op.text, left, right),
          op);
    }
  }

  Expr _unary() {
    final token = peek;
    if (token.type == Tok.punct) {
      switch (token.text) {
        case '!':
        case '-':
        case '+':
        case '~':
          pos++;
          return _at(Unary(token.text, _unary()), token);
        case '++':
        case '--':
          pos++;
          return _at(Update(token.text, true, _unary()), token);
      }
    } else if (token.type == Tok.ident) {
      switch (token.text) {
        case 'typeof':
        case 'void':
        case 'delete':
          pos++;
          return _at(Unary(token.text, _unary()), token);
        case 'await':
          if (_functionStack.isNotEmpty &&
              peekAt(1).type != Tok.punct &&
              !peekAt(1).newlineBefore) {
            fail('await is not supported');
          }
      }
    }
    final expression = _postfix();
    final op = peek;
    if (op.type == Tok.punct &&
        (op.text == '++' || op.text == '--') &&
        !op.newlineBefore) {
      pos++;
      return _at(Update(op.text, false, expression), op);
    }
    return expression;
  }

  List<Expr> _arguments() {
    expectPunct('(');
    final args = <Expr>[];
    final savedIn = _allowIn;
    _allowIn = true;
    while (!eatPunct(')')) {
      final token = peek;
      if (eatPunct('...')) {
        args.add(_at(Spread(parseAssignment()), token));
      } else {
        args.add(parseAssignment());
      }
      if (!peek.isPunct(')')) expectPunct(',');
    }
    _allowIn = savedIn;
    return args;
  }

  Expr _postfix() {
    final start = peek;
    Expr expression;
    if (start.isIdent('new')) {
      pos++;
      // The callee is a member chain with no call in it.
      var callee = _primary();
      while (true) {
        if (peek.isPunct('.')) {
          final dot = next();
          callee = _at(Member(callee, expectIdent()), dot);
        } else if (peek.isPunct('[')) {
          final bracket = next();
          final index = parseExpression();
          expectPunct(']');
          callee = _at(Index(callee, index), bracket);
        } else {
          break;
        }
      }
      final args = peek.isPunct('(') ? _arguments() : <Expr>[];
      expression = _at(NewExpr(callee, args), start);
    } else {
      expression = _primary();
    }
    var optional = false;
    while (true) {
      final token = peek;
      if (token.type == Tok.punct) {
        if (token.text == '.') {
          pos++;
          expression = _at(Member(expression, expectIdent()), token);
          continue;
        }
        if (token.text == '?.') {
          pos++;
          optional = true;
          if (peek.isPunct('(')) {
            expression =
                _at(Call(expression, _arguments(), optional: true), token);
          } else if (eatPunct('[')) {
            final index = parseExpression();
            expectPunct(']');
            expression = _at(Index(expression, index, optional: true), token);
          } else {
            expression =
                _at(Member(expression, expectIdent(), optional: true), token);
          }
          continue;
        }
        if (token.text == '[') {
          pos++;
          final savedIn = _allowIn;
          _allowIn = true;
          final index = parseExpression();
          _allowIn = savedIn;
          expectPunct(']');
          expression = _at(Index(expression, index), token);
          continue;
        }
        if (token.text == '(') {
          expression = _at(Call(expression, _arguments()), token);
          continue;
        }
      } else if (token.type == Tok.template) {
        fail('Tagged templates are not supported');
      }
      break;
    }
    return optional ? _at(OptionalChain(expression), start) : expression;
  }

  Expr _primary() {
    final token = next();
    switch (token.type) {
      case Tok.number:
      case Tok.string:
        return _at(Literal(token.value), token);
      case Tok.template:
        final data = token.value as TemplateData;
        return _at(
            TemplateLit(data.strings, [
              for (final tokens in data.expressions)
                JsParser(tokens).parseExpression(),
            ]),
            token);
      case Tok.regex:
        final data = token.value as RegexData;
        return _at(RegexLit(data.pattern, data.flags), token);
      case Tok.ident:
        switch (token.text) {
          case 'true':
            return _at(Literal(true), token);
          case 'false':
            return _at(Literal(false), token);
          case 'null':
            return _at(Literal(null), token);
          case 'this':
            return _at(ThisExpr(), token);
          case 'function':
            final name = peek.type == Tok.ident ? next().text : '';
            return _at(FunctionExpr(parseFunctionRest(name, token)), token);
          case 'class':
            fail('Classes are not supported', token);
          case 'arguments':
            if (_functionStack.isNotEmpty) _functionStack.last[0] = true;
        }
        return _at(Identifier(token.text), token);
      case Tok.punct:
        switch (token.text) {
          case '(':
            final savedIn = _allowIn;
            _allowIn = true;
            final expression = parseExpression();
            _allowIn = savedIn;
            expectPunct(')');
            return expression;
          case '[':
            final elements = <Expr?>[];
            final savedIn = _allowIn;
            _allowIn = true;
            while (!eatPunct(']')) {
              if (peek.isPunct(',')) {
                pos++;
                elements.add(null);
                continue;
              }
              final at = peek;
              if (eatPunct('...')) {
                elements.add(_at(Spread(parseAssignment()), at));
              } else {
                elements.add(parseAssignment());
              }
              if (!peek.isPunct(']')) expectPunct(',');
            }
            _allowIn = savedIn;
            return _at(ArrayLit(elements), token);
          case '{':
            return _objectLiteral(token);
        }
      case Tok.eof:
        break;
    }
    fail('Unexpected $token', token);
  }

  Expr _objectLiteral(Token start) {
    final props = <ObjectProp>[];
    final savedIn = _allowIn;
    _allowIn = true;
    while (!eatPunct('}')) {
      final token = peek;
      if (eatPunct('...')) {
        props.add(ObjectProp(null, parseAssignment(), spread: true));
      } else {
        String? key;
        Expr? computed;
        if (eatPunct('[')) {
          computed = parseAssignment();
          expectPunct(']');
        } else if (token.type == Tok.string) {
          pos++;
          key = token.value as String;
        } else if (token.type == Tok.number) {
          pos++;
          final n = token.value as num;
          key = n is int || n == n.truncateToDouble()
              ? n.truncate().toString()
              : n.toString();
        } else if (token.type == Tok.ident) {
          pos++;
          key = token.text;
          if ((key == 'get' || key == 'set') &&
              (peek.type == Tok.ident || peek.type == Tok.string) &&
              !peekAt(1).isPunct(':')) {
            fail('Getters and setters are not supported', token);
          }
        } else {
          fail('Unexpected $token in object literal');
        }
        if (eatPunct(':')) {
          props.add(ObjectProp(key, parseAssignment(), computed: computed));
        } else if (peek.isPunct('(')) {
          final fn = parseFunctionRest(key ?? '', token);
          props.add(ObjectProp(key, _at(FunctionExpr(fn), token),
              computed: computed));
        } else if (key != null && token.type == Tok.ident) {
          // `{ a }`, and `{ a = 1 }` where this is a destructuring pattern.
          Expr value = _at(Identifier(key), token);
          if (peek.isPunct('=')) {
            final eq = next();
            value = _at(Assign('=', value, parseAssignment()), eq);
          }
          props.add(ObjectProp(key, value, shorthand: true));
        } else {
          fail("Expected ':'");
        }
      }
      if (!peek.isPunct('}')) expectPunct(',');
    }
    _allowIn = savedIn;
    return _at(ObjectLit(props), start);
  }
}

/// Parses a whole script.
Program parseJs(String source) => JsParser.source(source).parseProgram();

/// Parses one expression.
Expr parseJsExpression(String source) {
  final parser = JsParser.source(source);
  final expression = parser.parseExpression();
  if (!parser.atEnd) parser.fail('Unexpected ${parser.peek}');
  return expression;
}
