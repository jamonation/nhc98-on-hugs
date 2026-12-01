export NHCDIR=/usr/src/nhc98-1.22 MACHINE=x86_64-Linux HFLAGS="+RTS -H128M -K32M -RTS" DEUNBOX=1 DEUNBOX_PL=/tmp/deunbox.pl MERGE=1
rm -rf /tmp/d302E; mkdir -p /tmp/empty
export SHIMS=/tmp/shims302u FIXES=/tmp/fixes
cd /usr/src/ghc/old-3.02/fptools/ghc
perl /tmp/depbuild.pl compiler includes /tmp/d302E > /tmp/d302E.out 2>&1
echo done >> /tmp/d302E.out
