# Cómo grabar la tarjeta con Gowin Programmer

**[English version](FLASHING.md)** · Versión en español (la de referencia)

Esta guía explica, paso a paso, cómo grabar un fichero `.fs` de este proyecto en la **WonderTANG
2.00b/2.02b** con la **Tang Nano 20K**. Se hace una sola vez por versión: lo grabado se queda en la
memoria flash de la Tang y arranca solo cada vez que se enciende el MSX.

## Lo que hace falta

- Un **PC con Windows** (Gowin Programmer también existe para Linux).
- Un **cable USB-C de datos** (algunos cables solo cargan y no sirven).
- El **`.fs`** de la variante que quieras, bajado de la *Release* de GitHub (ver la tabla del
  [README](README.es.md)). Uno solo: cada grabación sustituye a la anterior.
- **Gowin Programmer**. Viene con el IDE de Gowin (**Gowin EDA, versión Education**, gratuita) y
  también se puede bajar suelto desde la página de descargas de Gowin Semiconductor
  (<https://www.gowinsemi.com/en/support/download_eda/>; puede pedir que te registres). Si el
  instalador ofrece instalar el controlador USB, acéptalo.

## Antes de empezar

1. **Apaga el MSX** y saca el cartucho de la ranura.
2. Conecta la Tang al PC **solo por el USB-C** de la propia Tang Nano 20K. No grabes con el
   cartucho puesto en el MSX.

## Paso 1: abrir Gowin Programmer y encontrar la Tang

1. Abre **Gowin Programmer**.
2. Pulsa **Scan Device** (el botón de buscar dispositivos de la barra de arriba).
3. Si te pregunta qué chip es, elige **GW2AR-18C**. Debe aparecer una fila en la tabla con
   la serie **GW2AR** y el dispositivo **GW2AR-18C**.

**Si no aparece:** desconecta el USB, mantén pulsado el botón **S1** de la Tang, vuelve a conectar
el USB sin soltarlo y suelta S1 al cabo de un segundo. Luego pulsa otra vez **Scan Device**. Si
sigue sin aparecer, prueba otro cable o puerto USB, y comprueba que el controlador USB está
instalado.

## Paso 2: decir qué grabar y dónde

Haz **doble clic en la casilla «Operation»** de esa fila. Se abre la ventana
**Device configuration**. Rellénala así, de arriba abajo:

| Campo | Qué poner |
|---|---|
| **Access Mode** | `External Flash Mode` |
| **Operation** | `exFlash Erase,Program thru GAO-Bridge` |
| **File name** | el `.fs` que has bajado (botón `...`) |
| **Device** (en *External Flash Options*) | `Generic Flash` |
| **Start Address** | `0x000000` |

Pulsa **Save** para cerrar la ventana.

Importante:

- **External Flash Mode**, no *SRAM Mode*: lo de la SRAM se borra al quitar la corriente, y al
  desconectar el USB para llevar el cartucho al MSX se perdería.
- La dirección es **0x000000** en todas las variantes de este proyecto.

## Paso 3: grabar

1. Pulsa **Program/Configure** (el botón de grabar de la barra de arriba).
2. Espera a que la barra de progreso llegue al final. Puede tardar un par de minutos.
3. Abajo, en la ventana de mensajes, debe salir **«Finished»** y ningún error en rojo.

Si sale un error, no pasa nada: la Tang no se estropea. Vuelve al paso 1 (con el truco de S1 si
hace falta) y repite.

## Paso 4: probar

1. Desconecta el USB.
2. Pon el cartucho en el MSX **apagado**, conecta el HDMI de la Tang al monitor y enciende el MSX.
3. Desde MSX-DOS, ejecuta un programa de prueba de la *Release*:
   - **`V9TEST`** en cualquiera de las tres. La primera barra y el borde deben salir **negros**.
   - **`B6TEST`** para ver el 640×480.
   - **`PROTEST`** en la Pro Escritorio. Al empezar debe decir «V9990 Pro detectada».
4. **Con la Estándar + Texto**, ya al encender se ve el BASIC del MSX en el HDMI.

## Comprobar que el fichero está bien (opcional)

La *Release* trae `SHA256SUMS.txt`. En Windows, desde PowerShell, en la carpeta del fichero:

```
Get-FileHash msx-v9990-wondertang_estandar_0.5.fs
```

El número que sale debe ser el mismo que el de ese fichero en `SHA256SUMS.txt`.

## Volver a otra versión

Basta con grabar otro `.fs` siguiendo los mismos pasos. No hace falta borrar antes: la operación
*exFlash Erase,Program* borra y graba a la vez.
