#!/bin/sh -e
# On the x86-64 target: GHC 6.2.2's configure for x86_64-unknown-linux, unregisterised, as the
# porting guide's first step, plus the one header made by running a C program
# (DerivedConstants.h). Writes target-x86_64.tar for cross.sh.
V=6.2.2
rm -rf /work/target && mkdir -p /work/target && cd /work/target
tar xf /work/ghc-$V-src.tar
cd ghc-$V
./configure --enable-hc-boot --enable-hc-boot-unregisterised > /work/target/configure.log 2>&1
make -C ghc/includes config.h DerivedConstants.h > /work/target/includes.log 2>&1
grep '^TARGETPLATFORM.*= x86_64-unknown-linux' mk/config.mk
tar cf /work/target-x86_64.tar mk/config.mk mk/config.h ghc/includes/config.h ghc/includes/DerivedConstants.h
echo "==> /work/target-x86_64.tar: x86-64 configure results and DerivedConstants.h"
