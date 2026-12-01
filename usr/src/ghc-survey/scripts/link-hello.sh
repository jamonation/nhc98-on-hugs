export PATH=/usr/local/bin:$PATH
cd ${LIBDIR:-/tmp/lib302G}
G=${G:-/build/fptools/ghc}
mkdir -p cb; cd cb
for l in $G/lib/std/cbits/*.lc; do b=`basename $l .lc`; $G/utils/unlit/unlit $l $b.c >/dev/null 2>&1 || continue; c=$b.c; gcc -O -I$G/includes -I$G/lib/std/cbits -I$G/lib/std -c $c -o $b.o 2>&1 | grep -i " error" | head -2; done
ls *.o | wc -l; cd ..
[ -f Hello.o ] || $G/driver/ghc -I$G/includes -O -c Hello.hc -o Hello.o
# the driver always adds -lHS; the objects are linked explicitly below, so an empty archive satisfies it
rm -f libHS_cbits.a; ar rc libHS_cbits.a cb/*.o; [ -f libHS.a ] || { echo "" > e.c; gcc -c e.c -o e.o; ar rc libHS.a e.o; }
# only lib/std (the first block of libs.out); the other libraries need their own cbits
OBJS=""
for m in `awk '/^summary/{exit} /^OK/{print $2}' ${LIBDIR:-/tmp/lib302G}/libs.out`; do [ -f $m.o ] && OBJS="$OBJS $m.o"; done
$G/driver/ghc -o hello Hello.o $OBJS -L. -L$G/runtime -lHSrts -lm -lgmp 2>&1 | tail -20
ls -la hello && ./hello
