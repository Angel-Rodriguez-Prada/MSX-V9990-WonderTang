; ============================================================================
;  PROTEST.COM -- prueba de la V9990 Pro (fases 1 a 5, ordenes rapidas y ventanas) en el MSX
;  MSX-DOS 1/2 o Nextor. Se compila con sjasmplus:  sjasmplus protest.asm
;
;  Pantallas (una tecla para pasar a la siguiente), en la salida HDMI de la Tang,
;  modo B1 (256x212, 256 colores):
;   0. deteccion: dice en el MSX si es una V9990 Pro, su version y sus funciones
;   1. recorte: todo azul; con el recorte en (64,48)-(191,163), un LMMV de toda la
;      pantalla en rojo: solo cambia el rectangulo del centro
;   2. cola: 16 barras de colores mandadas seguidas, sin esperar; tienen que salir todas
;   3. bancos: un damero dibujado en el banco 1 (no se ve) y copiado al banco 0 (la pantalla)
;   4. barras fijas: franjas que suben; las 32 lineas de arriba y las de abajo (desde la 180)
;      se quedan quietas
;   5. letras por hardware: una frase con la letra del MSX, pintada por la tarjeta
;   6. B6 a 256 colores (fase 3): 640x480, una rejilla de 16 x 16 rectangulos, uno de cada
;      color (GRB 3-3-2 directo), pintados por el blitter con la cola
;   7. copia escalada y girada (fase 4), otra vez en B1: un dibujo de 32 x 32 (en el banco 1,
;      que no se ve) ampliado al triple a la izquierda, y a la derecha girando al doble
;   8. la capa transparente (fase 5), si la tarjeta la lleva (E#2 bit 7): una ventana azul con
;      texto y una linea con el fondo transparente, encima del dibujo que sigue girando; luego
;      el texto sube (la fila de arriba, E#68)
;   (7 y 8 solo si la tarjeta lleva la copia girada, E#2 bit 6: la Escritorio 0.4 no la lleva)
;   9. ordenes rapidas (version 2): 32 rellenos y 32 copias con el blitter y con las ordenes
;      rapidas (E#13 bit 1); dice en el MSX lo que tarda cada vez, en 1/60 s. Luego se comprueba
;      sola: a 2, 4, 8 y 16 bpp, la misma lista de rellenos y copias (bordes a medio byte, estrecha,
;      solapadas, sin alinear, con recorte) con el blitter en las filas 0-63 y con las ordenes
;      rapidas en las 128-191; el MSX lee las dos zonas por P#0 y dice IGUAL o DISTINTO
;  10. ventanas por hardware (E#59 bit 1), en B6 a 16 colores: tres ventanas sobre un fondo azul
;      con rayas; la blanca cruza la pantalla de izquierda a derecha y luego sube encima
;  11. paleta de 256 (version 3, E#59 bit 2, E#60), en B1 con R#13 = 0: 16 x 16 cuadros, uno por
;      entrada (rojo hacia la derecha, verde hacia abajo, azul al reves que el rojo), todos distintos;
;      apagada (paleta de 64) las filas 4-15 repiten las 0-3. Luego se comprueba sola: lee las 256
;      entradas por P#1 y mira que el puntero de R#14 da la vuelta dentro de su grupo
;  Al acabar: bloquea la tarjeta y hace un reset del V9990.
;
;  Registros de la Pro: docs/pro-fase1.md a pro-fase5.md (C:\msx-v9990\docs).
;  Copyright (c) 2026 Angel Rodriguez Prada. Licencia MIT.
; ============================================================================

        OUTPUT  "PROTEST.COM"
        ORG     100h

P_VRAM  EQU     60h
P_CMD   EQU     62h
P_RDAT  EQU     63h
P_RSEL  EQU     64h
P_STAT  EQU     65h
P_SYS   EQU     67h
P_PAL   EQU     61h
BDOS    EQU     5
RDSLT   EQU     000Ch
EXPTBL  EQU     0FCC1h
CALSLT  EQU     001Ch

inicio:
        ld      de,txt_hola
        call    texto
        ; ---- 0: deteccion ----
        call    desbloquea
        ld      a,63
        call    lee_reg
        cp      50h
        jp      nz,no_pro
        ld      de,txt_si
        call    texto
        ld      a,1                 ; E#1 version
        call    lee_ext
        call    hex
        ld      de,txt_fun
        call    texto
        ld      a,2                 ; E#2 funciones
        call    lee_ext
        call    hex
        ld      de,txt_crlf
        call    texto
        call    modo_b1
        ld      de,txt_t1
        call    texto_tecla

        ; ---- 1: recorte ----
        ld      a,03h               ; azul (GRB 332: 000 000 11)
        call    fondo
        ld      hl,clip_rect
        ld      a,4
        ld      b,8
        call    ext_bloque          ; E#4-E#11
        ld      a,12
        ld      e,1
        call    ext                 ; E#12: recorte encendido
        ld      a,0E0h              ; rojo... (GRB 332: G=000? R=111): 1Ch es rojo
        ld      a,1Ch
        call    fondo               ; un LMMV de toda la pantalla: solo pinta dentro del recorte
        ld      a,12
        ld      e,0
        call    ext                 ; recorte apagado
        ld      de,txt_t2
        call    texto_tecla

        ; ---- 2: cola de ordenes ----
        xor     a
        call    fondo
        ld      a,13
        ld      e,1
        call    ext                 ; cola encendida
        ld      b,16
        ld      c,0                 ; x = 0, 16, 32...
        ld      d,10h               ; color
cola_1:
        push    bc
        push    de
        ld      a,c
        ld      (cmd_lmmv+4),a      ; DX
        xor     a
        ld      (cmd_lmmv+5),a
        ld      a,20
        ld      (cmd_lmmv+6),a      ; DY = 20
        ld      a,14
        ld      (cmd_lmmv+8),a      ; NX = 14
        ld      a,170
        ld      (cmd_lmmv+10),a     ; NY = 170
        ld      a,d
        ld      (cmd_lmmv+16),a     ; FC
        ld      (cmd_lmmv+17),a
        ld      hl,cmd_lmmv
        call    orden               ; sin esperar: la cola las guarda
        pop     de
        pop     bc
        ld      a,c
        add     a,16
        ld      c,a
        ld      a,d
        add     a,0Fh
        ld      d,a
        djnz    cola_1
        call    espera_ce           ; P#5 CE = 1 mientras quede algo en la cola
        ld      a,13
        ld      e,0
        call    ext
        ld      de,txt_t3
        call    texto_tecla

        ; ---- 3: bancos de VRAM ----
        xor     a
        call    fondo
        ld      a,23
        ld      e,1
        call    ext                 ; destino del blitter: banco 1
        ld      b,8                 ; damero de 8 x 8 cuadros de 16 en (64..191, 40..167)
        ld      c,0
banco_1:
        push    bc
        ld      a,c
        and     7
        ld      d,a                 ; columna de la fila
        ld      a,c
        rrca
        rrca
        rrca
        and     7                   ; fila
        add     a,d
        and     1
        ld      a,0FFh
        jr      z,banco_2
        ld      a,0E0h              ; verde
banco_2:
        ld      (cmd_lmmv+16),a
        ld      (cmd_lmmv+17),a
        ld      a,c
        and     7
        add     a,a
        add     a,a
        add     a,a
        add     a,a
        add     a,64
        ld      (cmd_lmmv+4),a
        ld      a,c
        rrca
        rrca
        rrca
        and     7
        add     a,a
        add     a,a
        add     a,a
        add     a,a
        add     a,40
        ld      (cmd_lmmv+6),a
        ld      a,16
        ld      (cmd_lmmv+8),a
        ld      (cmd_lmmv+10),a
        ld      hl,cmd_lmmv
        call    orden
        call    espera_ce
        pop     bc
        inc     c
        ld      a,c
        cp      64
        jr      nz,banco_1
        ld      a,23
        ld      e,0
        call    ext                 ; destino: banco 0
        ld      de,txt_t4a
        call    texto_tecla         ; aqui la pantalla sigue negra: el damero esta en el banco 1
        ld      a,22
        ld      e,1
        call    ext                 ; origen del blitter: banco 1
        ld      hl,cmd_lmmm
        call    orden
        call    espera_ce
        ld      a,22
        ld      e,0
        call    ext
        ld      de,txt_t4
        call    texto_tecla

        ; ---- 4: barras fijas ----
        ld      c,0                 ; franjas horizontales de 8 lineas
        ld      d,0
franja_1:
        push    bc
        push    de
        xor     a
        ld      (cmd_lmmv+4),a
        ld      (cmd_lmmv+5),a
        ld      a,c
        ld      (cmd_lmmv+6),a
        xor     a
        ld      (cmd_lmmv+7),a
        ld      (cmd_lmmv+9),a
        ld      a,1                 ; NX = 256 (R#41 = 1, R#40 = 0)
        ld      (cmd_lmmv+9),a
        xor     a
        ld      (cmd_lmmv+8),a
        ld      a,8
        ld      (cmd_lmmv+10),a
        ld      a,d
        ld      (cmd_lmmv+16),a
        ld      (cmd_lmmv+17),a
        ld      hl,cmd_lmmv
        call    orden
        call    espera_ce
        pop     de
        pop     bc
        ld      a,d
        add     a,25h
        ld      d,a
        ld      a,c
        add     a,8
        ld      c,a
        jr      nz,franja_1         ; 32 franjas (0..248)
        xor     a
        ld      (cmd_lmmv+9),a
        ld      hl,barras
        ld      a,16
        ld      b,5
        call    ext_bloque          ; E#16-E#20: arriba 32, abajo desde 180, encendidas
        ld      a,18
        ld      e,40h
        call    wreg                ; R#18: R256, el scroll da la vuelta a las 256 lineas dibujadas
        ld      de,txt_t5
        call    texto
        ld      b,0                 ; 256 cuadros subiendo una linea por cuadro
        ld      c,0
barras_1:
        push    bc
        call    espera_vr
        pop     bc
        inc     c
        ld      a,17
        ld      e,c
        call    wreg                ; R#17: scroll Y
        djnz    barras_1
        ld      a,17
        ld      e,0
        call    wreg
        ld      a,18
        ld      e,0
        call    wreg
        ld      a,20
        ld      e,0
        call    ext                 ; barras apagadas
        ld      de,txt_tecla
        call    texto_tecla

        ; ---- 5: letras por hardware ----
        xor     a
        call    fondo
        call    carga_letra         ; la letra del MSX en la VRAM, 10000h + codigo * 8
        ld      hl,letras
        ld      a,24
        ld      b,6
        call    ext_bloque          ; E#24-E#29: BASE 10000h, ALTO 8, PASO 3, ESPACIO 0
        ld      a,30
        ld      e,20h
        call    ext                 ; ANCHO_N = 20h
        ld      a,61 | 80h          ; R#61 sin avanzar (WII)
        out     (P_RSEL),a
        ld      b,64                ; anchos de 20h a 5Fh: 8
anchos_1:
        ld      a,8
        out     (P_RDAT),a
        djnz    anchos_1
        ld      a,13
        ld      e,1
        call    ext                 ; cola encendida (las letras van por ella)
        ; colores: FC blanco, BC 0 con TP (LOP 1Ch: el 0 no se pinta), ARG 0, WM FFFFh, DY 100
        ld      hl,cmd_letra
        ld      a,38
        ld      b,14
        call    regs_bloque         ; R#38-R#51
        ld      a,32
        ld      e,16
        call    ext                 ; pluma X = 16
        ld      a,33
        ld      e,0
        call    ext
        ld      a,62
        ld      e,36
        call    wreg                ; E#36: la letra
        ld      hl,frase
        ld      c,0
letra_1:
        ld      a,(hl)
        or      a
        jr      z,letra_3
        ld      a,61 | 80h
        out     (P_RSEL),a
        ld      a,(hl)
        out     (P_RDAT),a
        inc     hl
        inc     c
        ld      a,c
        and     15
        jr      nz,letra_1
        call    espera_ce           ; cada 16 letras, que se vacie la cola (caben unas 25)
        ld      a,62
        ld      e,36
        call    wreg
        jr      letra_1
letra_3:
        call    espera_ce
        ld      a,13
        ld      e,0
        call    ext
        ld      de,txt_t6
        call    texto
        ld      de,txt_pluma        ; la pluma: 16 + 32 letras de 8 = 0110h si las pinto todas
        call    texto
        ld      a,33
        call    lee_ext
        call    hex
        ld      a,32
        call    lee_ext
        call    hex
        ld      de,txt_pluma2
        call    texto
        ld      a,15
        call    lee_ext
        call    hex
        ld      de,txt_crlf
        call    texto
        ld      de,txt_tecla
        call    texto_tecla

        ; ---- 6: B6 a 256 colores ----
        ld      hl,regs_b6_256
        ld      a,6
        ld      b,3
        call    regs_bloque         ; R#6 = 8Ah (mapa de bits, 1024 de ancho, 8 bpp), R#7 = 41h (B6), R#8
        ld      a,13
        ld      e,40h
        call    wreg                ; R#13: PLTM = 01, color directo GRB 3-3-2
        ld      a,13
        ld      e,1
        call    ext                 ; cola encendida
        ld      c,0                 ; color = fila * 16 + columna
b6_1:
        ld      a,c
        ld      (cmd_lmmv+16),a
        ld      (cmd_lmmv+17),a
        and     0Fh                 ; columna: X = columna * 40
        ld      l,a
        ld      h,0
        add     hl,hl
        add     hl,hl
        add     hl,hl               ; *8
        ld      d,h
        ld      e,l
        add     hl,hl
        add     hl,hl               ; *32
        add     hl,de               ; *40
        ld      a,l
        ld      (cmd_lmmv+4),a
        ld      a,h
        ld      (cmd_lmmv+5),a
        ld      a,c
        rrca
        rrca
        rrca
        rrca
        and     0Fh                 ; fila: Y = fila * 30
        ld      l,a
        ld      h,0
        add     hl,hl               ; *2
        ld      d,h
        ld      e,l
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl               ; *32
        or      a
        sbc     hl,de               ; *30
        ld      a,l
        ld      (cmd_lmmv+6),a
        ld      a,h
        ld      (cmd_lmmv+7),a
        ld      a,40
        ld      (cmd_lmmv+8),a
        xor     a
        ld      (cmd_lmmv+9),a
        ld      a,30
        ld      (cmd_lmmv+10),a
        ld      hl,cmd_lmmv
        push    bc
        call    orden               ; usa BC
        pop     bc
        ld      a,c
        and     15
        cp      15
        call    z,espera_ce         ; cada 16 ordenes, que se vacie la cola
        inc     c
        jr      nz,b6_1
        call    espera_ce
        ld      a,13
        ld      e,0
        call    ext
        xor     a
        ld      (cmd_lmmv+7),a
        ld      (cmd_lmmv+5),a
        ld      de,txt_t7
        call    texto_tecla
        ld      a,2
        call    lee_ext
        and     40h
        jp      z,giro_no           ; sin la copia girada: ni la 7 ni la 8 (la 8 la usa)


        ; ---- 7: copia escalada y girada ----
        call    modo_b1
        xor     a
        call    fondo
        ld      a,23
        ld      e,1
        call    ext                 ; el dibujo, en el banco 1 (no se ve)
        ld      hl,dib_cuad
        ld      b,5
dib_1:
        push    bc
        ld      de,cmd_lmmv+4       ; DX, DY, NX, NY (8 bytes) y el color
        ld      bc,8
        ldir
        ld      a,(hl)
        ld      (cmd_lmmv+16),a
        ld      (cmd_lmmv+17),a
        inc     hl
        push    hl
        ld      hl,cmd_lmmv
        call    orden
        call    espera_ce
        pop     hl
        pop     bc
        djnz    dib_1
        ld      a,23
        ld      e,0
        call    ext                 ; destino: el banco 0 (la pantalla)
        ld      a,22
        ld      e,1
        call    ext                 ; origen: el banco 1
        ld      hl,rot_tam
        ld      a,54
        ld      b,4
        call    ext_bloque          ; E#54-E#57: el origen es de 32 x 32
        ; al triple, en (8, 40): 96 x 96, un tercio de punto del origen por punto
        ld      hl,rot_x3
        ld      a,40
        ld      b,14
        call    ext_bloque          ; E#40-E#53
        ld      hl,rot_dst_x3
        call    rot_lanza
        call    espera_ce
        ld      de,txt_t8
        call    texto
        ; girando al doble en (120, 40): 128 x 128; dos vueltas
        ld      b,48
        call    gira
        ld      de,txt_tecla
        call    texto_tecla

        ; ---- 8: la capa transparente ----
        ld      a,2
        call    lee_ext
        and     80h
        jp      z,capa_no
        ; los dibujos: la letra del MSX (8 x 8) con cada fila dos veces (8 x 16), en 2000h
        ld      hl,2000h
        call    capa_dir
        ld      a,(EXPTBL)
        ld      hl,4
        call    RDSLT
        ld      e,a
        push    de
        ld      a,(EXPTBL)
        ld      hl,5
        call    RDSLT
        pop     de
        ld      d,a
        ex      de,hl               ; HL = CGTABL
        ld      bc,256 * 8
capa_1:
        push    bc
        push    hl
        ld      a,(EXPTBL)
        call    RDSLT
        out     (P_RDAT),a          ; E#66 (el registro ya elegido, sin avanzar)
        out     (P_RDAT),a
        pop     hl
        pop     bc
        inc     hl
        dec     bc
        ld      a,b
        or      c
        jr      nz,capa_1
        ; la paleta (3000h)
        ld      hl,3000h
        call    capa_dir
        ld      hl,capa_pal
        ld      b,32
        ld      c,P_RDAT
        otir
        ; el texto: todo en blanco y transparente
        ld      hl,0
        call    capa_dir
        ld      bc,2400
capa_2:
        ld      a,20h
        out     (P_RDAT),a
        xor     a
        out     (P_RDAT),a
        dec     bc
        ld      a,b
        or      c
        jr      nz,capa_2
        ; una ventana azul de 44 x 9 en la fila 3, columna 18 (letra blanca sobre azul: 13h)
        ld      d,3                 ; fila
capa_3:
        ld      e,18                ; columna
        call    capa_sitio
        ld      b,44
capa_4:
        ld      a,20h
        out     (P_RDAT),a
        ld      a,13h
        out     (P_RDAT),a
        djnz    capa_4
        inc     d
        ld      a,d
        cp      12
        jr      nz,capa_3
        ; la barra del titulo (amarilla sobre rojo: 24h) y el texto
        ld      de,3 * 256 + 18
        call    capa_sitio
        ld      hl,txt_c0
        ld      c,24h
        call    capa_txt
        ld      de,5 * 256 + 20
        call    capa_sitio
        ld      hl,txt_k1
        ld      c,13h
        call    capa_txt
        ld      de,6 * 256 + 20
        call    capa_sitio
        ld      hl,txt_k2
        ld      c,13h
        call    capa_txt
        ld      de,7 * 256 + 20
        call    capa_sitio
        ld      hl,txt_c3
        ld      c,13h
        call    capa_txt
        ld      de,9 * 256 + 20
        call    capa_sitio
        ld      hl,txt_c4
        ld      c,13h
        call    capa_txt
        ; una linea con el fondo transparente (letra blanca: 10h)
        ld      de,26 * 256 + 4
        call    capa_sitio
        ld      hl,txt_c5
        ld      c,10h
        call    capa_txt
        ld      a,68
        ld      e,0
        call    ext                 ; E#68: la fila 0 arriba
        ld      a,67
        ld      e,1
        call    ext                 ; E#67: la capa encendida
        ld      de,txt_t9
        call    texto
        ld      b,48
        call    gira                ; el dibujo sigue girando debajo
        ; el texto sube: la fila de arriba de 0 a 29 y otra vez 0
        ld      c,0
capa_5:
        ld      b,6
capa_6:
        push    bc
        call    espera_vr
        pop     bc
        djnz    capa_6
        inc     c
        ld      a,c
        cp      30
        jr      nz,capa_7
        ld      c,0
capa_7:
        ld      a,68
        ld      e,c
        call    ext
        ld      a,c
        or      a
        jr      nz,capa_5
        ld      de,txt_tecla
        call    texto_tecla
        ld      a,67
        ld      e,0
        call    ext                 ; la capa apagada
        jr      capa_fin
capa_no:
        ld      de,txt_t9no
        call    texto
capa_fin:
        ld      a,22
        ld      e,0
        call    ext
        jr      rapidas
giro_no:
        ld      de,txt_t8no
        call    texto

        ; ---- 9: ordenes rapidas (version 2) ----
rapidas:
        ld      a,1
        call    lee_ext
        cp      2
        jp      c,fin               ; version 1: no las lleva
        call    modo_b1
        ld      de,txt_t10
        call    texto
        ld      de,txt_carr1
        call    texto_tecla
        ld      e,0                 ; E#13 = 0: el blitter
        call    mide
        call    dec16
        ld      de,txt_r2
        call    texto
        ld      de,txt_carr2
        call    texto_tecla
        ld      e,2                 ; E#13 bit 1: ordenes rapidas
        call    mide
        call    dec16
        ld      de,txt_r2
        call    texto
        ; ---- 9b: la comprobacion: lo mismo con el blitter (filas 0-63) y con las ordenes rapidas
        ;      (filas 128-191), a 2, 4, 8 y 16 bpp, y el MSX compara las dos zonas byte a byte ----
        ld      de,txt_v0
        call    texto
        ld      a,14
        ld      e,0
        call    wreg                ; la paleta de 16 colores (para 2 y 4 bpp)
        ld      hl,pal16
        ld      b,16 * 3
        ld      c,61h
        otir
        ld      hl,comp_bpp
        ld      b,4
comp_1:
        push    bc
        push    hl
        ld      e,(hl)              ; R#6 (B1 con 2, 4, 8 o 16 bpp)
        push    de
        ld      a,6
        call    wreg
        pop     de
        ld      a,e
        cp      82h
        ld      e,40h               ; 8 bpp: color directo
        jr      z,comp_2
        ld      e,0                 ; 2 y 4 bpp: la paleta de 16 colores; 16 bpp: directo
comp_2:
        ld      a,13
        call    wreg
        inc     hl
        ld      a,(hl)
        ld      (comp_sh),a         ; bytes por linea = 1 << comp_sh
        inc     hl
        ld      e,(hl)
        inc     hl
        ld      d,(hl)
        call    texto               ; "   2 bpp: "
        xor     a
        ld      (comp_y),a
        ld      e,0
        call    dibuja_zona         ; el blitter
        ld      a,128
        ld      (comp_y),a
        ld      e,2
        call    dibuja_zona         ; las ordenes rapidas
        call    compara
        ld      de,txt_v1
        call    texto_tecla
        pop     hl
        ld      de,4
        add     hl,de
        pop     bc
        djnz    comp_1
        call    modo_b1

        ; ---- 10: ventanas por hardware (E#59 bit 1) ----
        ld      a,59
        call    lee_ext
        and     2
        jp      z,ven_no
        ld      hl,regs_b6_16
        ld      a,6
        ld      b,3
        call    regs_bloque         ; R#6 = 89h (1024 de ancho, 4 bpp), R#7 = 41h (B6), R#8
        ld      a,13
        ld      e,0
        call    wreg                ; R#13: paleta
        ld      a,14
        ld      e,0
        call    wreg                ; R#14: puntero de la paleta
        ld      hl,ven_pal
        ld      b,16 * 3
        ld      c,61h
        otir                        ; P#1: 16 colores (R, G, B)
        ld      hl,ven_fondo        ; el fondo, en el banco 0: azul con rayas
        ld      b,9
        call    lmmv_lista
        ld      a,23
        ld      e,1
        call    ext                 ; las imagenes de las ventanas, en el banco 1
        ld      hl,ven_imgs
        ld      b,9
        call    lmmv_lista
        ld      a,23
        ld      e,0
        call    ext
        ld      hl,ven_e0
        call    ven_ent
        ld      hl,ven_e1
        call    ven_ent
        ld      hl,ven_e2
        call    ven_ent
        ld      hl,ven_ord1
        ld      a,95
        ld      b,3
        call    ext_bloque          ; E#95-E#97: 3 entradas, de arriba abajo 2, 1, 0
        ld      a,13
        ld      e,4
        call    ext                 ; E#13 bit 2: ventanas encendidas
        ld      de,txt_t11
        call    texto_tecla
        ld      b,40                ; la blanca (0) cruza: X + 8 cada dos cuadros, de 40 a 360
ven_1:
        push    bc
        call    espera_vr
        call    espera_vr
        ld      hl,(ven_e0 + 1)
        ld      de,8
        add     hl,de
        ld      (ven_e0 + 1),hl
        ld      hl,ven_e0
        call    ven_ent
        pop     bc
        djnz    ven_1
        ld      de,txt_t12
        call    texto_tecla
        call    espera_vr
        ld      hl,ven_ord2
        ld      a,95
        ld      b,3
        call    ext_bloque          ; la blanca, arriba del todo
        ld      de,txt_tecla
        call    texto_tecla
        ld      a,13
        ld      e,0
        call    ext                 ; apagadas: solo el fondo
        jr      ven_fin
ven_no:
        ld      de,txt_t11no
        call    texto
ven_fin:

        ; ---- 11: paleta de 256 (version 3, E#59 bit 2) ----
        ld      a,1
        call    lee_ext
        cp      3
        jp      c,p256_no
        ld      a,59
        call    lee_ext
        and     04h
        jp      z,p256_no
        call    modo_b1
        ld      a,13
        ld      e,0
        call    wreg                ; R#13 = 0: paleta (PLTM = 0, sin YAE)
        call    p256_carga          ; las 256 entradas, grupo a grupo
        ld      a,60
        ld      e,1
        call    ext                 ; E#60 = 1: encendida, grupo 0
        ld      c,0                 ; cuadro = entrada = fila * 16 + columna, de 16 x 13 puntos
p256_1:
        ld      a,c
        ld      (cmd_lmmv+16),a
        ld      (cmd_lmmv+17),a
        and     0Fh
        add     a,a
        add     a,a
        add     a,a
        add     a,a
        ld      (cmd_lmmv+4),a      ; DX = columna * 16
        ld      a,c
        rrca
        rrca
        rrca
        rrca
        and     0Fh
        ld      b,a                 ; fila
        add     a,a
        add     a,a
        ld      e,a                 ; *4
        add     a,a                 ; *8
        add     a,e                 ; *12
        add     a,b                 ; *13
        ld      (cmd_lmmv+6),a      ; DY = fila * 13
        xor     a
        ld      (cmd_lmmv+5),a
        ld      (cmd_lmmv+7),a
        ld      (cmd_lmmv+9),a
        ld      (cmd_lmmv+11),a
        ld      a,16
        ld      (cmd_lmmv+8),a      ; NX = 16
        ld      a,13
        ld      (cmd_lmmv+10),a     ; NY = 13
        ld      hl,cmd_lmmv
        push    bc
        call    orden
        call    espera_ce
        pop     bc
        inc     c
        jr      nz,p256_1
        ld      de,txt_p1
        call    texto_tecla
        ld      a,60
        ld      e,0
        call    ext                 ; apagada: la paleta de 64 de siempre
        ld      de,txt_p2
        call    texto_tecla
        ; lectura: las 256 entradas por P#1 (encendida otra vez)
        call    p256_lee
        ld      de,txt_p3
        call    texto
        ld      hl,(p256_mal)
        ld      a,h
        or      l
        jr      nz,p256_2
        ld      de,txt_igual
        call    texto
        jr      p256_3
p256_2:
        ld      de,txt_dist
        call    texto
        ld      hl,(p256_mal)
        call    hex16
        ld      de,txt_p3b
        call    texto
p256_3:
        ; el puntero da la vuelta dentro del grupo: grupo 2, entrada 63 y tres bytes mas
        ld      a,60
        ld      e,81h
        call    ext                 ; grupo 2, encendida
        ld      a,14
        ld      e,63 * 4
        call    wreg
        ld      d,191
        call    p256_rgb
        call    p256_pon            ; la entrada 191, igual que estaba
        ld      a,31
        out     (P_PAL),a
        out     (P_PAL),a
        out     (P_PAL),a           ; blanco: tiene que caer en la 128 (grupo 2, entrada 0)
        ld      a,14
        ld      e,0
        call    wreg
        ld      b,0                 ; B = fallos
        in      a,(P_PAL)
        and     1Fh
        cp      31
        call    nz,p256_f
        in      a,(P_PAL)
        and     1Fh
        cp      31
        call    nz,p256_f
        in      a,(P_PAL)
        and     1Fh
        cp      31
        call    nz,p256_f
        ld      a,60
        ld      e,0C1h
        call    ext                 ; grupo 3: la 192 no se toca
        ld      a,14
        ld      e,0
        call    wreg
        ld      d,192
        call    p256_rgb
        in      a,(P_PAL)
        and     1Fh
        cp      l
        call    nz,p256_f
        in      a,(P_PAL)
        and     1Fh
        cp      h
        call    nz,p256_f
        in      a,(P_PAL)
        and     1Fh
        cp      e
        call    nz,p256_f
        push    bc
        ld      a,60
        ld      e,80h
        call    ext                 ; la 128 como estaba (grupo 2, cargando)
        ld      a,14
        ld      e,0
        call    wreg
        ld      d,128
        call    p256_rgb
        call    p256_pon
        ld      a,60
        ld      e,1
        call    ext                 ; encendida, grupo 0
        ld      de,txt_p4
        call    texto
        pop     bc
        ld      a,b
        or      a
        ld      de,txt_p4si
        jr      z,p256_4
        ld      de,txt_p4mal
p256_4:
        call    texto
        ld      de,txt_tecla
        call    texto_tecla
        ld      a,60
        ld      e,0
        call    ext                 ; apagada
        jr      p256_fin
p256_no:
        ld      de,txt_p256no
        call    texto
p256_fin:



        ; ---- fin ----
fin:
        ld      a,63 | 80h
        out     (P_RSEL),a
        xor     a
        out     (P_RDAT),a          ; bloquea
        ld      a,2
        out     (P_SYS),a           ; reset del V9990
        xor     a
        out     (P_SYS),a
        ld      de,txt_fin
        jp      texto

no_pro:
        ld      de,txt_no
        call    texto
        jr      fin

; ---------------------------------------------------------------------------
; registros
wreg:                               ; R#A = E
        out     (P_RSEL),a
        ld      a,e
        out     (P_RDAT),a
        ret
lee_reg:                            ; A = R#A (sin avanzar)
        or      0C0h
        out     (P_RSEL),a
        in      a,(P_RDAT)
        ret
ext:                                ; E#A = E
        push    de
        ld      e,a
        ld      a,62
        call    wreg
        pop     de
        ld      a,61
        jp      wreg
lee_ext:                            ; A = E#A
        ld      e,a
        ld      a,62
        call    wreg
        ld      a,61
        jr      lee_reg
ext_bloque:                         ; E#A.. = B bytes desde HL
        ld      e,a
        ld      a,62
        call    wreg
        ld      a,61 | 80h
        out     (P_RSEL),a
        ld      c,P_RDAT
        otir
        ret
regs_bloque:                        ; R#A.. = B bytes desde HL
        out     (P_RSEL),a
        ld      c,P_RDAT
        otir
        ret
desbloquea:
        ld      a,63 | 80h
        out     (P_RSEL),a
        ld      a,50h
        out     (P_RDAT),a
        ld      a,52h
        out     (P_RDAT),a
        ret
orden:                              ; R#32-R#52 desde HL (21 bytes); R#52 arranca
        ld      a,32
        out     (P_RSEL),a
        ld      bc,21 * 256 + P_RDAT
        otir
        ret
espera_ce:
        in      a,(P_STAT)
        rrca
        jr      c,espera_ce
        ret
espera_vr:                          ; espera el principio del borrado vertical
        in      a,(P_STAT)
        and     40h
        jr      nz,espera_vr
evr_1:
        in      a,(P_STAT)
        and     40h
        jr      z,evr_1
        ret

; copia girada: DX, DY, NX, NY (8 bytes) desde HL, y la arranca (E#58)
rot_lanza:
        ld      a,36
        ld      b,8
        call    regs_bloque         ; R#36-R#43
        ld      a,32
        ld      b,4
        ld      hl,regs_scroll
        call    regs_bloque         ; R#32-R#35: SX = SY = 0
        ld      a,45
        ld      e,0Ch
        call    wreg                ; LOP: copiar
        ld      a,58
        ld      e,0
        jp      ext                 ; E#58: arranca la copia girada
; B pasos de la copia girando (de 15 en 15 grados, un paso cada 2 cuadros), borrando antes el cuadro
gira:
        ld      c,0                 ; angulo (0-23)
gira_1:
        push    bc
        call    espera_vr
        call    espera_vr
        ld      hl,cmd_gira_bg
        call    orden               ; borra el cuadro de 128 x 128
        call    espera_ce
        pop     bc
        push    bc
        ld      l,c
        ld      h,0
        add     hl,hl               ; *2
        ld      d,h
        ld      e,l
        add     hl,hl
        add     hl,hl
        add     hl,hl               ; *16
        or      a
        sbc     hl,de               ; *14
        ld      de,rot_tabla
        add     hl,de
        ld      a,40
        ld      b,14
        call    ext_bloque          ; E#40-E#53
        ld      hl,rot_dst_gira
        call    rot_lanza
        call    espera_ce
        pop     bc
        inc     c
        ld      a,c
        cp      24
        jr      nz,gira_2
        ld      c,0
gira_2:
        djnz    gira_1
        ret
; capa: la direccion HL (E#64-E#65) y deja elegido E#66 sin avanzar
capa_dir:
        ld      a,64
        ld      e,l
        call    ext
        ld      a,65
        ld      e,h
        call    ext
        ld      a,62
        ld      e,66
        call    wreg
        ld      a,61 | 80h
        out     (P_RSEL),a
        ret
; capa: el sitio de la fila D, columna E (direccion 2 * (D * 80 + E))
capa_sitio:
        push    de
        ld      l,d
        ld      h,0
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl               ; *16
        push    hl
        add     hl,hl
        add     hl,hl               ; *64
        pop     bc
        add     hl,bc               ; *80
        ld      c,e
        ld      b,0
        add     hl,bc
        add     hl,hl               ; *2
        call    capa_dir
        pop     de
        ret
; capa: el texto de HL (acaba en 0) con el color C, en el sitio elegido
capa_txt:
        ld      a,(hl)
        or      a
        ret     z
        out     (P_RDAT),a
        ld      a,c
        out     (P_RDAT),a
        inc     hl
        jr      capa_txt

; ordenes rapidas: E#13 = E; 32 rellenos de toda la pantalla y 32 copias de media pantalla;
; HL = lo que ha tardado, en 1/60 s (JIFFY)
mide:
        ld      a,13
        call    ext
        ld      hl,(0FC9Eh)
        push    hl
        ld      b,0                 ; 256 rellenos
mide_1:
        push    bc
        ld      a,b
        and     0FCh                ; verde y rojo que cambian poco a poco
        or      02h
        call    fondo
        pop     bc
        djnz    mide_1
        ld      hl,barras9          ; el dibujo que se copia: 16 barras en la mitad de arriba
        ld      b,16
        call    lmmv_lista
        ld      b,128               ; 128 copias, corriendo el dibujo 4 puntos cada vez
        ld      c,0
mide_3:
        push    bc
        ld      a,c
        and     15
        add     a,a
        add     a,a
        ld      (cmd_copia9+4),a    ; DX = 0, 4 ... 60
        ld      hl,cmd_copia9
        call    orden
        call    espera_ce
        pop     bc
        inc     c
        djnz    mide_3
        ld      hl,(0FC9Eh)
        pop     de
        or      a
        sbc     hl,de
        push    hl
        ld      a,13
        ld      e,0
        call    ext
        pop     hl
        ret
; HL en decimal (5 cifras)
dec16:
        ld      de,10000
        call    dd_1
        ld      de,1000
        call    dd_1
        ld      de,100
        call    dd_1
        ld      de,10
        call    dd_1
        ld      a,l
        jr      dd_pon
dd_1:
        xor     a
dd_2:
        or      a
        sbc     hl,de
        jr      c,dd_3
        inc     a
        jr      dd_2
dd_3:
        add     hl,de
dd_pon:
        push    hl
        add     a,'0'
        ld      e,a
        ld      c,2
        call    BDOS
        pop     hl
        ret
hex16:                              ; HL en hexadecimal
        ld      a,h
        push    hl
        call    hex
        pop     hl
        ld      a,l
        jp      hex
; B rellenos (LMMV) de una lista: DX, DY, NX, NY (8 bytes) y el color (1 byte) cada uno
lmmv_lista:
        push    bc
        ld      de,cmd_lmmv + 4
        ld      bc,8
        ldir
        ld      a,(hl)
        inc     hl
        ld      (cmd_lmmv + 16),a
        ld      (cmd_lmmv + 17),a
        push    hl
        ld      hl,cmd_lmmv
        call    orden
        call    espera_ce
        pop     hl
        pop     bc
        djnz    lmmv_lista
        ret
; la lista de la comprobacion (comp_lista) en la zona de la fila comp_y, con E#13 = E
dibuja_zona:
        ld      a,13
        call    ext
        ld      hl,comp_lista
dz_1:
        ld      a,(hl)
        inc     hl
        or      a
        jr      z,dz_fin
        cp      1
        jr      nz,dz_clip
        ld      de,comp_cmd         ; una orden: SY y DY + comp_y
        ld      bc,21
        ldir
        push    hl
        ld      a,(comp_y)
        ld      b,a
        ld      a,(comp_cmd + 2)
        add     a,b
        ld      (comp_cmd + 2),a
        ld      a,(comp_cmd + 6)
        add     a,b
        ld      (comp_cmd + 6),a
        ld      hl,comp_cmd
        call    orden
        call    espera_ce
        pop     hl
        jr      dz_1
dz_clip:
        ld      de,comp_clip        ; el recorte (E#4-E#12): CY0 y CY1 + comp_y
        ld      bc,9
        ldir
        push    hl
        ld      a,(comp_y)
        ld      b,a
        ld      a,(comp_clip + 2)
        add     a,b
        ld      (comp_clip + 2),a
        ld      a,(comp_clip + 6)
        add     a,b
        ld      (comp_clip + 6),a
        ld      hl,comp_clip
        ld      a,4
        ld      b,9
        call    ext_bloque
        pop     hl
        jr      dz_1
dz_fin:
        ld      a,13
        ld      e,0
        jp      ext
; la fila A -> E:HL = A << comp_sh (su direccion en la VRAM)
dir_fila:
        ld      l,a
        ld      h,0
        ld      e,0
        ld      a,(comp_sh)
        ld      b,a
df_1:
        add     hl,hl
        rl      e
        djnz    df_1
        ret
; lectura de la VRAM desde E:HL (R#3-R#5); la primera lectura de P#0 ya da ese byte (24-11: antes
; habia una lectura de mas y cada fila se leia corrida un byte)
pon_lect:
        ld      a,3
        out     (P_RSEL),a
        ld      a,l
        out     (P_RDAT),a
        ld      a,h
        out     (P_RDAT),a
        ld      a,e
        out     (P_RDAT),a
        ret
; compara las filas 0-63 con las 128-191 y lo dice
compara:
        ld      hl,0
        ld      (comp_dif),hl
        xor     a
        ld      (comp_fila),a
cmp_1:
        ld      a,(comp_fila)
        call    dir_fila
        call    pon_lect
        call    bytes_fila
        ld      hl,comp_buf
cmp_2:
        in      a,(P_VRAM)
        ld      (hl),a
        inc     hl
        dec     bc
        ld      a,b
        or      c
        jr      nz,cmp_2
        ld      a,(comp_fila)
        add     a,128
        call    dir_fila
        call    pon_lect
        call    bytes_fila
        ld      hl,comp_buf
cmp_3:
        in      a,(P_VRAM)
        cp      (hl)
        call    nz,cmp_mal
        inc     hl
        dec     bc
        ld      a,b
        or      c
        jr      nz,cmp_3
        ld      a,(comp_fila)
        inc     a
        ld      (comp_fila),a
        cp      64
        jr      nz,cmp_1
        ld      hl,(comp_dif)
        ld      a,h
        or      l
        ld      de,txt_igual
        jp      z,texto
        ld      de,txt_dist
        call    texto
        ld      hl,(comp_dif)
        call    hex16
        ld      de,txt_dist2
        call    texto
        ld      a,(comp_mfila)
        call    hex
        ld      de,txt_dist3
        call    texto
        ld      hl,(comp_moff)
        call    hex16
        ld      de,txt_dist4
        call    texto
        ld      a,(comp_va)
        call    hex
        ld      de,txt_dist5
        call    texto
        ld      a,(comp_vb)
        call    hex
        ld      de,txt_crlf
        jp      texto
bytes_fila:                         ; BC = 1 << comp_sh
        ld      a,(comp_sh)
        ld      b,a
        ld      hl,1
bf_1:
        add     hl,hl
        djnz    bf_1
        ld      b,h
        ld      c,l
        ret
cmp_mal:                            ; un byte distinto: se cuenta y se apunta el primero
        push    hl
        push    af
        ld      hl,(comp_dif)
        ld      a,h
        or      l
        jr      nz,cm_0
        pop     af
        ld      (comp_vb),a         ; el de las rapidas
        ld      a,(comp_fila)
        ld      (comp_mfila),a
        pop     hl
        push    hl
        ld      a,(hl)
        ld      (comp_va),a         ; el del blitter
        push    de
        ld      de,comp_buf
        or      a
        sbc     hl,de
        ld      (comp_moff),hl      ; el byte dentro de la fila
        pop     de
        jr      cm_1
cm_0:
        pop     af
cm_1:
        ld      hl,(comp_dif)
        inc     hl
        ld      (comp_dif),hl
        pop     hl
        ret
; una entrada de ventana: HL = 14 bytes (E#80-E#93; se aplica al escribir E#93)
ven_ent:
        ld      a,80
        ld      b,14
        jp      ext_bloque

; B1, 256 x 212, 256 colores; imagen encendida; scroll 0
modo_b1:
        ld      hl,regs_b1
        ld      a,6
        ld      b,3
        call    regs_bloque         ; R#6-R#8
        ld      a,13
        ld      e,40h               ; R#13: PLTM = 01, color directo GRB 3-3-2 (sin esto, paleta sin cargar)
        call    wreg
        ld      a,15
        ld      e,0
        call    wreg
        ld      hl,regs_scroll
        ld      a,17
        ld      b,8
        jp      regs_bloque         ; R#17-R#24 a 0
; toda la pantalla de un color (A)
fondo:
        ld      (cmd_fondo+16),a
        ld      (cmd_fondo+17),a
        ld      hl,cmd_fondo
        call    orden
        jp      espera_ce

; la letra del MSX (CGTABL de la BIOS) en la VRAM: 10000h + codigo * 8, codigos 20h-5Fh
carga_letra:
        ld      a,(EXPTBL)
        ld      hl,4
        call    RDSLT
        ld      e,a
        push    de
        ld      a,(EXPTBL)
        ld      hl,5
        call    RDSLT
        pop     de
        ld      d,a                 ; DE = CGTABL
        ld      hl,20h * 8
        add     hl,de               ; desde el codigo 20h
        push    hl
        ld      a,0                 ; R#0-R#2: escritura en 10100h (10000h + 20h * 8)
        ld      e,00h
        call    wreg
        ld      a,1
        ld      e,01h
        call    wreg
        ld      a,2
        ld      e,01h
        call    wreg
        pop     hl
        ld      bc,64 * 8
cl_1:
        push    bc
        push    hl
        ld      a,(EXPTBL)
        call    RDSLT
        out     (P_VRAM),a
        pop     hl
        pop     bc
        inc     hl
        dec     bc
        ld      a,b
        or      c
        jr      nz,cl_1
        ret

; ---------------------------------------------------------------------------
texto:
        ld      c,9
        jp      BDOS
texto_tecla:
        call    texto
        ld      c,8
        jp      BDOS
hex:                                ; A en hexadecimal
        push    af
        rrca
        rrca
        rrca
        rrca
        call    hex_1
        pop     af
hex_1:
        and     0Fh
        add     a,'0'
        cp      '9' + 1
        jr      c,hex_2
        add     a,7
hex_2:
        ld      e,a
        ld      c,2
        jp      BDOS

; ---------------------------------------------------------------------------
; paleta de 256: entrada D -> L = rojo (columna * 2), H = verde (fila * 2), E = azul (31 - columna * 2)
p256_rgb:
        ld      a,d
        and     0Fh
        add     a,a
        ld      l,a
        cpl
        and     1Fh
        ld      e,a
        ld      a,d
        rrca
        rrca
        rrca
        and     1Eh
        ld      h,a
        ret
p256_pon:                           ; L, H, E por P#1
        ld      a,l
        out     (P_PAL),a
        ld      a,h
        out     (P_PAL),a
        ld      a,e
        out     (P_PAL),a
        ret
p256_f:
        inc     b
        ret
; las 256 entradas: en cada grupo, E#60 = grupo * 40h (b0 = 0 mientras se carga) y R#14 = 0
p256_carga:
        ld      d,0
p256_c1:
        ld      a,d
        and     3Fh
        jr      nz,p256_c2
        push    de
        ld      a,d
        and     0C0h
        ld      e,a
        ld      a,60
        call    ext
        ld      a,14
        ld      e,0
        call    wreg
        pop     de
p256_c2:
        call    p256_rgb
        call    p256_pon
        inc     d
        jr      nz,p256_c1
        ret
; lee las 256 entradas (encendida: E#60 = grupo * 40h + 1) y cuenta los bytes distintos en p256_mal
p256_lee:
        ld      hl,0
        ld      (p256_mal),hl
        ld      d,0
p256_l1:
        ld      a,d
        and     3Fh
        jr      nz,p256_l2
        push    de
        ld      a,d
        and     0C0h
        or      1
        ld      e,a
        ld      a,60
        call    ext
        ld      a,14
        ld      e,0
        call    wreg
        pop     de
p256_l2:
        call    p256_rgb
        in      a,(P_PAL)
        and     1Fh
        cp      l
        call    nz,p256_m
        in      a,(P_PAL)
        and     1Fh
        cp      h
        call    nz,p256_m
        in      a,(P_PAL)
        and     1Fh
        cp      e
        call    nz,p256_m
        inc     d
        jr      nz,p256_l1
        ret
p256_m:
        push    hl
        ld      hl,(p256_mal)
        inc     hl
        ld      (p256_mal),hl
        pop     hl
        ret
p256_mal:       dw      0

; ---------------------------------------------------------------------------
regs_b1:        db      82h, 00h, 0C0h          ; R#6 B1 8 bpp, R#7, R#8 imagen encendida y sin sprites
regs_b6_256:    db      8Ah, 41h, 0C0h          ; R#6 mapa de bits 1024 de ancho 8 bpp, R#7 C25M + HSCN (B6), R#8
regs_scroll:    db      0, 0, 0, 0, 0, 0, 0, 0
clip_rect:      db      64, 0, 48, 0, 191, 0, 163, 0
barras:         db      32, 0, 180, 0, 1
letras:         db      00h, 00h, 01h, 8, 3, 0  ; BASE 10000h, ALTO 8, PASO 3, ESPACIO 0
cmd_letra:      db      100, 0                  ; R#38-R#39 DY
                db      0, 0, 0, 0              ; R#40-R#43 (los pone la tarjeta)
                db      0, 1Ch                  ; R#44 ARG, R#45 LOP (TP)
                db      0FFh, 0FFh              ; R#46-R#47 WM
                db      0FFh, 0FFh, 0, 0        ; R#48-R#51 FC, BC
;                       SX      SY      DX      DY      NX      NY      ARG LOP WM        FC      BC      OP
cmd_fondo:      db      0, 0,   0, 0,   0, 0,   0, 0,   0, 1,   212, 0, 0, 0Ch, 0FFh, 0FFh, 0, 0,   0, 0,   20h
cmd_lmmv:       db      0, 0,   0, 0,   0, 0,   0, 0,   0, 0,   0, 0,   0, 0Ch, 0FFh, 0FFh, 0, 0,   0, 0,   20h
cmd_lmmm:       db      64, 0,  40, 0,  64, 0,  40, 0,  128, 0, 128, 0, 0, 0Ch, 0FFh, 0FFh, 0, 0,   0, 0,   40h

; pantalla 7: el dibujo de 32 x 32 en el banco 1 (DX, DY, NX, NY, color): cuatro cuadrantes y una marca
dib_cuad:       db      0, 0,   0, 0,   16, 0,  16, 0,  1Ch     ; rojo
                db      16, 0,  0, 0,   16, 0,  16, 0,  0E0h    ; verde
                db      0, 0,   16, 0,  16, 0,  16, 0,  03h     ; azul
                db      16, 0,  16, 0,  16, 0,  16, 0,  0FFh    ; blanco
                db      2, 0,   2, 0,   6, 0,   6, 0,   0FCh    ; amarillo, arriba a la izquierda
rot_tam:        db      32, 0, 32, 0                            ; E#54-E#57: SNX, SNY
rot_x3:         db      0, 0, 0,   0, 0, 0,   55h, 0,   0, 0,   0, 0,   55h, 0  ; U0, V0, DUX, DVX, DUY, DVY
rot_dst_x3:     db      8, 0,   40, 0,  96, 0,  96, 0           ; DX, DY, NX, NY
rot_dst_gira:   db      120, 0, 40, 0,  128, 0, 128, 0
cmd_gira_bg:    db      0, 0,   0, 0,   120, 0, 40, 0,  128, 0, 128, 0, 0, 0Ch, 0FFh, 0FFh, 0, 0,   0, 0,   20h
        INCLUDE "rot_tabla.inc"
; pantalla 8: la paleta de la capa ({R, G}, {B, 0}): 0 (no se ve), 1 blanco, 2 amarillo, 3 azul, 4 rojo
capa_pal:       db      00h, 00h,  0FFh, 0F0h,  0FFh, 00h,  00h, 0A0h,  0C0h, 00h
                db      0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
txt_c0:         db      " CONSOLA DE LA V9990 PRO                   ",0
txt_k1:         db      "Una capa de 80 x 30 letras encima",0
txt_k2:         db      "de la imagen: no toca la VRAM.",0
txt_c3:         db      "El color 0 deja ver lo de debajo.",0
txt_c4:         db      "A>_",0
txt_c5:         db      "Esta linea tiene el fondo transparente: se ve el dibujo que gira por debajo.",0

; pantalla 9: copia de la mitad de arriba (0, 0)-(255, 99) a (0, 106)
cmd_copia:      db      0, 0,   0, 0,   0, 0,   106, 0, 0, 1,   100, 0, 0, 0Ch, 0FFh, 0FFh, 0, 0,   0, 0,   40h
; pantalla 10: B6 a 4 bpp
regs_b6_16:     db      89h, 41h, 0C0h          ; R#6 mapa de bits 1024 de ancho 4 bpp, R#7 B6, R#8
ven_pal:        db      0, 0, 0,    0, 0, 12,   0, 0, 20,   31, 31, 31     ; 0 negro, 1 azul oscuro, 2 azul, 3 blanco
                db      24, 0, 0,   10, 28, 10, 0, 14, 0,   31, 31, 0      ; 4 rojo, 5 verde claro, 6 verde, 7 amarillo
                db      31, 16, 0,  0, 0, 0,    0, 0, 0,    0, 0, 0        ; 8 naranja
                db      0, 0, 0,    0, 0, 0,    0, 0, 0,    0, 0, 0
;                       DX         DY         NX         NY         color (dos puntos)
ven_fondo:      db      0, 0,      0, 0,      80h, 2,    0E0h, 1,   11h     ; 640 x 480 azul oscuro
                db      28h, 0,    0, 0,      28h, 0,    0E0h, 1,   22h     ; rayas de 40 puntos
                db      78h, 0,    0, 0,      28h, 0,    0E0h, 1,   22h
                db      0C8h, 0,   0, 0,      28h, 0,    0E0h, 1,   22h
                db      18h, 1,    0, 0,      28h, 0,    0E0h, 1,   22h
                db      68h, 1,    0, 0,      28h, 0,    0E0h, 1,   22h
                db      0B8h, 1,   0, 0,      28h, 0,    0E0h, 1,   22h
                db      08h, 2,    0, 0,      28h, 0,    0E0h, 1,   22h
                db      58h, 2,    0, 0,      28h, 0,    0E0h, 1,   22h
; las imagenes (banco 1): A 200 x 150 en (0, 0), B 240 x 160 en (256, 0), C 160 x 100 en (0, 200),
; cada una con su barra de titulo y un cuadro dentro
ven_imgs:       db      0, 0,      0, 0,      200, 0,    150, 0,    33h     ; A blanca
                db      0, 0,      0, 0,      200, 0,    16, 0,     44h     ;   barra roja
                db      80, 0,     60, 0,     40, 0,     40, 0,     88h     ;   cuadro naranja
                db      0, 1,      0, 0,      240, 0,    160, 0,    55h     ; B verde claro
                db      0, 1,      0, 0,      240, 0,    16, 0,     66h     ;   barra verde
                db      64, 1,     60, 0,     40, 0,     40, 0,     44h     ;   cuadro rojo
                db      0, 0,      200, 0,    160, 0,    100, 0,    77h     ; C amarilla
                db      0, 0,      200, 0,    160, 0,    16, 0,     88h     ;   barra naranja
                db      60, 0,     240, 0,    40, 0,     40, 0,     22h     ;   cuadro azul
;                       n   X          Y          ancho      alto       X imagen   Y imagen   banco
ven_e0:         db      0,  40, 0,     40, 0,     200, 0,    150, 0,    0, 0,      0, 0,      1
ven_e1:         db      1,  200, 0,    120, 0,    240, 0,    160, 0,    0, 1,      0, 0,      1
ven_e2:         db      2,  68h, 1,    4, 1,      160, 0,    100, 0,    0, 0,      200, 0,    1
ven_ord1:       db      3, 21h, 00h             ; de arriba abajo: 2, 1, 0
ven_ord2:       db      3, 02h, 10h             ; 0, 2, 1
txt_t8no:       db      "7 y 8. Esta version no lleva la copia girada ni la capa (E#2)",13,10,"$"
txt_t10:        db      "9. Ordenes rapidas: la misma carrera con el blitter y con las rapidas",13,10,"$"
txt_r1:         db      "h, ordenes rapidas ","$"
txt_r2:         db      " sesentavos de segundo",13,10,"$"
txt_t11:        db      "10. Ventanas: tres en B6. Tecla: la blanca se mueve",13,10,"$"
txt_t12:        db      "    Sin redibujar nada. Tecla: la blanca sube encima",13,10,"$"
txt_t11no:      db      "10. Esta version no lleva ventanas por hardware (E#59 bit 1)",13,10,"$"
; pantalla 9b: la comprobacion
        MACRO   C_ORDEN sx, sy, dx, dy, nx, ny, fc, op
        db      1
        dw      sx, sy, dx, dy, nx, ny
        db      0, 0Ch
        dw      0FFFFh, fc, 0
        db      op
        ENDM
        MACRO   C_RECORTE x0, y0, x1, y1, enc
        db      2
        dw      x0, y0, x1, y1
        db      enc
        ENDM
; (Y dentro de la zona de 64 filas; SY y DY de 0 a 63, sin acarreo al sumar 128)
comp_lista:
        C_ORDEN   0,  0,   0,  0, 256, 64, 9D27h, 20h        ; el fondo
        C_ORDEN   0,  0,   3,  2,  61, 20, 5A36h, 20h        ; el dibujo que se copia (bordes a medio byte)
        C_ORDEN   0,  0,  10,  8,   7,  5, 0C3E1h, 20h
        C_ORDEN   0,  0,  37, 30, 101,  9, 7F18h, 20h        ; relleno con los dos bordes impares
        C_ORDEN   0,  0, 141,  3,   2, 50, 0F0Fh, 20h        ; estrecho (dentro de una palabra)
        C_ORDEN   3,  2, 163, 40,  61, 20, 0, 40h            ; copia alineada (160 puntos mas a la derecha)
        C_ORDEN   0, 10,  16,  5, 120, 20, 0, 40h            ; copia solapada hacia arriba
        C_ORDEN  40, 44,  24, 44, 100,  6, 0, 40h            ; copia solapada hacia la izquierda, misma linea
        C_ORDEN   5,  2, 200, 10,  30, 10, 0, 40h            ; sin alinear: la hace el blitter en las dos
        C_RECORTE 50, 45, 180, 60, 1
        C_ORDEN   0,  0,   0, 40, 256, 24, 3399h, 20h        ; relleno con recorte
        C_RECORTE 100, 0, 200, 20, 1
        C_ORDEN   3,  2, 131,  1,  61, 20, 0, 40h            ; copia con recorte
        C_RECORTE 0, 0, 0, 0, 0
        db      0
comp_bpp:       db      80h, 6
                dw      txt_b2
                db      81h, 7
                dw      txt_b4
                db      82h, 8
                dw      txt_b8
                db      83h, 9
                dw      txt_b16
comp_y:         db      0
comp_sh:        db      0
comp_fila:      db      0
comp_mfila:     db      0
comp_dif:       dw      0
comp_moff:      dw      0
comp_va:        db      0
comp_vb:        db      0
pal16:          db      0, 0, 0,    31, 31, 31, 31, 0, 0,   0, 31, 0      ; negro, blanco, rojo, verde
                db      0, 0, 31,   31, 31, 0,  0, 31, 31,  31, 0, 31     ; azul, amarillo, cian, magenta
                db      16, 16, 16, 31, 16, 0,  16, 0, 0,   0, 16, 0      ; gris, naranja, granate, verde oscuro
                db      0, 0, 16,   16, 16, 0,  0, 16, 16,  24, 12, 31    ; azul oscuro, oliva, verde azulado, lila
barras9:
        DUP 16, n
        dw      n * 12, 0, 10, 100
        db      (n * 37 + 20) & 0FFh
        EDUP
;                       SX      SY      DX      DY      NX      NY      ARG LOP WM        FC      BC      OP
cmd_copia9:     db      0, 0,   0, 0,   0, 0,   106, 0, 192, 0, 100, 0, 0, 0Ch, 0FFh, 0FFh, 0, 0,   0, 0,   40h
txt_carr1:         db      "   Primero el blitter: rellena la pantalla 256 veces y copia",13,10
                db      "   las barras 128 veces. Mira la tele y pulsa una tecla",13,10,"   Tardo ","$"
txt_carr2:         db      "   Ahora lo mismo con las ordenes rapidas. Tecla",13,10,"   Tardo ","$"
txt_v1:         db      "   En la tele: arriba el blitter, abajo las rapidas. Tecla",13,10,"$"
txt_dist3:      db      ", byte ","$"
txt_dist4:      db      ": blitter ","$"
txt_dist5:      db      ", rapidas ","$"
txt_pluma:      db      "   Pluma ","$"
txt_pluma2:     db      "h (0110h si pinto las 32), estado E#15 ","$"
comp_cmd:       ds      21
comp_clip:      ds      9
txt_v0:         db      "   Comprobacion: lo mismo con el blitter y con las rapidas",13,10,"$"
txt_b2:         db      "    2 bpp: ","$"
txt_b4:         db      "    4 bpp: ","$"
txt_b8:         db      "    8 bpp: ","$"
txt_b16:        db      "   16 bpp: ","$"
txt_igual:      db      "IGUAL",13,10,"$"
txt_dist:       db      "DISTINTO: ","$"
txt_dist2:      db      "h bytes; el primero, fila ","$"
txt_hola:       db      "PROTEST: prueba de la V9990 Pro",13,10,"$"
txt_si:         db      "V9990 Pro detectada. Version ","$"
txt_fun:        db      ", funciones ","$"
txt_crlf:       db      13,10,"$"
txt_no:         db      "No es una V9990 Pro (R#63 no da 50h).",13,10,"$"
txt_t1:         db      "Mira la salida HDMI de la Tang. Tecla: recorte",13,10,"$"
txt_t2:         db      "1. Recorte: rojo solo en el rectangulo del centro. Tecla",13,10,"$"
txt_t3:         db      "2. Cola: 16 barras de colores. Tecla",13,10,"$"
txt_t4a:        db      "3. Bancos: damero dibujado en el banco 1 (aun no se ve). Tecla",13,10,"$"
txt_t4:         db      "   Copiado al banco 0: ahora se ve el damero. Tecla",13,10,"$"
txt_t5:         db      "4. Barras fijas: las franjas suben; arriba y abajo quietas",13,10,"$"
txt_tecla:      db      "   Tecla",13,10,"$"
txt_t6:         db      "5. Letras por hardware: la frase en blanco. Tecla",13,10,"$"
txt_t7:         db      "6. B6 a 256 colores: 16 x 16 rectangulos, todos distintos. Tecla",13,10,"$"
txt_t8:         db      "7. Copia escalada y girada: al triple y girando al doble",13,10,"$"
txt_t9:         db      "8. Capa transparente: ventana azul encima; luego el texto sube",13,10,"$"
txt_t9no:       db      "8. Esta version no lleva la capa transparente (E#2 bit 7 a 0)",13,10,"$"
txt_p1:         db      "11. Paleta de 256: 16 x 16 cuadros, todos distintos (rojo a la",13,10
                db      "    derecha, verde hacia abajo). Tecla: apagada",13,10,"$"
txt_p2:         db      "    Apagada (paleta de 64): las filas 4-15 repiten las 0-3. Tecla",13,10,"$"
txt_p3:         db      "    Las 256 entradas leidas por P#1: ","$"
txt_p3b:        db      "h bytes mal",13,10,"$"
txt_p4:         db      "    El puntero da la vuelta dentro del grupo: ","$"
txt_p4si:       db      "SI",13,10,"$"
txt_p4mal:      db      "NO (la 128 o la 192 mal)",13,10,"$"
txt_p256no:     db      "11. Esta version no lleva la paleta de 256 (E#1 < 3 o E#59 bit 2)",13,10,"$"
txt_fin:        db      "Fin. Tarjeta bloqueada y V9990 reiniciado.",13,10,"$"
frase:          db      "HOLA MSX: LETRAS DE LA V9990 PRO",0

; (al final, fuera del .COM que se carga con datos: el bufer de una linea para comparar)
comp_buf:       ds      512
