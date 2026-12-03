# Bootstrapping Haskell, continued: Hugs → nhc98 → GHC 3.02 → GHC 4.02 → GHC 6.2.2

This continues rekado's *Bootstrapping Haskell* (Hugs → nhc98) and the `nhc98-and-hugs` image in this repository's
top-level README. rekado's post stops at a working nhc98 runtime and Prelude. This one goes on to:

1. finish nhc98 and make it self-hosting (it compiles itself, byte-identical),
2. use that nhc98 to compile **GHC 3.02's compiler** (`hsc`) and libraries, with no prebuilt GHC binary,
3. use the resulting GHC 3.02 to compile **GHC 4.02**, which then compiles and runs programs, and rebuilds itself to a
   fixed point,
4. climb the ordinary GHC release path from there: 4.02 builds **4.08.2**, which builds **5.04.3**, which builds
   **6.2.2**. Each rebuilds itself to a fixed point, and the Happy each one needs is built from source too.

At the end of step 3 we are on the normal GHC bootstrap path: every later GHC was built by an earlier one. Step 4
walks that path to GHC 6.2.2, the release andreabedini's ghc-bootstrap also reaches, by a different route
(section 8).

```
Hugs (2006) ──interprets──▶ nhc98 1.22's compiler ──▶ native nhc98 ──compiles──▶ GHC 3.02 hsc (+ libs)
                                                                                      │ drives gcc 2.7 + perl
                                                                                      ▼
                                                              GHC 3.02 (hsc, driver, rts, libraries)
                                                                                      │ compiles
                                                                                      ▼
                                                                    GHC 4.02 (hsc, rts, libraries)
                                                                                      │ compiles itself, twice
                                                                                      ▼
                                                                    GHC 4.02 stage 2 = stage 3
                                                                                      │ compiles
                                                                                      ▼
                                              GHC 4.08.2 ──▶ GHC 5.04.3 ──▶ GHC 6.2.2   (each: stage 3 = stage 4)
                                                   │ Happy 1.13 │ Happy 1.14     (each Happy's parser made by the one before)
```

Everything here was done in a Debian Woody (3.0, i386) container; every step is a script in `usr/src/`
(`build.sh`, `happy.sh`, `ghc302.sh`, `ghc402.sh`, `ghc408.sh`, `happy1x.sh`, `ghc504.sh`, `ghc622.sh`). Section 10 says
how to run them.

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
| GHC 3.02's shipped `compiler/rename/ParseIface.hs` | Happy output | 3.02 ships it. A Happy built from source by nhc98 now exists before 3.02 (section 7), but is not used for this file yet. 4.02 does **not** ship it, and there Happy generates it |
| hand-written `ghc/rts/*.hc` in 4.02 to 6.2.2 | hand-written C-- with STG macros (each carries a CVS `$Id$` line or a copyright header), not compiler output; every script checks this and stops if one looks generated |
| GHC 6.2.2's shipped `ghc/compiler/parser/Lexer.hs` | Alex output (6.2.2 is the first GHC whose lexer is an Alex grammar) | not yet regenerated: that needs an Alex built from source, and Alex ships its own scanner as Alex output |
| source tarballs | GHC 3.02, 4.02, 4.08.2, 5.04.3 and 6.2.2 from `downloads.haskell.org`; Happy 1.6 = git commit `d6cc549` (1998-08-27); Happy 1.13 from the Wayback Machine's copy of haskell.org; Happy 1.14 from Debian's archive (`snapshot.debian.org`) | pinned by hash/commit (`usr/src/SHA256SUMS`) |

A *reference* chain also exists (the GHC 0.29 binary builds 2.10, which builds 3.02, in a libc5 Debian 1.3 chroot; `chain-0.29/`; 0.29 also built 2.05 as an early test).
It is **not** part of the bootstrap. We built it only to have a known-good GHC to compare against, and that
comparison is how the hardest bug (section 4) was found.

## 2. Hugs → nhc98 (`build.sh`)

rekado's recipe gets Hugs to interpret nhc98's compiler (`hugs-nhc`) so that it can compile nhc98's Prelude and
`hmake`. `build.sh` replays that and continues until nhc98 is self-hosting. The stage list:

`hugs runtime wrappers patches preprocess script prelude hmake hmakerc compiler hsc2hs base libs link selfhost fullself`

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

Result: `nhc98comp` built by Hugs (stage 0) → stage 1 built by stage 0 → stage 2 built by stage 1. Stages 1 and 2 are
**byte-identical** (a real fixed point, with both patches applied); stage 0 differs from them in 3 bytes, the embedded default
heap size. (An earlier version of the `selfhost` check compared the Hugs-built compiler with itself; the clean-room run found
and fixed that.)

That fixed point still links against the Prelude, `hmake` and libraries Hugs compiled, so `fullself` rebuilds those
natively. Compared by content (sections, relocations, symbols), 739 of 761 Prelude objects are identical to the
Hugs-built ones and the other 22 differ only in an embedded source path; every `hmake` and library object is identical.
So interpreted and native nhc98 generate the same code. Stage 3 (stage 2 against the native libraries) and stage 4
(built by stage 3) are byte-identical, md5 `934ba6f598a820ab13c0da060cda5ba9`. Only `hsc2hs`, run by Hugs over two
`base` modules, still involves Hugs.

## 3. nhc98 → GHC 3.02's compiler (`ghc302.sh`, `ghc-survey/`)

Why 3.02 and not 0.29? We surveyed both. Untouched, nhc98 (a Haskell 98 compiler) compiled 44 of 3.02's 206
modules. Merging import cycles and fixing a handful of root causes took that to 130 of 144 merged modules, and the
full set of fixes below to 146 of 156 (9 of the remaining 10 are native code generators). 3.02 is mostly Haskell 1.4.
0.29's compiler is Haskell 1.2 (no `do`, Dialogue I/O) and ships its parser only as generated C. After a similar
first round (unlit, renaming `do` identifiers, merging cycles), nhc98 compiled 5 of its 117 modules. 102 more were
blocked behind one merged cycle (`Cyc_AbsCFuns`) that needed Haskell 1.2 library shims and a Dialogue I/O adapter.

Why not 2.0x? It is the same kind of source as 3.02 (Haskell 1.3/1.4 plus GHC extensions), so no easier for nhc98, and
it has no source tarball on `downloads.haskell.org`. 2.05 and 2.10 were built only for the reference chain, by 0.29.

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
patterns before the `where` bindings). With it, `hsc` works with no workaround in GHC's source. (`fixes/OccurAnal.pl`, an equivalent workaround on GHC's side added in commit 53c8d76, was
still applied alongside the patch until it was removed as redundant.) This is a bug in a compiler people still occasionally use, so it is worth reporting upstream.

## 5. The 3.02 libraries, runtime and driver

* `libbuild.pl` compiles `lib/std`, `exts`, `concurrent`, `posix`, `misc` in import order, the way GHC's driver would:
  unlit, cpp, `hsc` with the driver's default simplifier flags, then the driver's interface post-processing
  (`_interface_ M 1 302`, "1 " before each declaration). It reads per-module flags from the library `Makefile`
  (`PrelMain` needs `-fno-prune-tydecls`; the reference compiler fails the same way without it) and keeps the flags for the
  C stage (`-#include`, `-monly-2-regs`) in `<Mod>.cflags`.
* **Results (clean-room run, order std exts concurrent posix misc):** `std` 37/37, `exts` 13/13, `concurrent` 7/7, `posix` 1/9
  (`PosixUtil` needs `PackedString` from `misc`, and blocks the other seven), `misc` 16/19. None of `posix` is needed by the chain.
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
* **Happy's own parser.** Happy's grammar-file parser, `src/Parser.hs`, ships as Happy output (Happy 1.3 made 1.6's;
  every release from 0.8 in 1996 to 1.20 ships one, and so does 2.x), so building Happy from it would put a generated
  file in the chain. (Upstream solved the same problem once: Happy 1.21.0, in 2021, shipped a hand-written
  parser-combinator parser, `Parser/Oracle.hs`, to build a minimal Happy from source; 2.0 dropped it again for
  checked-in generated code. 1.21 is too new for our compilers.)
  `happy.sh` (run between nhc98 and 3.02) avoids it. A hand-written recursive-descent parser for `Parser.ly`
  (`happy/Parser.lhs`: about 175 lines of Haskell 98 and a guide to checking it) builds happy0 with nhc98. It parses
  exactly like the shipped parser on 6066 variants of 14 grammar files, broken ones included (`happy/ParseCmp.hs`).
  happy0 generates `Parser.hs`; nhc98 builds happy1 from it; happy1 regenerates it byte-identically (fixed point).
  happy0, happy1 and a reference Happy built from the shipped file agree on all 216 output files (14 grammars, 4 modes,
  LALR info dumps). Five source fixes were needed (`happy/fixes.pl`); two repair Happy's non-GHC code paths, which had
  never been compiled. The 4.02 build then compiles Happy with 3.02 from the generated `Parser.hs`, and its
  `ParseIface.hs` is byte-identical to the nhc98-built Happy's.
* **Happy with a second compiler.** MicroHs (a combinator-based compiler with its own C runtime) builds the same Happy
  from the same hand-written parser (`happy/mhs/`). Its happy0 generates the same `Parser.hs` as nhc98's, its happy1
  regenerates it, and both produce the same 216 output files byte for byte. That MicroHs was built from its shipped
  `generated/mhs.c`, so this is a second code generator, not a second trusted root.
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

**4.02 rebuilds itself.** `ghc402.sh selfhost` takes that 4.02 (stage 1, built by 3.02), builds 4.02 again from a fresh
tarball with it (stage 2), and builds it once more with stage 2 (stage 3), libraries included. Stages 2 and 3 are
identical: the stripped `hsc`, all 235 compiler objects and 210 compiler interfaces, all 8 libraries (about 7,600
objects) and their 99 interfaces. Whatever 3.02 got wrong compiling stage 1 does not reach the compiler 4.02 makes of
itself. Two things had to change for that comparison to be possible:

* **Heap limit.** An `hsc` linked with 4.02's own runtime (stage 2 on) has a maximum heap, 64 MB by default, and refuses a
  heap size (`-H`) above it; 3.02's runtime, which stage 1 has, had no maximum. The script passes `-optCrts-M600m` to
  those.
* **Archive order.** 4.02 archives split-object libraries in the order `find` lists the pieces, which is the file
  system's order: every member was identical between stages 2 and 3 but in a different order, so `hsc`, linked with
  them, differed in 112 bytes of layout. `mk/target.mk` now sorts the list.

The whole self-host takes about 4 minutes: a 4.02 compiled by 4.02 is far faster than the nhc98-built 3.02.

## 8. GHC 4.02 → 4.08.2 → 5.04.3 → 6.2.2 (`ghc408.sh`, `happy1x.sh`, `ghc504.sh`, `ghc622.sh`)

From 4.02 on, each step is the ordinary GHC build of its day: `configure --with-ghc=<the previous GHC>`, then `make`.
The releases were chosen by what each one's build system says it can be built with:

| release | built by | needs Happy | notes |
|---|---|---|---|
| 4.08.2 (2001) | our 4.02 | ≥ 1.6 (ours from `happy.sh`) | has conditionals for compilers older than 4.02 |
| 5.04.3 (2003) | our 4.08.2 | ≥ 1.13 | still supports a 4.08 compiler (`compiling_with_4xx`) |
| 6.2.2 (2004) | our 5.04.3 | ≥ 1.13 | `#error GHC >= 5.00 is required for bootstrapping GHC` |

Each release is then rebuilt by itself until two builds made the same way are identical, as 4.02 was.

**Happy 1.13 and 1.14.** 5.04.3 and 6.2.2 ship their parsers already generated (by Happy 1.13 and 1.14). We delete
them and generate them again with Happys we built, so no 2002 or 2003 Happy binary is trusted. Each Happy release's own
`src/Parser.hs` is generated too (1.13's by Happy 1.8, 1.14's by 1.13), so `happy1x.sh` handles them like `happy.sh`
handled 1.6: our previous Happy generates the parser, the new Happy is compiled with it (happy-a), happy-a generates the
parser again, and happy-b, compiled from that, must generate it once more byte for byte. Happy 1.13 is built by our 4.08.2,
with its parser from our Happy 1.6; Happy 1.14 by our 5.04.3, with its parser from our 1.13. Then all five parsers
5.04.3 ships, regenerated by our 1.13, are **byte-identical** to the shipped ones, and so are all five of 6.2.2's,
regenerated by our 1.14. That is a direct check that this chain's Happys behave like the ones GHC's developers used.

(Finding the tarballs was part of the work. haskell.org no longer serves Happy 1.13 or 1.14; 1.13 is in the Wayback
Machine's copy of haskell.org, and 1.14 is Debian's upstream tarball on `snapshot.debian.org`, whose md5 matches
Debian's 2004 `.dsc`. Both are pinned by sha256.)

**4.02's optimiser miscompiles 4.08.2.** 4.08.2 built by 4.02 with `-O` produced a compiler that hung forever on its
first module, writing no output. gdb on the hung process showed it looping between two closures inside
`CgBindery.getCAddrModeAndInfo`, in the code generator. The stage-1 compiler is therefore built without `-O`. It is
only used once, to build the next one, which gets `-O`. A compiler built by an older one is something to get
through, not to keep.

**Why stage 3 = stage 4, not stage 2 = stage 3.** For 4.02, stage 2 (built by the 3.02-built 4.02) and stage 3 were
already identical. For 4.08.2 they are not: 193 files differ, but only in the numbers in local names (a floated binding is
`lvl28` in one and `lvl3` in the other). GHC numbers those from a lazy supply of unique numbers, so the numbers depend on
the order the compiler that ran happened to evaluate things in. Stage 2 was built by a compiler built by 4.02 at `-Onot`,
stage 3 by one built by 4.08.2 at `-O`: different code, different order. Stages 3 and 4 are both built by an `-O` 4.08.2
built by an `-O` 4.08.2, and they are identical. (ghc-bootstrap compares stages 4 and 5 of its 6.2.2 for the same
reason.)

**Two things that differ between builds but do not matter**, both found in 5.04.3, and allowed for in the comparison
after checking:

* GMP (the C library behind `Integer`) puts the name of its build directory into its objects. The comparison replaces
  `ghc504-stage3` and `ghc504-stage4` with a common name, of the same length, before comparing.
* GHC 5.x and 6.x write a large `Integer` constant into an interface file as its whole GMP limb array, including limbs
  that were never initialised. Seven of 5.04.3's 600 interface files (five of 6.2.2's 707) differ in those bytes. For
  each, the comparison prints both with `ghc --show-iface` and requires the two printouts to be identical.

**What was changed in GHC's sources.** Three things, all in build files or dead code, none in what a compiler
generates: 4.08.2 imports an unused function from a module where 4.02 does not have it (the import is removed), and
caps the heap for one module below what the 4.02-built compiler needs (the cap is removed). And 4.08.2, 5.04.3 and 6.2.2
archive split-object libraries in the order `find` lists the pieces, which is the file system's order. The archive
step sorts the list, as for 4.02, so that two builds can be compared at all. 6.2.2 needed nothing else.

Results:

| | built by | fixed point | stripped compiler md5 |
|---|---|---|---|
| GHC 4.08.2 | 4.02 | stage 3 = stage 4: `hsc`, 14 libraries, 403 interface files | `3f86530179788eb0506cb0872ba4c524` |
| Happy 1.13 | 4.08.2 | `Parser.hs` from happy-a = from happy-b; the two agree on 440 output files | |
| GHC 5.04.3 | 4.08.2 | stage 3 = stage 4: compiler, 22 libraries, 600 interface files | `5de5f03ebd37a8e3dbee3bde3e506553` |
| Happy 1.14 | 5.04.3 | as for 1.13, on 456 output files | |
| GHC 6.2.2 | 5.04.3 | tree 3 = tree 4: both compilers of its two-stage build, 17 libraries, 707 interface files | `442520cf7e373c980aea86969e8775aa` |

Each GHC also compiles and runs a test program at every stage (`Data.IORef`, a derived `Ord`, `Integer`, `Double`).

**Where this meets ghc-bootstrap.** andreabedini's ghc-bootstrap reaches GHC 6.2.2 too, by a different route. Two independent routes to the same compiler are what
David A. Wheeler's *diverse double-compiling* needs: if both 6.2.2s, rebuilt by themselves, come out identical, neither
route slipped anything in. The two cannot be compared yet: ghc-bootstrap builds an x86_64 *unregisterised* 6.2.2 with
a modern gcc, and ours is an i386 registerised one built with gcc 2.95. Building the same target on both sides is the
next step (section 9).

## 9. What is not finished

* `-O` with our 3.02 `hsc` hits "lookupBindC: no info" on some modules (found compiling Happy). Everything above is built
  without `-O`, so the compilers are slow and memory-hungry, but they work.
* `PosixTTY` runs out of heap in the 4.02 build; `Regex`, `Readline`, Socket need system libraries. None are needed for the chain.
* 4.02 is a fixed point (section 7), but 3.02 has not **rebuilt itself**. That would show whether the occasional crash of
  the nhc98-built 3.02 is nhc98 miscompiling it, and a self-built 3.02 could be compared with the one the 0.29 → 2.10 →
  3.02 chain makes, which starts from different binaries.
* **Comparing with ghc-bootstrap's 6.2.2** (section 8) needs both builds to target the same machine: either our chain
  builds an x86_64 unregisterised 6.2.2 (GHC's `.hc` porting route), or both build i386.
* GHC 3.02 still compiles its shipped `ParseIface.hs`; the nhc98-built Happy could regenerate it (next step).
* The MicroHs that cross-checks Happy is built from its shipped `generated/mhs.c`; building it from Hugs is next.
* GHC 6.2.2's lexer (`Lexer.hs`) is used as shipped: it is Alex output. Alex 2.0 ships its own scanner as Alex output
  (`Scan.hs`), so building Alex from source needs the same treatment Happy got.
* 6.2.2 builds a debug runtime (`libHSrts_debug.a`) with gcc 2.95, which 6.2.2's own sources say miscompiles one of its
  files with `DEBUG` on. Nothing in the chain uses it, but it should be switched off.
* `PgnParser.ly`, one of Happy's example grammars, fails under our Happy 1.13 and 1.14 (the same way under both). Not
  investigated.
* The seeds in section 1 remain.

## 10. Reproduce it

The whole chain, from a Linux x86_64 host and this repository to a working GHC 6.2.2, is scripted and has a
copy-and-paste guide: **[BOOTSTRAP.md](../../../BOOTSTRAP.md)** (`fetch-sources.sh`, `mkroot.sh`, `bootstrap.sh`, `verify.sh`).

Measured in a clean-room run on a 12-core x86_64 server (`bootstrap.sh all`, 46 minutes in all, with the parallel
stages): nhc98 about 29 minutes (12 of them the Prelude, compiled by nhc98 interpreted under Hugs), Happy 3, GHC 3.02 about
5 (`hsc` and libraries 2 each), GHC 4.02 about 9 (the compiler 4, the self-host 3). One job at a time (`JOBS=1`) the
chain took 87 to 102 minutes. Earlier estimates in this file ("hours") were pessimistic.

## 11. Things that cost time, for the next person

* Old tools: see "Woody quirks" at the end of BOOTSTRAP.md.
* A compiler that hangs without output is worth attaching gdb to before guessing (section 8): the program counter named
  the module in minutes.
* Never run two `depbuild.pl` on the same output directory; a failed `cat >` followed by `;` still ran the next command.
* Stale `.hi` files from a failed run named modules `Main`; the next run fails with confusing "identifier not defined" errors
  for dozens of modules. Delete `include/packages/*/**.hi` and the object directory after a failure.
* Check that a thing you compare actually exists. Two missing binaries compare equal under `cmp`.
* A reference implementation is worth building even if it is not part of the final chain. Section 4 would have been a
  month of reading `Simplify.lhs`.
