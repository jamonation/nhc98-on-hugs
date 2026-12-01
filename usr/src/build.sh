#!/bin/bash
# Bootstrap nhc98 1.22 using Hugs98 (Sep 2006) as the seed Haskell system.
# Run as root inside a Debian Woody (i386, GCC 2.95) chroot/container, with the
# pristine nhc98src-1.22 and hugs98-plus-Sep2006 trees under /usr/src.
# Usage: build.sh <stage>...   e.g.  build.sh hugs runtime wrappers patches preprocess
set -eu   # (Woody's bash 2.05 cannot do the stricter pipeline option)

export SRC=/usr/src
export NHCDIR=$SRC/nhc98-1.22
export HUGSSRC=$SRC/hugs98-plus-Sep2006
export PATCHES=$SRC/patches
export MACHINE=x86_64-Linux     # nhc98's name for this target; binaries are i386
LIB=$NHCDIR/lib/$MACHINE

JOBS=$(grep -c ^processor /proc/cpuinfo 2>/dev/null || echo 1)
log() { echo "==> $*"; }

# GNU sed on Woody has no -i; this does the same thing safely.
sedi() { local expr=$1 f=$2; sed -e "$expr" "$f" > "$f.new" && cat "$f.new" > "$f" && rm "$f.new"; }

stage_hugs() {
  log "patch and build Hugs (raised interpreter limits)"
  cd $SRC
  patch -p0 < $PATCHES/hugs-bigger-limits.patch
  cd $HUGSSRC
  ./configure --prefix=/usr
  make -j"${JOBS}"
  make install
}

stage_runtime() {
  log "configure nhc98 and build its C runtime"
  cd $NHCDIR
  # Woody's GCC 2.95 does not know -m32 (and the host is already i386)
  sedi 's#-m32##g' configure
  ./configure --prefix=usr --builddir=$PWD/build
  cd src/runtime
  make
}

stage_wrappers() {
  log "write the hugs-nhc / hugs-cpphs / hugs-greencard wrapper scripts"
  cat > $NHCDIR/hugs-nhc <<'SCRIPT'
#!/bin/bash
# Run nhc98's compiler (MainNhc98.hs) interpreted under Hugs.
HUGSDIR="$(dirname $(readlink -f $(which runhugs)))/../"
SEARCH_HUGS=$(printf "${NHCDIR}/src/%s/*:" compiler prelude libraries)

# MainNhc98.hs does not understand +RTS ... -RTS, so drop that range.
ARGS=""
SKIP="false"
# Hugs also searches the current directory, so while we are inside a library
# source dir (src/libraries/base) it would load *those* Data/*.hs, unpreprocessed,
# instead of its own. Run from / and make relative paths absolute.
HERE=$PWD
for arg in "$@"; do
    if [[ $arg == "+RTS" ]]; then
        SKIP="true"
    elif [[ $arg == "-RTS" ]]; then
        SKIP="false"
    elif [[ $SKIP == "false" ]]; then
        case $arg in
          -I[!/]*) arg="-I$HERE/${arg#-I}" ;;
          -*) ;;
          /*) ;;
          *) [ -e "$HERE/$arg" ] && arg="$HERE/$arg" ;;
        esac
        ARGS="${ARGS} $arg"
    fi
done
cd /

# The compiler is big: it needs a large Hugs heap and a deep C stack.
# (Hugs itself was rebuilt with larger NUM_STACK etc.: see hugs-bigger-limits.patch)
ulimit -s 1000000
runhugs -h${HUGS_HEAP:-64M} -98 \
        -P"${HUGSDIR}/lib/hugs/packages/*:${SEARCH_HUGS}" \
        ${NHCDIR}/src/compiler98/MainNhc98.hs \
        $ARGS
SCRIPT

  cat > $NHCDIR/hugs-cpphs <<'SCRIPT'
#!/bin/bash
# Run from / (Hugs searches the current directory; see hugs-nhc) with absolute paths.
HERE=$PWD; ARGS=""
for arg in "$@"; do
  case $arg in
    -I[!/]*) arg="-I$HERE/${arg#-I}" ;;
    -*) ;;
    /*) ;;
    *) if [ -f "$HERE/$arg" ]; then
         # Hugs' text I/O rejects non-ASCII bytes (a few base comments have them): blank them out.
         TMPF=/tmp/hugs-cpphs.$$.$(basename $arg); LC_ALL=C tr '\200-\377' '?' < "$HERE/$arg" > $TMPF
         arg=$TMPF
       fi ;;
  esac
  ARGS="$ARGS $arg"
done
cd /
runhugs ${NHCDIR}/src/cpphs/cpphs.hs --noline -D__HASKELL98__ $ARGS
RC=$?
[ -n "$TMPF" ] && rm -f $TMPF
exit $RC
SCRIPT

  cat > $NHCDIR/hugs-greencard <<'SCRIPT'
#!/bin/bash
HUGSDIR="$(dirname $(readlink -f $(which runhugs)))/../"
SEARCH_HUGS=$(printf "${NHCDIR}/src/%s/*:" compiler prelude libraries)
runhugs -98 \
        -P${HUGSDIR}/lib/hugs/packages/*:${NHCDIR}/include/*:${SEARCH_HUGS} \
        ${NHCDIR}/src/greencard/GreenCard.lhs \
        "$@"
SCRIPT
  chmod +x $NHCDIR/hugs-nhc $NHCDIR/hugs-cpphs $NHCDIR/hugs-greencard
}

stage_patches() {
  log "apply the nhc98 patches (CTypes split, NonStdTrace workaround, renamer where-scoping fix)"
  cd $NHCDIR
  for p in CTypes NHCBackend.hs NonStdTraceBootstrap.hs LexicalRCurl RenameWhereShadow; do
    patch -p1 < $PATCHES/$p.patch
  done
}

# Run a file through cpphs in place.
cpp_inplace() { # <cpphs command> <file>...
  local cmd=$1; shift
  for f in "$@"; do
    cp $f $f.original && $cmd $f.original > $f && rm $f.original
  done
}

stage_preprocess() {
  log "pre-process GreenCard, GcodeLowC and filepath with cpphs"
  cd $NHCDIR/src/greencard
  cpp_inplace "$NHCDIR/hugs-cpphs -D__NHC__" \
    DIS.lhs HandLex.hs ParseLib.hs HandParse.hs FillIn.lhs Proc.lhs \
    NHCBackend.hs NameSupply.lhs Process.lhs
  cd $NHCDIR
  cpp_inplace "$NHCDIR/hugs-cpphs -D__HUGS__" \
    src/compiler98/GcodeLowC.hs \
    src/libraries/filepath/System/FilePath.hs \
    src/libraries/filepath/System/FilePath/Posix.hs
}

stage_script() {
  log "point script/nhc98 at the Hugs-based helpers"
  cd $NHCDIR
  sed -e 's|^GREENCARD=.*$|GREENCARD="$NHC98BINDIR/../hugs-greencard"|' \
      -e 's|^CPPHS="\$NHC98LIBDIR/\$MACHINE/cpphs"$|CPPHS="$NHC98BINDIR/../hugs-cpphs -D__NHC__"|' \
      -e 's|^PRAGMA=.*$|PRAGMA=cat|' \
      script/nhc98 > script/nhc98.new
  cat script/nhc98.new > script/nhc98 && rm script/nhc98.new
  grep -n -E '^(GREENCARD|CPPHS|PRAGMA)=' script/nhc98
}

stage_prelude() {
  log "build the prelude with nhc98's compiler running under Hugs (slow: hours)"
  cd $NHCDIR/src/prelude
  # Serial by default. PRELUDE_JOBS=N tries a parallel build (see README: -j1 was advised;
  # parallel make may race on .hi interface files).
  time make -j${PRELUDE_JOBS:-1} NHC98COMP=$NHCDIR/hugs-nhc
}

stage_hmake() {
  log "build hmake (MkProg, MkConfig, ...) with the prelude just built"
  cd $NHCDIR/src/hmake
  # FileName.hs has a Latin-1 o-umlaut that nhc98 rejects
  mv FileName.hs FileName.hs.broken
  tr '\366' 'o' < FileName.hs.broken > FileName.hs
  rm FileName.hs.broken
  NHC98COMP=$NHCDIR/hugs-nhc make HC=$NHCDIR/script/nhc98
}

stage_hmakerc() {
  log "create hmake's config file (hmakerc)"
  $NHCDIR/script/hmake-config $LIB/hmakerc new
  $NHCDIR/script/hmake-config $LIB/hmakerc add $NHCDIR/script/nhc98
  $NHCDIR/script/hmake-config $LIB/hmakerc default $NHCDIR/script/nhc98
}

stage_compiler() {
  log "compile nhc98's compiler (compiler98) with itself interpreted by Hugs"
  cd $NHCDIR/src/compiler98
  [ -f Makefile.orig ] || cp -p Makefile Makefile.orig
  # The stock flags (-H16M -K2M +CTS ...) would be passed through to MainNhc98 by
  # hugs-nhc; wrap them in +RTS so the wrapper drops them.
  sed -e 's|^HMAKEFLAGS := -H16M -K2M +CTS -H16M -CTS .*$|HMAKEFLAGS := +RTS -H126M -K20M -RTS \\|' Makefile.orig > Makefile.new
  cat Makefile.new > Makefile && rm Makefile.new
  # Every module compiles; the final link fails until containers/filepath/packedstring exist.
  NHC98COMP=$NHCDIR/hugs-nhc make -j1 HC=$NHCDIR/script/nhc98 || log "link failed as expected: libraries come next"
}

# Build a cabal-style library package without needing the (not yet built)
# cabal-parse tool: the values it would extract from the .cabal file are given
# on the make command line instead.
lib() { # <pkg> <modules> <dirs> <search flags> <extra flags>
  local pkg=$1 srcs=$2 dirs=$3 search=$4 extra=$5
  log "library $pkg"
  ( cd $NHCDIR/src/libraries/$pkg && \
    NHC98COMP=$NHCDIR/hugs-nhc make -j1 -f ../Makefile.cabal CABALPARSE=true THISPKG=$pkg \
      SRCS="$srcs" DIRS="$dirs" LOCATION= SEARCH="$search" EXTRA_H_FLAGS="$extra" \
      EXTRA_C_FLAGS="" SRCS_C="" CINCLUDES="" )
}

stage_hsc2hs() {
  log "hsc2hs, interpreted by Hugs (the compiled one needs base, and base needs hsc2hs)"
  mkdir -p $NHCDIR/hsc2hs-hugs
  $NHCDIR/hugs-cpphs -DBUILD_NHC $NHCDIR/src/hsc2hs/Main.hs > $NHCDIR/hsc2hs-hugs/Main.hs
  # -P without "." so the library directory we run in cannot shadow Hugs' own modules
  cat > $LIB/hsc2hs <<'SCRIPT'
#!/bin/sh
exec runhugs -98 -P/usr/src/nhc98-1.22/hsc2hs-hugs:{Hugs}/packages/*:/usr/lib/hugs/packages/* /usr/src/nhc98-1.22/hsc2hs-hugs/Main.hs "$@"
SCRIPT
  chmod +x $LIB/hsc2hs
  $NHCDIR/script/hsc2hs --version
}

stage_base() {
  log "build the base library (Data.*, Control.*, System.* ...) under Hugs"
  cd $NHCDIR/src/libraries/base
  NHC98COMP=$NHCDIR/hugs-nhc make -j1 -f Makefile.nhc98 HC=$NHCDIR/script/nhc98
  ls -l $LIB/libHSbase.a
}

stage_libs() {
  # start clean: earlier objects may have been built before base existed
  rm -rf $NHCDIR/build/$MACHINE/obj/libraries/filepath $NHCDIR/build/$MACHINE/obj/libraries/packedstring \
         $NHCDIR/build/$MACHINE/obj/libraries/containers
  rm -f $LIB/libHSfilepath.a $LIB/libHSpackedstring.a $LIB/libHScontainers.a
  lib filepath "System/FilePath System/FilePath/Posix" "System System/FilePath" "-package base" "-cpp"
  lib packedstring "Data/PackedString" "Data" "-package base -package array" "-cpp"
  lib containers "Data/IntMap Data/IntSet Data/Map Data/Set" "Data" "-package base -package array -Iinclude" "-cpp"
}

stage_link() {
  log "link nhc98comp (still compiled via Hugs, but now with all libraries)"
  cd $NHCDIR/src/compiler98
  NHC98COMP=$NHCDIR/hugs-nhc make -j1 HC=$NHCDIR/script/nhc98
  cp -p $LIB/nhc98comp $LIB/nhc98comp.hugs
}

stage_selfhost() {
  log "rebuild compiler98 with the native nhc98comp (no Hugs) and compare"
  cd $NHCDIR/src/compiler98
  cp -p Makefile.orig Makefile             # stock flags: they reach the native compiler
  rm -rf $NHCDIR/build/$MACHINE/obj/compiler98
  find . -name '*.hi' -exec rm -f {} \;
  # native nhc98comp needs a bigger heap than its 400KB default
  env -u NHC98COMP HFLAGS="+RTS -H64M -K8M -RTS" make -j1 HC=$NHCDIR/script/nhc98 \
    HMAKE="$NHCDIR/script/hmake +RTS -H64M -K8M -RTS"   # hmake itself needs more than the default 400KB heap
  cmp $LIB/nhc98comp $LIB/nhc98comp.hugs && log "FIXPOINT: native-built compiler is byte-identical to the Hugs-built one"
}

for stage in "$@"; do "stage_$stage"; done
