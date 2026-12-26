import 'package:flutter_test/flutter_test.dart';
import 'package:moonqml/src/js/ast.dart';
import 'package:moonqml/src/js/builtins.dart';
import 'package:moonqml/src/js/date_format.dart';
import 'package:moonqml/src/js/parser.dart';
import 'package:moonqml/src/js/values.dart';

Object? run(String source) {
  final env = Env(null)..vars = createGlobals(console: (_, _) {});
  final scope = Env(env)..isFunction = true;
  return parseJs(source).run(scope);
}

void main() {
  test('arithmetic and precedence', () {
    expect(run('1 + 2 * 3'), 7);
    expect(run('(1 + 2) * 3'), 9);
    expect(run('2 ** 3 ** 2'), 512);
    expect(run('7 / 2'), 3.5);
    expect(run('6 / 2'), 3);
    expect(run('7 % 3'), 1);
    expect(run('-7 % 3'), -1);
    expect(toStr(run('1 / 0')), 'Infinity');
    expect(toStr(run('0.1 + 0.2')), '0.30000000000000004');
    expect(run('"a" + 1 + 2'), 'a12');
    expect(run('1 + 2 + "a"'), '3a');
    expect(run('"5" * "2"'), 10);
    expect(run('5 & 3 | 8'), 9);
    expect(run('1 << 31'), -2147483648);
    expect(run('-1 >>> 28'), 15);
    expect(run('typeof 1 + typeof "s" + typeof undefined + typeof null'),
        'numberstringundefinedobject');
    expect(run('typeof nope'), 'undefined');
  });

  test('equality and truthiness', () {
    expect(run('1 == "1"'), true);
    expect(run('1 === "1"'), false);
    expect(run('null == undefined'), true);
    expect(run('null === undefined'), false);
    expect(run('NaN == NaN'), false);
    expect(run('!!"" || !!0 || !!null || !!NaN'), false);
    expect(run('!![] && !!{}'), true);
    expect(run('null ?? "d"'), 'd');
    expect(run('0 ?? "d"'), 0);
    expect(run('0 || "d"'), 'd');
    expect(run('"a" < "b" && 2 < 10 && "2" < 10'), true);
  });

  test('variables, closures and hoisting', () {
    expect(run('var a = 1; let b = 2; const c = 3; a + b + c'), 6);
    expect(run('function f() { return g(); } function g() { return 4; } f()'), 4);
    expect(run('var fns = []; for (let i = 0; i < 3; i++) fns.push(() => i); '
        'fns.map(f => f()).join("")'), '012');
    expect(run('function counter() { var n = 0; return function() { return ++n; } } '
        'var c = counter(); c(); c(); c()'), 3);
    expect(run('var x = 1; { let x = 2; } x'), 1);
    expect(run('function f() { return typeof v; var v = 1; } f()'), 'undefined');
    expect(run('function f(a, b = a * 2, ...rest) { return a + b + rest.length; } '
        'f(1) + f(1, 1, 1, 1)'), 3 + 4);
    expect(run('function f() { return arguments.length; } f(1, 2, 3)'), 3);
  });

  test('control flow', () {
    expect(run('var s = 0; for (var i = 0; i < 5; i++) { if (i == 3) continue; '
        'if (i == 4) break; s += i; } s'), 3);
    expect(run('var s = ""; for (var k in {a: 1, b: 2}) s += k; s'), 'ab');
    expect(run('var s = 0; for (const v of [1, 2, 3]) s += v; s'), 6);
    expect(run('var i = 0; while (i < 3) i++; i'), 3);
    expect(run('var i = 0; do { i++; } while (i < 3); i'), 3);
    expect(run('function f(x) { switch (x) { case 1: return "one"; case 2: '
        'case 3: return "few"; default: return "many"; } } f(1) + f(3) + f(9)'),
        'onefewmany');
    expect(run('var r; try { throw new Error("boom"); } catch (e) { r = e.message; } '
        'finally { r += "!"; } r'), 'boom!');
    expect(run('var r; try { null.x; } catch (e) { r = e instanceof TypeError; } r'),
        true);
    expect(run('outer: for (var i = 0; i < 3; i++) { for (var j = 0; j < 3; j++) '
        '{ if (j == 1) continue outer; if (i == 2) break outer; } } i'), 2);
    expect(run('var x = 5; x > 3 ? "big" : "small"'), 'big');
  });

  test('objects, arrays and destructuring', () {
    expect(run('var o = {a: 1, "b": 2, [`c`]: 3}; o.a + o["b"] + o.c'), 6);
    expect(run('var a = 1; var o = {a, f() { return this.a + 1; }}; o.f()'), 2);
    expect(run('var {a, b: {c}, d = 4} = {a: 1, b: {c: 3}}; a + c + d'), 8);
    expect(run('var [x, , y = 9, ...rest] = [1, 2, undefined, 4, 5]; '
        'x + y + rest.length'), 12);
    expect(run('var a = 1, b = 2; [a, b] = [b, a]; a * 10 + b'), 21);
    expect(run('var o = {...{a: 1}, b: 2}; Object.keys(o).join()'), 'a,b');
    expect(run('[...[1, 2], ...[3]].length'), 3);
    expect(run('Math.max(...[1, 5, 3])'), 5);
    expect(run('var o = {a: {b: null}}; o.a.b?.c'), undefined);
    expect(run('var o = null; o?.a.b.c'), undefined);
    expect(run('var o = {}; o.f?.()'), undefined);
    expect(run('var o = {n: 1}; o.n++; o.n += 5; o.n'), 7);
    expect(run('var o = {}; o.a ??= 3; o.a ||= 4; o.a &&= 5; o.a'), 5);
    expect(run('"a" in {a: 1}'), true);
    expect(run('var o = {a: 1}; delete o.a; "a" in o'), false);
    expect(run('function P(x) { this.x = x; } P.prototype.dbl = function() '
        '{ return this.x * 2; }; new P(4).dbl()'), 8);
  });

  test('strings', () {
    expect(run('"Hello".toUpperCase() + "abc".length'), 'HELLO3');
    expect(run('"a,b,,c".split(",").length'), 4);
    expect(run('"a1b22c".split(/\\d+/).join("-")'), 'a-b-c');
    expect(run('"  x ".trim() + "|"'), 'x|');
    expect(run('"abc".slice(-2) + "abc".substring(2, 0) + "abc".substr(1, 1)'),
        'bcabb');
    expect(run('"5".padStart(3, "0") + "x".repeat(2)'), '005xx');
    expect(run('"a-b-c".replace("-", "+")'), 'a+b-c');
    expect(run('"a-b-c".replace(/-/g, "+")'), 'a+b+c');
    expect(run('"john smith".replace(/(\\w+) (\\w+)/, "\$2 \$1")'), 'smith john');
    expect(run('"abc".replace(/b/, m => m.toUpperCase())'), 'aBc');
    expect(run('"a-b".replaceAll("-", "")'), 'ab');
    expect(run('"x=12;y=7".match(/(\\w)=(\\d+)/)[2]'), '12');
    expect(run('"x=12;y=7".match(/\\d+/g).join()'), '12,7');
    expect(run('"x=12".match(/z/)'), null);
    expect(run('"abc".match(/b/).index'), 1);
    expect(run('/^\\d+\$/.test("123")'), true);
    expect(run('`a\${1 + 1}b\${"c"}`'), 'a2bc');
    expect(run('"abc".includes("b") && "abc".startsWith("a") && "abc".endsWith("c")'),
        true);
    expect(run('"abc".indexOf("c") + "abc".charAt(1) + "abc"[0]'), '2ba');
    expect(run('"%1 of %2".arg(3).arg("x")'), '3 of x');
    expect(run('"abc".charCodeAt(0) + String.fromCharCode(66)'), '97B');
    expect(run('var re = /a/g; var n = 0; while (re.exec("aaa")) n++; n'), 3);
  });

  test('arrays', () {
    expect(run('[3, 1, 2].sort().join()'), '1,2,3');
    expect(run('[10, 9, 1].sort((a, b) => a - b).join()'), '1,9,10');
    expect(run('[1, 2, 3].map(x => x * 2).filter(x => x > 2).reduce((a, b) => a + b, 0)'),
        10);
    expect(run('var a = [1, 2, 3]; a.push(4); a.shift(); a.unshift(0); a.pop(); a.join("")'),
        '023');
    expect(run('var a = [1, 2, 3, 4]; a.splice(1, 2, "x").length + a.join("")'),
        '21x4');
    expect(run('[1, [2, [3]]].flat(2).length'), 3);
    expect(run('[1, 2, 3].find(x => x > 1) + [1, 2, 3].findIndex(x => x > 5)'), 1);
    expect(run('[1, 2].includes(2) && [1, 2].indexOf(3) == -1 && Array.isArray([])'),
        true);
    expect(run('[1, 2, 3].slice(-2).concat([9], 8).reverse().join()'), '8,9,3,2');
    expect(run('var a = []; a[2] = 1; a.length'), 3);
    expect(run('var a = [1, 2, 3]; a.length = 1; a.join()'), '1');
    expect(run('Array.from({length: 3}, (_, i) => i * 2).join()'), '0,2,4');
    expect(run('[1, 2, 3].some(x => x > 2) && [1, 2, 3].every(x => x > 0)'), true);
    expect(run('[..."ab"].join("-")'), 'a-b');
    expect(run('new Array(3).fill(0).join("")'), '000');
  });

  test('numbers, Math and JSON', () {
    expect(run('(3.14159).toFixed(2)'), '3.14');
    expect(run('(255).toString(16)'), 'ff');
    expect(run('parseInt("42px") + parseFloat("1.5e1x")'), 57);
    expect(run('parseInt("ff", 16)'), 255);
    expect(toStr(run('parseInt("x")')), 'NaN');
    expect(run('Math.round(2.5) + Math.round(-2.5) + Math.floor(-0.5)'), 3 - 2 - 1);
    expect(run('Math.min(1, 2) + Math.abs(-3) + Math.sqrt(16)'), 8);
    expect(run('Number("12") + Number(true) + Number("")'), 13);
    expect(run('String(12) + (1e21).toString()'), '121e+21');
    expect(run('JSON.stringify({a: [1, "x", null], b: undefined, c: true})'),
        '{"a":[1,"x",null],"c":true}');
    expect(run('JSON.parse("{\\"a\\": [1, 2]}").a[1]'), 2);
    expect(run('JSON.stringify([1], null, 2)'), '[\n  1\n]');
    expect(run('isNaN("x") && !isFinite(1 / 0) && Number.isInteger(3.0)'), true);
    expect(run('var m = new Map([[1, "a"]]); m.set(2, "b"); m.get(1) + m.size'), 'a2');
    expect(run('new Set([1, 1, 2]).size'), 2);
    expect(run('encodeURIComponent("a b&c")'), 'a%20b%26c');
  });

  test('dates', () {
    expect(run('new Date(2026, 11, 25, 9, 5, 7).getMonth()'), 11);
    expect(run('var d = new Date(2026, 0, 31); d.setDate(d.getDate() + 1); '
        'd.getMonth() + "-" + d.getDate()'), '1-1');
    expect(run('new Date(2026, 11, 25).getDay()'), 5);
    expect(run('typeof Date.now()'), 'number');
    expect(run('new Date(0).getTime()'), 0);
    expect(run('new Date("2026-12-25T10:00:00").getHours()'), 10);
    final t = DateTime(2026, 12, 25, 15, 4, 9, 42);
    expect(formatQtDateTime(t, 'ddd MMM d hh:mm:ss AP yyyy'),
        'Fri Dec 25 03:04:09 PM 2026');
    expect(formatQtDateTime(t, 'HH:mm'), '15:04');
    expect(formatQtDateTime(t, "dddd, 'the' d 'of' MMMM yy"),
        'Friday, the 25 of December 26');
    expect(formatQtDateTime(t, 'h:m:s.zzz ap'), '3:4:9.042 pm');
    expect(formatWithOptions(t, {'hour': '2-digit', 'minute': '2-digit'},
        'toLocaleTimeString'), '03:04 PM');
    expect(formatWithOptions(t, {'hour': '2-digit', 'minute': '2-digit',
        'hour12': false}, 'toLocaleTimeString'), '15:04');
    expect(formatWithOptions(t, {'weekday': 'short', 'month': 'short',
        'day': 'numeric'}, 'toLocaleDateString'), 'Fri, Dec 25');
  });

  test('syntax errors name what is wrong', () {
    expect(() => parseJs('var = 3'), throwsA(isA<Exception>()));
    expect(() => parseJs('class A {}'),
        throwsA(predicate((e) => '$e'.contains('Classes'))));
    expect(() => run('undefinedName + 1'),
        throwsA(predicate((e) => '$e'.contains('undefinedName is not defined'))));
    expect(() => run('function f() { return f(); } f()'),
        throwsA(predicate((e) => '$e'.contains('Maximum call stack'))));
  });

  test('automatic semicolons and comments', () {
    expect(run('var a = 1\nvar b = 2 // c\n/* d */ a + b'), 3);
    expect(run('var a = 1\n;[a].length'), 1);
    expect(run('function f() { return\n1 } f()'), undefined);
    expect(run('var x = 4; x /= 2; x / 2'), 1);
  });
}
