cd /tmp/lib302
cat > T12.hs <<'XX'
module T12 where
import PrelBase
g :: Int -> [Int]
g x = let y = x : [] in y
XX
perl -e 'alarm 40; exec @ARGV' /tmp/hsc302 +RTS -H300M -K64M -RTS -fglasgow-exts -fno-implicit-prelude -fsimplify '[' -fmax-simplifier-iterations1 ']' -ddump-simpl -ddump-stg -i/tmp/lib302 -hifile=/tmp/lib302/T12.hi -C=/tmp/lib302/T12.hc ,-N < T12.hs 2>&1 | grep -v "^ *$" | cut -c1-160 | head -60
