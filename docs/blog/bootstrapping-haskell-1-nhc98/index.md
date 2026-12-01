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
doing it, from the Hugs interpreter to a working GHC 4.02.

<!--more-->

> **Bootstrapping Haskell from Hugs**
> - Prologue: rekado, [*Bootstrapping Haskell: part 1*](https://elephly.net/posts/2017-01-09-bootstrapping-haskell-part-1.html) (2017)
> - Part 1: **A self-hosting nhc98** (this post)
> - Part 2: [Compiling GHC 3.02 with nhc98](../bootstrapping-haskell-2-ghc-302/)
> - Part 3: [The bug was in the other compiler](../bootstrapping-haskell-3-the-where-bug/)
> - Part 4: [Up to GHC 4.02](../bootstrapping-haskell-4-ghc-402/)
> - Part 5: [How far to trust it, and how to run it yourself](../bootstrapping-haskell-5-trust-and-rerun/)

Here is where the series ends up:

```
$ ./hello4
Hello from GHC 4.02, built by GHC 3.02, built by nhc98
([1,3,3,5,9],[A,B 3])
(15511210043330985984000000,705082704)
```

That GHC has no GHC binary anywhere in its ancestry. And here is the whole route, which the rest of the series
walks through one box at a time:

![The bootstrap chain: Hugs interprets nhc98, which compiles itself, then GHC 3.02, which builds Happy and GHC 4.02. A reference chain from the GHC 0.29 binary is used only for comparison. Debian Woody's binaries sit underneath everything.](chain.svg)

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
patches, and scripts for every step in this series. [Part 5](../bootstrapping-haskell-5-trust-and-rerun/) has the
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

From here on, Hugs is out of the picture. We have a real Haskell compiler, built from source, and nothing in its
ancestry is a Haskell binary.


## Next

nhc98 compiles Haskell 98. GHC is not written in Haskell 98. In
[part 2](../bootstrapping-haskell-2-ghc-302/), I pick a GHC old enough for nhc98 to have a chance, and teach nhc98
to read it.
