#!/bin/bash
# Build GHC 3.02 with the nhc98 that build.sh produced (no GHC binary involved).
# Run as root in the same Debian Woody container as build.sh, after:
#   build.sh hugs runtime wrappers patches preprocess script prelude hmake hmakerc \
#            compiler base libs link selfhost        (see build.sh for the real stage list)
# Needs the 3.02 source tarball:  https://downloads.haskell.org/~ghc/3.02/ghc-3.02-src.tar.gz
#   put it at /usr/src/ghc-3.02-src.tar.gz  (Woody's curl cannot do modern TLS: fetch it elsewhere)
# Usage: ghc302.sh <stage>...
#   gcc27 unpack tools parser glue cpphs hsc libs rts cstage hello install
set -eu
export PATH=/opt/gcc27bin:/usr/local/bin:$PATH     # gcc 2.7.2.3 first (see stage_gcc27)

export SRC=/usr/src
export NHCDIR=$SRC/nhc98-1.22
export MACHINE=x86_64-Linux
SURVEY=$SRC/ghc-survey                # this repository's usr/src/ghc-survey
W=$SRC/ghc302-build                   # everything we generate lives here
T=$W/fptools/ghc                      # the unpacked 3.02 tree
P=$W/parser                           # parser built from source
S=$W/shims                            # generated + hand-written Haskell glue
H=$W/hsc-obj                          # nhc98 output for the compiler
L=$W/lib                              # compiled libraries (.hi/.hc/.o)
log() { echo "==> $*"; }

stage_gcc27() {
  log "gcc 2.7.2.3 (Debian potato 'gcc272'): GHC 3.x/4.x's via-C code and mangler do not work with Woody's gcc 2.95"
  # Symptom with 2.95: programs run until their first garbage collection, then 'Heap exhausted ... allocate 64MB'
  [ -f $SRC/gcc272.deb ] || { echo "fetch http://archive.debian.org/debian/dists/potato/main/binary-i386/devel/gcc272_2.7.2.3-15.deb to $SRC/gcc272.deb"; exit 1; }
  dpkg -i $SRC/gcc272.deb
  mkdir -p /opt/gcc27bin
  printf '#!/bin/sh\nexec /usr/bin/gcc272 "$@"\n' > /opt/gcc27bin/gcc && chmod +x /opt/gcc27bin/gcc
}

stage_unpack() {
  log "unpack the 3.02 sources"
  mkdir -p $W && cd $W
  [ -d fptools ] || tar xzf $SRC/ghc-3.02-src.tar.gz
  [ -d $T ] || { echo "unexpected tarball layout"; ls $W; exit 1; }
}

stage_tools() {
  log "flex, bison, happy stand-in"
  # GHC's own configure insists on a Happy; the shipped ParseIface.hs is used (the one remaining generated input).
  cp $SURVEY/chain-0.29/happy-standin.sh /usr/local/bin/happy && chmod +x /usr/local/bin/happy
  # Woody's flex/bison (the Debian archive is the seed; they are only used to regenerate the C parser)
  which flex >/dev/null 2>&1 && which bison >/dev/null 2>&1 || apt-get -y install flex bison
}

stage_parser() {
  log "ugen, the C lexer and the parser from source (nothing shipped pre-generated is used)"
  sh $SURVEY/scripts/gen-parser.sh $T $P
}

stage_glue() {
  log "ugen's generated Haskell -> nhc98 foreign imports, plus our shims"
  rm -rf $S; mkdir -p $S
  perl $SURVEY/ugen2ffi.pl $P/parser
  cp $P/parser/ffi/* $S/
  cp $SURVEY/shims/*.hs $S/
  cp $SURVEY/hspglue.c $P/parser/
}

stage_cpphs() {
  log "native cpphs (depbuild.pl preprocesses 3.02's sources with it)"
  cd $NHCDIR/src/cpphs
  make -f Makefile.nhc98 HC="$NHCDIR/script/nhc98 +RTS -H64M -K8M -RTS"
}

stage_hsc() {
  log "compile the 3.02 compiler with nhc98"
  export HFLAGS="+RTS -H128M -K32M -RTS" DEUNBOX=1 DEUNBOX_PL=$SURVEY/deunbox.pl MERGE=1
  export SHIMS=$S FIXES=$SURVEY/fixes
  rm -rf $H; cd $T
  perl $SURVEY/depbuild.pl compiler includes $H > $W/depbuild.out 2>&1
  grep -A12 '^modules:' $W/depbuild.out
  log "C parser archive and link"
  mkdir -p $W/stubs && : > $W/stubs/config.h
  cd $P/parser && cp $S/ugenout.c . && rm -f *.o libhsp.a
  for f in *.c; do case $f in main.c|printtree.c) continue;; esac; gcc -O -c -I. -I$W/stubs $f; done
  ar rc libhsp.a *.o && ranlib libhsp.a
  cd $H
  sh $NHCDIR/script/nhc98 -o $W/hsc $(ls *.o | grep -v '^x.o$') $P/parser/libhsp.a \
     $NHCDIR/lib/$MACHINE/libHSbase.a -lm
  ls -l $W/hsc
}

stage_libs() {
  log "compile the 3.02 libraries to .hc/.hi with that hsc"
  rm -rf $L; mkdir -p $L; : > $L/libs.out
  cp $T/lib/std/PrelGHC.hi-boot $L/PrelGHC.hi      # the hand-written interface of the primitives
  cp $T/lib/std/PrelErr.hi-boot $T/lib/std/Main.hi-boot $L/
  for d in std exts concurrent posix misc; do
    perl $SURVEY/libbuild.pl $T/lib/$d $L $W/hsc $T | tee -a $L/libs.out | grep -v '^OK' || true
  done
}

stage_rts() {
  log "configure and build the 3.02 runtime system and driver (plain C and perl)"
  cd $W/fptools
  ./configure i386-unknown-linux --with-hc=/bin/true > $W/configure.log 2>&1 || tail -5 $W/configure.log
  ( cd glafp-utils && make boot all )
  ( cd ghc/utils && make boot && make -C unlit all && make -C hscpp all )
  ( cd ghc/includes && make boot all )
  ( cd ghc/driver && make boot all )
  # glibc 2.2 calls it struct sigcontext (libc5 had sigcontext_struct)
  ( cd ghc/runtime/main && ../../utils/unlit/unlit Signals.lc Signals.c \
    && sed -e 's/struct sigcontext_struct scp)/struct sigcontext scp)/' Signals.c > Signals.c.new \
    && cat Signals.c.new > Signals.c && rm Signals.c.new )
  ( cd ghc/runtime && make boot && make -k )
  ls -l ghc/runtime/libHSrts.a
}

stage_cstage() {
  log ".hc -> .o with the 3.02 driver (gcc + the perl 'evil mangler')"
  G=$T LIBDIR=$L sh $SURVEY/scripts/cstage-libs.sh
}

stage_install() {
  log "make the in-tree 3.02 usable as a compiler: hsc, interfaces, libHS*.a, libHS_cbits.a"
  cp $W/hsc $T/compiler/hsc
  cp $L/PrelGHC.hi $T/lib/std/PrelGHC.hi
  for d in std exts concurrent posix misc; do
    ( cd $T/lib/$d; objs=""
      for f in *.lhs *.hs; do
        [ -f "$f" ] || continue; m=${f%.*}
        [ -f $L/$m.hi ] && cp $L/$m.hi $m.hi
        case $m in Regex|Readline|MatchPS|Socket|SocketPrim|BSD) continue;; esac   # need system libs / their own cbits
        [ -f $L/$m.o ] && objs="$objs $L/$m.o"
      done
      n=libHS$( [ $d = std ] || echo $d ).a; rm -f $n; ar rc $n $objs )
  done
  rm -f $T/lib/std/cbits/libHS_cbits.a; ar rc $T/lib/std/cbits/libHS_cbits.a $L/cb/*.o
  # a program through the real driver (hsc -> gcc -> mangler -> ld)
  mkdir -p $W/t && cd $W/t
  printf 'module Main where\nimport List (sort)\nmain :: IO ()\nmain = print (sort [3,1,2::Int]) >> putStrLn "built by the 3.02 driver"\n' > Main.hs
  $T/driver/ghc -o t Main.hs && ./t
}

stage_hello() {
  log "compile, link and run a program"
  cat > $L/Hello.hs <<'HS'
module Main where
main :: IO ()
main = putStrLn "Hello from nhc98-built GHC 3.02"
HS
  cd $L
  $W/hsc +RTS -H32m -K64M -RTS -fglasgow-exts \
    -fsimplify '[' -ffloat-lets-exposing-whnf -ffloat-primops-ok -fcase-of-case -fdo-case-elim -freuse-con \
               -fpedantic-bottoms -fmax-simplifier-iterations4 ']' \
    -i$L -hifile=$L/Hello.hi -C=$L/Hello.hc ,-N < Hello.hs
  G=$T LIBDIR=$L sh $SURVEY/scripts/link-hello.sh
}

for stage in "$@"; do "stage_$stage"; done
