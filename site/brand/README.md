# Cadence brand

Liquid metal on black: folds that catch the light once, going blue, cream, orange and
red. The palette and the look come from the owner's reference. [sheet.jpg](sheet.jpg)
shows everything on one page.

## Logo

A keyboard key with a channel melted into it. The opening reads as a C. It is a single
flat shape, so it works in one colour and at the size of a menu bar icon.

| File | Use |
|---|---|
| `logo/lockup-*.svg` | Logo and name together |
| `logo/mark-*.svg` | Logo alone |
| `logo/wordmark-*.svg` | Name alone, as outlines |
| `logo/lockup-ultra-*.svg` | Mark, "Cadence" and ULTRA, for Ultra mode |
| `logo/ultra-wordmark*.svg` | ULTRA alone |
| `logo/favicon.svg` | Browser tab; follows light and dark |
| `logo/mark-ultra*.svg` | Ultra mark, for small places such as the menu bar |
| [`packaging/icon.png`](../../packaging/icon.png) | App icon, 1024 by 1024 |
| `social.png` | Link previews |

`cream` files go on dark backgrounds and `ink` files on light ones. Use the logo only in
cream or ink. Do not put colour, a gradient or an outline on it. When it sits on the
liquid, keep it away from the cream folds, which would blur its edge.

Ultra is the one exception, approved by the owner on 2027-01-01: `lockup-ultra-cream.svg`,
`ultra-wordmark.svg` and `mark-ultra.svg` have the liquid colours flowing inside them. It stops
for people who ask for less motion. Use the flat `-cream` or `-ink` files where one colour is
needed, including a menu bar template icon.

## Colour

| Name | Value | Job |
|---|---|---|
| Ink | `#07080F` | Background. Most of any picture stays this colour |
| Cream | `#FFF0DC` | Text, the logo, main buttons |
| Orange | `#FF8F2B` | The text caret, keyboard focus, the side of the key |
| Red | `#E8382C` | The liquid only |
| Blue | `#1F4BFF` | The liquid only |

Cream on ink has a contrast of 17.7 to 1. Red and blue are too dark for small text on
ink. Text never sits on moving liquid: give it ink behind it.

## Type

Host Grotesk at medium weight, set large and tight, for headlines and text. Geist Mono
for commands and colour values. Both use the SIL Open Font License, in `fonts/`.

## Words

Say what happens, in short everyday sentences. The headline is "Ultra fast bare-metal
voice dictation on your Mac", with the Apple logo in place of the last word. Claims have to match the measurements in [GOALS.md](../../GOALS.md).

## The liquid

[liquid.js](../liquid.js) draws it live. It moves slowly, stirs under the
pointer, and stands still for people who ask their system for less motion.
