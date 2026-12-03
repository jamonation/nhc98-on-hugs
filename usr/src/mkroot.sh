#!/bin/bash
# runs on the HOST (Linux x86_64 with IA32 emulation, as root)
# Usage: mkroot.sh ROOT SRCDIR [--docker-import IMAGE]
#   ROOT    new directory that becomes a Debian Woody (3.0) i386 root filesystem
#   SRCDIR  the directory fetch-sources.sh filled
# With no debootstrap on the host, run this script inside a privileged Debian container:
#   docker run --rm --privileged -e MKROOT_IN_DOCKER=1 -v "$PWD":/repo -v SRCDIR:/dl -v ROOT:/root-out \
#     debian:bookworm bash /repo/usr/src/mkroot.sh /root-out /dl
# (--docker-import needs the docker CLI, so run it on the host afterwards, see BOOTSTRAP.md.)
# If you only want a container, the repo's Dockerfile builds the same root without --privileged.
set -eu
usage() { echo "usage: mkroot.sh ROOT SRCDIR [--docker-import IMAGE]"; exit 2; }
[ $# -ge 2 ] || usage
ROOT=$1; SRCDIR=$2; IMAGE=
if [ $# -ge 3 ]; then [ "$3" = --docker-import ] && [ $# -eq 4 ] || usage; IMAGE=$4; fi
REPO=$(cd "$(dirname "$0")/../.." && pwd)

# 1. can this host run i386 binaries at all? (a 96-byte i386 ELF that calls exit(0))
probe=${MKROOT_TEST_BIN:-}
if [ -z "$probe" ]; then
  probe=$(mktemp)
  printf '\177\105\114\106\001\001\001\000\000\000\000\000\000\000\000\000\002\000\003\000\001\000\000\000\124\200\004\010\064\000\000\000\000\000\000\000\000\000\000\000\064\000\040\000\001\000\000\000\000\000\000\000\001\000\000\000\000\000\000\000\000\200\004\010\000\200\004\010\140\000\000\000\140\000\000\000\005\000\000\000\000\020\000\000\270\001\000\000\000\273\000\000\000\000\315\200' > "$probe"
  chmod +x "$probe"
  trap 'rm -f "$probe"' EXIT
fi
if ! "$probe" >/dev/null 2>&1; then
  echo "this host cannot run i386 binaries (need an x86_64 kernel with IA32 emulation, or real i386)"
  exit 1
fi

[ "$(id -u)" = 0 ] || { echo "run as root (debootstrap and chroot need it)"; exit 1; }
[ -d "$SRCDIR" ] || { echo "$SRCDIR is not a directory: run fetch-sources.sh $SRCDIR first"; exit 1; }
for f in ghc-3.02-src.tar.gz ghc-4.02-src.tar.gz happy-1.6.tar.gz gcc272.deb hugs98-plus-Sep2006.tar.gz nhc98src-1.22.tar.gz \
         ghc-4.08.2-src.tar ghc-5.04.3-src.tar ghc-6.2.2-src.tar happy-1.13-src.tar.gz happy_1.14.orig.tar.gz; do
  [ -s "$SRCDIR/$f" ] || { echo "missing $SRCDIR/$f: run fetch-sources.sh $SRCDIR first"; exit 1; }
done
if [ -e "$ROOT/etc" ]; then echo "$ROOT already holds a root filesystem; use an empty ROOT"; exit 1; fi

if ! command -v debootstrap >/dev/null 2>&1; then
  if [ "${MKROOT_IN_DOCKER:-}" = 1 ]; then
    apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq debootstrap git tar gzip >/dev/null
  else
    echo "debootstrap is not installed. Install it, or run this script in a container:"
    echo '  docker run --rm --privileged -e MKROOT_IN_DOCKER=1 -v "$PWD":/repo -v SRCDIR:/dl -v ROOT:/root-out debian:bookworm bash /repo/usr/src/mkroot.sh /root-out /dl'
    exit 1
  fi
fi

mkdir -p "$ROOT"
echo "== debootstrap Woody i386 into $ROOT"
debootstrap --arch=i386 --no-check-gpg woody "$ROOT" http://archive.debian.org/debian
echo 'deb http://archive.debian.org/debian woody main' > "$ROOT/etc/apt/sources.list"
echo "== packages"
chroot "$ROOT" apt-get update
DEBIAN_FRONTEND=noninteractive chroot "$ROOT" apt-get -y install build-essential flex bison m4
chroot "$ROOT" apt-get clean

echo "== copy the committed scripts and the inputs into $ROOT/usr/src"
mkdir -p "$ROOT/usr/src"
# only committed files, never local scratch; the two big source trees are unpacked from
# their tarballs instead (git does not keep empty directories)
git -c safe.directory="$REPO" -C "$REPO" archive HEAD usr/src \
  | tar -x -C "$ROOT" --exclude=usr/src/nhc98-1.22 --exclude=usr/src/hugs98-plus-Sep2006
cp "$SRCDIR"/ghc-3.02-src.tar.gz "$SRCDIR"/ghc-4.02-src.tar.gz "$SRCDIR"/happy-1.6.tar.gz \
   "$SRCDIR"/gcc272.deb "$SRCDIR"/hugs98-plus-Sep2006.tar.gz "$SRCDIR"/nhc98src-1.22.tar.gz \
   "$SRCDIR"/ghc-4.08.2-src.tar "$SRCDIR"/ghc-5.04.3-src.tar "$SRCDIR"/ghc-6.2.2-src.tar \
   "$SRCDIR"/happy-1.13-src.tar.gz "$SRCDIR"/happy_1.14.orig.tar.gz "$ROOT/usr/src/"
tar -xzf "$SRCDIR/nhc98src-1.22.tar.gz" -C "$ROOT/usr/src" --no-same-owner
tar -xzf "$SRCDIR/hugs98-plus-Sep2006.tar.gz" -C "$ROOT/usr/src" --no-same-owner

if [ -n "$IMAGE" ]; then
  echo "== docker import as $IMAGE"
  tar --numeric-owner -C "$ROOT" -c . | docker import -c 'CMD ["/bin/bash"]' - "$IMAGE"
fi
echo "OK: Woody root at $ROOT (/usr/src holds the scripts and inputs)"
