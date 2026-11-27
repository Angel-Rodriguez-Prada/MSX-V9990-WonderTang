; ============================================================================
;  V9PAL4.COM (27-11-2026) -- mas casos para el fallo de la paleta tras el reset por P#7 (SRS = 1 y 0).
;  V9PAL3 (sola 0.6): tras ese reset, escribir 01 02 03 / 04 05 06 en las entradas 0 y 1 deja la 0 en
;  01 01 06; sin el reset sale bien. Antes de cada caso las entradas 0-7 a 1F (salvo D: a 00).
;   A reset y 01..06 en las entradas 5 y 6: ¿donde cae el fallo? (segunda linea: entradas 4-7)
;   B reset y 01..06 en las 0 y 1 con una pausa de ~100 us entre byte y byte
;   C reset con el maestro de 14 MHz (P#7 = 03h, 01h) y 01..06 en las 0 y 1 (luego P#7 = 00h)
;   D reset, las entradas 0-7 a 00 y 01..06 en las 0 y 1
;   E reset y 11..16 (hex) en las 0 y 1
;   F reset, la entrada 0 sola (01 02 03) y luego 01..06 en las 0 y 1
;   G reset y 01..06 en las 0 y 1 (el caso G de V9PAL3, de control)
;   H sin reset: 01..06 en las 0 y 1 (control)
;  Bien: B-H "01 02 03  04 05 06  1F 1F 1F  1F 1F 1F" (D con 00 en vez de 1F; E con 11..16);
;        A "1F 1F 1F  1F 1F 1F  1F..." y en la segunda linea "1F 1F 1F  01 02 03  04 05 06  1F 1F 1F"
;  Solo MSX-DOS. Se compila con sjasmplus: sjasmplus v9pal4.asm
;  Copyright (c) 2026 Angel Rodriguez Prada. Licencia MIT.
; ============================================================================
        OUTPUT  "V9PAL4.COM"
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
        ld      d,(hl)
        inc     hl
        push    hl
        ex      de,hl
        call    llama
        ld      a,(letra)
        ld      e,0
        call    lee_pal                 ; entradas 0-3
        ld      a,(letra)
        cp      'A'
        jr      nz,.s
        ld      a,' '
        ld      e,16
        call    lee_pal                 ; entradas 4-7
.s:     pop     hl
        jr      .c
llama:  jp      (hl)

casos:  db      'A' : dw c_a
        db      'B' : dw c_b
        db      'C' : dw c_c
        db      'D' : dw c_d
        db      'E' : dw c_e
        db      'F' : dw c_f
        db      'G' : dw c_g
        db      'H' : dw c_h
        db      0

c_a:    call    reset
        call    blanco
        ld      e,5 * 4
        ld      hl,dat1
        ld      b,6
        jp      escribe
c_b:    call    reset
        call    blanco
        ld      e,0
        ld      hl,dat1
        ld      b,6
        jp      escribe_lento
c_c:    ld      a,3
        out     (P_SYS),a               ; SRS = 1, MCS = 1 (14 MHz)
        ld      a,1
        out     (P_SYS),a               ; SRS = 0, MCS = 1
        call    blanco
        ld      e,0
        ld      hl,dat1
        ld      b,6
        call    escribe
        xor     a
        out     (P_SYS),a               ; MCS = 0 otra vez
        ret
c_d:    call    reset
        ld      a,0
        call    relleno
        ld      e,0
        ld      hl,dat1
        ld      b,6
        jp      escribe
c_e:    call    reset
        call    blanco
        ld      e,0
        ld      hl,dat2
        ld      b,6
        jp      escribe
c_f:    call    reset
        call    blanco
        ld      e,0
        ld      hl,dat1
        ld      b,3
        call    escribe
        ld      e,0
        ld      hl,dat1
        ld      b,6
        jp      escribe
c_g:    call    reset
        call    blanco
        ld      e,0
        ld      hl,dat1
        ld      b,6
        jp      escribe
c_h:    call    blanco
        ld      e,0
        ld      hl,dat1
        ld      b,6
        jp      escribe

reset:  ld      a,2
        out     (P_SYS),a               ; P#7: SRS = 1
        xor     a
        out     (P_SYS),a               ; P#7: SRS = 0 (como al final de V9TEST)
        ret

blanco: ld      a,1Fh
relleno:                                ; las entradas 0-7 (24 bytes) con A
        push    af
        ld      a,14
        ld      b,0
        call    reg
        pop     af
        ld      b,24
.b:     out     (P_PAL),a
        djnz    .b
        ret

reg:    out     (P_RSEL),a
        ld      a,b
        out     (P_RDAT),a
        ret

; escribe: R#14 = E, B bytes de HL por P#1, seguidos (como V9TEST)
escribe:
        push    bc
        ld      a,14
        ld      b,e
        call    reg
        pop     bc
.e:     ld      a,(hl)
        out     (P_PAL),a
        inc     hl
        djnz    .e
        ret
; escribe_lento: igual, con unos 100 us entre byte y byte
escribe_lento:
        push    bc
        ld      a,14
        ld      b,e
        call    reg
        pop     bc
.e:     ld      a,(hl)
        out     (P_PAL),a
        inc     hl
        ld      c,28                    ; 28 vueltas de 13 ciclos: unos 100 us a 3,58 MHz
.p:     dec     c
        jr      nz,.p
        djnz    .e
        ret

; lee_pal: escribe la letra A y 4 entradas desde R#14 = E (12 bytes de P#1, en hexadecimal)
lee_pal:
        push    de
        call    car
        ld      a,':'
        call    car
        pop     de
        ld      a,14
        ld      b,e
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
dat1:   db      01h,02h,03h, 04h,05h,06h
dat2:   db      11h,12h,13h, 14h,15h,16h
