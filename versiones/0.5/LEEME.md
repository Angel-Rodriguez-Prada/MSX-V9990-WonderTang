# MSX-V9990-WonderTANG 0.5

**[English version](README.md)** · Versión en español (la de referencia)

## Qué variante elegir

- **V9990 Estándar**: si quieres un GFX9000 con alta resolución, para su software y sus juegos.
- **V9990 Estándar + Texto**: lo mismo, y además el texto del MSX en el mismo monitor HDMI.
- **V9990 Pro Escritorio**: para ARdesk y los programas hechos para la Pro. **No tiene P1 ni
  P2**: los juegos del GFX9000 que usan esos modos no funcionan con ella.

Se graba solo una; para cambiar, se graba otra encima.

## Ficheros

| Fichero | Qué es | CheckSum |
|---|---|---|
| `msx-v9990-wondertang_estandar_0.5.fs` | **V9990 Estándar** | `0x4A91` |
| `msx-v9990-wondertang_estandar-texto_0.5.fs` | **V9990 Estándar + Texto** | `0x304A` |
| `msx-v9990-wondertang_pro-escritorio_0.5.fs` | **V9990 Pro Escritorio** | `0x0338` |
| `V9TEST.COM`, o `V9TEST.BAS` + `V9BAS.BIN` | prueba de B1-B4, P2 con dos paletas y PSET/ADVANCE | |
| `B6TEST.COM`, o `B6TEST.BAS` + `B6BAS.BIN` | prueba de B6 (16 y 4 colores) y B5 | |
| `V9PAL3.COM`, `V9PAL4.COM` | lectura de la paleta (el arreglo del color 0) | |
| `TEXTO.COM` | modo del texto por el HDMI (solo la Estándar + Texto) | |
| `PROTEST.COM` | prueba de la Pro Escritorio | |
| `SHA256SUMS.txt` | comprobación de todos | |

Los `.COM` van con MSX-DOS o Nextor. Desde BASIC, sin DOS: `RUN"B6TEST.BAS"` o `RUN"V9TEST.BAS"`
(con su `.BIN` en el mismo disco).

## Grabar

Paso a paso en [`GRABAR.md`](../../GRABAR.md). En las tres: Gowin Programmer, **External Flash
Mode**, **exFlash Erase,Program thru GAO-Bridge**, **Generic Flash**, dirección **0x000000**.

## Qué esperar

- **V9TEST**, en las tres: B1 con un aspa, 16 barras y tres líneas verticales a la derecha hechas
  con PSET/ADVANCE; luego B2, B3, B4 y P2. **La primera barra y el borde, negros.** En la Pro
  Escritorio las pantallas de P2 salen vacías: es lo normal, no tiene P2.
- **V9PAL3 y V9PAL4**: tablas de números con lo que hay en la paleta. Bien es:
  - V9PAL3: A, C-F, I, J `00 00 00  00 00 10  00 10 00  00 10 10`; B todo `1F`; G
    `01 02 03  04 05 06  1F...`; H `01 02 03...`.
  - V9PAL4: B-H `01 02 03  04 05 06  1F 1F 1F  1F 1F 1F` (D con `00` en vez de `1F`, E con
    `11`-`16`); A, en la segunda línea, `1F 1F 1F  01 02 03  04 05 06  1F 1F 1F`.
- **B6TEST**: tres pantallas (B6 a 16 colores, B6 a 4, B5) con un marco blanco, 16 barras, una
  rejilla y un damero de 1 punto.
- **Con la Estándar + Texto**, al encender se ve el BASIC en la salida del MSX y también en el HDMI
  de la Tang. Cuando un programa enciende la imagen del V9990, el HDMI pasa a ella; al acabar
  vuelve el texto. `TEXTO.COM`:

  | Orden | Qué hace |
  |---|---|
  | `TEXTO 3` | automático (el de al encender) |
  | `TEXTO 2` | siempre el texto |
  | `TEXTO 1 8 12` | el texto en una ventana encima del V9990 (x de 8 en 8 puntos, y de 4 en 4 líneas) |
  | `TEXTO 0` | sin texto |

  Solo SCREEN 0 (40 y 80 columnas); los modos gráficos del MSX (SCREEN 2-8) solo salen por la
  salida del propio MSX.
- **PROTEST**, en la Pro Escritorio: primero dice en la pantalla del MSX «V9990 Pro detectada»,
  con su versión y sus funciones. Luego, por el HDMI y con una tecla entre una y otra, una pantalla
  por función: recorte, cola de órdenes, bancos de VRAM, barras fijas, letras, 256 colores,
  órdenes rápidas (con la carrera contra el blitter), ventanas y la paleta de 256. Al acabar
  bloquea la tarjeta y reinicia el V9990.

## Probado

En un **Philips NMS 8245** (MSX2, 3,58 MHz), el 27-11-2026:

- **Estándar**: V9TEST bien, con la primera barra y el borde negros. La misma lógica, con otra
  colocación, también con V9PAL3 y V9PAL4 bien.
- **Estándar + Texto**: V9TEST perfecto y el texto por el HDMI. La misma lógica, con otra
  colocación, también con V9PAL3 y V9PAL4 bien.
- **Pro Escritorio**: PROTEST entero bien (también las barras fijas, sin la raya de la 0.5b), V9TEST
  y V9PAL3/V9PAL4 bien.

Compatibilidad con otros cartuchos comprobada en versiones anteriores con un SD Mapper y una GR8NET:
el cartucho solo usa los puertos 60h-6Fh (y escucha 98h-9Bh en la Estándar + Texto).

## Límites conocidos

- En B2 y B4 (sin borde) el monitor puede recortar un poco los lados.
- No probado con turbo (pensado para 3,58 MHz).
- Las patillas de la memoria de la Tang (SDRAM) aún no tienen restricciones de tiempo en la
  compilación. Las tres de esta versión se han elegido entre varias compilaciones porque funcionan
  bien en la placa. La Pro Escritorio va algo más justa: en una WonderTANG con más ruido podría
  sacar algún punto suelto. Está previsto mejorarlo en una versión próxima.
