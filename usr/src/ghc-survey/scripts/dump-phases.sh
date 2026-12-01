# usage: dd.sh <hsc> <dir> ; dumps all phases for T12
cd $2 && $1 +RTS -H64m -K64m -RTS -fglasgow-exts -fno-implicit-prelude -fsimplify '[' -fmax-simplifier-iterations1 ']' -ddump-ds -ddump-occur-anal -ddump-simpl-iterations -ddump-simpl -i$2 -hifile=$2/T12.hi -C=$2/T12.hc ,-N < T12.hs 2>&1 
