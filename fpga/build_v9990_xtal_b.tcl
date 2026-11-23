# ============================================================================
#  build_v9990_xtal_b.tcl -- V9990B6: solo el V9990 (como un GFX9000, puertos
#  60h-6Fh) con B5/B6 y la salida B (640x480 nativo en B5/B6):
#  config/v9990_b.sv (HSCN_SALIDA = 2). Mismo .sdc que v9990_xtal.
#  Uso: cd fpga && gw_sh build_v9990_xtal_b.tcl
# ============================================================================
set CFG     v9990
set VARIANT xtal
set OUT_NAME v9990_xtal_b
set FILE_SUBST {config/v9990.sv config/v9990_b.sv}
set BUILD_OPTS {-place_option 2 -route_option 2}
source build_common.tcl
