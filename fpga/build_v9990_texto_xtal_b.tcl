# ============================================================================
#  build_v9990_texto_xtal_b.tcl -- V9990B6: solo el V9990 con B5/B6 y la salida B,
#  y el texto del MSX (SCREEN 0) por el HDMI encima: config/v9990_texto_b.sv
#  (HSCN_SALIDA = 2, ENABLE_TEXTO = 1). Mismo .sdc que v9990_xtal.
#  Uso: cd fpga && gw_sh build_v9990_texto_xtal_b.tcl
# ============================================================================
set CFG     v9990
set VARIANT xtal
set OUT_NAME v9990_texto_xtal_b
set FILE_SUBST {config/v9990.sv config/v9990_texto_b.sv}
# 0.4 (23-11, P2 con dos paletas y PSET/ADVN): p0r1 108,3 MHz, p2r2 109,5 (pasa; justo).
# Los caminos largos (VOFS, mclk_cnt, COUNT del blitter): ver fpga/reports/v9990_0.4.
set BUILD_OPTS {-place_option 2 -route_option 2}
source build_common.tcl
