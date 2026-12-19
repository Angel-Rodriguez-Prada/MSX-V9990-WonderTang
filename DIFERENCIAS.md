# Diferencias con el V9990 original y con otras versiones

**[English version](DIFFERENCES.md)** · Versión en español (la de referencia)

En qué se parece y en qué no esta V9990 en FPGA al V9990 de Yamaha (el chip de la GFX9000), y qué
cambia respecto a otras versiones en FPGA. Para un programa, la Estándar y la Estándar + Texto son
la misma tarjeta; la Pro Escritorio es la misma sin P1 ni P2 y con sus funciones extra (ver el
[README](README.es.md)).

El núcleo es el **tiny9990** de Shinobu Hashimoto (buppu3), en la carcasa de **tnCartWonder** de
Albert Herranz, a través de la **V9990TANG 0.3beta** de Papipapito. La referencia es el *V9990
E-VDP-III Application Manual* de Yamaha: si la FPGA hace otra cosa que el manual, se considera un
fallo, aunque coincida con un emulador.

Estado: **Probado en la placa** = comprobado en un MSX real (Philips NMS 8245) con la tarjeta;
**Simulación** = comprobado solo en la simulación del circuito.

## 1. Arreglos respecto al tiny9990 y a la V9990TANG 0.3beta

| Qué | Antes (qué hacía mal) | Ahora / qué dice el manual | Estado |
|---|---|---|---|
| Paleta tras un reset | Tras un reset, escribir la entrada 1 dejaba restos en la entrada 0: el color 0 y el borde salían azules. Venía del tiny9990; la simulación no lo veía. | La entrada 0 ya no se estropea. | Probado en la placa |
| P2 con dos paletas | Todo el patrón usaba una sola paleta (pendiente en el tiny9990). | Los bytes pares del patrón usan la paleta A (R#13 b1-b0) y los impares la B (R#13 b3-b2). | Probado en la placa |
| PSET y ADVANCE | No movían el puntero al acabar (pendiente en el tiny9990). ADVANCE pintaba. | Al acabar, con AYE (R#52 b2) DY sube 1, o baja 1 con AYM (b3). ADVANCE ya no pinta, solo mueve. | Probado en la placa |
| B2 a 16 bpp | Cada pareja de puntos salía repetida. | Cada punto sale con su dato. | Simulación |
| STOP del blitter | Al parar una orden podía quedar a medias un acceso a la VRAM; si era una escritura, el acceso siguiente escribía. | STOP corta sin dejar ningún acceso a medias. | Simulación |
| Color 0 en BP2, BP4 y BP6 | Era transparente: salía el color de fondo (R#15). | Es un color normal de la paleta (manual p. 17). | Simulación |
| Byte 0 en BD8 | Salía el color de fondo. | Sale negro (manual p. 18 y 26). | Simulación |
| YAE (R#13 b5) | Se aplicaba también con paleta y con color directo a 8 bpp, y estropeaba la imagen. | Solo vale en YJK y YUV (manual p. 83 y 116). | Simulación |
| YJK/YUV con paleta, índice 0 | Salía negro. | Sale con su entrada de la paleta (manual p. 115). | Simulación |
| R256/R512 (R#18) | El scroll vertical daba siempre la vuelta en la página 0: el doble búfer con SCAY ≥ 256 no funcionaba. | Da la vuelta dentro de la página que se ve (manual p. 84). | Simulación |
| SCAX bit 0 a 16 bpp en B2 y B3 | Contaba. | No cuenta (manual p. 84). | Simulación |
| R#27 en P1 (qué capa va delante) | Fronteras mal: la vertical 64 líneas más abajo, la horizontal de 32 a 47 puntos a la derecha y movida por el scroll. | La capa B va delante desde el punto 64 × PRX o la línea 64 × PRY (manual p. 29-30 y 85). | Simulación |
| R#27 en P2 | También actuaba en P2: los sprites con PR1 = 1 salían encima de la imagen en la parte derecha. | Solo vale en P1 (manual p. 34). | Simulación |
| Sprites de P1/P2 en la Y | Salían una línea más arriba. | Salen en la línea Y + 1 (manual p. 31-32 y 36). | Simulación |
| IEHM (R#11 b7) | No hacía nada. | HI en todas las líneas (manual p. 83). | Simulación |
| Bit CE de P#6 | Se leía a 1 con la orden en marcha. | Es la bandera de fin de orden: se pone al acabar y se borra escribiendo 1 (manual p. 50 y 76). | Simulación |
| Escribir P#6 | Se perdía un VI, HI o CE que llegara en el mismo instante. | No se pierde ningún suceso (manual p. 76). | Simulación |
| SRS (P#7 b1) | Era un pulso y ponía a 0 todo P#7, también MCS. | El reset dura mientras SRS = 1 y P#7 no se borra (manual p. 76). | Simulación |
| TP con WM | Con transparencia y máscara parcial escribía bits con WM = 0, y miraba el color de origen ya pasado por la máscara. | TP y WM son independientes: un punto de origen 0 no se escribe; los demás, con la máscara (manual p. 53). | Simulación |
| BMLL | No hacía caso de DIX/DIY (copiaba siempre hacia adelante), y con NA = 0 no copiaba nada. | Con DIX = DIY = 1 copia hacia atrás, y NA = 0 son 512 KB (manual p. 52 y 68). | Simulación |
| LMCM y POINT | Dependían de DX: a 2 y 4 bpp el color salía en otros bits. | No usan DX: el primer punto va en los bits altos del primer byte (manual p. 55-56, 59 y 71). | Simulación |
| BMXL y BMLX | Solo cuadraban a 8 bpp: a 2, 4 y 16 bpp repetían o saltaban datos. | Funcionan a 2, 4, 8 y 16 bpp (manual p. 66-67). | Simulación |
| Cursores con IL | Con IL = 1 restaban 2 líneas también en B5/B6. | En B5/B6 IL no vale y no cuenta (manual p. 49 y 81). | Simulación |
| Cursores en color directo | El bit YS de la paleta hacía transparente el cursor. | YS no tapa el cursor (manual p. 49). | Simulación |

Los arreglos marcados «Simulación» no tienen una prueba propia en el MSX real. Las versiones 0.5
probadas en la placa ya los llevan, pero ningún programa de prueba los mira uno a uno.

### Heredado de la V9990TANG 0.3beta

Estos arreglos al tiny9990 ya venían en la V9990TANG 0.3beta de Papipapito y se conservan:

- C25M es el bit 6 de R#7, y el reloj de 25 MHz solo vale con HSCN.
- BD16 con el byte bajo en la dirección par.
- Leer el verde por P#1 ya no devuelve el azul.
- LMCM y POINT entregan el byte del punto que toca.
- Cuadro PAL de 313 líneas.
- Cursores con EOR, como openMSX (medido en una GFX9000).
- R#16 mueve la imagen.
- El color de fondo de los modos de paleta ya no se estropea tras un modo de color directo.
- CMMC: 8 puntos por byte a cualquier bpp. CMMM: lectura lineal bien decodificada.
- A 16 bpp, el byte bajo del color va a la dirección par en las órdenes.
- Un byte escrito en P#2 sin mirar TR espera con /WAIT en LMMC y CMMC, en vez de perderse.
- YJK y YUV, bien decodificados.
- Escribir R#17/R#21 a media pantalla reinicia la cuenta de líneas.
- Alineación horizontal de la imagen y del cursor.

## 2. Lo añadido

| Qué | Detalles | Estado |
|---|---|---|
| B5 y B6 por HDMI | B6 (640×480) sale como 640×480 a 60 Hz, punto a punto. B5 (640×400) sale como 640×480 a 60 Hz, con 40 líneas de borde arriba y abajo (el color de R#15). El tiny9990 tenía parte de la temporización, pero no leía la imagen: solo salía el color de fondo. Al entrar o salir de B5/B6 el monitor tarda 1 o 2 segundos en volver a enganchar. | Probado en la placa |
| B6 y la GFX9000 | La GFX9000 no puede sacar B6: no lleva el cristal de 25 MHz que pide ese modo. Esta tarjeta sí. | — |
| Texto del MSX por HDMI (solo la Estándar + Texto) | La tarjeta escucha las escrituras al VDP del MSX (98h-9Bh), sin contestar, y dibuja SCREEN 0 (TEXT1 y TEXT2) encima de la imagen del V9990, en ventana o a pantalla completa. Se controla con el puerto 6Eh (solo escritura): modo (apagado, ventana, pantalla completa, automático) y posición de la ventana. En automático, el texto se ve mientras el V9990 tiene la imagen apagada. | Probado en la placa |

Límites del texto: solo TEXT1 y TEXT2, con las tablas en los primeros 16 KB; si la Tang arranca
después que el MSX, hace falta un `SCREEN 0`; el /RESET del MSX no borra el modo elegido.

## 3. Diferencias que quedan con el chip

### Modos y salida

- **B0 y B7 no existen** (solo sale el color de fondo).
- **B4 a 8 y 16 bpp: no usar.** El chip solo tiene B4 a 2 y 4 bpp. En la FPGA esos modos salen mal
  y se dejan así a propósito.
- **B2 y B4 en el monitor**: no tienen borde, el monitor recorta los lados y se pierden las 2
  últimas líneas (probado en la placa).
- **B4 se reduce a 720 puntos**: un punto de cada 16 no se ve entero.
- Frecuencia: 60,27 Hz en NTSC (el chip, 59,94). B5/B6 a 60,00 Hz (B5 en el chip: 25,3 kHz y unos
  57 Hz). Un programa que cuente el tiempo con VI no debe dar por hecho 59,94 Hz.
- PAL sale como 720×576 a 50,45 Hz: sin probar en ningún monitor.
- No hay salida entrelazada: cada campo se dobla y la copia va a media intensidad (sin confirmar en
  la placa). El campo tiene 262/313 líneas (el chip, 262,5/312,5). EO solo cambia con IL.
- R#16 mueve la imagen, pero la ventana del HDMI es fija: lo que sale de ella se recorta.
- La paleta en B4, B5 y B6: el chip pide iguales las entradas n y n+32. La FPGA no lo necesita,
  pero el programa debe hacerlo. Qué hace la FPGA con la mitad alta: sin confirmar.
- Standby (DSPM = 3): un acceso por P#0 se queda en espera y el dato no vale. No usar.

### Lo que no tiene

- Superimpose (YS), digitalizar, DMA. El bit YS de la paleta no hace nada.
- ROM kanji: P#8-P#11 leen FFh y CMMK pinta como si los datos fueran 0.
- El tamaño de VRAM de R#8 (VSL) no cuenta: siempre 512 KB. En el chip, tras el reset hay que poner
  VSL = 10.
- R#22 b7-b6 (apagar capas de P1, no documentados).
- El puerto 6Fh (solo del Video9000) se ignora.
- Sin sonido: la salida HDMI es DVI, sin audio. La tarjeta solo ocupa los puertos 60h-6Fh (fijos):
  no tiene memoria, ROM ni mapper.

### Comportamientos distintos (a propósito o sin efecto práctico)

- Los registros de solo escritura (R#0-R#5, R#13, R#14) se leen con su valor. En el chip leen FFh.
  No hay que fiarse de leerlos.
- P#4 vale 0 tras el reset.
- P#0 no tiene búfer de lectura: si la VRAM cambia entre medias, la FPGA da el dato nuevo y el chip
  el viejo. Esperar a CE = 0 antes de leer lo que pinta el blitter.
- Tras una orden de bloque, la FPGA deja DY como estaba (solo lo cambian PSET y ADVANCE). El chip
  lo deja cambiado. Escribir siempre todos los parámetros antes de cada orden.
- Leer P#2 con TR = 0 no tiene /WAIT: da un dato viejo. Mirar TR antes de cada byte.
- /INT0 e /INT1 salen juntas por el /INT de la ranura.
- Velocidad del Z80: probada a 3,58 MHz en la placa y a 5,37 MHz en simulación. A 7,16 MHz las
  lecturas de P#0 fallan en simulación. Con turbo, Z80H o R800: sin confirmar.

### Sin confirmar (el manual no lo aclara o falta medirlo)

- PSET/ADVANCE: el manual dice que AXE/AXM mueven DX. La FPGA no lo mueve (como openMSX).
- LINE: si pinta MJ o MJ + 1 puntos. La FPGA pinta MJ.
- Orden de los bytes de CMMC en el chip.
- Cursores: en B2/B4 salen 14 líneas más abajo (41 en PAL), como openMSX. Qué cursor va encima,
  EOR y las unidades de X en B3-B6, también como openMSX. En B5/B6, sin probar.
- Sprites ocultos que cuentan para el límite de 16 por línea, prioridad entre sprites con distinto
  PR1, y R256/R512 en P1/P2: como el tiny9990.
- BMXL, BMLX y BMLL en la placa.
- Velocidad del blitter frente a una GFX9000.
- PAL y entrelazado en un monitor real.
- Si en una GFX9000 llegan a la ranura /WAIT y las dos líneas de interrupción.
