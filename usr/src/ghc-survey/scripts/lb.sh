G=/usr/src/ghc/old-3.02/fptools/ghc
rm -rf /tmp/lib302; mkdir -p /tmp/lib302
cp /tmp/pl/PrelGHC.hi /tmp/lib302/PrelGHC.hi
cp $G/lib/std/PrelErr.hi-boot $G/lib/std/Main.hi-boot /tmp/lib302/ 2>/dev/null
perl /tmp/libbuild.pl $G/lib/std /tmp/lib302 /tmp/hsc302 $G > /tmp/lib302.out 2>&1
echo done >> /tmp/lib302.out
