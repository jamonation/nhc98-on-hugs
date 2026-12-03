---
title: "Bootstrapping Haskell from Hugs, part 2: compiling GHC 3.02 with nhc98"
date: 2026-12-01T10:00:00-05:00
draft: true
description: "Choosing a GHC old enough for nhc98 to compile, and the scripted rewrites that get nhc98 through GHC 3.02's source."
---

In [part 1](../bootstrapping-haskell-1-nhc98/) we got from the Hugs interpreter to nhc98, a small Haskell compiler
that compiles itself. Now it has to compile GHC. That means choosing *which* GHC, and then dealing with the fact
that GHC was written for GHC, not for anybody else.

<!--more-->

> **Bootstrapping Haskell from Hugs**
> - Prologue: rekado, [*Bootstrapping Haskell: part 1*](https://elephly.net/posts/2017-01-09-bootstrapping-haskell-part-1.html) (2017)
> - Part 1: [A self-hosting nhc98](../bootstrapping-haskell-1-nhc98/)
> - Part 2: **Compiling GHC 3.02 with nhc98** (this post)
> - Part 3: [The bug was in the other compiler](../bootstrapping-haskell-3-the-where-bug/)
> - Part 4: [Up to GHC 4.02](../bootstrapping-haskell-4-ghc-402/)
> - Part 5: [From GHC 4.02 to 6.2.2](../bootstrapping-haskell-5-ghc-622/)
> - Part 6: [How far to trust it, and how to run it yourself](../bootstrapping-haskell-6-trust-and-rerun/)


## Which GHC?

GHC has compiled itself since the early 1990s. So "build GHC with nhc98" really means "find a GHC old enough for
nhc98 to understand". Old enough is good, because older GHCs use fewer of their own extensions. But too old is bad,
because the Haskell language itself changed a lot before 1998.

The obvious candidate was **GHC 0.29** from 1996, the oldest release whose source and binary are still on
haskell.org. It's written in Haskell 1.2, an older dialect: no `do` notation, and I/O done in a style the language
dropped long ago. It also leans on GHC-only features everywhere, and ships its parser only as generated C. After a
first round of fixes, nhc98 compiled 5 of its 117 modules, and most of the rest were stuck behind one huge knot of
modules that import each other. Getting further would have meant writing an adapter for that old I/O style before
anything else.

**GHC 3.02** from 1998 went much better. Untouched, nhc98 compiled 44 of its 206 modules. The failures, though, came down
to a few causes. Once I'd untangled the import cycles (more on that below) and fixed a handful of them, nhc98
compiled 130 of the 144 merged modules. 3.02 is written in Haskell 1.4, which is close to Haskell 98, the language
nhc98 speaks. That settled it. It also meant the target was a GHC that the project's own history connects to
everything after it.

What about the **GHC 2.x** releases in between? I never pointed nhc98 at them. They're written in the same Haskell
1.3/1.4-plus-GHC-extensions style as 3.02, so they wouldn't be any easier for nhc98. And they'd add steps rather than
remove any, because GHC 3.02 says it must be built by 2.10. None of them has a source release on haskell.org either;
their source only exists in GHC's version-control history. Once 3.02 worked, there was no reason to go lower. (Two
2.x versions do turn up in [part 3](../bootstrapping-haskell-3-the-where-bug/), built the traditional way, for a
different reason.)


## Teaching nhc98 to read GHC

By the end, nhc98 compiled 146 of the 156 modules (merging cycles changes the count). Nine of the other ten are native code
generators, which we don't need. But "compiles" hides a lot: many modules had to be *translated* first.

There's one rule for all of it: **every change is a script that runs over the original source.** Nothing is edited
by hand. That matters, because a reader has to be able to check that the GHC we build is the GHC that was
released. Here's the whole pipeline:

![Three lanes. The compiler's Haskell source goes through unlit and cpp, then deunbox.pl, fixes/*.pl and depbuild.pl, then nhc98. The ugen syntax-tree descriptions go through ugen and ugen2ffi.pl, which feed Haskell glue to nhc98 and C to gcc. The C parser's grammar goes through bison and flex, then gcc, into libhsp.a. Everything is linked into hsc, GHC 3.02's compiler, 2.6 MB.](ghc302-build.svg)

The blue boxes are the parts I had to write. From left to right:

**Unboxed values (`deunbox.pl`).** For speed, GHC's own source works with "unboxed" values: raw machine integers
written `Int#`, with their own operators like `+#`. They're a GHC extension nhc98 has never heard of. This script
rewrites them into ordinary `Int` and `+`, which is slower but means the same thing. One early version had a nasty
bug: it also rewrote text *inside string literals*. So the compiler's built-in name `"Int#"` became `"Int"`, and
GHC's table of primitive types stopped matching anything.

**Small rewrites (`fixes/*.pl`).** About seventeen modules need a few Perl substitutions each. These are places
where nhc98 is stricter, or just less clever, than GHC: type-class inference in very large groups of definitions,
importing record fields, the monomorphism restriction. Each one is a handful of lines, with a comment saying why.

**Import cycles (`depbuild.pl`).** GHC's modules import each other in circles. GHC copes using hand-written
interface files. nhc98 can't, so this script finds every cycle and merges its modules into one big module. It then
compiles everything in dependency order and sorts each failure into a category, which is how the list of problems
above was found.

**The parser glue (`ugen2ffi.pl`).** GHC 3.02 parses Haskell with a parser written in C, using flex and bison. It
talks to that parser through glue code written by a small GHC-specific tool called `ugen`, and that glue uses GHC's
own way of calling C. This script rewrites it into the standard foreign-function interface that nhc98 understands,
plus a few C helper functions.

**No pre-generated C.** GHC 3.02's tarball ships its parser, lexer and `ugen` already generated as C. We delete them
and run bison and flex on the original grammar instead.

GHC 3.02 also has native code generators for several CPUs. We skip them. GHC can always produce C and let gcc do the
rest.


## It compiles

At the end of all this there's a 2.6 MB program called `hsc`. That's GHC 3.02's compiler proper, built entirely by
nhc98. I fed it the first module of GHC's own standard library, `PrelBase.lhs`, and it wrote out C code and an
interface file. They looked like the real thing.

Then I gave it the next library module, and it never finished.


## Try it yourself

This carries on in the Woody shell from [part 1](../bootstrapping-haskell-1-nhc98/#try-it-yourself), with nhc98
built. The Perl scripts it uses are in the repository's `usr/src/ghc-survey`, which is `/usr/src/ghc-survey` in Woody.
In a new shell, set these first:

```bash
export SRC=/usr/src
export NHCDIR=$SRC/nhc98-1.22
export MACHINE=x86_64-Linux
export SURVEY=$SRC/ghc-survey
export W=$SRC/ghc302-build
export T=$W/fptools/ghc
export P=$W/parser
export S=$W/shims
export PATH=/usr/local/bin:$PATH
```

### Unpack GHC 3.02, and delete its generated parser

```bash
mkdir -p $W && cd $W
tar xzf $SRC/ghc-3.02-src.tar.gz
cd $T
rm -f compiler/parser/hslexer.c compiler/parser/hsparser.tab.c compiler/parser/hsparser.tab.h \
      utils/ugen/lex.c utils/ugen/syntax.tab.c utils/ugen/syntax.tab.h
find $T -name '*.hc' -o -name '*.o' -o -name '*.a' -o -name '*.tab.c'
```

The `find` should print nothing. GHC's `configure` insists on finding Happy, though nothing here runs it, so give
it a stand-in that only prints a version:

```bash
cp $SURVEY/chain-0.29/happy-standin.sh /usr/local/bin/happy
chmod +x /usr/local/bin/happy
```

### The C parser, from its grammar

First `ugen`, from its flex and bison sources. Then `ugen` reads the syntax-tree descriptions (`*.ugn`) and writes C
plus Haskell glue (`U_*.hs`). Finally flex and bison make the lexer and parser:

```bash
mkdir -p $P && cd $P
cp $T/utils/ugen/*.c $T/utils/ugen/*.h $T/utils/ugen/*.flex $T/utils/ugen/*.y .
flex -s -t lex.flex > lex.c
bison -d -b syntax syntax.y
gcc -O -o ugen *.c
mkdir -p parser && cd parser
cp $T/compiler/parser/*.ugn $T/compiler/parser/*.c $T/compiler/parser/*.h $T/compiler/parser/*.flex $T/compiler/parser/*.y .
for u in *.ugn; do ../ugen $u; b=${u%.ugn}; mv $b.hs U_$b.hs; done
flex -s -t hslexer.flex > hslexer.c
bison -d -v -b hsparser hsparser.y
ls U_*.hs hslexer.c hsparser.tab.c
```

`ugen2ffi.pl` rewrites the glue's GHC-only `_ccall_`s as standard foreign imports. Our hand-written shims go next to it:

```bash
rm -rf $S && mkdir -p $S
perl $SURVEY/ugen2ffi.pl $P/parser
cp $P/parser/ffi/* $S/
cp $SURVEY/shims/*.hs $S/
cp $SURVEY/hspglue.c $P/parser/
```

### Compile GHC with nhc98

`depbuild.pl` preprocesses every module (via a native cpphs, built first) and runs `deunbox.pl` and that module's
`fixes/*.pl` over it. It merges import cycles, then compiles everything in dependency order with nhc98. Each fix is a
few lines of Perl with a comment; this is `fixes/HsBinds.pl`, whole:

```perl
# nhc98 will not infer class contexts for these members of a large recursive group
s/^(ppr_binds EmptyBinds = empty)/ppr_binds :: (NamedThing id, Outputable id, Outputable pat)\n           => HsBinds flexi id pat -> SDoc\n$1/m;
s/^(ppr_monobind EmptyMonoBinds = empty)/ppr_monobind :: (NamedThing id, Outputable id, Outputable pat)\n              => MonoBinds flexi id pat -> SDoc\n$1/m;
s/^(ppr_sig \(Sig var ty _\))/ppr_sig :: (NamedThing name, Outputable name) => Sig name -> SDoc\n$1/m;
```

This takes a while:

```bash
cd $NHCDIR/src/cpphs
make -f Makefile.nhc98 HC="$NHCDIR/script/nhc98 +RTS -H64M -K8M -RTS"
export HFLAGS="+RTS -H128M -K32M -RTS" DEUNBOX=1 DEUNBOX_PL=$SURVEY/deunbox.pl MERGE=1 SHIMS=$S FIXES=$SURVEY/fixes
cd $T
perl $SURVEY/depbuild.pl compiler includes $W/hsc-obj > $W/depbuild.out 2>&1
grep -A12 '^modules:' $W/depbuild.out
```

Then build the C parser into a library and link everything into `hsc`:

```bash
mkdir -p $W/stubs && : > $W/stubs/config.h
cd $P/parser
cp $S/ugenout.c .
for f in *.c; do
  case $f in main.c|printtree.c) continue;; esac
  gcc -O -c -I. -I$W/stubs $f
done
ar rc libhsp.a *.o && ranlib libhsp.a
cd $W/hsc-obj
sh $NHCDIR/script/nhc98 -o $W/hsc $(ls *.o | grep -v '^x.o$') $P/parser/libhsp.a $NHCDIR/lib/$MACHINE/libHSbase.a -lm
ls -l $W/hsc
```

That's GHC 3.02's compiler, about 2.6 MB. Unlike mine at this point in the story, yours already has the fix from
part 3 (the last of part 1's patches), so it works.


## Next

In [part 3](../bootstrapping-haskell-3-the-where-bug/), the compiler we just built turns out to be subtly wrong.
Finding out why means building a *second* GHC 3.02 from a 1996 binary, just to have something to compare against.
The bug wasn't where I expected.
