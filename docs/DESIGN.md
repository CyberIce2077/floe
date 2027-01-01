# Floe: design

Floe looks like a control panel: a black screen, orange outlines, kanji beside English, 45° cut corners, a monospaced
font, and color only where it means something. It's always dark, whatever macOS is set to. The code is in
`Sources/UI.swift`; `Eva` there is the palette.

## Rules

1. **Orange is structure.** Outlines, labels, keys and whatever is selected. Dimmed (`ember`, `line`) for anything quiet.
2. **A solid fill is a state**, with black bold text on it: green is fine, orange is warm, red is hot. A fine reading is
   only green text, so trouble is what you see first. A count, a glyph or a button is never filled. The marks for
   full-screen and other-Space windows are, because they are states too.
3. **Borders are 2 points**, all of them: `border` in `UI.swift`. At 1 point they were too faint. Only the rules between
   rows are thinner, since they separate and don't frame.
4. **Corners are cut**, top left and bottom right: 12 points on a panel, 6 on a button or the key hint, 5 on a switch.
   Tiles inside a panel, the selection and the marks are plain squares. Nothing is rounded but the app icon's tile and
   the Dock's border, which follows macOS's own corners.
5. **Kanji go next to English, never instead of it**, and only on section names, Settings, Quit and Allowed.
6. **Capitals for names, sentences for sentences.** `STAY AWAKE`, but "Display and Mac won't sleep." Window titles keep
   their own capitalization, since they aren't Floe's words.
7. **What isn't Floe's keeps its colors.** App icons and window previews are never tinted or covered with scanlines.

## Palette

| `Eva.` | Hex | Use |
|---|---|---|
| `orange` | `#FF9A1F` | Structure, keys, what's selected or on; warm |
| `ember` | `#B0702A` | Kanji, glyphs, a switch that's off |
| `line` | `#583916` | Borders, rules, empty meter segments |
| `blue` | `#3EA8E0` | Load and usage |
| `green` | `#5BE08A` | Fine, allowed |
| `red` | `#E8302A` | Hot, critical, removing permissions |
| `text` | `#E9E6E0` | What you read |
| `dim` | `#9A958C` | Details, hints, what isn't selected |
| `panel` | `#0B0907` | Panels, on pure black |

What's selected has an orange border and a 13% orange fill. The windows' color space is fixed to sRGB: left to follow
each display, they can flicker between two shades after moving to another one.

## Type

The system's monospaced font everywhere: readings 22 bold, names 12 bold, section labels 11 bold, details 11 regular.
Mono is wide, so in the switcher an app's name shrinks (to 9 points in the row, 10 in the card) before it loses its middle.

## Pieces

| Piece | Look |
|---|---|
| `Panel` | Near-black box with a `line` border; `cut: 0` for a tile inside one |
| `Chip` | Every button. The one to press is orange with a faint tint, the rest are quiet |
| `Switch` | Orange with its block on the right when on, `line` and `ember` when off, at 35% when disabled |
| `Badge` | A state: solid fill, black bold kanji and word |
| `Meter` | Slanted segments in blue, lit up to the value |
| `Scanlines` | Faint lines over the menu bar panel and Settings. Not over the switcher |

Temperatures turn warm at 80 °C and hot at 95 °C (`warmAt` and `hotAt` in `Sources/Tray.swift`).

The Dock gets a `line` border and a backing behind its glass: black, 30% transparent (`backing`), so the wallpaper
still comes through. The menu bar gets the same backing and a border along
its bottom edge only, since its other edges are the screen's.

Dock dots are 4-point orange squares. The menu bar icon stays a template image, and Stay awake's glint on it is orange,
darker (`#B85A00`) on a light menu bar. Those two follow the menu bar's appearance, not Floe's.

Buttons, switches and the lock show a hand pointer and keep their focus ring. VoiceOver reads only the English, in normal
case: `name()` and `heading()` take care of that.

## App icon

The menu bar icon's floe on black with an orange border: pale faceted ice above a waterline of slanted segments, a dim
outline for the larger part below it, and the glint. The ice isn't orange, because a solid orange fill means warm. The
rounded tile is macOS's shape. `swift Resources/icon.swift` draws it and writes `Resources/AppIcon.icns`.

## Words

| Kanji | English | Where |
|---|---|---|
| 監視 · 温度 · 記憶・通信 | System · Temperature and usage · Storage and network | Menu bar panel |
| 設定 · 終了 | Settings · Quit | Menu bar panel |
| 権限 · 窓 · 入力 · 本体 | Permissions · Windows · Mouse · System | Settings |
| 許可 | Allowed | A permission that's granted |
