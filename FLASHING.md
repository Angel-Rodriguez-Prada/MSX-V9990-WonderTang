# How to flash the card with Gowin Programmer

English version · **[Versión en español](GRABAR.md)** (the reference version)

This guide explains, step by step, how to flash a `.fs` file of this project into the **WonderTANG
2.00b/2.02b** with the **Tang Nano 20K**. It is done once per version: what you flash stays in the
Tang's flash memory and starts by itself every time the MSX is switched on.

## What you need

- A **Windows PC** (Gowin Programmer also exists for Linux).
- A **USB-C data cable** (some cables only charge and will not work).
- The **`.fs`** of the variant you want, downloaded from the GitHub *Release* (see the table in the
  [README](README.md)). Only one: each flash replaces the previous one.
- **Gowin Programmer**. It comes with the Gowin IDE (**Gowin EDA, Education edition**, free) and can
  also be downloaded on its own from Gowin Semiconductor's download page
  (<https://www.gowinsemi.com/en/support/download_eda/>; it may ask you to register). If the
  installer offers to install the USB driver, accept it.

## Before you start

1. **Switch the MSX off** and take the cartridge out of the slot.
2. Connect the Tang to the PC **only through the USB-C** of the Tang Nano 20K itself. Do not flash
   with the cartridge plugged into the MSX.

## Step 1: open Gowin Programmer and find the Tang

1. Open **Gowin Programmer**.
2. Click **Scan Device** (the device search button in the top toolbar).
3. If it asks which chip it is, choose **GW2AR-18C**. A row must appear in the table with the series
   **GW2AR** and the device **GW2AR-18C**.

**If it does not appear:** unplug the USB, keep the Tang's **S1** button pressed, plug the USB back
in without releasing it and release S1 after a second. Then click **Scan Device** again. If it still
does not appear, try another cable or USB port, and check that the USB driver is installed.

## Step 2: say what to flash and where

**Double click on the "Operation" cell** of that row. The **Device configuration** window opens.
Fill it in like this, from top to bottom:

| Field | What to set |
|---|---|
| **Access Mode** | `External Flash Mode` |
| **Operation** | `exFlash Erase,Program thru GAO-Bridge` |
| **File name** | the `.fs` you downloaded (`...` button) |
| **Device** (under *External Flash Options*) | `Generic Flash` |
| **Start Address** | `0x000000` |

Click **Save** to close the window.

Important:

- **External Flash Mode**, not *SRAM Mode*: what goes into the SRAM is lost when power is removed,
  and it would be lost when you unplug the USB to take the cartridge to the MSX.
- The address is **0x000000** for every variant of this project.

## Step 3: flash

1. Click **Program/Configure** (the program button in the top toolbar).
2. Wait for the progress bar to reach the end. It may take a couple of minutes.
3. At the bottom, in the message window, **"Finished"** must appear, with no error in red.

If an error appears, don't worry: the Tang is not damaged. Go back to step 1 (with the S1 trick if
needed) and try again.

## Step 4: test

1. Unplug the USB.
2. Put the cartridge into the MSX **while it is off**, connect the Tang's HDMI to the monitor and
   switch the MSX on.
3. From MSX-DOS, run a test program from the *Release*:
   - **`V9TEST`** on any of the three. The first bar and the border must be **black**.
   - **`B6TEST`** to see 640×480.
   - **`PROTEST`** on the Pro Desktop. At the start it must say "V9990 Pro detectada" (V9990 Pro
     detected).
4. **With the Standard + Text**, the MSX BASIC screen already shows on the HDMI at power-on.

## Checking the file (optional)

The *Release* includes `SHA256SUMS.txt`. On Windows, from PowerShell, in the folder of the file:

```
Get-FileHash msx-v9990-wondertang_estandar_0.5.fs
```

The number shown must be the same as the one for that file in `SHA256SUMS.txt`.

## Going back to another version

Just flash another `.fs` following the same steps. There is no need to erase first: the *exFlash
Erase,Program* operation erases and programs in one go.
