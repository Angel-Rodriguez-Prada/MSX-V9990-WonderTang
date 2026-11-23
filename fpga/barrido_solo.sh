#!/bin/sh
# V9990B6: barrido de opciones de colocacion y rutado para solo el V9990 con B5/B6 y la salida B (salidas v9990_xtal_b_*).
# Uso: sh barrido.sh <a|b> "<opciones>" ...   p. ej.  sh barrido.sh a "-place_option 2 -route_option 2"
# Cada juego compila con OUT_NAME <nombre>_p<P>r<R> y pasa la puerta (puerta_<OUT_NAME>.txt).
GW=/c/Gowin/Gowin_V1.9.11.01_Education_x64/IDE/bin/gw_sh.exe
cd "$(dirname "$0")"
v=$1; shift
n=v9990_xtal_b; base=$n
for o in "$@"; do
    tag=$(echo "$o" | sed 's/-place_option /p/; s/ -route_option /r/; s/ -route_maxfan /f/; s/ -replicate_resources /x/; s/ //g')
    out=${n}_$tag
    t=barrido_$out.tcl
    sed -e "s/^set BUILD_OPTS .*/set BUILD_OPTS {$o}/" -e '/^set OUT_NAME/d' build_$base.tcl > $t
    sed -i "s/^source build_common.tcl/set OUT_NAME $out\nsource build_common.tcl/" $t
    echo "== $out ($o)"
    "$GW" $t > build_$out.log 2>&1
    python ../tools/check_build.py impl/pnr/$out --sin-ref "V9990B6: B5/B6 (Gowin 1.9.11)" \
        --compara 15834,9187,28 --max-cls 9331 --warn-cls 9250 --max-bsram 46 --rpll 2 \
        --fmax CLK_BASE=109 --log impl/gwsynthesis/$out.log --log impl/pnr/$out.log \
        --sdc constraints/v9990_xtal.sdc > puerta_$out.txt 2>&1
    grep -E "PUERTA|Fmax CLK_BASE|peor slack de setup" puerta_$out.txt
    rm -f $t
done
