# MSX-V9990-WonderTANG

> **English.** Yamaha V9990 (GFX9000) for MSX on the **WonderTANG 2.0x** (Tang Nano 20K),
> with the high-resolution **B5/B6** modes over HDMI and the **MSX text screen** on the same
> monitor. **Tested on a real MSX2** (Philips NMS 8245), alone and together with other
> cartridges (SD Mapper, GR8NET). Built on top of tnCart, tnCartWonder and V9990TANG (see
> *Créditos*). The documentation is in Spanish; the release notes have a short English part.

Un cartucho **V9990** (el chip del GFX9000) para MSX, en la **WonderTANG 2.00b/2.02b** (Tang
Nano 20K). Se pincha en una ranura del MSX y saca la imagen del V9990 por el **HDMI** de la Tang.

## Qué lleva

- **El V9990 completo** (núcleo tiny9990): modos de patrones P1 y P2, mapa de bits B1-B4, color
  directo (YJK, YUV, 256 y 32768 colores), PAL, entrelazado, cursores, blitter, interrupciones.
  Puertos 60h-6Fh, como un GFX9000.
- **B5 y B6** (640×400 y 640×480), los modos de alta resolución que no tenía el tiny9990. En
  B5/B6 el HDMI pasa a 640×480 de verdad (pantalla completa).
- **El texto del MSX por el HDMI** (en la variante «texto»): SCREEN 0 a 40 y 80 columnas sale por
  el mismo monitor, a pantalla completa mientras el V9990 no enseña nada, o en una ventana encima
  de su imagen. El cartucho escucha lo que el MSX escribe en su VDP (98h-9Bh) sin tocar el bus.
  `TEXTO.COM` elige el modo.
- **Arreglos del núcleo**: en P2, los bytes impares de cada patrón con la paleta B (como el chip);
  PSET y ADVANCE mueven el «lápiz» al acabar, como el chip (lo midió openMSX en un V9990 real).

No lleva memoria, ni Nextor, ni sonido: solo contesta a los puertos del V9990, así que convive
con otro cartucho (de SD, de memoria, de red).

Todas las variantes salen de este mismo proyecto y comparten el código: cambia la configuración
(`fpga/config/`) y su script de compilación. Hoy hay dos, **solo el V9990** y **V9990 + texto del
MSX**. En desarrollo está una tercera, la **V9990 Pro** (extensiones pensadas para un escritorio
gráfico), que llegará como otra variante del mismo proyecto cuando esté probada.

## Estado (23-11-2026)

Los ficheros para grabar están en las **Releases** de GitHub, una por versión. Qué cambia en cada
una, en [`CHANGELOG.md`](CHANGELOG.md); su guía (qué grabar, qué esperar, qué se ha probado), en
[`versiones/`](versiones/).

| Variante | Fichero de la *release* | Probado en la placa |
|---|---|---|
| **V9990 + texto del MSX por el HDMI, 0.4** | `msx-v9990-wondertang_texto_0.4.fs` | **Sí**: texto por el HDMI (automático, ventana y apagado), B1-B4, B5/B6, P2 con dos paletas, PSET/ADVANCE, con el SD Mapper |
| **Solo el V9990, 0.3** | `msx-v9990-wondertang_solo_0.3.fs` | **Sí**: B5/B6, un juego del GFX9000, ARdesk 1.1, con el SD Mapper y con la GR8NET, más de 20 minutos encendido |
| Solo el V9990, 0.4 | — | aún no: pasa las simulaciones, pero ninguna compilación llega todavía a los 109 MHz que pide la comprobación de tiempos |

Probado en un **Philips NMS 8245** (MSX2) con la Tang en la ranura de atrás y el otro cartucho en
la de arriba. Límites conocidos: en B2 y B4 (240 líneas, sin borde) el monitor puede recortar los
lados y se pierden las dos últimas líneas de abajo; pensado para 3,58 MHz (con turbo no se ha
probado).

## Grabar

Con el MSX apagado y la Tang conectada solo por USB, en **Gowin Programmer**: Scan Device
(GW2AR-18C; si no la reconoce, S1 pulsado al conectar el USB) → Operation: **External Flash Mode**,
**exFlash Erase,Program thru GAO-Bridge**, el `.fs`, Generic Flash, dirección **0x000000** →
Program/Configure. Más detalles y la lista de pruebas en el `LEEME.md` de la *release*.

Programas de prueba para el MSX (en la *release*, y sus fuentes en [`msx/`](msx/)):

| Programa | Qué hace |
|---|---|
| `B6TEST.COM` (o `B6TEST.BAS` + `B6BAS.BIN` desde BASIC) | B6 a 16 y 4 colores y B5: marco, barras, rejilla y damero |
| `V9TEST.COM` (o `V9TEST.BAS` + `V9BAS.BIN`) | B1-B4, P2 con dos paletas y PSET/ADVANCE encadenados |
| `TEXTO.COM` | modo del texto por el HDMI: `TEXTO 0` apagado, `1 x y` ventana, `2` siempre, `3` automático |

## Compilar

Hace falta el IDE de Gowin (probado con la 1.9.11 Education). Desde `fpga/`:

```
gw_sh build_v9990_xtal_b.tcl          # solo el V9990, con B5/B6 (salida B)
gw_sh build_v9990_texto_xtal_b.tcl    # el mismo con el texto del MSX por el HDMI
```

Salen en `fpga/impl/pnr/`. La comprobación de tiempos que tiene que pasar cada build es
`tools/check_build.py` (ver [`docs/VERIFICATION.md`](docs/VERIFICATION.md)). La colocación de
Gowin cambia con cualquier cambio del RTL y la frecuencia queda justa: si una build no pasa, hay
que probar otras opciones de `-place_option` / `-route_option` (los informes de la 0.4 están en
`fpga/reports/v9990_0.4/`). `gw_sh` no abre rutas de más de 260 caracteres: clona en una ruta corta.
Los programas del MSX se compilan con [sjasmplus](https://github.com/z00m128/sjasmplus).

Las configuraciones con MegaRAM de V9990TANG siguen en el código, sin cambios y sin probar en
placa. Las de Nextor no se incluyen (ver [`UPSTREAM.md`](UPSTREAM.md)).

## Documentación

Heredada de V9990TANG y ampliada:
[`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) (bloques, relojes, `.sdc`),
[`docs/WONDERTANG.md`](docs/WONDERTANG.md) (la placa, pines, LED),
[`docs/VERIFICATION.md`](docs/VERIFICATION.md) (puerta de cada build y bancos de simulación),
[`docs/notas/`](docs/notas/README.md) (una nota por área) y
[`docs/changelog.md`](docs/changelog.md).

## Créditos

Este proyecto se apoya en el trabajo de otros, en este orden:

1. **[tnCart](https://github.com/buppu3/tnCart)**, de **Shinobu Hashimoto (buppu3)**: el cartucho
   para la Tang Nano 20K y el núcleo **tiny9990**, el V9990 en FPGA.
2. **[tnCartWonder](https://github.com/herraa1/tnCartWonder)**, de **Albert Herranz (herraa1)**: la
   adaptación de tnCart a la WonderTANG 2.00b/2.02b (pines, relojes, bus, SDRAM, HDMI).
3. **[V9990TANG](https://github.com/Papipapito/V9990TANG)**, de **Papipapito**: el cartucho «solo
   V9990» para la WonderTANG, con el bus del slot reforzado, PAL, refresco de la SDRAM, la puerta
   de tiempos y los bancos de simulación; con arreglos del núcleo tomados del **MSXimus Z**.
4. **Este proyecto**, de **Angel Rodríguez Prada**: B5/B6 y la salida a 640×480, el texto del MSX
   por el HDMI, los arreglos de P2 y PSET/ADVANCE, los programas de prueba y las pruebas en un MSX
   real.

Referencias usadas: [openMSX](https://github.com/openMSX/openMSX) (su emulación del V9990) y el
[V9990 de rampa069](https://github.com/rampa069/v9990) (VHDL), además del *V9990 Application
Manual* de Yamaha.

## Licencia

BSD 3-Clause (ver [`LICENSE`](LICENSE)), con los avisos de Shinobu Hashimoto, Albert Herranz,
Papipapito y Angel Rodríguez Prada. Excepciones (detalladas en `LICENSE`): el IP DVI_TX cifrado de
Gowin en `fpga/src/board/rev1/dvi_tx/` y los informes generados por las herramientas de Gowin en
`fpga/reports/`.
