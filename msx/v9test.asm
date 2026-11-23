; ============================================================================
;  V9TEST.COM -- prueba de los modos del V9990 y de los arreglos de la 0.4
;  (V9990B6 en la WonderTANG). MSX-DOS 1/2 o Nextor. Se compila con sjasmplus:
;     sjasmplus v9test.asm            -> V9TEST.COM
;     sjasmplus -DBASIC v9test.asm    -> V9BAS.BIN (A000h, BLOAD"V9BAS.BIN",R)
;
;  Pantallas, una tecla para pasar a la siguiente:
;   1. B1 256x212, 16 colores: marco, 16 barras, dos diagonales (LINE) y, a la
;      derecha, tres lineas verticales hechas solo con PSET / ADVANCE
;      encadenados (escribiendo solo R#52): continua hacia abajo (PSET con
;      AYE), de puntos (PSET y ADVANCE alternos) y continua hacia arriba (PSET
;      con AYE y AYM). Sin el arreglo de la 0.4 salen tres puntos sueltos.
;   2. B2 384x240, 3. B3 512x212, 4. B4 768x240: marco, barras y diagonales.
;   5. P2 512x212, toda la VRAM a FFh (todos los puntos con el color 15):
;      a) R#13 = 00h, las paletas A y B iguales: blanco liso;
;      b) R#13 = 04h, la B con el 15 en rojo: rayas de 2 puntos blancas y
;         rojas (los bytes impares de cada patron van con la paleta B). Sin el
;         arreglo de la 0.4 sigue blanco liso.
;  Al final, reset del V9990 (puerto 67h). Todo se dibuja con el blitter salvo
;  el relleno de P2 (por P#0).
; ============================================================================

    IFDEF BASIC
        OUTPUT  "V9BAS.BIN"
        ORG     0A000h-7
        db      0FEh
        dw      inicio, fin_bin-1, inicio
    ELSE
        OUTPUT  "V9TEST.COM"
        ORG     100h
    ENDIF

P_VRAM  EQU     60h
P_PAL   EQU     61h
P_RDAT  EQU     63h
P_RSEL  EQU     64h
P_STAT  EQU     65h
P_SYS   EQU     67h
BDOS    EQU     5

inicio:
        ld      de,txt_hola
        call    texto
        call    tecla

        ; ---- 1: B1 256x212 con PSET / ADVANCE
        ld      a,81h                   ; R#6: mapa de bits, 256 (DCKM /4), imagen 256, 4 bpp
        ld      b,0                     ; MCS = 0
        ld      hl,256
        ld      de,212
        call    pantalla_bmp
        call    prueba_pset
        ld      de,txt_b1
        call    texto
        call    tecla

        ; ---- 2: B2 384x240
        ld      a,95h                   ; DCKM /2, imagen 512, 4 bpp
        ld      b,1                     ; MCS = 1 (maestro de 14 MHz)
        ld      hl,384
        ld      de,240
        call    pantalla_bmp
        ld      de,txt_b2
        call    texto
        call    tecla

        ; ---- 3: B3 512x212
        ld      a,95h
        ld      b,0
        ld      hl,512
        ld      de,212
        call    pantalla_bmp
        ld      de,txt_b3
        call    texto
        call    tecla

        ; ---- 4: B4 768x240
        ld      a,0A9h                  ; DCKM /1, imagen 1024, 4 bpp
        ld      b,1
        ld      hl,768
        ld      de,240
        call    pantalla_bmp
        ld      de,txt_b4
        call    texto
        call    tecla

        ; ---- 5: P2 con dos paletas
        call    pantalla_p2
        ld      de,txt_p2a
        call    texto
        call    tecla
        ld      a,13
        ld      b,04h                   ; R#13: paleta A = 0, B = 1 (16-31)
        call    reg
        ld      de,txt_p2b
        call    texto
        call    tecla

        ; ---- fin: reset del V9990
        ld      a,2
        out     (P_SYS),a
        xor     a
        out     (P_SYS),a
        ld      de,txt_fin
        call    texto
        ret

; ----------------------------------------------------------------------------
; pantalla_bmp: A = R#6, B = MCS, HL = ancho, DE = alto
pantalla_bmp:
        ld      (ancho),hl
        ld      (alto),de
        push    af
        ld      a,b
        out     (P_SYS),a               ; P#7: MCS
        call    v_base
        pop     af
        ld      b,a
        ld      a,6
        call    reg                     ; R#6
        ld      a,7
        ld      b,0
        call    reg                     ; R#7: NTSC, sin entrelazado
        ld      a,13
        ld      b,0
        call    reg                     ; R#13: paleta 0
        ld      hl,pal16
        ld      b,16
        call    paleta
        ; fondo azul
        ld      hl,0
        ld      (rx),hl
        ld      (ry),hl
        ld      hl,(ancho)
        ld      (rw),hl
        ld      hl,(alto)
        ld      (rh),hl
        ld      a,1
        call    rect
        ; marco blanco: arriba, abajo, izquierda, derecha
        ld      hl,1
        ld      (rh),hl
        ld      a,15
        call    rect
        ld      hl,(alto)
        dec     hl
        ld      (ry),hl
        ld      a,15
        call    rect
        ld      hl,0
        ld      (ry),hl
        ld      hl,1
        ld      (rw),hl
        ld      hl,(alto)
        ld      (rh),hl
        ld      a,15
        call    rect
        ld      hl,(ancho)
        dec     hl
        ld      (rx),hl
        ld      a,15
        call    rect
        ; 16 barras de ancho / 16, de y = 26 a 79
        ld      hl,(ancho)
        srl     h
        rr      l
        srl     h
        rr      l
        srl     h
        rr      l
        srl     h
        rr      l
        ld      (rw),hl
        ld      hl,26
        ld      (ry),hl
        ld      hl,54
        ld      (rh),hl
        ld      hl,0
        ld      (rx),hl
        xor     a
.bar:   push    af
        call    rect
        ld      hl,(rx)
        ld      de,(rw)
        add     hl,de
        ld      (rx),hl
        pop     af
        inc     a
        cp      16
        jr      nz,.bar
        ; diagonales (LINE): de (0,0) a (ancho-1, alto-1) y de (ancho-1,0) a (0, alto-1)
        ld      hl,0
        ld      (rx),hl
        xor     a                       ; ARG: X mayor, DIX = 0
        call    linea
        ld      hl,(ancho)
        dec     hl
        ld      (rx),hl
        ld      a,04h                   ; DIX = 1 (hacia la izquierda)
        call    linea
        jp      pantalla_on

; rect: LMMV de (rx, ry), (rw x rh), color A
rect:
        call    cb_color
        ld      hl,(rx)
        ld      (cb+4),hl               ; DX
        ld      hl,(ry)
        ld      (cb+6),hl               ; DY
        ld      hl,(rw)
        ld      (cb+8),hl               ; NX
        ld      hl,(rh)
        ld      (cb+10),hl              ; NY
        xor     a
        ld      (cb+12),a               ; ARG
        ld      a,20h                   ; LMMV
        jp      orden

; linea: LINE desde (rx, 0), MJ = ancho - 1, MI = alto - 1, ARG = A, blanco
linea:
        push    af
        ld      a,15
        call    cb_color
        pop     af
        ld      (cb+12),a
        ld      hl,(rx)
        ld      (cb+4),hl
        ld      hl,0
        ld      (cb+6),hl
        ld      hl,(ancho)
        dec     hl
        ld      (cb+8),hl               ; MJ
        ld      hl,(alto)
        dec     hl
        ld      (cb+10),hl              ; MI
        ld      a,0B0h                  ; LINE
        jp      orden

; cb_color: FC = A en los cuatro nibbles, LOP = copia, WM = FFFFh
cb_color:
        and     0Fh
        ld      b,a
        add     a,a
        add     a,a
        add     a,a
        add     a,a
        or      b
        ld      (cb+16),a
        ld      (cb+17),a
        ld      a,0Ch
        ld      (cb+13),a               ; LOP: WC = FC
        ld      hl,0FFFFh
        ld      (cb+14),hl
        ret

; orden: A = R#52 (orden); manda R#32-R#52 de cb y espera a que acabe
orden:
        ld      (cb+20),a
        ld      a,32
        out     (P_RSEL),a
        ld      hl,cb
        ld      b,21
        ld      c,P_RDAT
        otir
espera: in      a,(P_STAT)
        and     1                       ; CE
        jr      nz,espera
        ret

; solo_r52: arranca otra orden escribiendo solo R#52 = A (los demas, como esten)
solo_r52:
        ld      b,a
        ld      a,52
        call    reg
        jr      espera

; ----------------------------------------------------------------------------
; prueba_pset: tres lineas de 90 puntos, de y = 100 a 189, con PSET / ADVANCE
prueba_pset:
        ; 1) x = 200, hacia abajo: PSET con AYE (R#52 = E4h)
        ld      hl,200
        ld      de,100
        call    pset_ini
        ld      b,90
.p1:    push    bc
        ld      a,0E4h
        call    solo_r52
        pop     bc
        djnz    .p1
        ; 2) x = 216, de puntos: PSET E4h y ADVANCE F4h alternos (45 + 45)
        ld      hl,216
        ld      de,100
        call    pset_ini
        ld      b,45
.p2:    push    bc
        ld      a,0E4h
        call    solo_r52
        ld      a,0F4h
        call    solo_r52
        pop     bc
        djnz    .p2
        ; 3) x = 232, hacia arriba desde y = 189: PSET con AYE y AYM (ECh)
        ld      hl,232
        ld      de,189
        call    pset_ini
        ld      b,90
.p3:    push    bc
        ld      a,0ECh
        call    solo_r52
        pop     bc
        djnz    .p3
        ret

; pset_ini: HL = DX, DE = DY; NY = 255, blanco; manda todo con R#52 = 0 (STOP)
pset_ini:
        ld      (cb+4),hl
        ld      (cb+6),de
        ld      hl,255
        ld      (cb+10),hl
        xor     a
        ld      (cb+12),a
        ld      a,15
        call    cb_color
        xor     a                       ; STOP: carga los registros sin dibujar
        jp      orden

; ----------------------------------------------------------------------------
; pantalla_p2: P2 512x212, VRAM a FFh, paleta A = B (el 15 blanco), luego la B
; (16-31) con el 15 en rojo
pantalla_p2:
        xor     a
        out     (P_SYS),a               ; MCS = 0
        call    v_base
        ld      a,6
        ld      b,50h                   ; R#6: P2
        call    reg
        ld      a,7
        ld      b,0
        call    reg
        ld      a,13
        ld      b,0
        call    reg                     ; R#13: A = B = 0
        ld      hl,pal16
        ld      b,16
        call    paleta                  ; 0-15
        ld      hl,pal16b
        ld      b,16
        call    paleta_sigue            ; 16-31
        ; 256 bytes de FFh y 2048 vueltas: los 512 KB
        ld      hl,buf
        ld      b,0
.f:     ld      (hl),0FFh
        inc     hl
        djnz    .f
        xor     a
        out     (P_RSEL),a
        out     (P_RDAT),a              ; R#0
        out     (P_RDAT),a              ; R#1
        out     (P_RDAT),a              ; R#2: direccion 0, con incremento
        ld      de,2048
.v:     ld      hl,buf
        ld      bc,P_VRAM               ; B = 0: 256
        otir
        dec     de
        ld      a,d
        or      e
        jr      nz,.v
        jp      pantalla_on

; ----------------------------------------------------------------------------
; v_base: pantalla apagada y registros de base (scroll 0)
v_base:
        ld      a,8
        ld      b,42h                   ; R#8: DISP = 0, cursores y sprites fuera (SPD), 512 KB
        call    reg
        ld      a,15
        ld      b,0                     ; R#15: fondo, color 0
        call    reg
        ld      a,16
        ld      b,0
        call    reg
        ld      a,17
        out     (P_RSEL),a
        xor     a
        ld      b,8
.s:     out     (P_RDAT),a              ; R#17-R#24: scroll a 0
        djnz    .s
        ret

pantalla_on:
        ld      a,8
        ld      b,0C2h                  ; R#8: DISP, SPD
        jp      reg

; reg: R#A = B
reg:
        out     (P_RSEL),a
        ld      a,b
        out     (P_RDAT),a
        ret

; paleta: HL = tabla (R, G, B de 5 bits), B = entradas, desde la 0
paleta:
        push    bc
        ld      a,14
        ld      b,0
        call    reg                     ; R#14: puntero de paleta = 0
        pop     bc
paleta_sigue:
.p:     ld      a,(hl)
        out     (P_PAL),a
        inc     hl
        ld      a,(hl)
        out     (P_PAL),a
        inc     hl
        ld      a,(hl)
        out     (P_PAL),a
        inc     hl
        djnz    .p
        ret

; ----------------------------------------------------------------------------
    IFDEF BASIC
texto:  ld      a,(de)                  ; hasta el "$", como la funcion 9 del DOS
        cp      '$'
        ret     z
        call    0A2h                    ; CHPUT
        inc     de
        jr      texto
tecla:  jp      09Fh                    ; CHGET
    ELSE
texto:  ld      c,9
        jp      BDOS
tecla:  ld      c,8
        jp      BDOS
    ENDIF

; ----------------------------------------------------------------------------
pal16:  db      0,0,0,    0,0,16,   0,16,0,   0,16,16
        db      16,0,0,   16,0,16,  16,8,0,   24,24,24
        db      12,12,12, 0,0,31,   0,31,0,   0,31,31
        db      31,0,0,   31,0,31,  31,31,0,  31,31,31
pal16b: db      0,0,0,    0,0,16,   0,16,0,   0,16,16
        db      16,0,0,   16,0,16,  16,8,0,   24,24,24
        db      12,12,12, 0,0,31,   0,31,0,   0,31,31
        db      31,0,0,   31,0,31,  31,31,0,  31,0,0     ; el 15, rojo

txt_hola:
        db      "V9TEST: modos del V9990 y arreglos 0.4",13,10
        db      "Mira la salida HDMI de la WonderTANG.",13,10
        db      "Pulsa una tecla para B1.",13,10,"$"
txt_b1: db      "B1 256x212: marco, barras, aspa y",13,10
        db      "3 lineas a la derecha (continua, de",13,10
        db      "puntos, continua). Tecla: B2.",13,10,"$"
txt_b2: db      "B2 384x240. Tecla: B3.",13,10,"$"
txt_b3: db      "B3 512x212. Tecla: B4.",13,10,"$"
txt_b4: db      "B4 768x240. Tecla: P2.",13,10,"$"
txt_p2a:
        db      "P2, paletas iguales: blanco liso.",13,10
        db      "Tecla: paleta B distinta.",13,10,"$"
txt_p2b:
        db      "P2, paleta B: rayas blancas y rojas",13,10
        db      "de 2 puntos. Tecla: fin.",13,10,"$"
txt_fin:
        db      "V9990 reiniciado. Fin.",13,10,"$"

ancho:  dw      256
alto:   dw      212
rx:     dw      0
ry:     dw      0
rw:     dw      0
rh:     dw      0
cb:     ds      21
buf:    ds      256
fin_bin:
