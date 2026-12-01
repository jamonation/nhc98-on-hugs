export PATH=/usr/local/bin:$PATH
cd /tmp/lib302G; G=/build/fptools/ghc
$G/driver/ghc -I$G/includes -O -c H2.hc -o H2.o
OBJS=""; for m in `grep '^OK' /tmp/lib302G.out | awk '{print $2}'`; do OBJS="$OBJS $m.o"; done
$G/driver/ghc -o h2 H2.o $OBJS cb/*.o -L$G/runtime -lHSrts -lm -lgmp 2>&1 | tail; ./h2
