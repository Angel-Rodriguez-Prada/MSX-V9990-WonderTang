# MSX-V9990-WonderTANG 0.5

English version · **[Versión en español](LEEME.md)** (the reference version)

## Which variant to choose

- **V9990 Standard** (*Estándar*): if you want a GFX9000 with high resolution, for its software and
  games.
- **V9990 Standard + Text** (*Estándar + Texto*): the same, plus the MSX text screen on the same
  HDMI monitor.
- **V9990 Pro Desktop** (*Pro Escritorio*): for ARdesk and programs written for the Pro. **It has no
  P1 or P2**: GFX9000 games that use those modes do not work with it.

Only one is flashed at a time; to change, flash another one over it.

## Files

| File | What it is | CheckSum |
|---|---|---|
| `msx-v9990-wondertang_estandar_0.5.fs` | **V9990 Standard** | `0x4A91` |
| `msx-v9990-wondertang_estandar-texto_0.5.fs` | **V9990 Standard + Text** | `0x304A` |
| `msx-v9990-wondertang_pro-escritorio_0.5.fs` | **V9990 Pro Desktop** | `0x0338` |
| `V9TEST.COM`, or `V9TEST.BAS` + `V9BAS.BIN` | test of B1-B4, P2 with two palettes and PSET/ADVANCE | |
| `B6TEST.COM`, or `B6TEST.BAS` + `B6BAS.BIN` | test of B6 (16 and 4 colours) and B5 | |
| `V9PAL3.COM`, `V9PAL4.COM` | palette read-back (the colour 0 fix) | |
| `TEXTO.COM` | text mode on the HDMI (Standard + Text only) | |
| `PROTEST.COM` | test of the Pro Desktop | |
| `SHA256SUMS.txt` | checksums of all of them | |

The `.COM` files run on MSX-DOS or Nextor. From BASIC, without DOS: `RUN"B6TEST.BAS"` or
`RUN"V9TEST.BAS"` (with its `.BIN` on the same disk).

## Flashing

Step by step in [`FLASHING.md`](../../FLASHING.md). For all three: Gowin Programmer, **External
Flash Mode**, **exFlash Erase,Program thru GAO-Bridge**, **Generic Flash**, address **0x000000**.

## What to expect

- **V9TEST**, on all three: B1 with a cross, 16 bars and three vertical lines on the right drawn
  with PSET/ADVANCE; then B2, B3, B4 and P2. **The first bar and the border, black.** On the Pro
  Desktop the P2 screens are empty: that is normal, it has no P2.
- **V9PAL3 and V9PAL4**: tables of numbers with what is in the palette. Correct is:
  - V9PAL3: A, C-F, I, J `00 00 00  00 00 10  00 10 00  00 10 10`; B all `1F`; G
    `01 02 03  04 05 06  1F...`; H `01 02 03...`.
  - V9PAL4: B-H `01 02 03  04 05 06  1F 1F 1F  1F 1F 1F` (D with `00` instead of `1F`, E with
    `11`-`16`); A, on the second line, `1F 1F 1F  01 02 03  04 05 06  1F 1F 1F`.
- **B6TEST**: three screens (B6 at 16 colours, B6 at 4, B5) with a white frame, 16 bars, a grid and
  a 1-pixel checkerboard.
- **With the Standard + Text**, at power-on the BASIC screen shows on the MSX's own output and also
  on the Tang's HDMI. When a program turns on the V9990 picture, the HDMI switches to it; when it
  ends, the text comes back. `TEXTO.COM`:

  | Command | What it does |
  |---|---|
  | `TEXTO 3` | automatic (the power-on mode) |
  | `TEXTO 2` | always the text |
  | `TEXTO 1 8 12` | the text in a window over the V9990 (x in steps of 8 pixels, y in steps of 4 lines) |
  | `TEXTO 0` | no text |

  SCREEN 0 only (40 and 80 columns); the MSX graphics modes (SCREEN 2-8) only come out on the MSX's
  own output.
- **PROTEST**, on the Pro Desktop: first it says on the MSX screen "V9990 Pro detectada" (detected),
  with its version and functions. Then, on the HDMI and with a key press between them, one screen
  per function: clipping, command queue, VRAM banks, fixed bars, text, 256 colours, fast commands
  (with the race against the blitter), windows and the 256-entry palette. At the end it locks the
  card and resets the V9990.

## Tested

On a **Philips NMS 8245** (MSX2, 3.58 MHz), on 2026-11-27:

- **Standard**: V9TEST correct, with the first bar and the border black. The same logic, with
  another placement, also with V9PAL3 and V9PAL4 correct.
- **Standard + Text**: V9TEST perfect and the text on the HDMI. The same logic, with another
  placement, also with V9PAL3 and V9PAL4 correct.
- **Pro Desktop**: all of PROTEST correct (also the fixed bars, without the 0.5b stripe), V9TEST and
  V9PAL3/V9PAL4 correct.

Compatibility with other cartridges checked in earlier versions with an SD Mapper and a GR8NET: the
cartridge only uses ports 60h-6Fh (and listens to 98h-9Bh in the Standard + Text).

## Known limits

- In B2 and B4 (no border) the monitor may crop the sides a little.
- Not tested with turbo (designed for 3.58 MHz).
- The pins of the Tang's memory (SDRAM) have no timing constraints in the build yet. The three
  builds of this version were chosen among several because they work well on the board. The Pro
  Desktop is somewhat tighter: on a noisier WonderTANG it could show a stray pixel. Improving this
  is planned for a coming version.
