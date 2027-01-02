---
title: Mooncalc
description: Calculations, unit conversions, number bases and times — the launcher's answers, in a window.
sidebar:
  order: 11
---

Mooncalc is the calculator. It answers what the [launcher](../../configuration/modules/launcher/)
does — a calculation, a unit conversion, a number base — with the same arithmetic, and keeps
what you work out. The shell does not have to be running. The mouse's back and forward buttons
step between its pages.

## Calculator

Type a calculation and the answer shows as you type; **Enter** (or **=**) keeps it on the tape
above the field. `ans` is the last answer, so `ans * 2` carries on from it. The field takes what the
launcher takes — `5 km to mi`, `0xff`, `255 in hex` — and a bare number too.

- **The keypad** types into the field at the caret, its keys coloured by what they are: `×`, `÷` and `−` are `*`, `/` and `-`, `√` is `sqrt(`.
  **C** (or **Escape**) clears the field; **⌫** deletes a character.
- **The tape**: click a line to put its answer back in the field; the copy button beside it
  copies it. The bin (**Clear tape**) empties it and forgets `ans`. The tape lasts as long as the window.

Supports `+ - * / ^ % !` (`%` is the remainder), parentheses, `sqrt`, `sin`, `cos`, `tan`,
`ln`, `log`, `abs`, `ceil`, `floor` and more, and `pi` and `e`. A product needs no sign (`2π`,
`3(4+1)`), `1.5e3` is 1500, and a bracket left open is closed for you.

## Scientific

The same calculator — the field, the tape and `ans` are shared — with the rest of the keys beside
the everyday ones: trigonometric and hyperbolic functions and their inverses, logarithms, powers
and roots, factorial, rounding, remainder, `π`, `ℯ` and **EE** (times ten to the power of).

**Rad** switches angles to degrees, and **Deg** back; *Degrees* under the field says so on
either page.

| Typed | |
| --- | --- |
| `asin` `acos` `atan` | inverse functions (`arcsin` works too) |
| `sinh` `cosh` `tanh`, `asinh` `acosh` `atanh` | hyperbolic functions |
| `log(x)`, `log(b, x)` | logarithm to base 10, or to base `b` |
| `cbrt(x)`, `nrt(n, x)` | cube root, or the `n`th root |

## Converter

Pick a tab for the kind of quantity — length, mass, temperature, volume, area, speed, time, data, pressure,
energy or angle — type an amount and choose its unit: every other unit is listed with what it
comes to, each with a copy button.

## Programmer

A whole number in decimal, hexadecimal, binary and octal at once, grouped for reading, with how
many bits it takes and the word it fits in. Type it in the base chosen above the field, or with
a prefix — `0x`, `0b`, `0o` — in any. Switching the base rewrites what is typed in it. Each copy
button copies the number with its prefix.

## Time

**Now** is the current time — local, UTC, ISO 8601, Unix seconds and milliseconds, and the ISO
week — ticking as you watch.

**Convert** takes a time in one form and lists it in all the others: readable, ISO 8601, RFC 2822,
Unix seconds to nanoseconds, Julian date, Windows FILETIME, .NET ticks, NTP and Apple seconds. Type
a Unix time or a date such as `2027-01-02 15:04`; **Automatic** works out which it is, and **Read
as** names it when it cannot. The clock button fills in the time now.

To move between time zones, pick the one the time is **from** and the one it goes **to**. A time
that says its own offset (`2027-01-02T15:04:05+01:00`) keeps it.

## Install and run

It comes with the [snap](../install/): start **Mooncalc** from your launcher, or run `mooncalc`
(`moonswing.mooncalc` if the install script could not add the alias). `mooncalc scientific`,
`mooncalc converter`, `mooncalc programmer` or `mooncalc time` opens on that page.

From source, `make install` installs it beside the shell (see [Build from source](../build/));
on its own:

```sh
make install-mooncalc
```

## What it shares with the shell

- **The arithmetic.** The launcher's calculator, unit converter and number bases are
  Mooncalc's: a query answers the same in either. The launcher's angles are always in radians.
- **The calculator.** The [`calculator` module](../../configuration/modules/calculator/) opens the
  Calculator page from the bar, with a tape of its own.
- **The theme.** Mooncalc is drawn in your active Moonswing theme, and follows a theme switch.
