# syntax=docker/dockerfile:1
#
# A Debian Woody (3.0, 2002) i386 root with this repo's scripts and the checked inputs in /usr/src,
# ready to run the Hugs -> nhc98 -> Happy -> GHC 3.02 -> GHC 4.02 bootstrap. See BOOTSTRAP.md.
#
#   docker build -t nhc98-on-hugs .
#   docker run -it --name woody nhc98-on-hugs bash bootstrap.sh all     # about 50 minutes
#
# Needs an x86_64 Linux kernel that can run i386 binaries (Docker Desktop on an x86 Mac or PC
# works; on ARM, emulation makes Hugs far too slow to be practical).
#
# Nothing in this image is a Haskell binary: the build only fetches sources, checks their hashes,
# and debootstraps Woody from archive.debian.org. The compilers are built when you run
# bootstrap.sh. If you want them baked into a local image instead:
#   docker build --target built -t nhc98-on-hugs:built .

# debian:bookworm, pinned so the tools that fetch and debootstrap are the same for everyone
ARG HOST_IMAGE=debian:bookworm@sha256:1d04200c2ece1d4d75a2a6f8e11ebce7d86a2ae28b34bb2c9cbb3ee9f4953e75

# 1. fetch every input and check it against SHA256SUMS / MD5SUMS (fetch-sources.sh)
FROM ${HOST_IMAGE} AS sources
RUN apt-get update -qq \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends \
      ca-certificates curl git diffutils bzip2 >/dev/null \
 && rm -rf /var/lib/apt/lists/*
COPY usr/src /repo/usr/src
RUN bash /repo/usr/src/fetch-sources.sh /dl
# what goes into the Woody root's /usr/src: the scripts, plus the two big trees unpacked from
# their (hash-checked) tarballs rather than copied from the build context
RUN mkdir -p /stage/usr/src \
 && tar -C /repo/usr/src --exclude=./nhc98-1.22 --exclude=./hugs98-plus-Sep2006 -cf - . | tar -C /stage/usr/src -xf - \
 && cp /dl/ghc-3.02-src.tar.gz /dl/ghc-4.02-src.tar.gz /dl/happy-1.6.tar.gz /dl/gcc272.deb \
       /dl/hugs98-plus-Sep2006.tar.gz /dl/nhc98src-1.22.tar.gz /stage/usr/src/ \
 && cp /dl/ghc-4.08.2-src.tar /dl/ghc-5.04.3-src.tar /dl/ghc-6.2.2-src.tar \
       /dl/happy-1.13-src.tar.gz /dl/happy_1.14.orig.tar.gz /stage/usr/src/ \
 && tar -xzf /dl/nhc98src-1.22.tar.gz -C /stage/usr/src --no-same-owner \
 && tar -xzf /dl/hugs98-plus-Sep2006.tar.gz -C /stage/usr/src --no-same-owner

# 2. debootstrap, first stage: download and unpack Woody's base packages (no chroot needed)
FROM ${HOST_IMAGE} AS debootstrap
RUN apt-get update -qq \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends debootstrap >/dev/null \
 && rm -rf /var/lib/apt/lists/*
RUN debootstrap --foreign --arch=i386 --no-check-gpg woody /woody http://archive.debian.org/debian

# 3. debootstrap, second stage, run inside Woody itself; then the build tools
FROM scratch AS root
COPY --from=debootstrap /woody /
ENV PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
RUN /debootstrap/debootstrap --second-stage
RUN echo 'deb http://archive.debian.org/debian woody main' > /etc/apt/sources.list \
 && apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get -y install build-essential flex bison m4 \
 && apt-get clean
COPY --from=sources /stage/usr/src /usr/src
WORKDIR /usr/src
CMD ["/bin/bash"]

# optional: run the whole bootstrap at build time (about 50 minutes)
FROM root AS built
RUN bash /usr/src/bootstrap.sh all

# the default target is the ready-to-build root
FROM root
