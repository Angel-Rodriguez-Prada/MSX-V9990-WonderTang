; ============================================================================
;  B6TEST.COM -- prueba de B6 y B5 del V9990 (V9990B6 en la WonderTANG)
;  MSX-DOS 1/2 o Nextor. Se compila con sjasmplus:
;     sjasmplus --raw=B6TEST.COM b6test.asm
;  Version para BASIC (sin DOS, para un MSX sin Nextor): B6BAS.BIN, en A000h,
;  con cabecera de BLOAD; el texto y la tecla, por la BIOS (CHPUT, CHGET):
;     sjasmplus -DBASIC b6test.asm
;  y en BASIC: CLEAR 200,&H9FFF:BLOAD"B6BAS.BIN",R
;
;  Tres pantallas, una tecla para pasar a la siguiente:
;   1. B6 (640x480), 16 colores (BP4, imagen de 1024 de ancho)
;   2. B6 (640x480),  4 colores (BP2, imagen de 1024 de ancho)
;   3. B5 (640x400), 16 colores (en V9990B6, 640x480 con bandas)
;  Al final, reset del V9990 (puerto 67h).
;
;  Lo que se dibuja (la CPU, sin comandos):
;   - marco de 1 punto en blanco en el borde de la imagen (x 0 y 639, y 0 y
;     la ultima): tiene que verse entero, sin cortes;
;   - arriba, 16 barras verticales de 40 puntos (colores 0-15; con 4 colores,
;     0-3 cuatro veces);
;   - abajo a la izquierda, rejilla blanca cada 8 puntos sobre azul;
;   - abajo a la derecha (x 480-639), damero de 1 punto (blanco y negro).
; ============================================================================

    IFDEF BASIC
        OUTPUT  "B6BAS.BIN"
        ORG     0A000h-7
        db      0FEh
        dw      inicio, fin_bin-1, inicio
    ELSE
        OUTPUT  "B6TEST.COM"
        ORG     100h
    ENDIF

P_VRAM  EQU     60h
P_PAL   EQU     61h
P_RDAT  EQU     63h
P_RSEL  EQU     64h
P_SYS   EQU     67h
BDOS    EQU     5

inicio:
        ld      de,txt_hola
        call    texto
        call    tecla

        ; ---- 1: B6, 16 colores
        call    v_base
        ld      hl,pal16
        ld      b,16
        call    paleta
        ld      a,15
        ld      (blanco),a
        ld      a,1
        ld      (fondo),a
        ld      a,4                     ; 4 bpp
        ld      (bpp),a
        ld      hl,480
        ld      (alto),hl
        ld      a,89h                   ; R#6: mapa de bits, 1024 de ancho, BP4
        ld      b,41h                   ; R#7: C25M + HSCN (B6)
        call    modo
        call    dibuja
        ld      de,txt_b6_16
        call    texto
        call    tecla

        ; ---- 2: B6, 4 colores
        call    v_base
        ld      hl,pal4
        ld      b,4
        call    paleta
        ld      a,3
        ld      (blanco),a
        ld      a,1
        ld      (fondo),a
        ld      a,2                     ; 2 bpp
        ld      (bpp),a
        ld      hl,480
        ld      (alto),hl
        ld      a,88h                   ; R#6: mapa de bits, 1024 de ancho, BP2
        ld      b,41h                   ; B6
        call    modo
        call    dibuja
        ld      de,txt_b6_4
        call    texto
        call    tecla

        ; ---- 3: B5, 16 colores
        call    v_base
        ld      hl,pal16
        ld      b,16
        call    paleta
        ld      a,15
        ld      (blanco),a
        ld      a,1
        ld      (fondo),a
        ld      a,4
        ld      (bpp),a
        ld      hl,400
        ld      (alto),hl
        ld      a,89h                   ; BP4
        ld      b,01h                   ; R#7: HSCN sin C25M (B5)
        call    modo
        call    dibuja
        ld      de,txt_b5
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
; v_base: pantalla apagada y registros de base (scroll 0, paleta normal)
v_base:
        ld      a,8
        ; R#8: DISP = 0 (pantalla apagada), cursores fuera (SPD), 512 KB
        ld      b,42h
        call    reg
        ld      a,13
        ld      b,0                     ; R#13: paleta, sin YAE, PLTO 0
        call    reg
        ld      a,15
        ld      b,0                     ; R#15: fondo, color 0
        call    reg
        ld      a,16
        ld      b,0                     ; R#16: sin ajuste
        call    reg
        ; R#17-R#24: scroll a 0
        ld      a,17
        out     (P_RSEL),a
        xor     a
        ld      b,8
.s:     out     (P_RDAT),a
        djnz    .s
        ret

; modo: A = R#6, B = R#7; despues R#8 con DISP
modo:
        push    bc
        ld      b,a
        ld      a,6
        call    reg
        pop     bc
        ld      a,7
        call    reg
        ret

pantalla_on:
        ld      a,8
        ld      b,0C2h                  ; R#8: DISP, cursores fuera (SPD), 512 KB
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
; dibuja: prepara las 6 clases de linea empaquetadas y las manda linea a linea
;   0 = blanca entera (y = 0 y la ultima)
;   1 = barras
;   2 = rejilla, linea horizontal
;   3 = rejilla, linea normal, damero que empieza en blanco
;   4 = rejilla, linea normal, damero que empieza en negro
dibuja:
        ld      b,0
.cl:    push    bc
        ld      a,b
        call    genera                  ; linea de clase A en pix (640 bytes)
        pop     bc
        push    bc
        ld      a,b
        call    empaqueta               ; a lin0 + A * 320
        pop     bc
        inc     b
        ld      a,b
        cp      5
        jr      nz,.cl

        ld      hl,0
        ld      (y),hl
.lin:   ld      hl,(y)
        call    clase_de                ; A = clase de la linea Y
        call    manda
        ld      hl,(y)
        inc     hl
        ld      (y),hl
        ld      de,(alto)
        or      a
        sbc     hl,de
        jr      nz,.lin
        jp      pantalla_on

; clase_de: HL = y -> A = clase
clase_de:
        ld      a,h
        or      l
        jr      z,.blanca
        push    hl
        ld      de,(alto)
        dec     de
        or      a
        sbc     hl,de
        pop     hl
        jr      z,.blanca
        ; la mitad de arriba (y < alto / 2): barras
        push    hl
        ld      de,(alto)
        srl     d
        rr      e
        or      a
        sbc     hl,de
        pop     hl
        jr      c,.barras
        ld      a,l
        and     7
        jr      z,.rejilla
        ld      a,l
        and     1
        add     a,3
        ret
.blanca:
        xor     a
        ret
.barras:
        ld      a,1
        ret
.rejilla:
        ld      a,2
        ret

; manda: A = clase, (y) = linea. VRAM = y * bytes por linea de la imagen
;   4 bpp, 1024 de ancho: 512 bytes por linea; 2 bpp: 256
manda:
        push    af
        ld      hl,(y)
        ld      a,(bpp)
        cp      4
        jr      nz,.d2
        add     hl,hl                   ; HL = y * 2: direccion = HL * 256
.d2:    ; direccion = HL * 256: R#0 = 0, R#1 = L, R#2 = H
        xor     a
        out     (P_RSEL),a
        out     (P_RDAT),a              ; R#0
        ld      a,l
        out     (P_RDAT),a              ; R#1
        ld      a,h
        out     (P_RDAT),a              ; R#2
        pop     af
        ; HL = lin0 + A * 320
        ld      l,a
        ld      h,0
        ld      d,h
        ld      e,l
        add     hl,hl
        add     hl,hl
        add     hl,de                   ; * 5
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl                   ; * 320
        ld      de,lin0
        add     hl,de
        ld      c,P_VRAM
        ld      a,(bpp)
        cp      4
        jr      nz,.m2
        ld      b,0
        otir                            ; 256
        ld      b,64
        otir                            ; + 64 = 320
        ret
.m2:    ld      b,160
        otir
        ret

; genera: A = clase -> pix[0..639] = color de cada punto
genera:
        ld      hl,pix
        or      a
        jr      nz,.no_blanca
        ld      a,(blanco)
        ld      bc,640
        jp      llena
.no_blanca:
        cp      1
        jr      nz,.no_barras
        ; 16 barras de 40 puntos, color = numero de barra (y AND 3 con 4 colores)
        ld      c,0
.bar:   ld      a,(bpp)
        cp      4
        ld      a,c
        jr      z,.b16
        and     3
.b16:   ld      b,40
.bp:    ld      (hl),a
        inc     hl
        djnz    .bp
        inc     c
        ld      a,c
        cp      16
        jr      nz,.bar
        jr      marco
.no_barras:
        cp      2
        jr      nz,.normal
        ; linea horizontal de la rejilla (x < 480) y damero (x >= 480)
        ld      a,(blanco)
        ld      bc,480
        call    llena
        ld      d,0                     ; damero: y par (8, 16...), como la clase 3
        jr      damero
.normal:
        ; rejilla: fondo con un punto blanco cada 8
        push    af
        ld      bc,480
        ld      a,(fondo)
        call    llena
        ld      hl,pix
        ld      de,8
        ld      b,60
        ld      a,(blanco)
.rv:    ld      (hl),a
        add     hl,de
        djnz    .rv
        pop     af
        ; clase 3 (y par) -> D = 0; clase 4 (y impar) -> D = 1
        ld      d,0
        cp      3
        jr      z,.dm
        ld      d,1
.dm:    ld      hl,pix+480
damero: ; HL = pix + 480, D = 0 (blanco primero) o 1 (negro primero)
        ld      b,160
.dd:    ld      a,b
        xor     d
        and     1
        jr      z,.dn
        ld      a,(blanco)
        jr      .dp
.dn:    xor     a
.dp:    ld      (hl),a
        inc     hl
        djnz    .dd
marco:  ; los dos puntos del borde, en blanco
        ld      a,(blanco)
        ld      (pix),a
        ld      (pix+639),a
        ret

; llena: HL = destino, BC = cuenta, A = valor -> HL detras
llena:
        ld      (hl),a
        inc     hl
        dec     bc
        ld      e,a
        ld      a,b
        or      c
        ld      a,e
        jr      nz,llena
        ret

; empaqueta: A = clase -> lin0 + A * 320, de pix (4 bpp: 2 puntos por byte,
; el de la izquierda en el nibble alto; 2 bpp: 4 por byte, el primero arriba)
empaqueta:
        ld      l,a
        ld      h,0
        ld      d,h
        ld      e,l
        add     hl,hl
        add     hl,hl
        add     hl,de
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        ld      de,lin0
        add     hl,de
        ex      de,hl                   ; DE = destino
        ld      hl,pix
        ld      a,(bpp)
        cp      4
        jr      nz,.e2
        ld      bc,320
.e4:    ld      a,(hl)
        add     a,a
        add     a,a
        add     a,a
        add     a,a
        inc     hl
        or      (hl)
        inc     hl
        ld      (de),a
        inc     de
        dec     bc
        ld      a,b
        or      c
        jr      nz,.e4
        ret
.e2:    ld      b,160
.e2b:   push    bc
        ld      c,0
        ld      b,4
.e2c:   ld      a,c
        add     a,a
        add     a,a
        ld      c,a
        ld      a,(hl)
        and     3
        or      c
        ld      c,a
        inc     hl
        djnz    .e2c
        ld      a,c
        ld      (de),a
        inc     de
        pop     bc
        djnz    .e2b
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
        db      12,12,12, 8,8,31,   8,31,8,   8,31,31
        db      31,8,8,   31,8,31,  31,31,8,  31,31,31
pal4:   db      0,0,0,    0,0,16,   31,8,8,   31,31,31

txt_hola:
        db      "B6TEST: B6 y B5 del V9990 (V9990B6)",13,10
        db      "Mira la salida HDMI de la WonderTANG.",13,10
        db      "Pulsa una tecla para B6 a 16 colores.",13,10,"$"
txt_b6_16:
        db      "B6, 640x480, 16 colores. Tecla: B6 a 4 colores.",13,10,"$"
txt_b6_4:
        db      "B6, 640x480, 4 colores. Tecla: B5.",13,10,"$"
txt_b5:
        db      "B5, 640x400, 16 colores. Tecla: fin.",13,10,"$"
txt_fin:
        db      "V9990 reiniciado. Fin.",13,10,"$"

blanco: db      15
fondo:  db      1
bpp:    db      4
alto:   dw      480
y:      dw      0

pix:    ds      640
lin0:   ds      5*320
fin_bin:
