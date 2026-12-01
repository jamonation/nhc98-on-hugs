# Bootstrapping Haskell, continued: Hugs → nhc98 → GHC 3.02 → GHC 4.02

This continues rekado's *Bootstrapping Haskell* (Hugs → nhc98) and the `nhc98-and-hugs` image in this repository's
top-level README. rekado's post stops at a working nhc98 runtime and Prelude. This one goes on to:

1. finish nhc98 and make it self-hosting (it compiles itself, byte-identical),
2. use that nhc98 to compile **GHC 3.02's compiler** (`hsc`) and libraries, with no prebuilt GHC binary,
3. use the resulting GHC 3.02 to compile **GHC 4.02**, which then compiles and runs programs.

At the end of step 3 we are on the normal GHC bootstrap path: every later GHC was built by an earlier one.

```
Hugs (2006) ──interprets──▶ nhc98 1.22's compiler ──▶ native nhc98 ──compiles──▶ GHC 3.02 hsc (+ libs)
                                                                                      │ drives gcc 2.7 + perl
                                                                                      ▼
                                                              GHC 3.02 (hsc, driver, rts, libraries)
                                                                                      │ compiles
                                                                                      ▼
                                                                    GHC 4.02 (hsc, rts, libraries)
```

Everything here was done in a Debian Woody (3.0, i386) container; every step is a script in `usr/src/`
(`build.sh`, `ghc302.sh`, `ghc402.sh`). The commands in section 9 are what to copy.

## 1. Ground rules and an honest seed list

*Deriving a file from source is fine; shipping a prebuilt or generated artifact is not.* That rule decided several
things below (we regenerate the C parser with flex and bison instead of using the 1998 `hsparser.tab.c`;
we build Happy from source instead of using a binary). The things we did **not** remove, and why they are acceptable
here, are listed once, up front:

| seed | what it is | why it is acceptable |
|---|---|---|
| Debian Woody (3.0) userland: gcc 2.95, perl 5.6, bash 2.05, binutils, flex 2.5.4a, bison 1.35, make | packages from `archive.debian.org` | distribution packages, not bootstrapped from nothing |
| Debian *potato* `gcc272` 2.7.2.3 | a second, older gcc | same; **required** from step 3 on (section 6) |
| Hugs98 (Sep 2006) | the interpreter that starts nhc98 | the same seed rekado used |
| an i386 userland on an x86_64 kernel | `docker run --platform linux/386`-style container; `uname -m` is faked | all these compilers target i386 |
| GHC 3.02's shipped `compiler/rename/ParseIface.hs` | Happy output | 3.02 ships it; Happy 1.5 is not available. 4.02 does **not** ship it, and there we build Happy 1.6 ourselves |
| source tarballs | `ghc-3.02-src.tar.gz` `d4a10cc2…ab2`, `ghc-4.02-src.tar.gz` `29e35491…d95`, Happy 1.6 = git commit `d6cc549` (1998-08-27) | pinned by hash/commit |

A *reference* chain also exists (GHC 0.29 binary → 2.05 → 2.10, in a libc5 Debian 1.3 chroot; `chain-0.29/`).
It is **not** part of the bootstrap. We built it only to have a known-good GHC to compare against, and that
comparison is how the hardest bug (section 4) was found.

## 2. Hugs → nhc98 (`build.sh`)

rekado's recipe gets Hugs to interpret nhc98's compiler (`hugs-nhc`) so that it can compile nhc98's Prelude and
`hmake`. `build.sh` replays that and continues until nhc98 is self-hosting. The stage list:

`hugs runtime wrappers patches preprocess script prelude hmake hmakerc compiler hsc2hs base libs link selfhost`

Things that were not obvious and are now in the script:

* **`hsc2hs` under Hugs.** nhc98's `base` library needs `hsc2hs` for two modules, and a compiled `hsc2hs` needs `base`.
  A circle. `hsc2hs` is plain Haskell, so `stage_hsc2hs` runs it with `runhugs` after passing the source through
  `hugs-cpphs -DBUILD_NHC`.
* **Hugs searches the current directory.** While building `base` we are *inside* `src/libraries/base`, so Hugs
  loaded those (unpreprocessed) `Data/*.hs` instead of its own. The `hugs-nhc` and `hugs-cpphs` wrappers now
  `cd /` and make relative paths absolute.
* **Hugs' text I/O rejects non-ASCII bytes.** A comment in `Data.Monoid` contains `∈`; `hugs-cpphs` blanks bytes >127.
* **Woody's bash 2.05 has no `arr+=(x)`.** Plain string concatenation instead.
* **`hmake` needs a bigger heap than 400 KB** (pass `+RTS -H64M`), or `selfhost` dies with "Insufficient heap memory"
  and a naive `cmp` of two *missing* binaries says "identical".
* **Two patches to nhc98 itself** (in `patches/`):
  * `LexicalRCurl`: the layout algorithm lacks the `parse-error(t)` rule for an explicit `}`; GHC's sources need it.
  * `RenameWhereShadow`: see section 4. This one is a real nhc98 bug.

Result: `nhc98comp` built by Hugs → rebuilt by itself → rebuilt again. The last two binaries are **byte-identical**
(checked after applying both patches, so the patched compiler is a fixed point).

## 3. nhc98 → GHC 3.02's compiler (`ghc302.sh`, `ghc-survey/`)

Why 3.02 and not 0.29? We tried both on evidence. nhc98 (a Haskell 98 compiler) compiled only 5 of 117 modules of
0.29's compiler (Haskell 1.2, shipped as `.hc` files) but 146 of 156 of 3.02's, before any work. 3.02 is mostly
Haskell 1.4.

GHC 3.02's `hsc` is a Haskell front end plus a C parser (`hsp`: flex + bison + a tool called `ugen` that generates
glue). Building it with nhc98 needs these pieces, each a script, none a hand-edited generated file:

* `depbuild.pl` — unlit → cpp → "deunbox" → compile every module of GHC's `compiler/` in import order, **merging each
  import cycle** into one `Cyc_*` module (GHC breaks cycles with `.hi-boot`; nhc98 cannot), and classifying every failure.
* `deunbox.pl` — rewrites GHC's unboxed syntax (`Int#`, `I#`, `+#`, `(# #)`) into Haskell 98. Early versions rewrote
  *inside string literals* (`"Char#"` became `"Char"`), which broke the compiler's wired-in names; strings are now protected.
* `ugen2ffi.pl` — ugen generates Haskell that uses GHC's `_ccall_` and ``enum'' literals. This rewrites it into nhc98
  `foreign import ccall` plus a C file with one real function per accessor (the C accessors are macros).
* `fixes/<Module>.pl` — per-module Perl `s///` patches (see `fixes/`): nhc98 language gaps (no bare import of record fields,
  monomorphism-restriction differences, class-context inference in large binding groups), and things GHC's libraries
  gave that nhc98 doesn't (`shims/`).
* `scripts/gen-parser.sh` — builds `ugen`, the lexer and the parser **from source** (flex, bison). The shipped
  generated files are deleted first.
* Native code generators (`Mach*`, `Stix*`, `AsmCodeGen`, 9 modules) are not built: GHC 3.02 reaches machine code
  through C (`-fvia-C`) and does not need them.

Result: a 2.6 MB `hsc` that compiles GHC's own `PrelBase.lhs` to STG-C and an interface file.

## 4. The bug that took longest: nhc98's `where` scoping

`hsc` compiled `PrelBase` fine but **the simplifier miscompiled**: `y = x : []` came out as `\x2 -> x : x2` (the `[]`
argument vanished), and `PrelArr` made it loop forever. GHC's driver *always* runs the simplifier (even without `-O`),
so there was no way around it.

How it was found — and why the reference chain was worth building: we built 3.02's `hsc` a second time with a real
GHC 2.10, then diffed `-ddump-ds`, `-ddump-occur-anal` and `-ddump-simpl-iterations` between the two compilers on a
five-line input. The first difference was in the occurrence analyser: the constructor `(:)`'s unfolding template had
an extra lambda.

The cause is in **nhc98**, not in GHC's sources: its renamer renamed a function's argument patterns *after* the
`where` bindings were in scope, so a `where`-bound name captured a pattern variable of the same name. Haskell 98
says the `where` scope covers only the right-hand side. GHC 3.02's `OccurAnal.occAnal` has exactly this shape:

```haskell
occAnal env expr@(Lam (ValBinder binder) body) = ... where (binders, body) = collectValBinders expr
```

and nhc98 analysed the *pattern's* `body`. The smallest reproducer: `g x = x + 1 where x = 10` makes an nhc98 program segfault.

Fix: `patches/RenameWhereShadow.patch` (about 50 lines in `Rename.hs`: `renameFun`, `renameDeclAlt`, `renameCaseAlt` rename
patterns before the `where` bindings). With it, `hsc` works with no workaround; `fixes/OccurAnal.pl` is an equivalent local
workaround for an unpatched nhc98. This is a bug in a compiler people still occasionally use, so it is worth reporting upstream.

## 5. The 3.02 libraries, runtime and driver

* `libbuild.pl` compiles `lib/std`, `exts`, `concurrent`, `posix`, `misc` in import order, the way GHC's driver would:
  unlit, cpp, `hsc` with the driver's default simplifier flags, then the driver's interface post-processing
  (`_interface_ M 1 302`, "1 " before each declaration). It reads per-module flags from the library `Makefile`
  (`PrelMain` needs `-fno-prune-tydecls`; the reference compiler fails the same way without it) and keeps the flags for the
  C stage (`-#include`, `-monly-2-regs`) in `<Mod>.cflags`.
* **Results:** `std` 37/37, `exts` 13/13, `concurrent` 7/7, `posix` 9/9, `misc` 16/19 (Socket needs `posix` built first).
* The 3.02 **runtime and driver are plain C and perl** and build natively in Woody with one change
  (`struct sigcontext_struct` → `struct sigcontext`, because of glibc 2.2). The driver then turns `.hc` into objects with
  gcc and the perl "evil mangler" and links.
* `install` fills the in-tree `lib/*` directories with interfaces and `libHS*.a` so the real driver can be used:
  `ghc -o t Main.hs` runs `hsc`, gcc, the mangler and `ld`.

## 6. The second hard bug: gcc 2.95 against GHC's mangler

With Woody's own gcc 2.95, hello world worked — and everything that never garbage-collected. As soon as a program
exhausted its first allocation area the runtime said

```
Heap exhausted; while trying to allocate 64957128 bytes in a 8000000-byte heap
```

for a program that held 300 KB, and `-Sstderr` showed a *negative* number of bytes allocated. The same compiled
Haskell, rebuilt with gcc 2.7.2.1 in the old libc5 chroot, behaved: "allocate 28 bytes". GHC 3.x/4.x's via-C
output and the perl mangler were written for gcc 2.7/2.8's assembly. We did not pin down exactly what 2.95 does differently
(the heap pointer or the request size reaches the collector wrong on the heap-check path), because the fix is a package: **Debian
potato's `gcc272` (2.7.2.3)**, installed next to 2.95, first in `PATH` through a one-line `gcc` shim
(`ghc302.sh gcc27`). The runtime and every `.hc → .o` step are rebuilt with it. The GC test passes; the 4.02
compiler then runs.

## 7. GHC 3.02 → GHC 4.02 (`ghc402.sh`)

This is the step that made the rest of the history ordinary. Differences from 3.02's own build:

* **Happy.** 4.02 does not ship `ParseIface.hs`; it generates it with Happy. We build **Happy 1.6** (git `d6cc549`) with
  our 3.02 (without `-O`) and generate the file. It needs a large heap and stack (`-H200m -K64m`) because it is compiled
  without optimisation; the Makefile's `+RTS -K2m -H10m` crashes it.
* **bison 1.35** (Woody) wants `;` before `}` in grammar actions that `byacc` accepted; a one-line `perl -pi` on `hsparser.y`.
* **Host detection.** The kernel is x86_64 and `config.guess` says so; a `uname` shim returns `i686`.
* **`-Rghc-timing`** makes the driver expect an rts statistics file that the (nhc98-built) 3.02 `hsc` can't write;
  a `ghc` shim drops the flag.
* **`hscpp`** (`utils/hscpp`) must be built; `-cpp` runs it.
* **Memory.** The 4.02 `hsc` is compiled by our 3.02 *unoptimised*, and needs more heap than the Makefile's `-H10m`/`-H14m`:
  `-H300m` for every library module. Profiling libraries are switched off (`GhcLibWays =`).

Result: a 11.7 MB `hsc`, the 4.02 runtime and libraries, and a driver that compiles, links and runs:

```
$ ./hello4 +RTS -K8m -RTS
Hello from GHC 4.02, built by GHC 3.02, built by nhc98
([1,3,3,5,9],[A,B 3])
(15511210043330985984000000,705082704)
```

(`705082704` is `sum [1..100000]` in 32-bit `Int`.)

## 8. What is not finished

* `-O` with our 3.02 `hsc` hits "lookupBindC: no info" on some modules (found compiling Happy). Everything above is built
  without `-O`, so the compilers are slow and memory-hungry, but they work.
* `PosixTTY` runs out of heap in the 4.02 build; `Regex`, `Readline`, Socket need system libraries. None are needed for the chain.
* The 3.02 `hsc` was compiled by nhc98 and the 4.02 `hsc` by that, but neither has **rebuilt itself** (no fixpoint check for GHC).
* Only the first jump (3.02 → 4.02) is done. 4.04 → 4.06 → 4.08 → 5.x → 6.x … are the next links; the sources are in the same
  place (`downloads.haskell.org/~ghc/<ver>/ghc-<ver>-src.tar.gz`).
* The seeds in section 1 remain.

## 9. Reproduce it

Start from the `nhc98-and-hugs` Woody image of the top-level README (or build it as there), put the tarballs in `/usr/src`,
and copy this repository's `usr/src` there:

```bash
cd /usr/src
# nhc98, from pristine sources
bash build.sh hugs runtime wrappers patches preprocess script prelude hmake hmakerc compiler hsc2hs base libs link selfhost

# fetch elsewhere (Woody's curl cannot do modern TLS) and copy in:
#   ghc-3.02-src.tar.gz   (sha256 d4a10cc20e209f6cf63b744c5e4706666f89b7102708c206045a042b4b1f4ab2)
#   ghc-4.02-src.tar.gz   (sha256 29e354915e5e723966cf2366fe1b16468692dc6d684a5f707a5f319a81cdfd95)
#   happy-1.6.tar.gz      (git archive d6cc549 of https://github.com/haskell/happy)
#   gcc272.deb            (http://archive.debian.org/debian/dists/potato/main/binary-i386/devel/gcc272_2.7.2.3-15.deb)

bash ghc302.sh gcc27 unpack tools parser glue cpphs hsc libs rts cstage install     # GHC 3.02
bash ghc402.sh unpack config happy compiler rts libs hello                          # GHC 4.02
```

Expect the Hugs-interpreted nhc98 stages to be the slowest (hours: Hugs is interpreting a compiler); the GHC stages are tens
of minutes each on a modern server. (We did not time them carefully.)

## 10. Things that cost time, for the next person

* Old tools: Woody `sed` has no `-i`, `grep` has no `-o`/`--include`, `find` no `-delete`, `tr` and `awk` are fussy about
  non-ASCII; no `file`/`timeout`/`ps`/`pgrep`/`free`. Write a script file and run that; quoting through
  `ssh`+`docker exec`+`sh -c` mangles `$`, `\` and `&&`.
* Never run two `depbuild.pl` on the same output directory; a failed `cat >` followed by `;` still ran the next command.
* Stale `.hi` files from a failed run named modules `Main`; the next run fails with confusing "identifier not defined" errors
  for dozens of modules. Delete `include/packages/*/**.hi` and the object directory after a failure.
* Check that a thing you compare actually exists. Two missing binaries compare equal under `cmp`.
* A reference implementation is worth building even if it is not part of the final chain. Section 4 would have been a
  month of reading `Simplify.lhs`.
