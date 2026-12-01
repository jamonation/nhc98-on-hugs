export PATH=/usr/local/bin:$PATH
cd /tmp/lib302G; G=/build/fptools/ghc
$G/driver/ghc -I$G/includes -O -c H2.hc -o H2.o
OBJS=""; for m in `awk '/^summary/{exit} /^OK/{print $2}' ${LIBDIR:-/tmp/lib302G}/libs.out`; do [ -f $m.o ] && OBJS="$OBJS $m.o"; done
$G/driver/ghc -o h2 H2.o $OBJS cb/*.o -L$G/runtime -lHSrts -lm -lgmp 2>&1 | tail; ./h2
