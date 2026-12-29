# MSX-V9990-WonderTANG

**[English version](README.md)** · Versión en español (la de referencia)

Un cartucho **V9990** (el chip del GFX9000) para MSX, en la **WonderTANG 2.00b/2.02b** (Tang
Nano 20K). Se pincha en una ranura del MSX y saca la imagen del V9990 por el **HDMI** de la Tang.

> **Para programarla:** toda la documentación técnica (puertos, registros, modos, blitter y las
> funciones de la Pro Escritorio) está en la guía **[Programar la V9990](http://msxclub.es/guias/programar-v9990)**, en msxclub.es.

## Por qué existe

Este proyecto nace de una necesidad concreta: buscar una **tarjeta con más resolución para
ARdesk**, el escritorio gráfico para MSX2 ([www.msxclub.es](http://msxclub.es)). Un escritorio con ventanas, menús y letras pide más
puntos de los que da el VDP del MSX2, y el V9990 tiene los modos **B5 y B6** (640×400 y 640×480),
justo los que hacen falta.

El punto de partida fue [V9990TANG](https://github.com/Papipapito/V9990TANG), que ya ponía un V9990
en la WonderTANG. Pero le faltaban precisamente B5 y B6, que nadie había hecho en una FPGA. Al
añadirlos y probarlos en un MSX real, el proyecto creció en dos direcciones:

- **la V9990 Estándar**, un V9990 completo y compatible con el GFX9000, con B5 y B6;
- **la V9990 Pro Escritorio**, que añade lo que necesita un escritorio: el MSX manda órdenes a la
  tarjeta en lugar de mandar puntos.

## Las variantes

Todas salen de este mismo proyecto y comparten el código; cambia la configuración
(`fpga/config/`) y su guion de compilación.

| Variante | Qué es | Para qué |
|---|---|---|
| **V9990 Estándar** | el V9990 completo, con B5/B6 a 640×480 por el HDMI | programas y juegos del GFX9000, y alta resolución |
| **V9990 Estándar + Texto** | la Estándar y, además, el texto del MSX (SCREEN 0) por el mismo HDMI | trabajar con un solo monitor |
| **V9990 Pro Escritorio** | un V9990 que, tras un desbloqueo, añade funciones para un escritorio gráfico; sin los modos de patrones P1 y P2 | ARdesk y programas hechos para la Pro |

### V9990 Estándar

- **El V9990 completo** (núcleo tiny9990): modos P1 y P2, mapa de bits B1-B4, color directo (YJK,
  YUV, 256 y 32768 colores), PAL, entrelazado, cursores, blitter, interrupciones. Puertos 60h-6Fh,
  como un GFX9000.
- **B5 y B6** (640×400 y 640×480), con 4 y 16 colores. En B5/B6 el HDMI pasa a 640×480 de verdad.
  La GFX9000 original no puede sacar el B6 (le falta el cristal de 25 MHz); esta tarjeta sí.
- **Revisada contra el manual de Yamaha**, página a página: P2 con sus dos paletas, PSET y ADVANCE
  que mueven el «lápiz» como el chip, el color 0, el reset por programa, las interrupciones y una
  escritura de la paleta que dejaba restos en el color 0. Todo, en
  [`DIFERENCIAS.md`](DIFERENCIAS.md).

No lleva memoria, ni Nextor, ni sonido: solo contesta a los puertos del V9990, así que convive
con otro cartucho (de SD, de memoria, de red).

### V9990 Estándar + Texto

Lo mismo y, además, **el texto del MSX por el HDMI**: SCREEN 0 a 40 y 80 columnas sale por el
mismo monitor, a pantalla completa mientras el V9990 no enseña nada, o en una ventana encima de su
imagen. El cartucho escucha lo que el MSX escribe en su VDP (98h-9Bh), sin contestar ni intervenir
en las líneas de la ranura. `TEXTO.COM` elige el modo.

### V9990 Pro Escritorio

Sin desbloquear es un V9990 normal, pero **sin los modos de patrones P1 y P2**, que un escritorio no
usa: así queda sitio en la FPGA para lo demás. Por eso, los juegos del GFX9000 que usan P1 o P2 no
funcionan con esta variante; para ellos está la Estándar. Tras el desbloqueo añade:

- **Recorte** del blitter, para no pintar fuera de una ventana.
- **Cola de órdenes**: el MSX deja varias órdenes seguidas y la tarjeta las hace sola.
- **2 MB de VRAM** en cuatro bancos de 512 KB, para guardar fondos, imágenes y letras.
- **Barras fijas** arriba y abajo, que no se mueven con el scroll.
- **Letras por hardware**, proporcionales, con un solo OUT por letra.
- **640×480 y 640×400 a 256 colores**, con una **paleta de 256 entradas**.
- **Órdenes rápidas**: rellenos y copias casi tres veces más deprisa que el blitter (medido en la
  placa).
- **16 ventanas por hardware**: mover, subir o cerrar una ventana es cambiar unos registros, sin
  repintar lo que había debajo.

`PROTEST.COM` las prueba una a una, y su fuente ([`msx/protest.asm`](msx/protest.asm)) es por ahora
el ejemplo de cómo se usan.

## Estado (27-11-2026): versión 0.5

Los ficheros para grabar están en las **Releases** de GitHub, una por versión. Qué cambia en cada
una, en [`CHANGELOG.md`](CHANGELOG.md); la guía de cada una (qué grabar, qué esperar, qué se ha
probado), en [`versiones/`](versiones/).

| Variante | Fichero de la *release* | Probado en la placa |
|---|---|---|
| **V9990 Estándar** | `msx-v9990-wondertang_estandar_0.5.fs` | **Sí** |
| **V9990 Estándar + Texto** | `msx-v9990-wondertang_estandar-texto_0.5.fs` | **Sí** |
| **V9990 Pro Escritorio** | `msx-v9990-wondertang_pro-escritorio_0.5.fs` | **Sí**: PROTEST entero |

Probado en un **Philips NMS 8245** (MSX2), también junto a otros cartuchos (SD Mapper, GR8NET).
Qué se ha probado con cada una, en [`versiones/0.5/LEEME.md`](versiones/0.5/LEEME.md).
Límites conocidos: en B2 y B4 (sin borde) el monitor puede recortar un poco los lados; pensado
para 3,58 MHz (con turbo no se ha probado).

## Grabar

Guía paso a paso, con qué hacer si la Tang no aparece: **[`GRABAR.md`](GRABAR.md)**.

En resumen: con el MSX apagado y la Tang conectada solo por USB, en **Gowin Programmer**: Scan
Device (GW2AR-18C) → doble clic en Operation → **External Flash Mode**, **exFlash Erase,Program thru
GAO-Bridge**, el `.fs`, **Generic Flash**, dirección **0x000000** → Save → Program/Configure.

Programas de prueba para el MSX (en la *release*, y sus fuentes en [`msx/`](msx/)):

| Programa | Qué hace |
|---|---|
| `V9TEST.COM` (o `V9TEST.BAS` + `V9BAS.BIN`) | B1-B4, P2 con dos paletas y PSET/ADVANCE encadenados |
| `B6TEST.COM` (o `B6TEST.BAS` + `B6BAS.BIN` desde BASIC) | B6 a 16 y 4 colores y B5: marco, barras, rejilla y damero |
| `TEXTO.COM` | modo del texto por el HDMI: `TEXTO 0` apagado, `1 x y` ventana, `2` siempre, `3` automático |
| `PROTEST.COM` | las funciones de la Pro Escritorio, una pantalla por función |

## Código fuente

El código fuente de la 0.5 está en este repositorio: la FPGA, los programas del MSX y los bancos de
simulación. Puedes estudiarlo, usarlo y modificarlo según su [licencia](LICENSE). Solo pido que
quien lo aproveche conserve los avisos de copyright y mencione a los autores (ver
[Créditos](#créditos)).

## Compilar

Hace falta el IDE de Gowin (probado con la 1.9.11 Education). Desde `fpga/`:

```
gw_sh build_v9990_xtal_b.tcl                 # V9990 Estándar
gw_sh build_v9990_texto_xtal_b.tcl           # V9990 Estándar + Texto
gw_sh build_v9990_pro_escritorio_xtal_b.tcl  # V9990 Pro Escritorio
```

Salen en `fpga/impl/pnr/`. La comprobación de tiempos que tiene que pasar cada compilación es
`tools/check_build.py` (ver [`docs/VERIFICATION.md`](docs/VERIFICATION.md)). La colocación de
Gowin cambia con cualquier cambio del RTL y la frecuencia queda justa: si una compilación no pasa,
hay que probar otras opciones de `-place_option` / `-route_option`. Los ficheros de la 0.5 se
compilaron con `-place_option 0 -route_option 1` (Estándar y Estándar + Texto) y
`-place_option 2 -route_option 1` (Pro Escritorio); sus informes, en `fpga/reports/v9990_0.5/`.
`gw_sh` no abre rutas de más de 260 caracteres: clona en una ruta corta.
Los programas del MSX se compilan con [sjasmplus](https://github.com/z00m128/sjasmplus).

Las configuraciones con MegaRAM de V9990TANG siguen en el código, sin cambios y sin probar en
placa. Las de Nextor no se incluyen (ver [`UPSTREAM.md`](UPSTREAM.md)).

## Documentación

**[Programar la V9990](http://msxclub.es/guias/programar-v9990)** (msxclub.es): la guía para programar las tres
variantes: puertos, registros, modos, paleta, VRAM, blitter, interrupciones y la Pro Escritorio con sus
registros extendidos.

**[`DIFERENCIAS.md`](DIFERENCIAS.md)**: en qué se parece y en qué no al V9990 de Yamaha, y
qué se ha arreglado respecto al tiny9990 y a V9990TANG, con el estado de cada punto.

Heredada de V9990TANG y ampliada:
[`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) (bloques, relojes, `.sdc`),
[`docs/WONDERTANG.md`](docs/WONDERTANG.md) (la placa, pines, LED),
[`docs/VERIFICATION.md`](docs/VERIFICATION.md) (puerta de cada compilación y bancos de simulación),
[`docs/notas/`](docs/notas/README.md) (una nota por área) y
[`docs/changelog.md`](docs/changelog.md).

## Cómo se ha hecho

- **Diseño:** Angel Rodríguez Prada.
- **Código de la FPGA:** Claude (Anthropic).

## Créditos

Este proyecto se apoya en el trabajo de otros, en este orden:

1. **[tnCart](https://github.com/buppu3/tnCart)**, de **Shinobu Hashimoto (buppu3)**: el cartucho
   para la Tang Nano 20K y el núcleo **tiny9990**, el V9990 en FPGA.
2. **[tnCartWonder](https://github.com/herraa1/tnCartWonder)**, de **Albert Herranz (herraa1)**: la
   adaptación de tnCart a la WonderTANG 2.00b/2.02b (pines, relojes, bus, SDRAM, HDMI).
3. **[V9990TANG](https://github.com/Papipapito/V9990TANG)**, de **Papipapito**: el cartucho «solo
   V9990» para la WonderTANG, con el bus del slot reforzado, PAL, refresco de la SDRAM, la puerta
   de tiempos y los bancos de simulación; con arreglos del núcleo tomados del **MSXimus Z**.
4. **Este proyecto**, de **Angel Rodríguez Prada** ([www.msxclub.es](http://msxclub.es)): B5/B6 y la salida a 640×480, el texto del MSX
   por el HDMI, la revisión contra el manual de Yamaha, la V9990 Pro Escritorio, los programas de
   prueba y las pruebas en un MSX real.

Referencias usadas: el *V9990 Application Manual* de Yamaha (la referencia),
[openMSX](https://github.com/openMSX/openMSX) (su emulación del V9990) y el
[V9990 de rampa069](https://github.com/rampa069/v9990) (VHDL).

## Licencia

BSD 3-Clause (ver [`LICENSE`](LICENSE)), con los avisos de Shinobu Hashimoto, Albert Herranz,
Papipapito y Angel Rodríguez Prada. Los ficheros nuevos de la Pro (`fpga/v9990/pro/` y
`fpga/src/peripheral/video/pro_capa.sv`) son de licencia MIT, como dice su cabecera. Otras
excepciones (detalladas en `LICENSE`): el IP DVI_TX cifrado de Gowin en
`fpga/src/board/rev1/dvi_tx/` y los informes generados por las herramientas de Gowin en
`fpga/reports/`.
