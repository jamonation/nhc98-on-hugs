#!/bin/bash
# x86-64 GHC 6.2.2 rebuilds itself (Debian etch amd64, gcc 3.4), as ghc622.sh selfhost does on i386:
# tree n (2, 3, 4) is a fresh source tree booted from tree n-1's compiler (tree 1 is hc-build's,
# /work/hcb); trees 3 and 4 must be identical. Usage: selfhost.sh all | tree <n> <boot ghc> | compare <i> <j>
set -eu
V=6.2.2
JOBS=${JOBS:-`grep -c '^processor' /proc/cpuinfo`}
log() { echo "==> $*"; }

tree() { # <n> <boot compiler>
  local n=$1 hc=$2 B=/work/x64-tree$1 W=/work/x64-tree$1/ghc-$V
  log "tree $n: GHC $V booted from $hc"
  rm -rf $B && mkdir -p $B && cd $B && tar xf /work/ghc-$V-src.tar
  cd $W
  patch -p1 < /usr/src/x64/patches/mblock-map-window.patch
  HappyCmd=$W/distrib/fake-happy ./configure --with-ghc=$hc > $B/config.log 2>&1
  perl -pi -e "s/-name '\*\.\\\$\(way_\)o' -print\) \| xargs/-name '*.\\\$(way_)o' -print | LC_ALL=C sort) | xargs/" mk/target.mk
  grep 'LC_ALL=C sort) | xargs' mk/target.mk > /dev/null || { echo "mk/target.mk: archive order not fixed"; exit 1; }
  printf 'GhcUnregisterised = YES\nGhcWithNativeCodeGen = NO\nGhcWithInterpreter = NO\nGhcLibWays =\nSplitObjs = NO\nGhcLibsWithReadline = NO\nGhcHcOpts = -O\n' > mk/build.mk
  make boot > $B/boot.log 2>&1
  make -j$JOBS all > $B/all.log 2>&1 || { log "parallel make stopped; finishing serially"; make all > $B/all.2.log 2>&1; }
  ls -l ghc/compiler/stage1/ghc-$V ghc/compiler/stage2/ghc-$V
  mkdir -p $B/t && cd $B/t && cp /usr/src/x64/Main.hs .
  ../ghc-$V/ghc/compiler/stage2/ghc-inplace -O --make -o hello Main.hs > hello.log 2>&1 || { cat hello.log; exit 1; }
  ./hello +RTS -K16m -RTS > hello.out
  # a 64-bit Int: the sum does not wrap as it does on i386 (705082704)
  printf "Hello from GHC 6.2.2\n5000050000\n([A,B 1,B 3],15511210043330985984000000)\n166833.33333333334\n(-9223372036854775808,9223372036854775807)\n" | cmp - hello.out
  cat hello.out
}

compare() { # <i> <j>: as ghc622.sh compare_trees
  local si=/work/x64-tree$1/ghc-$V sj=/work/x64-tree$2/ghc-$V d=/work/x64-compare-$1-$2 a f s t
  local bad=0 nlib=0 nsame=0 nhi
  rm -rf $d && mkdir -p $d && cd $d
  for s in 1 2; do
    strip -o ghc$s.$1 $si/ghc/compiler/stage$s/ghc-$V && strip -o ghc$s.$2 $sj/ghc/compiler/stage$s/ghc-$V
    if cmp -s ghc$s.$1 ghc$s.$2; then log "stage $s compiler: tree $1 = tree $2 (stripped, md5 `md5sum < ghc$s.$1 | cut -c1-32`)"
    else echo "DIFFERS: ghc/compiler/stage$s/ghc-$V"; bad=$((bad+1)); fi
  done
  for a in `cd $si && find libraries ghc/rts -name '*.a' | sort`; do
    nlib=$((nlib+1))
    for s in $1 $2; do t=/work/x64-tree$s/ghc-$V
      # the debug RTS is compiled with -g, and gcc 3.4's DWARF depends on the directory it ran in
      # (not just its name: the string table's order too), so archives are compared without debug
      # sections; any other mention of the tree's name is normalised (same length, same layout)
      perl -0777 -pe 's/x64-tree\d/x64-treeN/g' < $t/$a > lib.a && objcopy --strip-debug lib.a
      { objdump -s -r lib.a | grep -v 'file format\|^In archive'; nm lib.a 2>/dev/null; } > `echo $a | tr / _`.$s
    done
    cmp -s `echo $a | tr / _`.$1 `echo $a | tr / _`.$2 || { echo "DIFFERS: $a"; bad=$((bad+1)); }
  done
  ( cd $si && find ghc/compiler libraries -name '*.hi' | sort ) > hi.list
  nhi=`wc -l < hi.list | tr -d ' '`
  while read f; do
    cmp -s $si/$f $sj/$f && continue
    $sj/ghc/compiler/stage1/ghc-inplace --show-iface $si/$f > iface.$1 2>&1
    $sj/ghc/compiler/stage1/ghc-inplace --show-iface $sj/$f > iface.$2 2>&1
    if cmp -s iface.$1 iface.$2; then echo "  same contents, other bytes (Integer limbs): $f"; nsame=$((nsame+1))
    else echo "DIFFERS: $f" >> hi.diff; bad=$((bad+1)); fi
  done < hi.list
  [ -s hi.diff ] && echo "DIFFERS: `wc -l < hi.diff | tr -d ' '` interface files (list: $d/hi.diff)"
  if [ $bad = 0 ]; then log "FIXPOINT: tree $1 = tree $2: 2 compilers, $nlib libraries, $nhi interface files ($nsame of them with the same contents in other bytes)"
  else log "tree $1 vs tree $2: $bad file(s) differ"; return 1; fi
}

all() { # trees 2, 3, 4 and the comparisons
  tree 2 /work/hcb/ghc-$V/ghc/compiler/ghc-inplace
  tree 3 /work/x64-tree2/ghc-$V/ghc/compiler/stage2/ghc-inplace
  tree 4 /work/x64-tree3/ghc-$V/ghc/compiler/stage2/ghc-inplace
  log "compare tree 2 and tree 3 (for information)"
  compare 2 3 > /work/x64-compare-2-3.log 2>&1 || true; tail -1 /work/x64-compare-2-3.log
  log "compare tree 3 and tree 4"
  compare 3 4
}

"$@"
