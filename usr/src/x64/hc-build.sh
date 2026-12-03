#!/bin/sh -e
# GHC 6.2.2's distrib/hc-build, step by step, on x86-64 (Debian etch, gcc 3.4), from the .hc bundle our
# i386 6.2.2 made (cross.sh). Run in etch64 (Dockerfile.etch). Three changes from the script:
#  - the RTS gets ghc-bootstrap's megablock-map patch (their D50): 6.2.2's 64-bit HEAP_ALLOCED keys its
#    map on the low 32 bits of an address, and under ASLR about one process in 400 dies;
#  - GhcWithInterpreter=NO on make's command line: mk/bootstrap.mk is read before mk/build.mk, so the
#    build.mk setting comes too late, and GHCi's libraries (readline...) get linked;
#  - -L for parsec: without GHCi bootstrap.mk drops its -L but still links -lHSparsec.
T=/work/hcb
rm -rf $T; mkdir -p $T; cd $T
tar xf /work/ghc-6.2.2-src.tar
tar xzf /work/ghc-6.2.2-x86_64-unknown-linux-hc.tar.gz      # paths start ghc-6.2.2/
cd ghc-6.2.2
patch -p1 < /usr/src/x64/patches/mblock-map-window.patch
TOP=`pwd`
printf 'GhcWithInterpreter=NO\nGhcWithNativeCodeGen=NO\nSplitObjs=NO\nGhcLibWays=\n' > mk/build.mk
echo "*** Building compiler..."
./configure --enable-hc-boot --enable-hc-boot-unregisterised
make -C glafp-utils boot all
make -C ghc boot
make -C libraries boot all
make -C ghc all GhcWithInterpreter=NO EXTRA_HC_BOOT_LIBS=-L$TOP/libraries/parsec
echo "*** Building libraries..."
HappyCmd="$TOP/distrib/fake-happy" ./configure --with-ghc="$TOP/ghc/compiler/ghc-inplace"
PRIMOP_BITS="primop-data-decl.hs-incl primop-tag.hs-incl primop-list.hs-incl primop-has-side-effects.hs-incl primop-out-of-line.hs-incl primop-commutable.hs-incl primop-needs-wrapper.hs-incl primop-can-fail.hs-incl primop-strictness.hs-incl primop-usage.hs-incl primop-primop-info.hs-incl"
find libraries hslibs | grep '\.\(o\|a\)$' | xargs rm -f
make -C ghc/includes boot && make -C ghc/includes all
make -C ghc/rts      boot && make -C ghc/rts      all
make -C libraries boot all
make -C ghc/utils clean && make -C ghc/utils boot all
make -C hslibs  boot all
(cd ghc/compiler; touch $PRIMOP_BITS parser/hschooks.o prelude/PrimOp.o main/Config.hs main/Config.o ghc-*)
echo "*** hc-build done"
