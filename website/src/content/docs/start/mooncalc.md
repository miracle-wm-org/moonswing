---
title: Mooncalc
description: Calculations, unit conversions and number bases — the launcher's answers, in a window.
sidebar:
  order: 11
---

Mooncalc is the calculator. It answers what the [launcher](../../configuration/modules/launcher/)
does — a calculation, a unit conversion, a number base — with the same arithmetic, and keeps
what you work out. The shell does not have to be running. The mouse's back and forward buttons
step between its pages.

## Calculator

Type a calculation and the answer shows as you type; **Enter** (or **=**) keeps it on the tape
above. `ans` is the last answer, so `ans * 2` carries on from it. The field takes what the
launcher takes — `5 km to mi`, `0xff`, `255 in hex` — and a bare number too.

- **The keypad** types into the field: `×`, `÷` and `−` are `*`, `/` and `-`, `√` is `sqrt(`.
  **C** (or **Escape**) clears the field; **⌫** deletes a character.
- **The tape**: click a line to put its answer back in the field; the copy button beside it
  copies it. **Clear tape** empties it and forgets `ans`. The tape lasts as long as the window.

Supports `+ - * / ^ % !` (`%` is the remainder), parentheses, `sqrt`, `sin`, `cos`, `tan`,
`ln`, `log`, `abs`, `ceil`, `floor` and more, and `pi` and `e`.

## Converter

Pick a kind of quantity — length, mass, temperature, volume, area, speed, time, data, pressure,
energy or angle — type an amount and choose its unit: every other unit is listed with what it
comes to, each with a copy button.

## Programmer

A whole number in decimal, hexadecimal, binary and octal at once, grouped for reading, with how
many bits it takes and the word it fits in. Type it in the base chosen above the field, or with
a prefix — `0x`, `0b`, `0o` — in any. Switching the base rewrites what is typed in it. Each copy
button copies the number with its prefix.

## Install and run

It comes with the [snap](../install/): start **Mooncalc** from your launcher, or run `mooncalc`
(`moonswing.mooncalc` if the install script could not add the alias). `mooncalc converter` or
`mooncalc programmer` opens on that page.

From source, `make install` installs it beside the shell (see [Build from source](../build/));
on its own:

```sh
make install-mooncalc
```

## What it shares with the shell

- **The arithmetic.** The launcher's calculator, unit converter and number bases are
  Mooncalc's: a query answers the same in either.
- **The theme.** Mooncalc is drawn in your active Moonswing theme, and follows a theme switch.
