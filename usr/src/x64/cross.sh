#!/bin/bash
# The i386 half of the x86-64 port: on Woody, the GHC 6.2.2 that ghc622.sh built (tree 4's stage 2)
# compiles GHC 6.2.2 to C for x86-64 Linux, unregisterised, and packs the C into an .hc bundle.
# This is 6.2.2's own porting route ("Cross-compiling to produce an unregisterised GHC" in
# docs/building/building.sgml): configure on the target, copy its config.h here, set the TARGET
# variables in mk/config.mk, build with the build.mk below, then `make hc-file-bundle`.
# Two things the guide leaves out:
#   - ghc/includes/DerivedConstants.h is made by compiling and running a C program, so it has to
#     come from the target too (the i386 one has the wrong info-table size);
#   - hsc2hs works the same way (it measures C structs by running a program), and the libraries'
#     .hsc files must be measured on x86-64. hsc2hs-cross queues those programs ($B/hsc/queue);
#     run-target.sh runs them on the target, and the second pass replays the output ($B/hsc/out).
# Usage: cross.sh <stage>...    unpack config ghc libs stage2 utils bundle
#   (libs stops after its first pass if programs are queued; run.sh carries them across)
# Needs /usr/src/x64/target-x86_64.tar from target.sh, made by configure on the target.
set -eu
SRC=/usr/src
V=6.2.2
B=$SRC/ghc622-x64                         # the build directory
W=$B/ghc-$V
X=$SRC/x64                                # these scripts
HC=$SRC/ghc622-tree4/ghc-$V/ghc/compiler/stage2/ghc-inplace   # our i386 6.2.2 (ghc622.sh selfhost)
LOG=$SRC/logs/x64
JOBS=${JOBS:-`grep -c '^processor' /proc/cpuinfo`}
export PATH=$B/bin:/usr/local/bin:$PATH
log() { echo "==> $*"; }

stage_unpack() {
  # the same tree ghc622.sh builds: its five parsers made again by our Happy 1.14
  mkdir -p $LOG
  GHC622_TREE=$B GHC622_LOG=$LOG bash $SRC/ghc622.sh unpack parsers
}

stage_config() {
  log "configure $V on i386, then make it build for x86_64-unknown-linux"
  mkdir -p $B/bin $B/target
  ( cd $B/target && tar xf $X/target-x86_64.tar )
  printf '#!/bin/sh\nexec %s "$@"\n' $HC > $B/bin/ghc
  printf '#!/bin/sh\nexec /usr/local/bin/happy-1.14 "$@"\n' > $B/bin/happy
  chmod +x $B/bin/ghc $B/bin/happy
  cd $W
  ./configure --with-ghc=$B/bin/ghc > $LOG/config.log 2>&1
  # the TARGET variables, as the guide says; HOST stays i386 (stage 1 runs here)
  perl -pi -e 's/^(TARGETPLATFORM\s*=\s*)i386/${1}x86_64/; s/^(Target(Platform|Arch)_CPP\s*=\s*)i386/${1}x86_64/;
               s/^i386(_unknown_linux_TARGET|_TARGET_ARCH)/x86_64$1/' mk/config.mk
  diff mk/config.mk $B/target/mk/config.mk | grep -E '^[<>] *(TARGETPLATFORM|Target[A-Za-z_]*|[A-Za-z0-9_]*_TARGET[A-Z_]*)[ \t]*=' \
    && { echo "mk/config.mk: TARGET settings still differ from the target's"; exit 1; } || true
  grep '^LeadingUnderscore=NO' mk/config.mk $B/target/mk/config.mk | wc -l | grep -q 2 \
    || { echo "LeadingUnderscore differs from the target's"; exit 1; }
  # the guide's build.mk, and hsc2hs-cross for the .hsc files
  cat > mk/build.mk <<EOF
GhcUnregisterised = YES
GhcLibHcOpts = -O -H32m -keep-hc-files
GhcLibWays =
SplitObjs = NO
GhcWithNativeCodeGen = NO
GhcWithInterpreter = NO
GhcStage1HcOpts = -O -H32m -fasm
GhcStage2HcOpts = -O -fvia-C -keep-hc-files
HSC2HS = $X/hsc2hs-cross
EOF
  # archive members in a fixed order (see ghc622.sh)
  perl -pi -e "s/-name '\*\.\\\$\(way_\)o' -print\) \| xargs/-name '*.\\\$(way_)o' -print | LC_ALL=C sort) | xargs/" mk/target.mk
  # the target's configure results; ghc/includes/config.h last, so make keeps it
  cp $B/target/mk/config.h mk/config.h
  sleep 1; cp $B/target/ghc/includes/config.h ghc/includes/config.h
}

stage_ghc() {
  log "glafp-utils, includes, and stage 1: an i386 compiler that writes C for x86-64"
  cd $W
  ( cd glafp-utils && make boot && make ) > $LOG/glafp.log 2>&1
  make -C ghc/includes boot > $LOG/includes.log 2>&1
  # make just built DerivedConstants.h with i386 sizes; the target's goes in its place
  sleep 1; cp $B/target/ghc/includes/DerivedConstants.h ghc/includes/
  cmp ghc/includes/config.h $B/target/ghc/includes/config.h
  ( cd ghc && make boot && { make -j$JOBS || make; } ) > $LOG/ghc.log 2>&1
  ls -l ghc/compiler/stage1/ghc-$V
}

stage_libs() {
  log "the libraries, compiled to C by stage 1"
  # hsc2hs-cross runs a copy of hsc2hs: stage_utils's make clean deletes the one in the tree
  mkdir -p $B/hsc && cp $W/ghc/utils/hsc2hs/hsc2hs-bin $W/ghc/utils/hsc2hs/template-hsc.h $B/hsc/
  cd $W/libraries
  rm -rf $B/hsc/queue
  make -k boot > $LOG/libs-boot.log 2>&1 || true
  if [ -d $B/hsc/queue ]; then
    log "`ls $B/hsc/queue/*.args | wc -l | tr -d ' '` hsc2hs programs queued for the target ($B/hsc/queue)"
    exit 3
  fi
  make boot > $LOG/libs-boot.log 2>&1
  { make -j$JOBS || make; } > $LOG/libs.log 2>&1
  log "`find . -name '*.hc' | wc -l | tr -d ' '` library modules as C"
}

stage_stage2() {
  log "stage 2: the compiler as C, compiled by stage 1"
  cd $W/ghc
  { make boot stage=2 && { make -j$JOBS stage=2 || make stage=2; }; } > $LOG/stage2.log 2>&1
  log "`find compiler -name '*.hc' | wc -l | tr -d ' '` compiler modules as C"
}

stage_utils() {
  log "ghc/utils as C, compiled by stage 1"
  cd $W/ghc/utils
  make clean > $LOG/utils.log 2>&1
  make -k HC=$W/ghc/compiler/stage1/ghc-inplace EXTRA_HC_OPTS='-O -fvia-C -keep-hc-files' >> $LOG/utils.log 2>&1 || true
}

stage_bundle() {
  cd $W
  make hc-file-bundle Project=Ghc > $LOG/bundle.log 2>&1
  log "`wc -l < hc-files-to-go | tr -d ' '` files: `ls $W/ghc-$V-x86_64-unknown-linux-hc.tar.gz`"
}

for stage in "$@"; do "stage_$stage"; done
