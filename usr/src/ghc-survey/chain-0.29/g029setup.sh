set -x
docker rm -f g029 >/dev/null 2>&1
docker run -d --name g029 --platform linux/386 debian:bookworm sleep 100000 >/dev/null
docker cp /tmp/g029.tar g029:/tmp/
docker exec g029 sh -c 'mkdir -p /g && cd /g && tar xf /tmp/g029.tar; apt-get update >/dev/null 2>&1; apt-get install -y -q curl ca-certificates binutils >/dev/null 2>&1; mkdir -p /c5 /w; cd /w; B=http://archive.debian.org/debian/dists/bo/main/binary-i386/base; for d in libc5_5.4.33-6.deb ldso_1.8.12-1.deb; do curl -sO $B/$d; ar x $d; tar xzf data.tar.gz -C /c5; rm -f data.tar.gz control.tar.gz debian-binary; done; find /c5 -name "ld-linux*" -o -name "libc.so*" -o -name "libm.so*" | head'
