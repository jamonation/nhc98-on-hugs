---
title: "Bootstrapping Haskell from Hugs, part 1: a self-hosting nhc98"
date: 2026-12-01T09:00:00-05:00
draft: true
description: "Picking up rekado's Bootstrapping Haskell experiment: running nhc98 on the Hugs interpreter inside a 2002 Debian, until nhc98 can compile itself."
---

GHC, the Glasgow Haskell Compiler, is written in Haskell. To build GHC you need GHC. To build *that* GHC you
needed an older one, and so on, back to a binary somebody compiled in the 1990s that everyone has trusted ever
since. In 2017 Ricardo Wurmus (rekado) asked whether that chain could be broken: start from a Haskell system that
*isn't* written in Haskell, and climb up to GHC without ever downloading a GHC binary. This series is about
doing it, from the Hugs interpreter to a working GHC 6.2.2.

<!--more-->

> **Bootstrapping Haskell from Hugs**
> - Prologue: rekado, [*Bootstrapping Haskell: part 1*](https://elephly.net/posts/2017-01-09-bootstrapping-haskell-part-1.html) (2017)
> - Part 1: **A self-hosting nhc98** (this post)
> - Part 2: [Compiling GHC 3.02 with nhc98](../bootstrapping-haskell-2-ghc-302/)
> - Part 3: [The bug was in the other compiler](../bootstrapping-haskell-3-the-where-bug/)
> - Part 4: [Up to GHC 4.02](../bootstrapping-haskell-4-ghc-402/)
> - Part 5: [From GHC 4.02 to 6.2.2](../bootstrapping-haskell-5-ghc-622/)
> - Part 6: [How far to trust it, and how to run it yourself](../bootstrapping-haskell-6-trust-and-rerun/)

Here is where the series ends up:

```
$ ./hello4
Hello from GHC 4.02, built by GHC 3.02, built by nhc98
([1,3,3,5,9],[A,B 3])
(15511210043330985984000000,705082704)
```

That GHC has no GHC binary anywhere in its ancestry. And here is the whole route, which the rest of the series
walks through one box at a time:

![The bootstrap chain: Hugs interprets nhc98, which compiles itself, then GHC 3.02, which builds Happy and GHC 4.02; then GHC 4.08.2, 5.04.3 and 6.2.2, each built by the one before with a Happy built from source, and each rebuilding itself until two builds are identical. A reference chain from the GHC 0.29 binary is used only for comparison. Debian Woody's binaries sit underneath everything.](chain.svg)

This first part covers the top three boxes: getting from Hugs to an nhc98 that can compile itself.


## Why bother?

If the only way to get a compiler is to run an older binary of the same compiler, then every copy of that compiler
inherits whatever that oldest binary does. That includes any mistake or backdoor in it, and they don't have to
appear anywhere in the source code. Ken Thompson described this in 1984 in
["Reflections on Trusting Trust"](https://www.cs.cmu.edu/~rdriley/487/papers/Thompson_1984_ReflectionsonTrustingTrust.pdf).
The [Bootstrappable Builds](https://bootstrappable.org) project exists to make the problem go away. Its rule is
that you should be able to build software from source, using tools you also built from source, starting from as
small a pile of pre-built binaries as possible.

Most compilers can be bootstrapped this way now. Haskell has been a stubborn exception.

There's also a less principled reason: it's a good excuse to run software from 1998, and to find out how much of it
still works.


## The plan, and where rekado stopped

There are two old Haskell implementations that matter here:

- **Hugs** is an *interpreter* written in C. A C compiler can build it, so it can be the start of the chain. But it
  can only run programs, not compile them, and it can't run GHC: GHC is far too big and uses too many extensions.
- **nhc98** is a small Haskell *compiler*, written in Haskell. It has been abandoned since 2010, and it only
  produces 32-bit programs. It's written in plain enough Haskell that Hugs can run it.

So the plan is to use Hugs to run nhc98, use the interpreted nhc98 to compile nhc98 into a real program, and then
use that to go after GHC.

rekado got the first part working. Hugs interpreted nhc98's compiler, which compiled nhc98's standard library (the
Prelude) in a little over two hours. Then he tried to build `hmake`, nhc98's build tool, and every program it
produced crashed. He traced the crashes to pointer arithmetic in nhc98's C runtime, and that's where his post ends.

The crash turned out to be about *which* C compiler you use. rekado was building with GCC 4. nhc98's runtime was
written in the GCC 2.x era (Debian's own nhc98 package was built with GCC 2.95), and its pointer tricks don't survive
a modern optimiser. Build it with a GCC 2.x and the crash never happens.


## A 2002 computer in a container

So everything in this series runs inside **Debian 3.0, "Woody"**, released in 2002. It's a 32-bit system with GCC
2.95, perl 5.6 and bash 2.05. Debian still hosts every old release at `archive.debian.org`, and modern 64-bit Linux
kernels still run 32-bit programs, so a working Woody is one `debootstrap` away:

```
debootstrap --arch=i386 --no-check-gpg woody /srv/woody http://archive.debian.org/debian
chroot /srv/woody /bin/bash
```

From the inside, it really is 2002. `sed` has no `-i`, `find` has no `-delete`, `grep` has no `-o`, and bash has
no `array+=(x)`. I found each of those the usual way. Every script in this project now gets checked by a small lint
for exactly these things.

The [repository](https://github.com/jamonation/nhc98-on-hugs) holds the original Hugs and nhc98 source trees,
patches, and scripts for every step in this series. [Part 6](../bootstrapping-haskell-6-trust-and-rerun/) has the
copy-and-paste version.


## Hugs runs nhc98

Hugs was designed to run small programs for students, not compilers. Asked to interpret nhc98, it gives up with
`Control stack overflow`, and then, once that's fixed, `Too many ForeignPtrs open`. Both are compile-time limits in
Hugs' C source, so the first patch raises them:

```
-#define NUM_STACK          Pick(1800,   16000,      160000)
+#define NUM_STACK          Pick(1800,   16000,      4000000)
```

and three others like it. After that, a short wrapper script called `hugs-nhc` makes "Hugs running nhc98's
`MainNhc98.hs`" look like a compiler, so nhc98's own Makefiles can call it as if it were the real thing. Another
wrapper does the same for `cpphs`, a C-preprocessor replacement written in Haskell, which nhc98's sources need.
rekado worked out most of this; the patches and wrappers are his ideas, tidied into a script.

Then you wait. Hugs interpreting a compiler that compiles a standard library is about as slow as it sounds. rekado's
took over two hours on a 2017 laptop. On a modern server it takes about 35 minutes, the longest single step in the
whole series.


## The tarball already contains the answer

Here's a trap that's easy to miss. nhc98's source tarball ships **1,101 `.hc` files**: nhc98's compiler, libraries
and tools, already compiled to C. They're there so ordinary users can build nhc98 without having a Haskell compiler
first.

For a bootstrap, they're poison. If they're present, `make` will happily compile them, and you'll have
"bootstrapped" nhc98 from a pre-compiled nhc98 without Hugs doing anything at all. You'd never notice, because it
works.

So the very first step deletes every one of them, along with a few prebuilt object files and Hugs' own generated
parser (which gets regenerated from its grammar with bison). A check refuses to continue if any reappear. This idea
(*a generated file is as untrustworthy as a binary*) comes up again and again in this series.


## Finishing nhc98

A Prelude isn't a compiler yet. We still need nhc98's other libraries, its compiler linked as a native program, and
proof that the native compiler works. Getting there meant a handful of small battles that are typical of this whole
project:

**A circular dependency.** nhc98's `base` library needs a tool called `hsc2hs` for two of its modules. `hsc2hs` is a
Haskell program, and it needs `base`. The way out is the same trick as before: `hsc2hs` is plain Haskell, so Hugs
can *run* it, and the interpreter stands in for the compiled tool until the real one exists.

**Hugs looks in the current directory first.** While building `base` we're sitting inside `base`'s source
directory. When Hugs needed its *own* `Data.List`, it found nhc98's unpreprocessed one instead, and the error
messages were nonsense. The fix is two lines: the wrappers change to `/` before starting Hugs.

**Hugs rejects non-ASCII text.** One comment in `Data.Monoid` contains the character `∈`. The preprocessing wrapper
now replaces any byte above 127 before Hugs sees it. It's a comment; nobody is hurt.

**Two bugs in nhc98 itself.** One is about layout, Haskell's indentation rules, and GHC's source trips over it. The
other is much more interesting, and it gets its own post
([part 3](../bootstrapping-haskell-3-the-where-bug/)). Both are small patches, applied before anything is compiled.


## A fixed point

How do you know the compiler you've built is right? For a compiler that compiles itself, there's a neat test. Build
it, use it to build itself again, then use *that* to build itself once more. The last two should be identical,
byte for byte. If they are, the compiler has reached a **fixed point**: compiling its own source gives you
exactly itself.

![Hugs builds stage 0; stage 0 builds stage 1; stage 1 builds stage 2. Stages 1 and 2 are byte-for-byte identical. Stage 0 differs from stage 1 in 3 bytes, the built-in default heap size.](fixpoint.svg)

Ours does. The Hugs-built compiler (stage 0) differs from the natively built ones in exactly three bytes, which
encode a default heap size, and nothing else.

A confession about that check: my first version of it was broken. It compared the Hugs-built compiler with...
itself, because the "rebuild" step didn't actually replace anything. Of course they matched. If a check has never
failed, it's worth making sure it *can* fail.

That fixed point has a catch, though. Every stage links against the same Prelude and libraries, and Hugs compiled
those. So the last step rebuilds all of them with the native compiler: the Prelude, `hmake`, and the four libraries.
That takes about three and a half minutes, against Hugs' thirty-five. Then the compiler gets rebuilt twice more
against the new libraries.

The results are better than I'd hoped. Of the 761 Prelude objects, 739 are identical, in code, data and symbols, to
the ones Hugs built. The other 22 differ only in a file name embedded in an error message. My wrapper gave Hugs
absolute paths, while the native build uses relative ones. Every object in `hmake` and the libraries is identical.
So nhc98 generates the same code whether Hugs is interpreting it or it's running natively. And the compiler built
from all-native parts reaches its own fixed point: stage 4 is byte-identical to stage 3.

From here on, Hugs is out of the picture, apart from one preprocessor, `hsc2hs`, which it still runs over two library
modules. We have a real Haskell compiler, built from source, and nothing in its ancestry is a Haskell binary.


## Try it yourself

Every command in this series is below, in order, ready to paste. Parts 2 to 4 carry on in the same shell. You'll need
an x86-64 Linux machine with Docker, about an hour for this part, and the
[repository](https://github.com/jamonation/nhc98-on-hugs), which holds the patches and, for later parts, the GHC
scripts.

### A Woody to work in

On your own machine:

```shell
git clone https://github.com/jamonation/nhc98-on-hugs
cd nhc98-on-hugs
docker build -t nhc98-on-hugs .
docker run -it --name woody nhc98-on-hugs
```

`docker build` takes a couple of minutes. It downloads the Hugs, nhc98 and GHC source tarballs and checks each against
the hashes in the repository. It then builds Woody from Debian's archive and unpacks everything into `/usr/src`.
`docker run` leaves you at a root shell inside Woody, and everything from here on is typed there. If you leave,
`docker start -ai woody` gets you back. (No Docker? [`BOOTSTRAP.md`](https://github.com/jamonation/nhc98-on-hugs/blob/main/BOOTSTRAP.md)
section 2 makes the same system with `debootstrap` and `chroot`.)

A few names used throughout. If you open a new shell, paste these again:

```bash
export SRC=/usr/src
export NHCDIR=$SRC/nhc98-1.22
export HUGSSRC=$SRC/hugs98-plus-Sep2006
export MACHINE=x86_64-Linux
export LIB=$NHCDIR/lib/$MACHINE
```

`MACHINE` is nhc98's name for the platform. It goes by what the kernel reports (64-bit), but every program it makes is
32-bit.

### Delete the shipped compiled code

```bash
cd $NHCDIR
find . -name '*.hc' | wc -l
find . \( -name '*.hc' -o -name '*.o' -o -name '*.a' -o -name '*.so' \) -exec rm -f {} \;
rm -rf src/libraries/*/dist
rm -f $HUGSSRC/src/parser.c
```

The count should be 1101. Woody's `find` has no `-delete`, hence the `-exec rm`.

### Build Hugs

This patch raises four of Hugs' compile-time limits:

```diff
--- hugs98-plus-Sep2006/src/prelude.h
+++ hugs98-plus-Sep2006/src/prelude.h
@@ -755 +755 @@
-#define NUM_STACK          Pick(1800,   16000,      160000)
+#define NUM_STACK          Pick(1800,   16000,      4000000)
@@ -762,2 +762,2 @@
-#define NUM_STABLEPTRS	   Pick(10,     100,        10000)
-#define NUM_MALLOCPTRS	   Pick(10,     100,        10000)
+#define NUM_STABLEPTRS	   Pick(10,     100,        1000000)
+#define NUM_MALLOCPTRS	   Pick(10,     100,        1000000)
@@ -774 +774 @@
-#define MAX_EVAL_DEPTH	   Pick(1024,	4096,	    16384)
+#define MAX_EVAL_DEPTH	   Pick(1024,	4096,	    1000000)
```

Apply it, then build and install Hugs. `make` regenerates `parser.c` from the grammar with bison:

```bash
cd $SRC
patch -p0 < patches/hugs-bigger-limits.patch
cd $HUGSSRC
./configure --prefix=/usr
make
make install
ls -l src/parser.c
echo '1+1' | hugs -98 | grep '> 2'
```

The last line should print Hugs' prompt followed by `2`.

### nhc98's C runtime

Woody's GCC 2.95 doesn't know the `-m32` flag that nhc98's `configure` adds, so take it out. Woody's `sed` has no
`-i` either, so this writes a new file and copies it back over the old one (which keeps it executable). You'll see that
pattern again.

```bash
cd $NHCDIR
sed -e 's#-m32##g' configure > configure.new && cat configure.new > configure && rm configure.new
./configure --prefix=usr --builddir=$PWD/build
cd src/runtime
make
```

### Three wrappers

`hugs-nhc` makes "Hugs running nhc98's compiler" look like a compiler. It drops the `+RTS ... -RTS` options that
nhc98's Makefiles pass, which `MainNhc98.hs` doesn't understand. Inside a library's source directory, it starts Hugs
from `/`, because Hugs looks in the current directory before its own library. It also gives Hugs a very large C stack:

```bash
cat > $NHCDIR/hugs-nhc <<'EOF'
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
# Only the library builds need to run from /; the prelude, hmake and compiler98
# builds pass relative paths that are only valid in the directory they ran in.
case $HERE in
  */src/libraries/*) cd / ;;
esac

# The compiler is big: it needs a large Hugs heap and a deep C stack.
ulimit -s 1000000
runhugs -h${HUGS_HEAP:-64M} -98 \
        -P"${HUGSDIR}/lib/hugs/packages/*:${SEARCH_HUGS}" \
        ${NHCDIR}/src/compiler98/MainNhc98.hs \
        $ARGS
EOF
```

`hugs-cpphs` runs cpphs, the C preprocessor written in Haskell, under Hugs. Hugs refuses to read files with
non-ASCII bytes in them, so it works on a copy with those bytes replaced:

```bash
cat > $NHCDIR/hugs-cpphs <<'EOF'
#!/bin/bash
# Run from / (Hugs searches the current directory; see hugs-nhc) with absolute paths.
HERE=$PWD; ARGS=""
for arg in "$@"; do
  case $arg in
    -I[!/]*) arg="-I$HERE/${arg#-I}" ;;
    -*) ;;
    /*) ;;
    *) if [ -f "$HERE/$arg" ]; then
         # Hugs' text I/O rejects non-ASCII bytes (a few comments have them): blank them out.
         TMPF=/tmp/hugs-cpphs.$$.$(basename $arg); LC_ALL=C tr '\200-\377' '?' < "$HERE/$arg" > $TMPF
         # the copy lives in /tmp, so #include "X.hs" must also be searched next to the original
         ARGS="$ARGS -I$(dirname $HERE/$arg)"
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
EOF
```

`hugs-greencard` does the same for GreenCard, a tool that generates C bindings:

```bash
cat > $NHCDIR/hugs-greencard <<'EOF'
#!/bin/bash
HUGSDIR="$(dirname $(readlink -f $(which runhugs)))/../"
SEARCH_HUGS=$(printf "${NHCDIR}/src/%s/*:" compiler prelude libraries)
runhugs -98 \
        -P${HUGSDIR}/lib/hugs/packages/*:${NHCDIR}/include/*:${SEARCH_HUGS} \
        ${NHCDIR}/src/greencard/GreenCard.lhs \
        "$@"
EOF
chmod +x $NHCDIR/hugs-nhc $NHCDIR/hugs-cpphs $NHCDIR/hugs-greencard
```

### Patch nhc98

Five patches, all in the repository's `usr/src/patches`:

- `CTypes.patch` is rekado's. It splits one large FFI module in two, so Hugs doesn't overflow its stack on it.
- `NHCBackend.hs.patch` and `NonStdTraceBootstrap.hs.patch` are also rekado's. They give GreenCard a version of
  `trace` that works under Hugs.
- `LexicalRCurl.patch` fixes the layout bug: an explicit `}` has to close any indentation blocks still open inside it.
- `RenameWhereShadow.patch` fixes the `where` bug from [part 3](../bootstrapping-haskell-3-the-where-bug/).

```bash
cd $NHCDIR
for p in CTypes NHCBackend.hs NonStdTraceBootstrap.hs LexicalRCurl RenameWhereShadow; do
  patch -p1 < $SRC/patches/$p.patch
done
```

### Preprocess a few files

A handful of sources use C preprocessor directives, which Hugs can't handle. Run them through `hugs-cpphs` once, in
place:

```bash
cd $NHCDIR/src/greencard
for f in DIS.lhs HandLex.hs ParseLib.hs HandParse.hs FillIn.lhs Proc.lhs NHCBackend.hs NameSupply.lhs Process.lhs; do
  cp $f $f.original && $NHCDIR/hugs-cpphs -D__NHC__ $f.original > $f && rm $f.original
done
cd $NHCDIR
for f in src/compiler98/GcodeLowC.hs src/libraries/filepath/System/FilePath.hs src/libraries/filepath/System/FilePath/Posix.hs; do
  cp $f $f.original && $NHCDIR/hugs-cpphs -D__HUGS__ $f.original > $f && rm $f.original
done
```

If cpphs prints `Can't find file`, stop: it has quietly dropped an `#include`.

Then point nhc98's driver script at the wrappers:

```bash
cd $NHCDIR
sed -e 's|^GREENCARD=.*$|GREENCARD="$NHC98BINDIR/../hugs-greencard"|' \
    -e 's|^CPPHS="\$NHC98LIBDIR/\$MACHINE/cpphs"$|CPPHS="$NHC98BINDIR/../hugs-cpphs -D__NHC__"|' \
    -e 's|^PRAGMA=.*$|PRAGMA=cat|' \
    script/nhc98 > script/nhc98.new
cat script/nhc98.new > script/nhc98 && rm script/nhc98.new
grep -E '^(GREENCARD|CPPHS|PRAGMA)=' script/nhc98
```

### The Prelude: take a break

```bash
cd $NHCDIR/src/prelude
time make NHC98COMP=$NHCDIR/hugs-nhc
```

About 35 minutes on a modern machine. It ends by running `ranlib` on `$LIB/Prelude.a`.

### hmake, and the compiler under Hugs

`hmake` is nhc98's build tool. One of its files has an `ö` in a copyright line, which nhc98 rejects:

```bash
cd $NHCDIR/src/hmake
tr '\366' 'o' < FileName.hs > FileName.hs.new && mv FileName.hs.new FileName.hs
NHC98COMP=$NHCDIR/hugs-nhc make HC=$NHCDIR/script/nhc98
$NHCDIR/script/hmake-config $LIB/hmakerc new
$NHCDIR/script/hmake-config $LIB/hmakerc add $NHCDIR/script/nhc98
$NHCDIR/script/hmake-config $LIB/hmakerc default $NHCDIR/script/nhc98
```

Now compile nhc98's own compiler, still with Hugs doing the compiling. Its Makefile passes heap options that only a
compiled nhc98 understands; wrapping them in `+RTS ... -RTS` makes `hugs-nhc` drop them. The final link fails, because
the libraries it needs don't exist yet. That's expected:

```bash
cd $NHCDIR/src/compiler98
cp -p Makefile Makefile.orig
sed -e 's|^HMAKEFLAGS := -H16M -K2M +CTS -H16M -CTS .*$|HMAKEFLAGS := +RTS -H126M -K20M -RTS \\|' Makefile.orig > Makefile
NHC98COMP=$NHCDIR/hugs-nhc make HC=$NHCDIR/script/nhc98 || echo "link failed: expected, the libraries come next"
```

### The libraries

`hsc2hs`, interpreted by Hugs, stands in for the compiled one, which can't be built until `base` exists:

```bash
mkdir -p $NHCDIR/hsc2hs-hugs
$NHCDIR/hugs-cpphs -DBUILD_NHC $NHCDIR/src/hsc2hs/Main.hs > $NHCDIR/hsc2hs-hugs/Main.hs
cat > $LIB/hsc2hs <<'EOF'
#!/bin/sh
exec runhugs -98 -P/usr/src/nhc98-1.22/hsc2hs-hugs:{Hugs}/packages/*:/usr/lib/hugs/packages/* /usr/src/nhc98-1.22/hsc2hs-hugs/Main.hs "$@"
EOF
chmod +x $LIB/hsc2hs
$NHCDIR/script/hsc2hs --version
```

Then `base`. The tarball ships `.hi` interface files alongside the sources; delete them so nothing pre-built is used:

```bash
cd $NHCDIR/src/libraries/base
find . -name '*.hi' -exec rm -f {} \;
NHC98COMP=$NHCDIR/hugs-nhc make -f Makefile.nhc98 HC=$NHCDIR/script/nhc98
ls -l $LIB/libHSbase.a
```

The other three libraries the compiler needs are Cabal packages. Their Makefile normally asks a Cabal-parsing tool for
the module list, and that tool isn't built yet, so give it the answers directly:

```bash
cd $NHCDIR/src/libraries/filepath
find . -name '*.hi' -exec rm -f {} \;
NHC98COMP=$NHCDIR/hugs-nhc make -f ../Makefile.cabal CABALPARSE=true THISPKG=filepath \
  SRCS="System/FilePath System/FilePath/Posix" DIRS="System System/FilePath" \
  LOCATION= SEARCH="-package base" EXTRA_H_FLAGS="-cpp" EXTRA_C_FLAGS= SRCS_C= CINCLUDES=

cd $NHCDIR/src/libraries/packedstring
find . -name '*.hi' -exec rm -f {} \;
NHC98COMP=$NHCDIR/hugs-nhc make -f ../Makefile.cabal CABALPARSE=true THISPKG=packedstring \
  SRCS="Data/PackedString" DIRS="Data" \
  LOCATION= SEARCH="-package base -package array" EXTRA_H_FLAGS="-cpp" EXTRA_C_FLAGS= SRCS_C= CINCLUDES=

cd $NHCDIR/src/libraries/containers
find . -name '*.hi' -exec rm -f {} \;
NHC98COMP=$NHCDIR/hugs-nhc make -f ../Makefile.cabal CABALPARSE=true THISPKG=containers \
  SRCS="Data/IntMap Data/IntSet Data/Map Data/Set" DIRS="Data" \
  LOCATION= SEARCH="-package base -package array -Iinclude" EXTRA_H_FLAGS="-cpp" EXTRA_C_FLAGS= SRCS_C= CINCLUDES=
```

Now the compiler links. Keep a copy of this one, stage 0, the last thing Hugs builds:

```bash
cd $NHCDIR/src/compiler98
NHC98COMP=$NHCDIR/hugs-nhc make HC=$NHCDIR/script/nhc98
cp -p $LIB/nhc98comp $LIB/nhc98comp.hugs
```

### The fixed point

`rebuild` compiles the compiler again with whatever `nhc98comp` is installed, natively, without Hugs. Run it twice:
stage 0 builds stage 1, then stage 1 builds stage 2.

```bash
rebuild() {
  cd $NHCDIR/src/compiler98
  cp -p Makefile.orig Makefile
  rm -rf $NHCDIR/build/$MACHINE/obj/compiler98
  find . -name '*.hi' -exec rm -f {} \;
  sleep 1
  find . -name '*.hs' -o -name '*.lhs' | xargs touch
  HFLAGS="+RTS -H64M -K8M -RTS" make HC=$NHCDIR/script/nhc98 HMAKE="$NHCDIR/script/hmake +RTS -H64M -K8M -RTS"
}
rebuild
cp -p $LIB/nhc98comp $LIB/nhc98comp.stage1
rebuild
cmp $LIB/nhc98comp.stage1 $LIB/nhc98comp && echo "fixed point: stage 1 and stage 2 are identical"
cmp -l $LIB/nhc98comp.hugs $LIB/nhc98comp.stage1
md5sum $LIB/nhc98comp
```

You should see the "fixed point" line, then three differing bytes between stage 0 and stage 1, then:

```text
b71f17022e2422dc48109af003f79bc5  /usr/src/nhc98-1.22/lib/x86_64-Linux/nhc98comp
```

### Rebuild everything natively

Now replace what Hugs built: the Prelude, `hmake` and the libraries, compiled this time by the native compiler. Most
of the generated `.hi` interface files have to go too, except `src/prelude/Main.hi`, which is hand-written and part
of the source. No `NHC98COMP=` this time, so nhc98's driver uses the installed native compiler:

```bash
OBJD=$NHCDIR/build/$MACHINE/obj
cp -p $LIB/nhc98comp $LIB/nhc98comp.stage2
export HFLAGS="+RTS -H64M -K8M -RTS"

cd $NHCDIR/src/prelude
rm -rf $OBJD/prelude $LIB/Prelude.a
find . -name '*.hi' ! -path ./Main.hi -exec rm -f {} \;
make HC=$NHCDIR/script/nhc98

cd $NHCDIR/src/hmake
rm -rf $OBJD/hmake $LIB/MkProg $LIB/Older $LIB/MkConfig $LIB/runhs
find . -name '*.hi' -exec rm -f {} \;
make HC=$NHCDIR/script/nhc98

cd $NHCDIR/src/libraries/base
rm -rf $OBJD/libraries/base $LIB/libHSbase.a
find . -name '*.hi' -exec rm -f {} \;
make -f Makefile.nhc98 HC=$NHCDIR/script/nhc98

cd $NHCDIR/src/libraries/filepath
rm -rf $OBJD/libraries/filepath $LIB/libHSfilepath.a
find . -name '*.hi' -exec rm -f {} \;
make -f ../Makefile.cabal HC=$NHCDIR/script/nhc98 CABALPARSE=true THISPKG=filepath \
  SRCS="System/FilePath System/FilePath/Posix" DIRS="System System/FilePath" \
  LOCATION= SEARCH="-package base" EXTRA_H_FLAGS="-cpp" EXTRA_C_FLAGS= SRCS_C= CINCLUDES=

cd $NHCDIR/src/libraries/packedstring
rm -rf $OBJD/libraries/packedstring $LIB/libHSpackedstring.a
find . -name '*.hi' -exec rm -f {} \;
make -f ../Makefile.cabal HC=$NHCDIR/script/nhc98 CABALPARSE=true THISPKG=packedstring \
  SRCS="Data/PackedString" DIRS="Data" \
  LOCATION= SEARCH="-package base -package array" EXTRA_H_FLAGS="-cpp" EXTRA_C_FLAGS= SRCS_C= CINCLUDES=

cd $NHCDIR/src/libraries/containers
rm -rf $OBJD/libraries/containers $LIB/libHScontainers.a
find . -name '*.hi' -exec rm -f {} \;
make -f ../Makefile.cabal HC=$NHCDIR/script/nhc98 CABALPARSE=true THISPKG=containers \
  SRCS="Data/IntMap Data/IntSet Data/Map Data/Set" DIRS="Data" \
  LOCATION= SEARCH="-package base -package array -Iinclude" EXTRA_H_FLAGS="-cpp" EXTRA_C_FLAGS= SRCS_C= CINCLUDES=
```

Then the compiler, twice more, using the `rebuild` function from above:

```bash
rebuild
cp -p $LIB/nhc98comp $LIB/nhc98comp.stage3
rebuild
cmp $LIB/nhc98comp.stage3 $LIB/nhc98comp && echo "full fixed point: stage 3 and stage 4 are identical"
md5sum $LIB/nhc98comp
```

```text
full fixed point: stage 3 and stage 4 are identical
934ba6f598a820ab13c0da060cda5ba9  /usr/src/nhc98-1.22/lib/x86_64-Linux/nhc98comp
```

The repository's `build.sh fullself` runs the same steps, and also compares every rebuilt object with the one Hugs
built.


## Next

nhc98 compiles Haskell 98. GHC is not written in Haskell 98. In
[part 2](../bootstrapping-haskell-2-ghc-302/), I pick a GHC old enough for nhc98 to have a chance, and teach nhc98
to read it.
