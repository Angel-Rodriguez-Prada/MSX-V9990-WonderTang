# Differences from the original V9990 and from other versions

English version · **[Versión en español](DIFERENCIAS.md)** (the reference version)

How this FPGA V9990 is like, and unlike, Yamaha's V9990 (the chip of the GFX9000), and what changes
compared with other FPGA versions. To a program, the Standard and the Standard + Text are the same
card; the Pro Desktop is the same without P1 or P2 and with its extra functions (see the
[README](README.md)).

The core is the **tiny9990** by Shinobu Hashimoto (buppu3), in the **tnCartWonder** shell by Albert
Herranz, by way of Papipapito's **V9990TANG 0.3beta**. The reference is Yamaha's *V9990 E-VDP-III
Application Manual*: if the FPGA does something other than the manual, it counts as a bug, even if
it matches an emulator.

Status: **Tested on the board** = checked on a real MSX (Philips NMS 8245) with the card;
**Simulation** = checked only in the circuit simulation.

## 1. Fixes compared with tiny9990 and V9990TANG 0.3beta

| What | Before (what it did wrong) | Now / what the manual says | Status |
|---|---|---|---|
| Palette after a reset | After a reset, writing entry 1 left garbage in entry 0: colour 0 and the border came out blue. It came from tiny9990; the simulation did not show it. | Entry 0 is no longer corrupted. | Tested on the board |
| P2 with two palettes | The whole pattern used a single palette (pending in tiny9990). | Even pattern bytes use palette A (R#13 b1-b0) and odd ones palette B (R#13 b3-b2). | Tested on the board |
| PSET and ADVANCE | They did not move the pointer when finished (pending in tiny9990). ADVANCE drew. | When finished, with AYE (R#52 b2) DY goes up by 1, or down by 1 with AYM (b3). ADVANCE no longer draws, it only moves. | Tested on the board |
| B2 at 16 bpp | Each pair of pixels came out repeated. | Each pixel comes out with its own data. | Simulation |
| Blitter STOP | Stopping a command could leave a VRAM access half done; if it was a write, the next access wrote. | STOP cuts without leaving any access half done. | Simulation |
| Colour 0 in BP2, BP4 and BP6 | It was transparent: the backdrop colour (R#15) showed. | It is a normal palette colour (manual p. 17). | Simulation |
| Byte 0 in BD8 | The backdrop colour showed. | It is black (manual p. 18 and 26). | Simulation |
| YAE (R#13 b5) | It also applied with palette and with 8 bpp direct colour, and spoiled the picture. | It only applies in YJK and YUV (manual p. 83 and 116). | Simulation |
| YJK/YUV with palette, index 0 | It came out black. | It comes out with its palette entry (manual p. 115). | Simulation |
| R256/R512 (R#18) | Vertical scroll always wrapped in page 0: double buffering with SCAY ≥ 256 did not work. | It wraps inside the page on display (manual p. 84). | Simulation |
| SCAX bit 0 at 16 bpp in B2 and B3 | It counted. | It does not count (manual p. 84). | Simulation |
| R#27 in P1 (which layer is in front) | Wrong borders: the vertical one 64 lines lower, the horizontal one 32 to 47 pixels to the right and moved by the scroll. | Layer B is in front from pixel 64 × PRX or line 64 × PRY (manual p. 29-30 and 85). | Simulation |
| R#27 in P2 | It also acted in P2: sprites with PR1 = 1 came out over the picture on the right side. | It only applies in P1 (manual p. 34). | Simulation |
| P1/P2 sprites in Y | They came out one line too high. | They come out at line Y + 1 (manual p. 31-32 and 36). | Simulation |
| IEHM (R#11 b7) | It did nothing. | HI on every line (manual p. 83). | Simulation |
| CE bit of P#6 | It read as 1 while the command ran. | It is the command-end flag: set when it ends, cleared by writing 1 (manual p. 50 and 76). | Simulation |
| Writing P#6 | A VI, HI or CE arriving at the same instant was lost. | No event is lost (manual p. 76). | Simulation |
| SRS (P#7 b1) | It was a pulse and cleared all of P#7, MCS too. | The reset lasts while SRS = 1 and P#7 is not cleared (manual p. 76). | Simulation |
| TP with WM | With transparency and a partial mask it wrote bits with WM = 0, and looked at the source colour after masking. | TP and WM are independent: a source pixel 0 is not written; the others, through the mask (manual p. 53). | Simulation |
| BMLL | It ignored DIX/DIY (always copied forwards), and with NA = 0 copied nothing. | With DIX = DIY = 1 it copies backwards, and NA = 0 means 512 KB (manual p. 52 and 68). | Simulation |
| LMCM and POINT | They depended on DX: at 2 and 4 bpp the colour came out in other bits. | They do not use DX: the first pixel goes in the high bits of the first byte (manual p. 55-56, 59 and 71). | Simulation |
| BMXL and BMLX | They only worked at 8 bpp: at 2, 4 and 16 bpp they repeated or skipped data. | They work at 2, 4, 8 and 16 bpp (manual p. 66-67). | Simulation |
| Cursors with IL | With IL = 1 they subtracted 2 lines also in B5/B6. | In B5/B6 IL does not apply and does not count (manual p. 49 and 81). | Simulation |
| Cursors in direct colour | The palette YS bit made the cursor transparent. | YS does not hide the cursor (manual p. 49). | Simulation |

The fixes marked "Simulation" have no test of their own on the real MSX. The 0.5 versions tested on
the board include them, but no test program checks them one by one.

### Inherited from V9990TANG 0.3beta

These tiny9990 fixes already came in Papipapito's V9990TANG 0.3beta and are kept:

- C25M is bit 6 of R#7, and the 25 MHz clock only applies with HSCN.
- BD16 with the low byte at the even address.
- Reading green through P#1 no longer returns blue.
- LMCM and POINT return the byte of the right pixel.
- 313-line PAL frame.
- Cursors with EOR, like openMSX (measured on a GFX9000).
- R#16 moves the picture.
- The backdrop colour of palette modes is no longer spoiled after a direct-colour mode.
- CMMC: 8 pixels per byte at any bpp. CMMM: linear read correctly decoded.
- At 16 bpp, the low colour byte goes to the even address in commands.
- A byte written to P#2 without checking TR waits with /WAIT in LMMC and CMMC, instead of being lost.
- YJK and YUV correctly decoded.
- Writing R#17/R#21 mid-screen restarts the line count.
- Horizontal alignment of the picture and the cursor.

## 2. What has been added

| What | Details | Status |
|---|---|---|
| B5 and B6 on HDMI | B6 (640×480) comes out as 640×480 at 60 Hz, pixel for pixel. B5 (640×400) comes out as 640×480 at 60 Hz, with 40 border lines at top and bottom (the R#15 colour). tiny9990 had part of the timing but did not read the picture: only the backdrop colour showed. When entering or leaving B5/B6 the monitor takes 1 or 2 seconds to lock again. | Tested on the board |
| B6 and the GFX9000 | The GFX9000 cannot output B6: it lacks the 25 MHz crystal that mode needs. This card can. | — |
| MSX text on HDMI (Standard + Text only) | The card listens to the writes to the MSX VDP (98h-9Bh), without answering, and draws SCREEN 0 (TEXT1 and TEXT2) over the V9990 picture, in a window or full screen. It is controlled with port 6Eh (write only): mode (off, window, full screen, automatic) and window position. In automatic mode the text shows while the V9990 has its picture off. | Tested on the board |

Text limits: TEXT1 and TEXT2 only, with the tables in the first 16 KB; if the Tang starts after the
MSX, a `SCREEN 0` is needed; the MSX /RESET does not clear the selected mode.

## 3. Differences that remain with the chip

### Modes and output

- **B0 and B7 do not exist** (only the backdrop colour shows).
- **B4 at 8 and 16 bpp: do not use.** The chip only has B4 at 2 and 4 bpp. In the FPGA those modes
  come out wrong and are left that way on purpose.
- **B2 and B4 on the monitor**: they have no border, the monitor crops the sides and the last 2
  lines are lost (tested on the board).
- **B4 is reduced to 720 pixels**: one pixel in 16 is not fully shown.
- Frequency: 60.27 Hz in NTSC (the chip, 59.94). B5/B6 at 60.00 Hz (B5 on the chip: 25.3 kHz and
  about 57 Hz). A program that times itself with VI must not assume 59.94 Hz.
- PAL comes out as 720×576 at 50.45 Hz: not tested on any monitor.
- There is no interlaced output: each field is doubled and the copy is at half intensity (not
  confirmed on the board). The field has 262/313 lines (the chip, 262.5/312.5). EO only changes with IL.
- R#16 moves the picture, but the HDMI window is fixed: what goes outside it is cropped.
- The palette in B4, B5 and B6: the chip needs entries n and n+32 to be equal. The FPGA does not,
  but programs should do it. What the FPGA does with the upper half: not confirmed.
- Standby (DSPM = 3): a P#0 access is left waiting and the data is not valid. Do not use.

### What it does not have

- Superimpose (YS), digitising, DMA. The palette YS bit does nothing.
- Kanji ROM: P#8-P#11 read FFh and CMMK draws as if the data were 0.
- The VRAM size in R#8 (VSL) does not count: always 512 KB. On the chip, VSL = 10 must be set after
  reset.
- R#22 b7-b6 (turning off P1 layers, undocumented).
- Port 6Fh (Video9000 only) is ignored.
- No sound: the HDMI output is DVI, without audio. The card only uses ports 60h-6Fh (fixed): it has
  no memory, ROM or mapper.

### Different behaviour (on purpose or with no practical effect)

- Write-only registers (R#0-R#5, R#13, R#14) read back their value. On the chip they read FFh. Do not
  rely on reading them.
- P#4 is 0 after reset.
- P#0 has no read buffer: if VRAM changes in between, the FPGA gives the new data and the chip the
  old one. Wait for CE = 0 before reading what the blitter draws.
- After a block command, the FPGA leaves DY as it was (only PSET and ADVANCE change it). The chip
  leaves it changed. Always write all parameters before each command.
- Reading P#2 with TR = 0 has no /WAIT: it gives stale data. Check TR before each byte.
- /INT0 and /INT1 come out together on the slot /INT.
- Z80 speed: tested at 3.58 MHz on the board and at 5.37 MHz in simulation. At 7.16 MHz P#0 reads
  fail in simulation. With turbo, Z80H or R800: not confirmed.

### Not confirmed (the manual does not make it clear, or it still needs measuring)

- PSET/ADVANCE: the manual says AXE/AXM move DX. The FPGA does not move it (like openMSX).
- LINE: whether it draws MJ or MJ + 1 pixels. The FPGA draws MJ.
- CMMC byte order on the chip.
- Cursors: in B2/B4 they come out 14 lines lower (41 in PAL), like openMSX. Which cursor is on top,
  EOR and the X units in B3-B6, also like openMSX. In B5/B6, not tested.
- Hidden sprites counting towards the 16-per-line limit, priority between sprites with different
  PR1, and R256/R512 in P1/P2: as in tiny9990.
- BMXL, BMLX and BMLL on the board.
- Blitter speed compared with a GFX9000.
- PAL and interlace on a real monitor.
- Whether /WAIT and both interrupt lines reach the slot on a GFX9000.
