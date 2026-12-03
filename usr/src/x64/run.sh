#!/bin/bash
# GHC 6.2.2 for x86-64, from the i386 chain: run on the Docker host, from this directory.
#   1. etch64 (Dockerfile.etch): Debian etch amd64, gcc 3.4, GMP 4.2.1 from source
#   2. target.sh: 6.2.2's configure on x86-64, and DerivedConstants.h
#   3. cross.sh in the Woody container: our i386 6.2.2 compiles GHC 6.2.2 to C for x86-64; the
#      libraries' hsc2hs programs make a round trip to etch64 (run-target.sh)
#   4. hc-build.sh: the .hc bundle becomes an x86-64 GHC 6.2.2, which rebuilds the RTS and the
#      libraries from source
#   5. selfhost.sh: it rebuilds itself from source until tree 3 = tree 4
# WOODY is the container that ran bootstrap.sh through ghc622 (selfhost); X64_DOCKER is how to run
# docker for etch64: the VM's (vm.sh, the default), or plain `docker` on a host booted with
# vsyscall=emulate; ETCH names the etch container (etch64).
# Usage: run.sh [step...]   (default: all of them: etch target cross build selfhost)
set -eu
cd "$(dirname "$0")"
X=$PWD
WOODY=${WOODY:-woody}
X64_DOCKER=${X64_DOCKER:-$X/vm.sh ssh docker}
ETCH=${ETCH:-etch64}                     # the etch container
GMP=gmp-4.2.1.tar.gz
GMP_SHA256=44878583298e7405b90de21998b8eed2b0ca7281ac8abab6ee4f9e118bb530be
log() { echo "==> $*"; }
woody() { docker exec -i $WOODY "$@"; }
etch() { $X64_DOCKER exec -i $ETCH "$@"; }

step_etch() {
  log "etch64: Debian etch amd64, gcc 3.4, GMP 4.2.1"
  [ -f $GMP ] || curl -sfLO https://ftp.gnu.org/gnu/gmp/$GMP
  echo "$GMP_SHA256  $GMP" | sha256sum -c
  tar cf - Dockerfile.etch $GMP | $X64_DOCKER build -q --ulimit nofile=1024:1024 -t etch64 -f Dockerfile.etch -
  $X64_DOCKER rm -f $ETCH > /dev/null 2>&1 || true
  $X64_DOCKER run -d --ulimit nofile=1024:1024 --name $ETCH etch64 sleep 2000000000 > /dev/null
  # these scripts, and the 6.2.2 source from the Woody root (checked by fetch-sources.sh)
  tar cf - --exclude=$GMP . | etch sh -c 'mkdir -p /usr/src/x64 && tar xf - -C /usr/src/x64'
  woody cat /usr/src/ghc-6.2.2-src.tar | etch sh -c 'cat > /work/ghc-6.2.2-src.tar'
}

step_target() {
  etch sh /usr/src/x64/target.sh
  etch cat /work/target-x86_64.tar | woody sh -c 'mkdir -p /usr/src/x64 && cat > /usr/src/x64/target-x86_64.tar'
}

step_cross() {
  tar cf - --exclude=$GMP . | woody tar xf - -C /usr/src/x64
  woody rm -rf /usr/src/ghc622-x64
  woody bash /usr/src/x64/cross.sh unpack config ghc
  # first pass: the hsc2hs programs are queued; the target runs them (in the same directories,
  # with the tree's headers), and the second pass replays what they printed
  woody bash /usr/src/x64/cross.sh libs && rc=0 || rc=$?
  if [ $rc = 3 ]; then
    woody sh -c 'cd /usr/src && { find ghc622-x64/ghc-6.2.2 -name "*.h"; echo ghc622-x64/hsc/queue; echo ghc622-x64/hsc/template-hsc.h; } > /tmp/hsc.list && tar cf - -T /tmp/hsc.list' \
      | etch sh -c 'rm -rf /usr/src/ghc622-x64 && tar xf - -C /usr/src'
    etch sh /usr/src/x64/run-target.sh
    etch tar cf - -C /usr/src/ghc622-x64/hsc out | woody tar xf - -C /usr/src/ghc622-x64/hsc
    woody bash /usr/src/x64/cross.sh libs
  elif [ $rc != 0 ]; then exit $rc; fi
  woody bash /usr/src/x64/cross.sh stage2 utils bundle
  woody cat /usr/src/ghc622-x64/ghc-6.2.2/ghc-6.2.2-x86_64-unknown-linux-hc.tar.gz \
    | etch sh -c 'cat > /work/ghc-6.2.2-x86_64-unknown-linux-hc.tar.gz'
}

step_build() {
  log "hc-build on x86-64 (log: /work/hcb.log in etch64)"
  etch sh -c 'sh -e /usr/src/x64/hc-build.sh > /work/hcb.log 2>&1' || { etch tail -20 /work/hcb.log; exit 1; }
  etch sh -c 'mkdir -p /work/t && cd /work/t && cp /usr/src/x64/Main.hs . &&
    /work/hcb/ghc-6.2.2/ghc/compiler/ghc-inplace -O --make -o hello Main.hs > build.log 2>&1 && ./hello +RTS -K16m -RTS'
}

step_selfhost() {
  etch bash /usr/src/x64/selfhost.sh all
}

steps=${*:-etch target cross build selfhost}
for s in $steps; do "step_$s"; done
