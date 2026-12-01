export NHCDIR=/usr/src/nhc98-1.22 MACHINE=x86_64-Linux
cd /tmp/hsp && cp /tmp/shims302u/ugenout.c . && rm -f *.o libhsp.a
for f in *.c; do case $f in main.c|printtree.c) continue;; esac; gcc -O -c -I. -I/tmp/stubs $f 2>&1 | grep -i "error\|undefined" | head -4; done
ar rc libhsp.a *.o && ranlib libhsp.a
cd /tmp/d302E
ls *.o | grep -v '^x.o$' > /tmp/objs.txt
sh $NHCDIR/script/nhc98 -o /tmp/hsc302 $(cat /tmp/objs.txt) /tmp/hsp/libhsp.a $NHCDIR/lib/x86_64-Linux/libHSbase.a -lm > /tmp/link302.log 2>&1
echo "exit $?" >> /tmp/link302.log
