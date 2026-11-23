# MSX-V9990-WonderTANG 0.4

English version · **[Versión en español](LEEME.md)** (the reference version)

## Files

| File | What it is | CheckSum |
|---|---|---|
| `msx-v9990-wondertang_texto_0.4.fs` | **V9990 + the MSX text on the HDMI**, with P2 with two palettes and PSET/ADVANCE fixed. The recommended one | `0x2DDB` |
| `msx-v9990-wondertang_solo_0.3.fs` | the V9990 only (with B5/B6), without the 0.4 fixes | `0x188C` |
| `B6TEST.COM`, or `B6TEST.BAS` + `B6BAS.BIN` | test of B6 (16 and 4 colours) and B5 | |
| `V9TEST.COM`, or `V9TEST.BAS` + `V9BAS.BIN` | test of B1-B4, P2 with two palettes and PSET/ADVANCE | |
| `TEXTO.COM` | text mode on the HDMI | |
| `SHA256SUMS.txt` | checksums of all of them | |

The `.COM` files run on MSX-DOS or Nextor. From BASIC, without DOS: `RUN"B6TEST.BAS"` or
`RUN"V9TEST.BAS"` (with its `.BIN` on the same disk).

## Flashing

With the MSX switched off and the Tang connected by USB only, in Gowin Programmer:

1. **Scan Device** → GW2AR-18C (if it is not detected, keep S1 pressed while plugging the USB).
2. Double click on **Operation**: Access Mode **External Flash Mode**, Operation **exFlash
   Erase,Program thru GAO-Bridge**, the `.fs`, Device **Generic Flash**, address **0x000000**.
3. **Save** → **Program/Configure**, until "Finished".
4. Unplug the USB, put the cartridge in the MSX and switch it on.

## What to expect

- **With the text variant**, at power-on the BASIC screen shows on the MSX's own output and also on
  the Tang's HDMI. When a program turns on the V9990 picture, the HDMI switches to it; when it
  ends, the text comes back. `TEXTO.COM`:

  | Command | What it does |
  |---|---|
  | `TEXTO 3` | automatic (the power-on mode) |
  | `TEXTO 2` | always the text |
  | `TEXTO 1 8 12` | the text in a window over the V9990 (x in steps of 8 dots, y in steps of 4 lines) |
  | `TEXTO 0` | no text |

  SCREEN 0 only (40 and 80 columns); the MSX graphic modes (SCREEN 2-8) only come out on the MSX's
  own video output.
- **B6TEST**: three screens (B6 at 16 colours, B6 at 4, B5) with a white frame, 16 bars, a grid and
  a 1-dot checkerboard.
- **V9TEST**: B1 with three vertical lines on the right drawn with PSET/ADVANCE (solid, dotted,
  solid), B2, B3, B4, and P2: plain white and, after a key, white and red stripes 2 dots wide.

## Tested

On a **Philips NMS 8245** (MSX2, 3.58 MHz), with the Tang in the rear slot:

- the text variant 0.4: the text on the HDMI (automatic, window, off), B6TEST, the whole V9TEST,
  with an SD Mapper in the other slot;
- the V9990-only 0.3: B6TEST, a GFX9000 game, ARdesk 1.1, with the SD Mapper and with a GR8NET,
  more than 20 minutes on.

Limits: in B2 and B4 the monitor may crop the sides a little and the last two lines at the bottom
are lost; not tested with turbo (designed for 3.58 MHz). The cartridge only uses ports 60h-6Fh (and
listens to 98h-9Bh in the text variant): it works together with other cartridges.
