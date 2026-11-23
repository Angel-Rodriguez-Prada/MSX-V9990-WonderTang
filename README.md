# MSX-V9990-WonderTANG

English version · **[Versión en español](README.es.md)** (the reference version)

A **V9990** cartridge (the chip of the GFX9000) for MSX, on the **WonderTANG 2.00b/2.02b** (Tang
Nano 20K). It plugs into an MSX slot and outputs the V9990 picture through the Tang's **HDMI**.

## What it has

- **The full V9990** (tiny9990 core): pattern modes P1 and P2, bitmap modes B1-B4, direct colour
  (YJK, YUV, 256 and 32768 colours), PAL, interlace, cursors, blitter, interrupts. Ports 60h-6Fh,
  like a GFX9000.
- **B5 and B6** (640×400 and 640×480), the high-resolution modes the tiny9990 did not have. In
  B5/B6 the HDMI output switches to a real 640×480 (full screen).
- **The MSX text screen on the HDMI** (in the "texto" variant): SCREEN 0 at 40 and 80 columns comes
  out on the same monitor, full screen while the V9990 shows nothing, or in a window over its
  picture. The cartridge listens to what the MSX writes to its own VDP (98h-9Bh), without
  answering or driving the slot lines. `TEXTO.COM` selects the mode.
- **Core fixes**: in P2, the odd bytes of each pattern use palette B (as the real chip does); PSET
  and ADVANCE move the "pen" when they finish, as the real chip does (measured by openMSX on a real
  V9990).

It has no memory, no Nextor and no sound: it only answers the V9990 ports, so it works together
with another cartridge (SD, memory, network).

All variants come from this same project and share the code: what changes is the configuration
(`fpga/config/`) and its build script. Today there are two, **V9990 only** and **V9990 + MSX
text**. A third one is in development, the **V9990 Pro** (extensions aimed at a graphical
desktop), which will arrive as another variant of this same project once it has been tested.

## Status (2026-11-23)

The files to flash are in the GitHub **Releases**, one per version. What changes in each one, in
[`CHANGELOG.md`](CHANGELOG.md) (Spanish); its guide (what to flash, what to expect, what has been
tested), in [`versiones/`](versiones/).

| Variant | Release file | Tested on the board |
|---|---|---|
| **V9990 + MSX text on the HDMI, 0.4** | `msx-v9990-wondertang_texto_0.4.fs` | **Yes**: text on the HDMI (automatic, window and off), B1-B4, B5/B6, P2 with two palettes, PSET/ADVANCE, with an SD Mapper |
| **V9990 only, 0.3** | `msx-v9990-wondertang_solo_0.3.fs` | **Yes**: B5/B6, a GFX9000 game, ARdesk 1.1, with an SD Mapper and with a GR8NET, more than 20 minutes on |
| V9990 only, 0.4 | — | not yet: it passes the simulations, but no build reaches yet the 109 MHz required by the timing check |

Tested on a **Philips NMS 8245** (MSX2) with the Tang in the rear slot and the other cartridge in
the top one. Known limits: in B2 and B4 (240 lines, no border) the monitor may crop the sides and
the last two lines at the bottom are lost; designed for 3.58 MHz (not tested with turbo).

## Flashing

With the MSX switched off and the Tang connected by USB only, in **Gowin Programmer**: Scan Device
(GW2AR-18C; if it is not detected, keep S1 pressed while plugging the USB) → Operation: **External
Flash Mode**, **exFlash Erase,Program thru GAO-Bridge**, the `.fs`, Generic Flash, address
**0x000000** → Program/Configure. More details and the test list in the release notes.

Test programs for the MSX (in the release, and their sources in [`msx/`](msx/)):

| Program | What it does |
|---|---|
| `B6TEST.COM` (or `B6TEST.BAS` + `B6BAS.BIN` from BASIC) | B6 at 16 and 4 colours and B5: frame, bars, grid and checkerboard |
| `V9TEST.COM` (or `V9TEST.BAS` + `V9BAS.BIN`) | B1-B4, P2 with two palettes and chained PSET/ADVANCE |
| `TEXTO.COM` | text mode on the HDMI: `TEXTO 0` off, `1 x y` window, `2` always, `3` automatic |

## Building

You need the Gowin IDE (tested with 1.9.11 Education). From `fpga/`:

```
gw_sh build_v9990_xtal_b.tcl          # V9990 only, with B5/B6 (output B)
gw_sh build_v9990_texto_xtal_b.tcl    # the same with the MSX text on the HDMI
```

The results go to `fpga/impl/pnr/`. The timing check every build must pass is
`tools/check_build.py` (see [`docs/VERIFICATION.md`](docs/VERIFICATION.md), Spanish). Gowin's
placement changes with any RTL change and the frequency margin is tight: if a build does not pass,
try other `-place_option` / `-route_option` values (the 0.4 reports are in
`fpga/reports/v9990_0.4/`). `gw_sh` cannot open paths longer than 260 characters: clone into a
short path. The MSX programs are built with [sjasmplus](https://github.com/z00m128/sjasmplus).

V9990TANG's MegaRAM configurations are still in the code, unchanged and not tested on a board. The
Nextor ones are not included (see [`UPSTREAM.md`](UPSTREAM.md), Spanish).

## Documentation

Inherited from V9990TANG and extended, in Spanish:
[`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) (blocks, clocks, `.sdc`),
[`docs/WONDERTANG.md`](docs/WONDERTANG.md) (the board, pins, LED),
[`docs/VERIFICATION.md`](docs/VERIFICATION.md) (build gate and simulation testbenches),
[`docs/notas/`](docs/notas/README.md) (one note per area) and
[`docs/changelog.md`](docs/changelog.md).

## Credits

This project builds on the work of others, in this order:

1. **[tnCart](https://github.com/buppu3/tnCart)**, by **Shinobu Hashimoto (buppu3)**: the cartridge
   for the Tang Nano 20K and the **tiny9990** core, the V9990 in FPGA.
2. **[tnCartWonder](https://github.com/herraa1/tnCartWonder)**, by **Albert Herranz (herraa1)**: the
   port of tnCart to the WonderTANG 2.00b/2.02b (pins, clocks, bus, SDRAM, HDMI).
3. **[V9990TANG](https://github.com/Papipapito/V9990TANG)**, by **Papipapito**: the "V9990 only"
   cartridge for the WonderTANG, with a hardened slot bus, PAL, SDRAM refresh, the timing gate and
   the simulation testbenches; with core fixes taken from the **MSXimus Z**.
4. **This project**, by **Angel Rodríguez Prada**: B5/B6 and the 640×480 output, the MSX text on the
   HDMI, the P2 and PSET/ADVANCE fixes, the test programs and the tests on a real MSX.

References used: [openMSX](https://github.com/openMSX/openMSX) (its V9990 emulation) and
[rampa069's V9990](https://github.com/rampa069/v9990) (VHDL), plus Yamaha's *V9990 Application
Manual*.

## License

BSD 3-Clause (see [`LICENSE`](LICENSE)), with the notices of Shinobu Hashimoto, Albert Herranz,
Papipapito and Angel Rodríguez Prada. Exceptions (detailed in `LICENSE`): Gowin's encrypted DVI_TX
IP in `fpga/src/board/rev1/dvi_tx/` and the reports generated by the Gowin tools in
`fpga/reports/`.
