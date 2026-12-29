# ============================================================================
#  build_v9990_pro_escritorio_xtal_b.tcl -- V9990 Pro, version Escritorio: la Pro
#  (config/v9990_pro_b.sv, ENABLE_PRO = 1, salida B) sin los modos de patrones P1 y
#  P2 (DISABLE_P1A y DISABLE_P1B del tiny9990), que un escritorio no usa: deja sitio
#  y margen de tiempo (docs/tarjeta-ideal.md, seccion 5). Los modos de mapa de bits
#  B1-B7, los cursores y los sprites siguen. Genera solo una copia de t9990.sv con
#  las dos definiciones activas en impl/t9990_escritorio.sv y compila con ella.
#  Uso: cd fpga && gw_sh build_v9990_pro_escritorio_xtal_b.tcl
# ============================================================================
set CFG     v9990
set VARIANT xtal
if {![info exists OUT_NAME]} { set OUT_NAME v9990_pro_escritorio_xtal_b }
file mkdir impl
set f [open v9990/tiny9990/t9990.sv r]; set t [read $f]; close $f
set n1 [regsub -line {^//`define DISABLE_P1A} $t {`define DISABLE_P1A} t]
set n2 [regsub -line {^//`define DISABLE_P1B} $t {`define DISABLE_P1B} t]
# (23-11-2026) sin la copia escalada y girada: con las ordenes rapidas y las ventanas por hardware no cabe
set n3 [regsub -line {^//`define PRO_SIN_GIRO} $t {`define PRO_SIN_GIRO} t]
if {$n1 != 1 || $n2 != 1 || $n3 != 1} { puts "ERROR: no encuentro las definiciones DISABLE_P1A/P1B/PRO_SIN_GIRO en t9990.sv"; exit 1 }
set f [open impl/t9990_escritorio.sv w]; puts -nonewline $f $t; close $f
set FILE_SUBST {config/v9990.sv config/v9990_pro_b.sv v9990/tiny9990/t9990.sv impl/t9990_escritorio.sv}
if {![info exists BUILD_OPTS]} { set BUILD_OPTS {-place_option 2 -route_option 2} }
source build_common.tcl
