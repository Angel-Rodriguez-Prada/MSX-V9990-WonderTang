; ============================================================================
;  V9PAL3.COM (27-11-2026) -- la paleta justo despues del reset por P#7 (SRS = 1 y 0, como al final de
;  V9TEST). En la placa (sola 0.6), tras ese reset, la primera paleta deja en el azul de la entrada 0 el
;  de la entrada 1 (V9PAL2, caso A); sin el reset sale bien. Cada caso hace el reset (menos J), un paso
;  antes, la escritura y lee las entradas 0-3 por P#1:
;   A reset, blanco y la paleta de V9TEST       B reset y solo el blanco (12 x 1F)
;   C reset, una lectura de P#1, y A            D reset, R#6 = 81h, y A
;   E reset, medio segundo, y A                 F reset y la paleta sin el blanco
;   G reset, blanco y 01 02 03 / 04 05 06       H reset y solo la entrada 0 (01 02 03)
;   I reset, blanco y la paleta dos veces       J sin reset: blanco y la paleta (control)
;  Bien: A, C, D, E, F, I, J 00 00 00  00 00 10  00 10 00  00 10 10;   B todo 1F
;        G 01 02 03  04 05 06  1F 1F 1F  1F 1F 1F;   H 01 02 03 y lo que hubiera en la 1-3
;  Solo MSX-DOS. Se compila con sjasmplus: sjasmplus v9pal3.asm
;  Copyright (c) 2026 Angel Rodriguez Prada. Licencia MIT.
; ============================================================================
        OUTPUT  "V9PAL3.COM"
        ORG     100h

P_PAL   EQU     61h
P_RDAT  EQU     63h
P_RSEL  EQU     64h
P_SYS   EQU     67h
BDOS    EQU     5

inicio:
        ld      hl,casos
.c:     ld      a,(hl)
        or      a
        ret     z
        ld      (letra),a
        inc     hl
        ld      e,(hl)
        inc     hl
        ld      d,(hl)                  ; DE = lo de antes (con el reset)
        inc     hl
        ld      c,(hl)
        inc     hl
        ld      b,(hl)                  ; BC = la escritura
        inc     hl
        push    hl
        push    bc
        ex      de,hl
        call    llama
        pop     hl
        call    llama
        ld      a,(letra)
        call    lee_pal
        pop     hl
        jr      .c
llama:  jp      (hl)

casos:  db      'A' : dw r_nada,  w_bpal
        db      'B' : dw r_nada,  blanco
        db      'C' : dw r_leer,  w_bpal
        db      'D' : dw r_r6,    w_bpal
        db      'E' : dw r_pausa, w_bpal
        db      'F' : dw r_nada,  pal_16
        db      'G' : dw r_nada,  w_bdist
        db      'H' : dw r_nada,  w_solo0
        db      'I' : dw r_nada,  w_bdos
        db      'J' : dw nada,    w_bpal
        db      0

; ---- lo de antes
reset:  ld      a,2
        out     (P_SYS),a               ; P#7: SRS = 1
        xor     a
        out     (P_SYS),a               ; P#7: SRS = 0 (como al final de V9TEST)
nada:   ret
r_nada: jp      reset
r_leer: call    reset
        ld      a,14
        ld      b,0
        call    reg
        in      a,(P_PAL)
        ret
r_r6:   call    reset
        ld      a,6
        ld      b,81h
        jp      reg
r_pausa:
        call    reset
        ld      bc,0                    ; 65536 vueltas de 26 ciclos: casi medio segundo a 3,58 MHz
.p:     dec     bc
        ld      a,b
        or      c
        jr      nz,.p
        ret

; ---- la escritura
w_bpal: call    blanco
pal_16: ld      hl,pal16                ; como V9TEST: 16 entradas desde la 0
        ld      b,16
        jp      paleta
w_bdist:
        call    blanco
        ld      hl,paldist
        ld      b,2
        jp      paleta
w_solo0:
        ld      hl,paldist
        ld      b,1
        jp      paleta
w_bdos: call    w_bpal
        jr      pal_16

; las entradas 0-3 en blanco (1F 1F 1F)
blanco:
        ld      a,14
        ld      b,0
        call    reg
        ld      b,12
        ld      a,1Fh
.b:     out     (P_PAL),a
        djnz    .b
        ret

reg:
        out     (P_RSEL),a
        ld      a,b
        out     (P_RDAT),a
        ret

; paleta: la misma rutina que V9TEST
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

; lee_pal: escribe la letra A y las entradas 0-3 (12 bytes de P#1, en hexadecimal, de 3 en 3)
lee_pal:
        call    car
        ld      a,':'
        call    car
        ld      a,14
        ld      b,0
        call    reg
        ld      b,12
.l:     push    bc
        ld      a,b
        cp      12
        jr      z,.e
        cp      9
        jr      z,.e
        cp      6
        jr      z,.e
        cp      3
        jr      nz,.n
.e:     ld      a,' '
        call    car
.n:     ld      a,' '
        call    car
        in      a,(P_PAL)
        and     1Fh
        push    af
        rrca
        rrca
        rrca
        rrca
        call    nib
        pop     af
        call    nib
        pop     bc
        djnz    .l
        ld      a,13
        call    car
        ld      a,10
        jp      car
nib:    and     0Fh
        add     a,90h
        daa
        adc     a,40h
        daa
car:    push    hl
        push    de
        push    bc
        ld      e,a
        ld      c,2
        call    BDOS
        pop     bc
        pop     de
        pop     hl
        ret

letra:  db      0
paldist: db     1,2,3,    4,5,6
pal16:  db      0,0,0,    0,0,16,   0,16,0,   0,16,16
        db      16,0,0,   16,0,16,  16,8,0,   24,24,24
        db      12,12,12, 0,0,31,   0,31,0,   0,31,31
        db      31,0,0,   31,0,31,  31,31,0,  31,31,31
