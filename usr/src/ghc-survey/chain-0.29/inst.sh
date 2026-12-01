#!/bin/sh
T=/build/ghc-2.10/ghc
export PATH=/local/fp/bin/i386-unknown-linux:$PATH
cd $T && make install 2>&1 | tail -2
cp runtime/main/TopClosure.o runtime/libHSrts.a /usr/local/lib/
for f in `cd lib; ls */*.hi`; do b=${f##*/}; [ -e /usr/local/lib/imports/$b ] || cp lib/$f /usr/local/lib/imports/; done
perl -e 'open(F,"/usr/local/bin/ghc"); my @l=<F>; close F; @l = grep { !/^(\$?(bindir|libdir|libexecdir|datadir)=|60\x27)/ } @l; splice(@l,1,0,"\$bindir=\x27/usr/local/bin\x27;\n","\$libdir=\x27/usr/local/lib\x27;\n","\$libexecdir=\x27/usr/local/lib\x27;\n","\$datadir=\x27/usr/local/share\x27;\n"); open(F,">/usr/local/bin/ghc"); print F @l;'
cd /tmp && rm -f H H.o H.hi && /usr/local/bin/ghc H.hs -o H 2>&1 | tail -3 && ./H
