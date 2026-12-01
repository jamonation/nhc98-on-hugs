export PATH=/usr/local/bin:$PATH
cd /tmp/lib302G
G=/build/fptools/ghc
mkdir -p cb; cd cb
for c in $G/lib/std/cbits/*.c; do b=`basename $c .c`; gcc -O -I$G/includes -I$G/lib/std/cbits -I$G/lib/std -c $c -o $b.o 2>&1 | grep -i " error" | head -2; done
ls *.o | wc -l; cd ..
OBJS=""
for m in `grep '^OK' /tmp/lib302G.out | awk '{print $2}'`; do OBJS="$OBJS $m.o"; done
$G/driver/ghc -o hello Hello.o $OBJS cb/*.o -L$G/runtime -lHSrts -lm -lgmp 2>&1 | tail -20
ls -la hello && ./hello
