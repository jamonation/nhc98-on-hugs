#!/bin/sh
# run inside libc5 chroot: build GHC 3.02's hsc with the installed GHC 2.10
cd /build/fptools || exit 1
export PATH=/usr/local/bin:$PATH
chmod +x config.sub config.guess install-sh
rm -f config.cache
[ -f configure ] || autoconf 2>&1 | tail -3
./configure i386-unknown-linux --with-hc=/usr/local/bin/ghc 2>&1 | tail -5
perl -pi -e 's/ docs / /' ghc/Makefile
(cd glafp-utils && make all 2>&1 | tail -2)
cd ghc
for d in utils driver includes; do (cd $d && make all 2>&1 | tail -2); done
echo === boot; make boot 2>&1 | tail -5
echo === compiler; cd compiler && make -k all 2>&1 | tail -60
echo "make exit $?"
