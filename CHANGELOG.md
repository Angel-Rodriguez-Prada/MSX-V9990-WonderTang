# Cambios

Una entrada por versión publicada, la más nueva arriba. Cada versión tiene:

- una **etiqueta** de git (`v0.4`, `v0.5`...) en el commit de esa versión;
- una **Release** en GitHub con los `.fs` y los programas del MSX para descargar;
- su carpeta en [`versiones/`](versiones/) con el `LEEME.md` (qué grabar, qué esperar, qué se ha
  probado) y los `SHA256SUMS.txt` de los ficheros de la Release.

La historia anterior (V9990TANG 0.1beta-0.3beta, de Papipapito) está en
[V9990TANG](https://github.com/Papipapito/V9990TANG).

## 0.5 (27-11-2026)

Tres variantes con nombres nuevos: **V9990 Estándar** (antes «solo el V9990»), **V9990 Estándar +
Texto** (antes «texto») y, por primera vez, **V9990 Pro Escritorio**.

- **El color 0 de la paleta, arreglado.** Tras un reset, escribir un color dejaba restos en la
  entrada 0, y el fondo y el borde salían azules en vez de negros. Venía del tiny9990: la dirección
  de la memoria de la paleta cambiaba en el mismo instante en que se cerraba la escritura. La
  simulación no lo veía; se encontró midiendo en la placa.
- **Revisión contra el manual de Yamaha**, página a página, con 19 arreglos: el color 0 en los modos
  de 2, 4 y 16 colores; R256/R512 y el scroll a 16 bpp; R#27; sprites una línea más abajo, como el
  chip; IEHM; los cursores; la bandera de fin de P#6; el reset por programa sin
  borrar P#7; y varias órdenes del blitter (TP con WM, BMLL, LMCM/POINT, BMXL/BMLX).
- **B2 a 16 bpp**: ya no repite cada pareja de puntos.
- **La Estándar pasa la comprobación de tiempos** (118 MHz; pide 109). En la 0.4 no llegaba y se
  publicó la 0.3.
- **V9990 Pro Escritorio**, nueva: recorte, cola de órdenes, 2 MB de VRAM en bancos, barras fijas,
  letras por hardware, 640×480 a 256 colores con paleta de 256, órdenes rápidas y 16 ventanas por
  hardware. Sin P1 ni P2. Programa de prueba `PROTEST`.
- Programa nuevo: `PROTEST`.
- Guía para grabar: [`GRABAR.md`](GRABAR.md).
- Las diferencias con el chip y lo arreglado, punto por punto: [`DIFERENCIAS.md`](DIFERENCIAS.md).

Ficheros: `msx-v9990-wondertang_estandar_0.5.fs` (CheckSum `0x4A91`),
`msx-v9990-wondertang_estandar-texto_0.5.fs` (`0x304A`) y
`msx-v9990-wondertang_pro-escritorio_0.5.fs` (`0x0338`). Probados en un Philips NMS 8245; detalles
en [`versiones/0.5/LEEME.md`](versiones/0.5/LEEME.md).

## 0.4 (23-11-2026)

Primera publicación de MSX-V9990-WonderTANG, sobre V9990TANG 0.3beta.

- **B5 y B6** (640×400 y 640×480) en el núcleo tiny9990, con la salida HDMI a 640×480 de verdad
  en esos modos.
- **El texto del MSX por el HDMI** (variante «texto»): SCREEN 0 a 40 y 80 columnas en el mismo
  monitor, en automático, en ventana o apagado (`TEXTO.COM`, o `OUT &H6E`).
- **P2 con dos paletas**: los bytes impares de cada patrón con la paleta B, como el chip.
- **PSET y ADVANCE** mueven el «lápiz» al acabar (DY ± 1, SX = 0, NY − 1), como el chip; ADVANCE ya
  no pinta.
- Programas de prueba **B6TEST**, **V9TEST** y **TEXTO**, en MSX-DOS y desde BASIC.
- Quitado de V9990TANG: los binarios de `bitstream/` y las configuraciones con Nextor.

Ficheros: `msx-v9990-wondertang_texto_0.4.fs` (CheckSum `0x2DDB`, recomendada) y
`msx-v9990-wondertang_solo_0.3.fs` (CheckSum `0x188C`, solo el V9990, sin los arreglos de P2 y
PSET/ADVANCE). Probados en un Philips NMS 8245; detalles en
[`versiones/0.4/LEEME.md`](versiones/0.4/LEEME.md).
