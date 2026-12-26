/// The tokenizer shared by the JavaScript parser and the QML document parser.
///
/// QML's object syntax is spelt with JavaScript's tokens, so one lexer serves
/// both: a document is tokenized once, whole, and the two parsers index into
/// the same list. Whether a `/` starts a regular expression is decided from the
/// token before it, which is what lets the list be built ahead of the parser.
library;

enum Tok { ident, number, string, template, regex, punct, eof }

class Token {
  Token(this.type, this.text, this.offset, this.line, this.newlineBefore,
      [this.value]);

  final Tok type;

  /// The identifier, the punctuator, or the literal's source.
  final String text;
  final int offset;
  final int line;

  /// Whether a line break sits between this token and the one before it:
  /// automatic semicolon insertion, and where a QML member ends.
  final bool newlineBefore;

  /// A number's value, a string's contents, a [TemplateData] or a
  /// [RegexData].
  final Object? value;

  /// The offset just past the token; set by the lexer.
  int end = 0;

  bool isPunct(String p) => type == Tok.punct && text == p;
  bool isIdent(String name) => type == Tok.ident && text == name;

  @override
  String toString() => type == Tok.eof ? 'end of file' : "'$text'";
}

class TemplateData {
  TemplateData(this.strings, this.expressions);

  /// One more string than there are expressions.
  final List<String> strings;
  final List<List<Token>> expressions;
}

class RegexData {
  RegexData(this.pattern, this.flags);
  final String pattern;
  final String flags;
}

class JsSyntaxError implements Exception {
  JsSyntaxError(this.message, this.line);
  final String message;
  final int line;

  @override
  String toString() => 'SyntaxError: $message (line $line)';
}

const _punctuators = [
  '>>>=', '...', '===', '!==', '**=', '<<=', '>>=', '>>>', '&&=', '||=', '??=', //
  '=>', '==', '!=', '<=', '>=', '&&', '||', '??', '?.', '++', '--', '+=', '-=',
  '*=', '/=', '%=', '&=', '|=', '^=', '<<', '>>', '**',
  '{', '}', '(', ')', '[', ']', ';', ',', '<', '>', '+', '-', '*', '/', '%',
  '&', '|', '^', '!', '~', '?', ':', '=', '.', '@', '#',
];

/// Words after which a `/` begins a regular expression rather than dividing.
const _regexAfterWords = {
  'return', 'typeof', 'instanceof', 'in', 'of', 'new', 'delete', 'void', //
  'throw', 'case', 'do', 'else',
};

class Lexer {
  Lexer(this.source, {int offset = 0, int line = 1})
      : _pos = offset,
        _line = line;

  final String source;
  int _pos;
  int _line;

  int get position => _pos;
  int get line => _line;

  /// Tokenizes to the end of the source — or, inside a template literal's
  /// `${`, to the brace that closes it, which is consumed.
  List<Token> tokenize({bool untilCloseBrace = false}) {
    final tokens = <Token>[];
    var depth = 0;
    while (true) {
      final newline = _skipTrivia();
      if (_pos >= source.length) {
        if (untilCloseBrace) {
          throw JsSyntaxError('Unterminated template literal', _line);
        }
        tokens.add(Token(Tok.eof, '', _pos, _line, newline)..end = _pos);
        return tokens;
      }
      final start = _pos;
      final startLine = _line;
      final c = source.codeUnitAt(_pos);
      Token token;
      if (_isIdentStart(c)) {
        while (_pos < source.length && _isIdentPart(source.codeUnitAt(_pos))) {
          _pos++;
        }
        token = Token(
            Tok.ident, source.substring(start, _pos), start, startLine, newline);
      } else if (_isDigit(c) ||
          (c == 0x2e &&
              _pos + 1 < source.length &&
              _isDigit(source.codeUnitAt(_pos + 1)))) {
        final value = _number();
        token = Token(Tok.number, source.substring(start, _pos), start,
            startLine, newline, value);
      } else if (c == 0x22 || c == 0x27) {
        final value = _string(c);
        token = Token(Tok.string, source.substring(start, _pos), start,
            startLine, newline, value);
      } else if (c == 0x60) {
        final value = _template();
        token = Token(Tok.template, source.substring(start, _pos), start,
            startLine, newline, value);
      } else if (c == 0x2f && _regexAllowed(tokens)) {
        final value = _regex();
        token = Token(Tok.regex, source.substring(start, _pos), start,
            startLine, newline, value);
      } else {
        String? punct;
        for (final p in _punctuators) {
          if (source.startsWith(p, _pos)) {
            punct = p;
            break;
          }
        }
        if (punct == null) {
          throw JsSyntaxError(
              "Unexpected character '${source[_pos]}'", _line);
        }
        // `a?.5:b` is a conditional, not an optional chain.
        if (punct == '?.' &&
            _pos + 2 < source.length &&
            _isDigit(source.codeUnitAt(_pos + 2))) {
          punct = '?';
        }
        _pos += punct.length;
        if (untilCloseBrace) {
          if (punct == '{') depth++;
          if (punct == '}') {
            if (depth == 0) {
              tokens.add(Token(Tok.eof, '', start, startLine, newline)
                ..end = start);
              return tokens;
            }
            depth--;
          }
        }
        token = Token(Tok.punct, punct, start, startLine, newline);
      }
      token.end = _pos;
      tokens.add(token);
    }
  }

  bool _regexAllowed(List<Token> tokens) {
    if (tokens.isEmpty) return true;
    final prev = tokens.last;
    switch (prev.type) {
      case Tok.number:
      case Tok.string:
      case Tok.template:
      case Tok.regex:
        return false;
      case Tok.ident:
        return _regexAfterWords.contains(prev.text);
      case Tok.punct:
        return prev.text != ')' && prev.text != ']' && prev.text != '}';
      case Tok.eof:
        return true;
    }
  }

  /// Skips whitespace and comments; whether a line break was among them.
  bool _skipTrivia() {
    var newline = false;
    while (_pos < source.length) {
      final c = source.codeUnitAt(_pos);
      if (c == 0x0a) {
        newline = true;
        _line++;
        _pos++;
      } else if (c == 0x20 || c == 0x09 || c == 0x0d || c == 0xa0 || c == 0xfeff) {
        _pos++;
      } else if (c == 0x2f && _pos + 1 < source.length) {
        final next = source.codeUnitAt(_pos + 1);
        if (next == 0x2f) {
          while (_pos < source.length && source.codeUnitAt(_pos) != 0x0a) {
            _pos++;
          }
        } else if (next == 0x2a) {
          final end = source.indexOf('*/', _pos + 2);
          final stop = end < 0 ? source.length : end + 2;
          for (var i = _pos; i < stop; i++) {
            if (source.codeUnitAt(i) == 0x0a) {
              _line++;
              newline = true;
            }
          }
          _pos = stop;
        } else {
          break;
        }
      } else {
        break;
      }
    }
    return newline;
  }

  static bool _isDigit(int c) => c >= 0x30 && c <= 0x39;
  static bool _isIdentStart(int c) =>
      (c >= 0x61 && c <= 0x7a) ||
      (c >= 0x41 && c <= 0x5a) ||
      c == 0x5f ||
      c == 0x24 ||
      c > 0x7f;
  static bool _isIdentPart(int c) => _isIdentStart(c) || _isDigit(c);

  num _number() {
    final start = _pos;
    if (source.codeUnitAt(_pos) == 0x30 && _pos + 1 < source.length) {
      final radixChar = source[_pos + 1].toLowerCase();
      final radix = switch (radixChar) { 'x' => 16, 'o' => 8, 'b' => 2, _ => 0 };
      if (radix != 0) {
        _pos += 2;
        final digits = _pos;
        while (_pos < source.length &&
            (_isIdentPart(source.codeUnitAt(_pos)))) {
          _pos++;
        }
        final text = source.substring(digits, _pos).replaceAll('_', '');
        final value = int.tryParse(text, radix: radix);
        if (value == null) throw JsSyntaxError('Invalid number', _line);
        return value;
      }
    }
    void digits() {
      while (_pos < source.length) {
        final c = source.codeUnitAt(_pos);
        if (_isDigit(c) || c == 0x5f) {
          _pos++;
        } else {
          break;
        }
      }
    }

    digits();
    var isInt = true;
    if (_pos < source.length && source.codeUnitAt(_pos) == 0x2e) {
      isInt = false;
      _pos++;
      digits();
    }
    if (_pos < source.length &&
        (source.codeUnitAt(_pos) == 0x65 || source.codeUnitAt(_pos) == 0x45)) {
      final save = _pos;
      _pos++;
      if (_pos < source.length &&
          (source.codeUnitAt(_pos) == 0x2b ||
              source.codeUnitAt(_pos) == 0x2d)) {
        _pos++;
      }
      if (_pos < source.length && _isDigit(source.codeUnitAt(_pos))) {
        isInt = false;
        digits();
      } else {
        _pos = save;
      }
    }
    final text = source.substring(start, _pos).replaceAll('_', '');
    if (isInt) {
      final value = int.tryParse(text);
      if (value != null) return value;
    }
    final value = double.tryParse(text);
    if (value == null) throw JsSyntaxError('Invalid number', _line);
    return value;
  }

  /// Reads one escape sequence; `_pos` is just past the backslash.
  void _escape(StringBuffer out) {
    if (_pos >= source.length) {
      throw JsSyntaxError('Unterminated string', _line);
    }
    final c = source[_pos++];
    switch (c) {
      case 'n':
        out.write('\n');
      case 't':
        out.write('\t');
      case 'r':
        out.write('\r');
      case 'b':
        out.write('\b');
      case 'f':
        out.write('\f');
      case 'v':
        out.write('\v');
      case '0':
        out.writeCharCode(0);
      case 'x':
        final code = int.tryParse(
            source.substring(_pos, (_pos + 2).clamp(0, source.length)),
            radix: 16);
        if (code == null) throw JsSyntaxError('Invalid escape', _line);
        out.writeCharCode(code);
        _pos += 2;
      case 'u':
        if (_pos < source.length && source[_pos] == '{') {
          final end = source.indexOf('}', _pos);
          final code = end < 0
              ? null
              : int.tryParse(source.substring(_pos + 1, end), radix: 16);
          if (code == null) throw JsSyntaxError('Invalid escape', _line);
          out.writeCharCode(code);
          _pos = end + 1;
        } else {
          final code = int.tryParse(
              source.substring(_pos, (_pos + 4).clamp(0, source.length)),
              radix: 16);
          if (code == null) throw JsSyntaxError('Invalid escape', _line);
          out.writeCharCode(code);
          _pos += 4;
        }
      case '\r':
        if (_pos < source.length && source[_pos] == '\n') _pos++;
        _line++;
      case '\n':
        _line++;
      default:
        out.write(c);
    }
  }

  String _string(int quote) {
    _pos++;
    final out = StringBuffer();
    while (true) {
      if (_pos >= source.length) {
        throw JsSyntaxError('Unterminated string', _line);
      }
      final c = source.codeUnitAt(_pos);
      if (c == quote) {
        _pos++;
        return out.toString();
      }
      if (c == 0x5c) {
        _pos++;
        _escape(out);
      } else if (c == 0x0a) {
        throw JsSyntaxError('Unterminated string', _line);
      } else {
        out.writeCharCode(c);
        _pos++;
      }
    }
  }

  TemplateData _template() {
    _pos++;
    final strings = <String>[];
    final expressions = <List<Token>>[];
    var out = StringBuffer();
    while (true) {
      if (_pos >= source.length) {
        throw JsSyntaxError('Unterminated template literal', _line);
      }
      final c = source.codeUnitAt(_pos);
      if (c == 0x60) {
        _pos++;
        strings.add(out.toString());
        return TemplateData(strings, expressions);
      }
      if (c == 0x5c) {
        _pos++;
        _escape(out);
      } else if (c == 0x24 &&
          _pos + 1 < source.length &&
          source.codeUnitAt(_pos + 1) == 0x7b) {
        strings.add(out.toString());
        out = StringBuffer();
        final inner = Lexer(source, offset: _pos + 2, line: _line);
        expressions.add(inner.tokenize(untilCloseBrace: true));
        _pos = inner._pos;
        _line = inner._line;
      } else {
        if (c == 0x0a) _line++;
        out.writeCharCode(c);
        _pos++;
      }
    }
  }

  RegexData _regex() {
    _pos++;
    final start = _pos;
    var inClass = false;
    while (true) {
      if (_pos >= source.length || source.codeUnitAt(_pos) == 0x0a) {
        throw JsSyntaxError('Unterminated regular expression', _line);
      }
      final c = source.codeUnitAt(_pos);
      if (c == 0x5c) {
        _pos += 2;
        continue;
      }
      if (c == 0x5b) inClass = true;
      if (c == 0x5d) inClass = false;
      if (c == 0x2f && !inClass) break;
      _pos++;
    }
    final pattern = source.substring(start, _pos);
    _pos++;
    final flagsStart = _pos;
    while (_pos < source.length && _isIdentPart(source.codeUnitAt(_pos))) {
      _pos++;
    }
    return RegexData(pattern, source.substring(flagsStart, _pos));
  }
}
