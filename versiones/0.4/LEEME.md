# MSX-V9990-WonderTANG 0.4

**English.** Yamaha V9990 (GFX9000) for MSX on the WonderTANG 2.0x (Tang Nano 20K). Flash one
`.fs` with Gowin Programmer (External Flash Mode, exFlash Erase,Program thru GAO-Bridge, address
0x000000), with the MSX switched off. `msx-v9990-wondertang_texto_0.4.fs` adds the MSX text screen
(SCREEN 0) on the HDMI output; `msx-v9990-wondertang_solo_0.3.fs` is the V9990 alone. Both were
tested on a Philips NMS 8245 (MSX2). Test programs: `B6TEST`, `V9TEST`, `TEXTO` (MSX-DOS/Nextor,
or the `.BAS` loaders from BASIC).

## Ficheros

| Fichero | Qué es | CheckSum |
|---|---|---|
| `msx-v9990-wondertang_texto_0.4.fs` | **V9990 + el texto del MSX por el HDMI**, con P2 con dos paletas y PSET/ADVANCE arreglados. La recomendada | `0x2DDB` |
| `msx-v9990-wondertang_solo_0.3.fs` | solo el V9990 (con B5/B6), sin los arreglos de la 0.4 | `0x188C` |
| `B6TEST.COM`, o `B6TEST.BAS` + `B6BAS.BIN` | prueba de B6 (16 y 4 colores) y B5 | |
| `V9TEST.COM`, o `V9TEST.BAS` + `V9BAS.BIN` | prueba de B1-B4, P2 con dos paletas y PSET/ADVANCE | |
| `TEXTO.COM` | modo del texto por el HDMI | |
| `SHA256SUMS.txt` | comprobación de todos | |

Los `.COM` van con MSX-DOS o Nextor. Desde BASIC, sin DOS: `RUN"B6TEST.BAS"` o `RUN"V9TEST.BAS"`
(con su `.BIN` en el mismo disco).

## Grabar

Con el MSX apagado y la Tang conectada solo por USB, en Gowin Programmer:

1. **Scan Device** → GW2AR-18C (si no la reconoce, mantener S1 pulsado al conectar el USB).
2. Doble clic en **Operation**: Access Mode **External Flash Mode**, Operation **exFlash
   Erase,Program thru GAO-Bridge**, el `.fs`, Device **Generic Flash**, dirección **0x000000**.
3. **Save** → **Program/Configure**, hasta «Finished».
4. Desconectar el USB, el cartucho al MSX y encender.

## Qué esperar

- **Con la de texto**, al encender se ve el BASIC en la salida del MSX y también en el HDMI de la
  Tang. Cuando un programa enciende la imagen del V9990, el HDMI pasa a ella; al acabar vuelve el
  texto. `TEXTO.COM`:

  | Orden | Qué hace |
  |---|---|
  | `TEXTO 3` | automático (el de al encender) |
  | `TEXTO 2` | siempre el texto |
  | `TEXTO 1 8 12` | el texto en una ventana encima del V9990 (x de 8 en 8 puntos, y de 4 en 4 líneas) |
  | `TEXTO 0` | sin texto |

  Solo SCREEN 0 (40 y 80 columnas); los modos gráficos del MSX (SCREEN 2-8) solo salen por la
  salida del propio MSX.
- **B6TEST**: tres pantallas (B6 a 16 colores, B6 a 4, B5) con un marco blanco, 16 barras, una
  rejilla y un damero de 1 punto.
- **V9TEST**: B1 con tres líneas verticales a la derecha hechas con PSET/ADVANCE (continua, de
  puntos, continua), B2, B3, B4, y P2: blanco liso y, con una tecla, rayas blancas y rojas de 2
  puntos.

## Probado

En un **Philips NMS 8245** (MSX2, 3,58 MHz), con la Tang en la ranura de atrás:

- la de texto 0.4: el texto por el HDMI (automático, ventana, apagado), B6TEST, V9TEST entero, con
  un SD Mapper en la otra ranura;
- la sola 0.3: B6TEST, un juego del GFX9000, ARdesk 1.1, con el SD Mapper y con la GR8NET, más de
  20 minutos encendida.

Límites: en B2 y B4 el monitor puede recortar un poco los lados y se pierden las dos últimas líneas
de abajo; no probado con turbo (pensado para 3,58 MHz). El cartucho solo usa los puertos 60h-6Fh
(y escucha 98h-9Bh en la de texto): convive con otros cartuchos.
