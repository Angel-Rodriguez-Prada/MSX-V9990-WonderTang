# ============================================================================
#  build_v9990_pro_xtal_b.tcl -- V9990 Pro: solo el V9990 con B5/B6 y la salida B,
#  y las extensiones de la Pro detras del desbloqueo de R#63 (docs/pro-fase1.md):
#  config/v9990_pro_b.sv (HSCN_SALIDA = 2, ENABLE_PRO = 1). Mismo .sdc que v9990_xtal.
#  Uso: cd fpga && gw_sh build_v9990_pro_xtal_b.tcl
# ============================================================================
set CFG     v9990
set VARIANT xtal
set OUT_NAME v9990_pro_xtal_b
set FILE_SUBST {config/v9990.sv config/v9990_pro_b.sv}
set BUILD_OPTS {-place_option 0 -route_option 1}
source build_common.tcl
