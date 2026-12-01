#!/bin/sh
# gen-parser.sh <ghc-3.02-tree> <outdir>      (run inside the libc5 /bo chroot, via chain-0.29/inbo)
# Builds GHC 3.02's C front end from SOURCE only -- nothing shipped pre-generated is used:
#   utils/ugen:  lex.flex -(flex)-> lex.c,  syntax.y -(bison)-> syntax.tab.c,  gcc -> ugen
#   ugen *.ugn -> {binding,constr,...}.{c,h} and U_*.hs      (the tree's tree.c etc. are hand-written)
#   hslexer.flex -(flex -s)-> hslexer.c,  hsparser.y -(bison -d)-> hsparser.tab.{c,h}
# The 3.02 tarball ships hslexer.c / hsparser.tab.c (byacc, 1998) and ugen's lex.c / syntax.tab.c;
# we deliberately do not use them. flex 2.5.4 + bison 1.25 are the Debian 1.3 (1997) versions.
set -e
T=$1; O=$2; mkdir -p $O
U=$T/utils/ugen; P=$T/compiler/parser
cp $U/*.c $U/*.h $U/*.flex $U/*.y $U/*.ugn $O/ 2>/dev/null || true
cd $O; rm -f lex.c syntax.tab.c syntax.tab.h          # drop shipped generated files
flex -s -t lex.flex > lex.c
bison -d -b syntax syntax.y
gcc -O -o ugen *.c
mkdir -p parser; cp $P/*.ugn $P/*.c $P/*.h $P/*.flex $P/*.y parser/
cd parser; rm -f hslexer.c hsparser.tab.c hsparser.tab.h   # likewise: regenerate
for u in *.ugn; do ../ugen $u; b=${u%.ugn}; mv $b.hs U_$b.hs; done      # ugen writes $b.c $b.h $b.hs
flex -s -t hslexer.flex > hslexer.c
bison -d -v -b hsparser hsparser.y
ls U_*.hs hslexer.c hsparser.tab.c
