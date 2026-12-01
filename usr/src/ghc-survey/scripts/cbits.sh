#!/bin/sh
# cbits.sh: compile 3.02's lib/std/cbits/*.lc to $LIBDIR/cb/*.o (needs unlit and the includes from the rts stage;
# run with gcc 2.7 first in PATH). Used by ghc302.sh install (libHS_cbits.a) and by link-hello.sh.
export PATH=/usr/local/bin:$PATH
cd ${LIBDIR:-/tmp/lib302G}
G=${G:-/build/fptools/ghc}
mkdir -p cb; cd cb
for l in $G/lib/std/cbits/*.lc; do b=`basename $l .lc`; $G/utils/unlit/unlit $l $b.c >/dev/null 2>&1 || continue; c=$b.c; gcc -O -I$G/includes -I$G/lib/std/cbits -I$G/lib/std -c $c -o $b.o 2>&1 | grep -i " error" | head -2; done
ls *.o | wc -l
