---
title: "Bootstrapping Haskell from Hugs, part 3: the bug was in the other compiler"
date: 2026-12-01T11:00:00-05:00
draft: true
description: "Our nhc98-built GHC 3.02 miscompiles code. Building a reference GHC from a 1996 binary, diffing the two, and finding a scoping bug in nhc98."
---

At the end of [part 2](../bootstrapping-haskell-2-ghc-302/), nhc98 had compiled GHC 3.02's compiler. The result
compiled one library module, then looped forever on the next. This post is about finding out why. That meant
resurrecting a 1996 compiler on a 1997 Linux, and the bug turned out to be somewhere I hadn't looked.

<!--more-->

> **Bootstrapping Haskell from Hugs**
> - Prologue: rekado, [*Bootstrapping Haskell: part 1*](https://elephly.net/posts/2017-01-09-bootstrapping-haskell-part-1.html) (2017)
> - Part 1: [A self-hosting nhc98](../bootstrapping-haskell-1-nhc98/)
> - Part 2: [Compiling GHC 3.02 with nhc98](../bootstrapping-haskell-2-ghc-302/)
> - Part 3: **The bug was in the other compiler** (this post)
> - Part 4: [Up to GHC 4.02](../bootstrapping-haskell-4-ghc-402/)
> - Part 5: [From GHC 4.02 to 6.2.2](../bootstrapping-haskell-5-ghc-622/)
> - Part 6: [How far to trust it, and how to run it yourself](../bootstrapping-haskell-6-trust-and-rerun/)


## Wrong, not broken

A compiler that crashes is easy to debug. A compiler that produces wrong code is harder. Looking at what our `hsc`
made of something as simple as

```haskell
y = x : []
```

it came out as, roughly, `\x2 -> x : x2`. The empty list had vanished, and a mysterious extra argument had appeared.
On bigger code, the same mistake built programs that never terminated.

This was happening in GHC's **simplifier**, the pass that tidies and optimises code. You'd think I could just turn
it off. But GHC 3.02's driver runs the simplifier on every compile, even when you don't ask for optimisation,
because later stages depend on it.

So somewhere in nearly a hundred thousand lines of 1998 Haskell, compiled by a different compiler through a pile of
my own Perl rewrites, something was off. Was it GHC? nhc98? One of my scripts? Staring at the simplifier wasn't
going to answer that.


## Building a GHC to compare against

What I needed was a **correct** GHC 3.02, built the traditional way, to compare ours against. It's for comparison
only: nothing from it goes into the final chain.

GHC 3.02's own documentation says it should be built with GHC 2.10. GHC 2.10 can be built by GHC 0.29. And GHC
0.29's binary from 1996 is still on haskell.org. So the reference chain is three steps, but each one needs its own
era of Linux.

**A 1997 Linux.** The 0.29 binary is linked against libc5, a C library that predates glibc. So the reference chain
runs in Debian 1.3, "bo", from 1997, unpacked from `archive.debian.org` packages into a chroot. It comes with GCC
2.7.2 and perl 5.003.

**A 1997 Linux on a 2020s kernel.** Two things broke:
- Docker's default security filter rejects some of libc5's old system calls, so the container runs without it.
- libc5's `malloc` makes assumptions about how the kernel hands out memory with `brk()` that stopped being true
  decades ago, and memory allocation fails in confusing ways. The fix is a tiny helper that runs the program under
  `ptrace` and adjusts what `brk()` returns so libc5 gets exactly what it asked for. It also switches off address
  space randomisation, which libc5 has never heard of.

With that in place, the 1996 binary built GHC 2.10 (and its parser generator, Happy, from the same tree), and GHC
2.10 built a second GHC 3.02 `hsc`. That one worked.


## Two compilers, one diff

Now I had two `hsc` programs built from the same source by different compilers: one that worked and one that didn't.

GHC can print its internal representation after each pass. So I wrote a five-line test program, ran both
compilers on it with the dump flags on, and diffed the output pass by pass. The first difference was early, in a
pass called the occurrence analyser. In the broken compiler, the definition of the list constructor `(:)` had one
lambda too many. Everything downstream inherited that mistake.

That narrowed the search from a hundred thousand lines to one function in GHC's `OccurAnal.lhs`:

```haskell
occAnal env expr@(Lam (ValBinder binder) body) = ...
  where (binders, body) = collectValBinders expr
```

Look at the two `body`s. One comes from the pattern on the first line: it's what's left after removing *one*
lambda. The other comes from the `where` clause: it's what's left after removing *all* of them. The right-hand side
uses `body`, and Haskell's rules say the `where` clause's `body` is the one in scope there. The pattern's `body` is
shadowed.

![The occAnal code with three highlighted occurrences of body. A green arrow shows that by Haskell 98's rules, the body on the right-hand side refers to the where clause's binding (all lambdas removed). A red arrow shows nhc98 1.22 binding it to the pattern's body instead (one lambda removed). Below: the smallest form of the bug, g x = x + 1 where x = 10, which should be 11 for every argument; compiled by nhc98 1.22, the program crashes.](where-bug.svg)

GHC's code was fine. **nhc98 got the scoping wrong.** Its renamer, the pass that works out which name refers to
what, brought the `where` bindings into scope *before* it processed the function's arguments. So a `where`-bound
name and an argument with the same name got mixed up. When nhc98 compiled GHC, the occurrence analyser it produced
was quietly using the wrong `body`.

The smallest program that shows the bug is one line:

```haskell
g x = x + 1 where x = 10
```

By Haskell's rules, `g` returns 11 whatever you give it. Compiled with nhc98 1.22, the program crashes.


## The fix

The fix is about fifty lines in nhc98's `Rename.hs`. It renames a function's argument patterns first, and only then
brings the `where` bindings into scope, in the order the language report describes. It's applied as a patch before
nhc98 is built. The patched nhc98 still compiles itself to a fixed point, and with it GHC 3.02's simplifier simply
works, without any workaround in GHC's source.

This bug has been in nhc98 for years. Code that shadows an argument with a `where` binding of the same name is
unusual, but GHC's source happened to do it in exactly the wrong place. nhc98 isn't really maintained any more, but
the fix should live somewhere other than my repository. [TK: link to the upstream report, once filed.]


## Try it yourself

This is the heart of `RenameWhereShadow.patch`, the last of the patches applied in
[part 1](../bootstrapping-haskell-1-nhc98/#patch-nhc98). In `renameFun`, the function's argument patterns are now
renamed (`newpats`) *before* `bindDecls` brings the `where` bindings into scope. Before the patch, that happened
after. Two other functions, one for local definitions and one for `case` alternatives, get the same change:

```diff
--- a/src/compiler98/Rename.hs
+++ b/src/compiler98/Rename.hs
@@ -467,11 +467,13 @@ renameFun (Fun pats rhs decls') =
  let decls = groupFun decls'
  in pushScope >>>
         mapS0 (bindPat Var) pats >>>
+        mapS renameExp pats >>>= \newpats ->   -- rename the patterns BEFORE the where-bound
+                                                -- names come into scope (Haskell 98: a where
+                                                -- binding shadows an argument of the same name)
         pushScope >>>
         bindDecls decls >>>
         renameDecls decls >>>= \newdecls ->     -- do first, to get infix right
-    unitS Fun =>>>
-        mapS renameExp pats =>>>
+    unitS (Fun newpats) =>>>
         renameRhs rhs =>>>
         unitS newdecls >>>
         popScope >>>
```

To check that your nhc98 has it, in the Woody shell from part 1:

```bash
export NHCDIR=/usr/src/nhc98-1.22
mkdir -p /tmp/where && cd /tmp/where
cat > Main.hs <<'EOF'
module Main where

g :: Int -> Int
g x = x + 1 where x = 10

main :: IO ()
main = print (map g [1, 2, 3])
EOF
$NHCDIR/script/nhc98 -o where Main.hs
./where
```

It should print `[11,11,11]`. An unpatched nhc98 1.22 compiles the same program into one that crashes.

The reference chain (GHC 0.29, then 2.10, then 3.02 in a Debian 1.3 root) isn't needed for anything in this series,
so it isn't in these copy-and-paste sections. Its scripts, including the `ptrace` helper `brkfix2.c`, are in the
repository's `usr/src/ghc-survey/chain-0.29`.


## What I took from it

Building the reference chain felt like a detour at the time: two extra compilers, a 1997 Linux, and a `ptrace` hack,
all for something that isn't part of the result. Without it, I'd still be reading GHC's simplifier, looking for a
bug that was never there.

If you're debugging a compiler that a different compiler built, a second known-good build to diff against is worth
almost any amount of effort.


## Next

With a working `hsc`, the rest of GHC 3.02 should be the easy part: libraries, a runtime, hello world. In
[part 4](../bootstrapping-haskell-4-ghc-402/) it is, right up until the first garbage collection.
