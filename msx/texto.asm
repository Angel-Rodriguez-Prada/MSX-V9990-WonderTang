; ============================================================================
;  TEXTO.COM -- el texto del MSX por el HDMI de la WonderTANG (V9990B6 con texto)
;  MSX-DOS 1/2 o Nextor. Se compila con sjasmplus:
;     sjasmplus texto.asm
;
;  Uso:  TEXTO modo [x y]
;    modo 0  apagado
;         1  ventana (x, y: posicion; x en unidades de 8 puntos 0-63,
;            y en unidades de 4 lineas 0-63)
;         2  pantalla completa
;         3  automatico (pantalla completa mientras el V9990 no ensena nada)
;  Sin parametros, explica el uso.
;
;  Escribe en el puerto 6Eh: 00xxxxmm modo, 01xxxxxx X, 10xxxxxx Y.
;  Ejemplos:  TEXTO 3      TEXTO 1 8 12      TEXTO 0
;
;  Copyright (c) 2026 Angel Rodriguez Prada. Licencia MIT.
; ============================================================================

        OUTPUT  "TEXTO.COM"
        ORG     100h

P_TEXTO EQU     6Eh
BDOS    EQU     5

inicio:
        ld      a,(80h)             ; la linea de ordenes acaba con un 0 (MSX-DOS 1 no lo pone siempre)
        ld      l,a
        ld      h,0
        ld      bc,81h
        add     hl,bc
        ld      (hl),0
        ld      hl,81h
        call    numero              ; modo
        jr      c,uso
        ld      a,e
        cp      4
        jr      nc,uso
        ld      (modo),a
        call    numero              ; x (opcional)
        jr      c,solo_modo
        ld      a,e
        cp      64
        jr      nc,uso
        or      40h
        ld      (px),a
        call    numero              ; y (obligatoria si hay x)
        jr      c,uso
        ld      a,e
        cp      64
        jr      nc,uso
        or      80h
        out     (P_TEXTO),a
        ld      a,(px)
        out     (P_TEXTO),a
solo_modo:
        ld      a,(modo)
        out     (P_TEXTO),a
        ret

uso:
        ld      de,txt_uso
        ld      c,9
        jp      BDOS

; numero: salta espacios desde HL y lee un decimal (0-255) en E.
; Carry = no hay numero (fin de linea o caracter raro).
numero:
        ld      a,(hl)
        cp      ' '
        jr      nz,num_1
        inc     hl
        jr      numero
num_1:
        sub     '0'
        cp      10
        ccf
        ret     c                   ; no es una cifra (incluye el 0 del final)
        ld      e,0
num_2:
        ld      a,(hl)
        sub     '0'
        cp      10
        jr      nc,num_fin
        ld      d,a
        ld      a,e
        add     a,a                 ; e * 10
        ld      b,a
        add     a,a
        add     a,a
        add     a,b
        add     a,d
        ld      e,a
        inc     hl
        jr      num_2
num_fin:
        or      a
        ret

modo:   db      0
px:     db      0

txt_uso:
        db      "TEXTO: el texto del MSX por el HDMI (V9990B6)",13,10
        db      13,10
        db      "  TEXTO modo [x y]",13,10
        db      "  0 apagado",13,10
        db      "  1 ventana: x 0-63 (de 8 en 8 puntos), y 0-63 (de 4 en 4 lineas)",13,10
        db      "  2 pantalla completa",13,10
        db      "  3 automatico: pantalla completa si el V9990 no muestra nada",13,10
        db      13,10
        db      "  Ej.: TEXTO 3     TEXTO 1 8 12     TEXTO 0",13,10,"$"
