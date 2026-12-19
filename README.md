# MSX-V9990-WonderTANG

English version · **[Versión en español](README.es.md)** (the reference version)

A **V9990** cartridge (the chip of the GFX9000) for MSX, on the **WonderTANG 2.00b/2.02b** (Tang
Nano 20K). It plugs into an MSX slot and outputs the V9990 picture through the Tang's **HDMI**.

> **To program it:** all the technical documentation (ports, registers, modes, blitter and the Pro
> Desktop functions) is in the guide **[Programming the V9990](http://msxclub.es/en/guias/programar-v9990)**, on msxclub.es.

## Why it exists

This project was born from a concrete need: finding a **higher-resolution graphics card for
ARdesk**, the graphical desktop for the MSX2 ([www.msxclub.es](http://msxclub.es)). A desktop with windows, menus and text needs more
pixels than the MSX2 VDP can give, and the V9990 has the **B5 and B6** modes (640×400 and
640×480), exactly the ones needed.

The starting point was [V9990TANG](https://github.com/Papipapito/V9990TANG), which already put a
V9990 on the WonderTANG. But it lacked precisely B5 and B6, which nobody had done in an FPGA. While
adding them and testing them on a real MSX, the project grew in two directions:

- **the V9990 Standard**, a complete V9990 compatible with the GFX9000, with B5 and B6;
- **the V9990 Pro Desktop**, which adds what a desktop needs: the MSX sends commands to the card
  instead of sending pixels.

## The variants

All of them come from this same project and share the code; what changes is the configuration
(`fpga/config/`) and its build script. The file names keep the Spanish names (*estandar*, *texto*,
*escritorio*).

| Variant | What it is | What for |
|---|---|---|
| **V9990 Standard** (*Estándar*) | the complete V9990, with B5/B6 at 640×480 on the HDMI | GFX9000 software and games, and high resolution |
| **V9990 Standard + Text** (*Estándar + Texto*) | the Standard plus the MSX text screen (SCREEN 0) on the same HDMI | working with a single monitor |
| **V9990 Pro Desktop** (*Pro Escritorio*) | a V9990 that, once unlocked, adds functions for a graphical desktop; without the P1 and P2 pattern modes | ARdesk and programs written for the Pro |

### V9990 Standard

- **The complete V9990** (tiny9990 core): P1 and P2 modes, bitmap modes B1-B4, direct colour (YJK,
  YUV, 256 and 32768 colours), PAL, interlace, cursors, blitter, interrupts. Ports 60h-6Fh, like a
  GFX9000.
- **B5 and B6** (640×400 and 640×480), with 4 and 16 colours. In B5/B6 the HDMI output switches to
  a real 640×480. The original GFX9000 cannot output B6 (it lacks the 25 MHz crystal); this card
  can.
- **Checked against Yamaha's manual**, page by page: P2 with its two palettes, PSET and ADVANCE
  moving the "pen" like the chip, colour 0, the software reset, interrupts, and a palette write
  that left garbage in colour 0. All of it, in
  [`DIFFERENCES.md`](DIFFERENCES.md).

It has no memory, no Nextor and no sound: it only answers the V9990 ports, so it works together
with another cartridge (SD, memory, network).

### V9990 Standard + Text

The same, plus **the MSX text screen on the HDMI**: SCREEN 0 at 40 and 80 columns comes out on the
same monitor, full screen while the V9990 shows nothing, or in a window over its picture. The
cartridge listens to what the MSX writes to its own VDP (98h-9Bh), without answering or driving
the slot lines. `TEXTO.COM` selects the mode.

### V9990 Pro Desktop

Before unlocking it is a normal V9990, but **without the P1 and P2 pattern modes**, which a desktop
does not use: that leaves room in the FPGA for the rest. So GFX9000 games that use P1 or P2 do not
work with this variant; the Standard is for them. Once unlocked it adds:

- **Clipping** for the blitter, so nothing is drawn outside a window.
- **Command queue**: the MSX leaves several commands in a row and the card runs them on its own.
- **2 MB of VRAM** in four 512 KB banks, to keep backgrounds, images and fonts.
- **Fixed bars** at the top and bottom that do not move with the scroll.
- **Hardware text**, proportional, one OUT per character.
- **640×480 and 640×400 at 256 colours**, with a **256-entry palette**.
- **Fast commands**: fills and copies almost three times faster than the blitter (measured on the
  board).
- **16 hardware windows**: moving, raising or closing a window means changing a few registers,
  without repainting what was underneath.

`PROTEST.COM` tests them one by one; how to use them, in the guide
[Programming the V9990](http://msxclub.es/en/guias/programar-v9990).

## Status (2026-11-27): version 0.5

The files to flash are in the GitHub **Releases**, one per version. What changes in each one, in
[`CHANGELOG.md`](CHANGELOG.md) (Spanish); the guide for each one (what to flash, what to expect,
what has been tested), in [`versiones/`](versiones/).

| Variant | Release file | Tested on the board |
|---|---|---|
| **V9990 Standard** | `msx-v9990-wondertang_estandar_0.5.fs` | **Yes** |
| **V9990 Standard + Text** | `msx-v9990-wondertang_estandar-texto_0.5.fs` | **Yes** |
| **V9990 Pro Desktop** | `msx-v9990-wondertang_pro-escritorio_0.5.fs` | **Yes**: all of PROTEST |

Tested on a **Philips NMS 8245** (MSX2), also together with other cartridges (SD Mapper, GR8NET).
What has been tested with each one, in [`versiones/0.5/README.md`](versiones/0.5/README.md).
Known limits: in B2 and B4 (no border) the monitor may crop the sides a little; designed for
3.58 MHz (not tested with turbo).

## Flashing

Step-by-step guide, with what to do if the Tang is not detected: **[`FLASHING.md`](FLASHING.md)**.

In short: with the MSX switched off and the Tang connected by USB only, in **Gowin Programmer**:
Scan Device (GW2AR-18C) → double click on Operation → **External Flash Mode**, **exFlash
Erase,Program thru GAO-Bridge**, the `.fs`, **Generic Flash**, address **0x000000** → Save →
Program/Configure.

Test programs for the MSX (in the release):

| Program | What it does |
|---|---|
| `V9TEST.COM` (or `V9TEST.BAS` + `V9BAS.BIN`) | B1-B4, P2 with two palettes and chained PSET/ADVANCE |
| `B6TEST.COM` (or `B6TEST.BAS` + `B6BAS.BIN` from BASIC) | B6 at 16 and 4 colours and B5: frame, bars, grid and checkerboard |
| `TEXTO.COM` | text mode on the HDMI: `TEXTO 0` off, `1 x y` window, `2` always, `3` automatic |
| `PROTEST.COM` | the functions of the Pro Desktop, one screen per function |

## Source code

This repository has what you need to use the card: the files to flash (in the **Releases**), the
test programs, the guides and the notes of each version. The source code (the FPGA, the MSX
programs and the simulation testbenches) is in a private repository, by invitation. If you want to
collaborate, get in touch through [www.msxclub.es](http://msxclub.es).

## Documentation

**[Programming the V9990](http://msxclub.es/en/guias/programar-v9990)** (msxclub.es): the guide to programming the three
variants: ports, registers, modes, palette, VRAM, blitter, interrupts and the Pro Desktop with its
extended registers.

**[`DIFFERENCES.md`](DIFFERENCES.md)**: how it is like and unlike Yamaha's V9990, and what has
been fixed compared with tiny9990 and V9990TANG, with the status of each point.

## How it was made

- **Design:** Angel Rodríguez Prada.
- **FPGA code:** Claude (Anthropic).

## Credits

This project builds on the work of others, in this order:

1. **[tnCart](https://github.com/buppu3/tnCart)**, by **Shinobu Hashimoto (buppu3)**: the cartridge
   for the Tang Nano 20K and the **tiny9990** core, the V9990 in FPGA.
2. **[tnCartWonder](https://github.com/herraa1/tnCartWonder)**, by **Albert Herranz (herraa1)**: the
   port of tnCart to the WonderTANG 2.00b/2.02b (pins, clocks, bus, SDRAM, HDMI).
3. **[V9990TANG](https://github.com/Papipapito/V9990TANG)**, by **Papipapito**: the "V9990 only"
   cartridge for the WonderTANG, with a hardened slot bus, PAL, SDRAM refresh, the timing gate and
   the simulation testbenches; with core fixes taken from the **MSXimus Z**.
4. **This project**, by **Angel Rodríguez Prada** ([www.msxclub.es](http://msxclub.es)): B5/B6 and the 640×480 output, the MSX text on the
   HDMI, the check against Yamaha's manual, the V9990 Pro Desktop, the test programs and the tests
   on a real MSX.

References used: Yamaha's *V9990 Application Manual* (the reference),
[openMSX](https://github.com/openMSX/openMSX) (its V9990 emulation) and
[rampa069's V9990](https://github.com/rampa069/v9990) (VHDL).

## License

BSD 3-Clause (see [`LICENSE`](LICENSE)), with the notices of Shinobu Hashimoto, Albert Herranz,
Papipapito and Angel Rodríguez Prada. The new Pro files (`fpga/v9990/pro/` and
`fpga/src/peripheral/video/pro_capa.sv`) are under the MIT License, as their headers say. Other
exceptions (detailed in `LICENSE`): Gowin's encrypted DVI_TX IP in `fpga/src/board/rev1/dvi_tx/`
and the reports generated by the Gowin tools in `fpga/reports/`.
