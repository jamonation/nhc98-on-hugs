#!/bin/bash
# runs on the HOST (modern Linux or macOS; needs curl, git, tar, gzip, diff)
# Usage: fetch-sources.sh DIR
# Downloads every input into DIR, builds happy-1.6.tar.gz from git, then checks
# all hashes (SHA256SUMS) and that the repo's unpacked trees are pristine.
set -eu
DIR=${1:?usage: fetch-sources.sh DIR}
HERE=$(cd "$(dirname "$0")" && pwd)
HAPPY_COMMIT=d6cc549548f30a0f4100d0041dc75fc48d7f6d1e   # d6cc549, 1998-08-27
HAPPY_TREE=7264568cbb54f25f7f011a48c627d051bf2e81fd
mkdir -p "$DIR"; DIR=$(cd "$DIR" && pwd)

get() { # <file> <url>
  if [ -s "$DIR/$1" ]; then echo "have $1"; else echo "fetch $1"; curl -fsSL -o "$DIR/$1.part" "$2" && mv "$DIR/$1.part" "$DIR/$1"; fi
}
sumc() { # <algo> <sums-file>
  if command -v ${1}sum >/dev/null 2>&1; then ( cd "$DIR" && ${1}sum -c "$2" )
  else ( cd "$DIR" && shasum -a ${1#sha} -c "$2" ); fi
}

get ghc-3.02-src.tar.gz http://downloads.haskell.org/~ghc/3.02/ghc-3.02-src.tar.gz
get ghc-4.02-src.tar.gz http://downloads.haskell.org/~ghc/4.02/ghc-4.02-src.tar.gz
get gcc272.deb http://archive.debian.org/debian/dists/potato/main/binary-i386/devel/gcc272_2.7.2.3-15.deb
get hugs98-plus-Sep2006.tar.gz https://www.haskell.org/hugs/downloads/2006-09/hugs98-plus-Sep2006.tar.gz
get nhc98src-1.22.tar.gz http://www.haskell.org/nhc98/nhc98src-1.22.tar.gz

# Happy 1.6: no tarball exists, so verify the git tree id and archive it (no prefix:
# ghc402.sh unpacks it inside happy/).
if [ ! -s "$DIR/happy-1.6.tar.gz" ]; then
  echo "build happy-1.6.tar.gz from git $HAPPY_COMMIT"
  rm -rf "$DIR/happy.git.tmp"
  # fetch just that commit (a full clone of the history is slow)
  git init -q "$DIR/happy.git.tmp"
  git -C "$DIR/happy.git.tmp" fetch -q --depth 1 https://github.com/haskell/happy "$HAPPY_COMMIT"
  git -C "$DIR/happy.git.tmp" checkout -q FETCH_HEAD
  got=$(git -C "$DIR/happy.git.tmp" rev-parse "HEAD^{tree}")
  [ "$got" = "$HAPPY_TREE" ] || { echo "Happy tree id mismatch: $got != $HAPPY_TREE"; exit 1; }
  git -C "$DIR/happy.git.tmp" archive --format=tar "$HAPPY_COMMIT" | gzip -n > "$DIR/happy-1.6.tar.gz"
  rm -rf "$DIR/happy.git.tmp"
else
  echo "have happy-1.6.tar.gz (not re-verified: tree id is checked only when it is built)"
fi

echo "== hashes"
sumc sha256 "$HERE/SHA256SUMS"
sumc md5 "$HERE/MD5SUMS"

echo "== repo trees are pristine"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
tar -xzf "$DIR/nhc98src-1.22.tar.gz" -C "$TMP"
tar -xzf "$DIR/hugs98-plus-Sep2006.tar.gz" -C "$TMP"
# git does not track empty directories
find "$TMP" -type d -empty -delete
diff -r "$TMP/nhc98-1.22" "$HERE/nhc98-1.22"
diff -r "$TMP/hugs98-plus-Sep2006" "$HERE/hugs98-plus-Sep2006"
echo "OK: all inputs fetched into $DIR and the repo trees match the tarballs"
