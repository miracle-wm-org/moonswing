# Mooncalc

Calculations, unit conversions and number bases — and the arithmetic the shell's launcher
answers the same queries with.

- `lib/calc/` — the arithmetic, pure Dart with no Flutter: the expression gate and evaluator
  (`expression.dart`, over `math_expressions`), the unit table and converter
  (`unit_convert.dart`), number bases as `BigInt` (`number_base.dart`), and `answer.dart`, the
  three as one answer for the app's field. The shell's launcher imports the first three.
- `lib/calculator/` — the Calculator page: the tape, `ans` and what is typed (`CalculatorSession`), the field,
  the keypad.
- `lib/converter/`, `lib/programmer/` — the Converter and Programmer pages.
- `lib/time/` — the Time page: the formats a time is written in and the arithmetic between them
  (`time_formats.dart`, pure), the time zones (`zones.dart`, over `package:timezone`).
- `lib/app/` + `lib/main.dart` — the standalone app: the five pages in the shared app layout,
  in a `MoonswingStandaloneApp`. `mooncalc converter` opens on that page.

Everything the app needs from around it — theme, icons, controls, the clipboard — comes from
`package:moonswing_host`.

```sh
flutter run -d linux
flutter test
```

See "The host interface" and "The calculator" in the repository's `CLAUDE.md`.
