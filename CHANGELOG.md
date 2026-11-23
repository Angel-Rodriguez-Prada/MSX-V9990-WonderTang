# Cambios

Una entrada por versión publicada, la más nueva arriba. Cada versión tiene:

- una **etiqueta** de git (`v0.4`, `v0.5`...) en el commit de esa versión;
- una **Release** en GitHub con los `.fs` y los programas del MSX para descargar;
- su carpeta en [`versiones/`](versiones/) con el `LEEME.md` (qué grabar, qué esperar, qué se ha
  probado) y los `SHA256SUMS.txt` de los ficheros de la Release.

La historia anterior (V9990TANG 0.1beta-0.3beta, de Papipapito) está en
[`docs/changelog.md`](docs/changelog.md).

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
