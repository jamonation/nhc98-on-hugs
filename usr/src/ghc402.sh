#!/bin/bash
# Build GHC 4.02 with the GHC 3.02 that ghc302.sh built (itself built by nhc98).
# Run after: ghc302.sh gcc27 unpack tools parser glue cpphs hsc libs rts cstage install
# Needs ghc-4.02-src.tar.gz (https://downloads.haskell.org/~ghc/4.02/, sha256 29e35491...cfd95) and
# happy-1.6.tar.gz (git archive d6cc549 of https://github.com/haskell/happy, 1998-08-27) in /usr/src.
# Usage: ghc402.sh <stage>...      unpack config happy compiler rts libs hello
set -eu
export SRC=/usr/src
export PATH=/opt/gcc27bin:/usr/local/bin:$PATH
W3=$SRC/ghc302-build/fptools/ghc          # the finished 3.02
W=$SRC/ghc402-build/fptools               # the 4.02 tree
LOG=$SRC/logs
log() { echo "==> $*"; }

stage_unpack() {
  log "unpack GHC 4.02 and Happy 1.6"
  mkdir -p $SRC/ghc402-build && cd $SRC/ghc402-build && tar xzf $SRC/ghc-4.02-src.tar.gz
  mkdir -p $W/happy && cd $W/happy && tar xzf $SRC/happy-1.6.tar.gz && rm -f pax_global_header
}

stage_config() {
  log "configure 4.02 for i386, with our 3.02 as the compiler"
  # config.guess asks uname -m; the kernel is x86_64 but the userland is i386
  printf '#!/bin/sh\ncase "$1" in -m|-p) echo i686;; *) exec /bin/uname "$@";; esac\n' > /usr/local/bin/uname
  chmod +x /usr/local/bin/uname
  # the 4.02 Makefiles call plain `ghc`; -Rghc-timing needs rts statistics our nhc98-built hsc does not write
  cat > /usr/local/bin/ghc <<W
#!/bin/sh
args=""
for a in "\$@"; do case \$a in -Rghc-timing) ;; *) args="\$args \$a";; esac; done
exec $W3/driver/ghc \$args
W
  chmod +x /usr/local/bin/ghc
  # configure insists on some Happy >= 1.4; the real one is built below
  [ -x /usr/local/bin/happy ] || { cp $SRC/ghc-survey/chain-0.29/happy-standin.sh /usr/local/bin/happy; chmod +x /usr/local/bin/happy; }
  cd $W
  ./configure i386-unknown-linux --with-hc=$W3/driver/ghc > $SRC/logs/config402.log 2>&1
  perl -pi -e 's/ docs / /' ghc/Makefile
  # bison 1.35 wants ';' before '}' in grammar actions (byacc and bison 1.25 did not)
  perl -pi -e 's/(\{\s*\$\$\s*=\s*[^;{}]*?)\s*\}/$1; }/' ghc/compiler/parser/hsparser.y
  # no profiling libraries, and enough heap for our unoptimised hsc
  printf 'GhcLibWays =\nGhcLibHcOpts = -O -split-objs -odir $*\n' > mk/build.mk
  for f in ghc/lib/*/Makefile ghc/lib/Makefile; do perl -pi -e 's/-H\d+m/-H300m/g' $f; done
  perl -pi -e 's/^(SRC_HC_OPTS \+= -recomp -cpp -fglasgow-exts -fvia-C -Rghc-timing \$\(GhcLibHcOpts\))/$1 -H300m/' ghc/lib/std/Makefile
}

stage_happy() {
  log "Happy 1.6, compiled by our 3.02 (4.02 does not ship ParseIface.hs; it needs Happy)"
  cd $W/happy
  make boot HC=$W3/driver/ghc HappyHcOpts= > $LOG/happy-boot.log 2>&1 || true
  make HC=$W3/driver/ghc HappyHcOpts= > $LOG/happy.log 2>&1
  H=$W/happy/src
  # large heap and stack: happy built without -O overflows the Makefile's small RTS settings
  cat > /usr/local/bin/happy <<W
#!/bin/sh
skip=0; args=""
for a in "\$@"; do case \$a in +RTS) skip=1;; -RTS) skip=0;; *) [ \$skip = 0 ] && args="\$args \$a";; esac; done
exec $H/happy +RTS -H200m -K64m -RTS \$args
W
  chmod +x /usr/local/bin/happy
}

stage_compiler() {
  log "the 4.02 compiler (hsc), compiled by our 3.02"
  cd $W/glafp-utils && make boot all > $LOG/g402.log 2>&1
  cd $W/ghc
  for d in utils includes driver; do ( cd $d && make boot all ) > $LOG/$d402.log 2>&1; done
  ( cd utils && make -C unlit all && make -C hscpp all ) > $LOG/utils402.log 2>&1   # -cpp needs hscpp
  make boot > $LOG/boot402.log 2>&1
  cd compiler && make -k all > $LOG/c402.log 2>&1
  ls -l hsc
}

stage_rts() {
  log "4.02 runtime system"
  cd $W/ghc/rts && make -k all > $LOG/rts402.log 2>&1
}

stage_libs() {
  log "4.02 libraries, compiled by the 4.02 hsc (PosixTTY runs out of heap: not needed)"
  cd $W/ghc/lib && make -k all > $LOG/lib402.log 2>&1 || true
  ( cd posix && make -k all HC_OPTS=-H300m > $LOG/libposix402.log 2>&1 ) || true
}

stage_hello() {
  log "a program through the 4.02 driver"
  mkdir -p $SRC/ghc402-build/t && cd $SRC/ghc402-build/t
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
  $W/ghc/driver/ghc -H100m -o hello4 Main.hs
  ./hello4 +RTS -K8m -RTS        # the default 1MB stack overflows on the lazy sum
}

for stage in "$@"; do "stage_$stage"; done
