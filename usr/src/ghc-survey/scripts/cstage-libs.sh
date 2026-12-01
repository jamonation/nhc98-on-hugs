export PATH=/usr/local/bin:$PATH
cd ${LIBDIR:-/tmp/lib302G}
G=${G:-/build/fptools/ghc}
fail=0
for f in *.hc; do
  m=${f%.hc}
  [ -f $m.o ] && continue
  fl=""; [ -f $m.cflags ] && fl=`cat $m.cflags | tr '\n' ' '`
  $G/driver/ghc -I$G/includes -I$G/lib/std -I$G/lib/posix -O $fl -c $f -o $m.o > $m.cclog 2>&1 || { echo "FAIL $m"; grep -i "error\|undeclared\|incomplete" $m.cclog | head -3; fail=$((fail+1)); }
done
echo "fail=$fail"; ls *.o | wc -l
