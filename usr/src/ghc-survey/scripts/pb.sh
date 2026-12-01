cd /tmp; rm -rf pl; mkdir pl; cd pl
G=/usr/src/ghc/old-3.02/fptools/ghc; L=$G/lib/std
cp $L/PrelGHC.hi-boot PrelGHC.hi
cp $L/PrelErr.hi-boot PrelErr.hi-boot
perl -ne 'if (/^\\begin\{code\}/) {$c=1; print "\n"; next} if (/^\\end\{code\}/) {$c=0; print "\n"; next} print($c ? $_ : "\n")' $L/PrelBase.lhs > PrelBase.raw
gcc -E -P -traditional -x c -I/tmp/stubs -I$G/includes -I$G/compiler -D__HASKELL1__=4 -D__GLASGOW_HASKELL__=302 PrelBase.raw > PrelBase.hs 2> cpp.err
head -3 cpp.err
/tmp/hsc302 +RTS -H64M -RTS -fno-implicit-prelude -fglasgow-exts -v -i/tmp/pl -hifile=/tmp/pl/PrelBase.hi -C=/tmp/pl/PrelBase.hc ,-N < PrelBase.hs 2>&1 | head -40
ls -la /tmp/pl
