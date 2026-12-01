export NHCDIR=/usr/src/nhc98-1.22 MACHINE=x86_64-Linux HFLAGS="+RTS -H128M -K32M -RTS" DEUNBOX=1 DEUNBOX_PL=/tmp/deunbox.pl MERGE=1
rm -rf /tmp/d029c /tmp/empty; mkdir -p /tmp/empty
export NO_SRC_INC=1 SHIMS=/tmp/shims029 FIXES=/tmp/fixes029
cd /usr/src/ghc/old-0.29/ghc-0.29/ghc
ls compiler | head -30 > /tmp/d029c.layout
perl /tmp/depbuild.pl compiler includes /tmp/d029c > /tmp/d029c.out 2>&1
echo done >> /tmp/d029c.out
