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
> - Part 5: [How far to trust it, and how to run it yourself](../bootstrapping-haskell-5-trust-and-rerun/)


## Which GHC?

GHC has compiled itself since the early 1990s. So "build GHC with nhc98" really means "find a GHC old enough for
nhc98 to understand". Old enough is good, because older GHCs use fewer of their own extensions. But too old is bad,
because the Haskell language itself changed a lot before 1998.

The obvious candidate was **GHC 0.29** from 1996, the oldest release whose source and binary are still on
haskell.org. I pointed nhc98 at its compiler, and nhc98 managed 5 of its 117 modules. 0.29 is written in Haskell
1.2, an older dialect, and leans on GHC-only features everywhere. Some of its source only survives as generated
C. Dead end.

**GHC 3.02** from 1998 went much better. Before I changed anything at all, nhc98 compiled 146 of its 156 compiler
modules. It's written in Haskell 1.4, which is close to Haskell 98, the language nhc98 speaks. That settled it. It
also meant the target was a GHC that the project's own history connects to everything after it.


## Teaching nhc98 to read GHC

"146 of 156" sounds nearly done. It wasn't, quite, and the remaining ten modules weren't the only problem. The other
146 compiled, but some of them had to be *translated* first.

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


## Next

In [part 3](../bootstrapping-haskell-3-the-where-bug/), the compiler we just built turns out to be subtly wrong.
Finding out why means building a *second* GHC 3.02 from a 1996 binary, just to have something to compare against.
The bug wasn't where I expected.
