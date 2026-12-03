#!/bin/bash
# Milestone checks, run inside the Woody root.
# Usage: verify.sh scrubbed|nhc98|happy|ghc302|ghc402
# Prints "PASS PART: ..." or "FAIL PART: ..." and exits to match.
SRC=/usr/src
NHCDIR=$SRC/nhc98-1.22
HUGSSRC=$SRC/hugs98-plus-Sep2006
LIB=$NHCDIR/lib/x86_64-Linux
W3=$SRC/ghc302-build
T3=$W3/fptools/ghc
W4=$SRC/ghc402-build/fptools
LOG=$SRC/logs
part=${1:?usage: verify.sh scrubbed|nhc98|happy|ghc302|ghc402}

pass() { echo "PASS $part: $*"; exit 0; }
fail() { echo "FAIL $part: $*"; exit 1; }

check_scrubbed() {
  stamp=$SRC/stamps/build.scrub
  [ -f $stamp ] || fail "no scrub stamp ($stamp): run build.sh scrub first"
  old=$(find $NHCDIR \( -name '*.hc' -o -name '*.o' -o -name '*.a' -o -name '*.so' \) ! -newer $stamp)
  if [ -n "$old" ]; then
    n=$(echo "$old" | wc -l)
    echo "$old" | head -10
    fail "$n compiled files in nhc98-1.22 predate the scrub (shipped in the tarball)"
  fi
  [ -s $HUGSSRC/src/parser.c ] || fail "Hugs' parser.c is missing"
  [ $HUGSSRC/src/parser.c -nt $stamp ] || fail "Hugs' parser.c predates the scrub (shipped, not regenerated)"
  out=$(echo '1+1' | hugs -98 2>&1 | grep '> 2$')
  [ -n "$out" ] || fail "hugs -98 did not evaluate 1+1"
  pass "no shipped compiled code left; Hugs parser.c regenerated; hugs evaluates 1+1"
}

check_nhc98() {
  for f in nhc98comp nhc98comp.hugs nhc98comp.stage1 nhc98comp.stage2 nhc98comp.stage3; do
    [ -s $LIB/$f ] || fail "$LIB/$f is missing or empty (run build.sh selfhost fullself)"
  done
  # selfhost: compiled by itself twice, byte-identical. (The Hugs-built stage 0 differs from native
  # builds only in the embedded default heap size, a 3-byte difference.)
  cmp $LIB/nhc98comp.stage1 $LIB/nhc98comp.stage2 || fail "native stage 2 differs from native stage 1: no fixpoint"
  nd=`cmp -l $LIB/nhc98comp.hugs $LIB/nhc98comp.stage1 | wc -l | tr -d ' '`
  [ "$nd" -le 3 ] || fail "the Hugs-built nhc98comp differs from the native one in $nd bytes (expected 3)"
  # fullself: Prelude, hmake and libraries rebuilt natively too; stage 3 built stage 4 (installed)
  cmp $LIB/nhc98comp.stage3 $LIB/nhc98comp || fail "stage 4 differs from stage 3: no fixpoint once the libraries are native"
  if strings -a $LIB/nhc98comp | grep "$NHCDIR/src" > /dev/null; then
    fail "the installed nhc98comp still embeds absolute source paths (Hugs-built library code?)"
  fi
  pass "nhc98comp is a fixpoint (stage 1 = stage 2, md5 `md5sum < $LIB/nhc98comp.stage2`); rebuilt with native libraries, stage 3 = stage 4 (md5 `md5sum < $LIB/nhc98comp`); Hugs-built stage 0 differs in $nd bytes"
}

check_ghc302() {
  GCCFIRST=/opt/gcc27bin:$PATH
  [ -x $T3/driver/ghc ] || fail "$T3/driver/ghc is missing: run ghc302.sh first"
  d=$W3/t/verify; rm -rf $d; mkdir -p $d; cd $d
  # 1. the install program
  printf 'module Main where\nimport List (sort)\nmain :: IO ()\nmain = print (sort [3,1,2::Int]) >> putStrLn "built by the 3.02 driver"\n' > Main.hs
  PATH=$GCCFIRST $T3/driver/ghc -o t Main.hs > ghc.log 2>&1 || { cat ghc.log; fail "the 3.02 driver could not compile the sort program"; }
  out=$(./t 2>&1)
  want=$(printf '[1,2,3]\nbuilt by the 3.02 driver')
  [ "$out" = "$want" ] || { echo "$out"; fail "sort program printed the wrong output"; }
  # 2. a GC-heavy program: runs into the garbage collector many times with a 4 MB heap
  mkdir gc && cd gc
  printf 'module Main where\nmain :: IO ()\nmain = print (length (filter even [1..%s::Int]))\n' $GCITER > Main.hs
  PATH=$GCCFIRST $T3/driver/ghc -o gc Main.hs > ghc.log 2>&1 || { cat ghc.log; fail "the 3.02 driver could not compile the GC test"; }
  out=$(./gc +RTS -H4m -RTS 2>&1)
  [ "$out" = "500000" ] || { echo "$out"; fail "GC test with gcc 2.7 did not print 500000"; }
  # 3. canary: the same program compiled with gcc 2.95 first in PATH. It is a NOTE, never a FAIL.
  # The 2.95 bug lives in the runtime and library objects built with it ("Heap exhausted ... 64 MB");
  # a program module alone compiled with 2.95 against our gcc 2.7 runtime (checked up to 5000000
  # iterations) still runs correctly, so this only shows which compiler the driver picked up.
  cd .. && mkdir gc295 && cd gc295 && cp ../gc/Main.hs .
  P295=$(echo "$PATH" | sed 's#/opt/gcc27bin:##')
  PATH=$P295 $T3/driver/ghc -o gc Main.hs > ghc.log 2>&1 || { cat ghc.log; fail "the 3.02 driver could not compile the canary with gcc 2.95"; }
  used=$(PATH=$P295 gcc -v 2>&1 | grep '^gcc version' | head -1)
  out295=$(./gc +RTS -H4m -RTS 2>&1 | tail -1)
  echo "NOTE ghc302: canary program built with ${used:-an unknown gcc} printed: $out295"
  pass "install program, GC-heavy program (gcc 2.7)"
}

check_happy() {
  HB=$SRC/happy-build
  for f in Parser.hs.1 Parser.hs.2 boot/Main self/Main seed/Main; do
    [ -s $HB/$f ] || fail "$HB/$f is missing: run happy.sh first"
  done
  # happy0 was built from the hand-written parser, and from no Happy-generated file
  cmp $HB/boot/Parser.lhs $SRC/happy/Parser.lhs > /dev/null || fail "happy0 was not built from happy/Parser.lhs"
  [ -f $HB/boot/Parser.hs ] && fail "happy0's build directory contains a Parser.hs"
  # happy1 was built from what happy0 generated, and generates the same again
  cmp $HB/self/Parser.hs $HB/Parser.hs.1 > /dev/null || fail "happy1 was not built from happy0's Parser.hs"
  cmp $HB/Parser.hs.1 $HB/Parser.hs.2 > /dev/null || fail "happy1 generates a different Parser.hs than happy0: no fixpoint"
  for d in seed boot self; do
    grep "^happy " $HB/$d/build.log > /dev/null && fail "hmake ran happy while building $d"
  done
  ng=`ls $HB/corpus | wc -l | tr -d " "`
  nok=`grep -c "^ParseCmp: no differences" $LOG/happy-parsecmp.log`
  [ "$nok" = "$ng" ] || fail "the hand-written parser does not parse exactly like the shipped one ($nok of $ng grammars agree)"
  n=`ls $HB/out/seed | wc -l | tr -d " "`
  [ "$n" -gt 200 ] || fail "only $n output files in $HB/out/seed: run happy.sh compare"
  diff -r $HB/out/seed $HB/out/boot > /dev/null || fail "happy0 and the shipped-parser Happy produce different output"
  diff -r $HB/out/seed $HB/out/self > /dev/null || fail "happy1 and the shipped-parser Happy produce different output"
  pass "Happy built by nhc98 from a hand-written parser; regenerated Parser.hs is a fixpoint (md5 `md5sum < $HB/Parser.hs.1`); happy0, happy1 and the shipped-parser Happy agree on $n output files"
}

check_ghc402() {
  [ -x $W4/ghc/driver/ghc ] || fail "$W4/ghc/driver/ghc is missing: run ghc402.sh first"
  d=$SRC/ghc402-build/t/verify; rm -rf $d; mkdir -p $d; cd $d
  cat > Main.hs <<'HS'
module Main where
import List (sort)
data T = A | B Int deriving (Show, Eq)
main :: IO ()
main = do
  putStrLn "Hello from GHC 4.02, built by GHC 3.02, built by nhc98"
  print (sort [5,3,9,1,3 :: Int], [A, B 3])
  print (product [1..25 :: Integer], sum [1..100000 :: Int])
HS
  PATH=/opt/gcc27bin:/usr/local/bin:$PATH $W4/ghc/driver/ghc -H100m -o hello4 Main.hs > ghc.log 2>&1 || { cat ghc.log; fail "the 4.02 driver could not compile the hello program"; }
  out=$(./hello4 +RTS -K8m -RTS 2>&1)
  want=$(printf 'Hello from GHC 4.02, built by GHC 3.02, built by nhc98\n([1,3,3,5,9],[A,B 3])\n(15511210043330985984000000,705082704)')
  [ "$out" = "$want" ] || { echo "$out"; fail "hello program printed the wrong output"; }
  # 4.02's interface parser came from the 3.02-built Happy; the nhc98-built one must agree
  pi=$W4/ghc/compiler/rename/ParseIface.hs
  cmp $pi $SRC/happy-build/out/self/ParseIface402.y.g.hs > /dev/null \
    || fail "ParseIface.hs from the 3.02-built Happy differs from the nhc98-built Happy's"
  head -1 $W4/happy/src/Parser.hs | grep 'Happy Version 1.6' > /dev/null \
    || fail "the 3.02-built Happy was not built from the Parser.hs happy.sh generated"
  # 4.02 rebuilt itself twice (ghc402.sh selfhost): stage 2 and stage 3 must be identical
  s2=$SRC/ghc402-stage2/fptools/ghc; s3=$SRC/ghc402-stage3/fptools/ghc
  [ -x $s2/compiler/hsc ] && [ -x $s3/compiler/hsc ] || fail "no stage 2 or stage 3 hsc: run ghc402.sh selfhost"
  strip -o $d/hsc2 $s2/compiler/hsc && strip -o $d/hsc3 $s3/compiler/hsc
  cmp $d/hsc2 $d/hsc3 > /dev/null || fail "the hsc 4.02 built (stage 2) differs from the one it built in turn (stage 3)"
  grep '^==> FIXPOINT: stage 2 = stage 3' $LOG/ghc402.selfhost.log > /dev/null \
    || fail "ghc402.sh selfhost did not find stage 2 = stage 3 (see $LOG/ghc402.selfhost.log)"
  [ `grep -c '^Hello from GHC 4.02' $LOG/ghc402.selfhost.log` = 2 ] \
    || fail "the stage 2 and stage 3 compilers did not both run the hello program"
  fix=`sed -n 's/^==> FIXPOINT: stage 2 = stage 3: //p' $LOG/ghc402.selfhost.log`
  pass "GHC 4.02 compiles and runs a program; its ParseIface.hs is identical whether Happy was built by GHC 3.02 or nhc98; 4.02 rebuilt by itself is a fixpoint (stage 2 = stage 3: $fix; stripped hsc md5 `md5sum < $d/hsc2 | cut -c1-32`)"
}

GCITER=1000000
case $part in
  scrubbed) check_scrubbed;;
  nhc98) check_nhc98;;
  happy) check_happy;;
  ghc302) check_ghc302;;
  ghc402) check_ghc402;;
  *) echo "usage: verify.sh scrubbed|nhc98|happy|ghc302|ghc402"; exit 2;;
esac
