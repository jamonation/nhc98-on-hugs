#!/bin/sh
# usage: build-ghc2.sh <treedir-in-chroot>   (run inside the libc5 chroot)
T=$1
export PATH=/local/fp/bin/i386-unknown-linux:$PATH
cd $T || exit 1
chmod +x config.sub config.guess install-sh
rm -f configure config.cache
autoconf 2>&1 | tail -3
./configure i386-unknown-linux 2>&1 | tail -3
# no literate tools in this tree: build only the compiler pieces
perl -pi -e 's/ docs / /' ghc/Makefile
# the library build needs a bigger heap than the driver default
perl -0pi -e 's/^(SRC_HC_OPTS \+= -recomp)/SRC_HC_OPTS += -H40m\n$1/m' ghc/lib/Makefile
grep -q WithHappyHc mk/config.mk || echo 'WithHappyHc = ghc-0.29' >> mk/config.mk
(cd glafp-utils && make all 2>&1 | tail -2)
cd happy/src && make depend 2>&1 | tail -2; make all 2>&1 | tail -2; cd ../../ghc
for d in utils driver includes; do (cd $d && make all 2>&1 | tail -2); done
echo === boot; make boot 2>&1 | tail -3
cd compiler && rm -f .depend && make depend 2>&1 | tail -2; cd ..
echo === all; make all 2>&1
echo "make exit $?"
