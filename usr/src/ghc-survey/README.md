# From nhc98 to GHC 3.02 — what we did, how, and what is still impure

This directory continues the work in [rekado's "Bootstrapping Haskell"](https://elephly.net/posts/2017-01-09-bootstrapping-haskell-part-1.html)
series: Hugs -> nhc98 -> GHC. The tree above this one already gets from the Hugs98 and nhc98 1.22 sources
to a **self-hosted nhc98** (`../build.sh`). This directory is the next stage: **use that nhc98 to build an old GHC**,
and, in parallel, **prove that a path exists from the oldest GHC to newer ones**.

Everything here was found by experiment; nothing is guessed. Where something is *not* proven, it says so.

## 0. Clean-room recipe (what a reader runs)

Everything below ran in one Debian Woody (i386) container, from the pristine nhc98 and Hugs sources, with no GHC binary:

```
build.sh hugs runtime wrappers patches preprocess script prelude hmake hmakerc compiler hsc2hs base libs link selfhost fullself
# nhc98 is now self-hosted (patched with RenameWhereShadow + LexicalRCurl; rebuilt twice: byte-identical; then Prelude,
# hmake and libraries rebuilt natively and the compiler twice more: byte-identical again)
curl -O https://downloads.haskell.org/~ghc/3.02/ghc-3.02-src.tar.gz     # sha256 d4a10cc2...ab2; put it in /usr/src
ghc302.sh unpack tools parser glue cpphs hsc libs rts cstage hello      # prints: Hello from nhc98-built GHC 3.02
```
`tools` apt-installs flex/bison from the Woody archive and installs the Happy stand-in; `parser` builds ugen and the C parser from
source; `hsc` is nhc98 compiling GHC 3.02's compiler; `libs` is `libbuild.pl`; `rts`/`cstage`/`hello` use 3.02's own runtime,
driver (perl "evil mangler") and gcc 2.95. Verified in container `nhcfresh` on 2025-12-01 (stage order matters: `posix` before `misc`).
Known remaining seeds: Woody gcc/perl/bash/flex/bison, Hugs, 3.02's shipped `ParseIface.hs`, an i386 userland on x86_64. (Happy's own
shipped `Parser.hs` is no longer used: see `../happy.sh`.)
Not yet linked in the hello test: `exts`/`concurrent`/`posix`/`misc` objects (they need their own cbits); `Regex`/`Readline` need system libs.

## 1. Where we are

| claim | status | evidence |
|---|---|---|
| nhc98 (self-hosted) compiles 146 of 156 modules of GHC 3.02's compiler (`hsc`) | **done** | `scripts/s302.sh` summary: `COMPILED 146 / BLOCKED 9 / UNDEFINED 1` (the 10 are the native-code generators, not needed for `-fvia-C`) |
| those modules link, with the C parser, into a working `hsc` | **done** | `scripts/link302.sh` -> `/tmp/hsc302`, 2.6 MB |
| that `hsc` compiles GHC's own `PrelBase.lhs` to STG-C and an interface file | **done** | 803 404-byte `PrelBase.hc`, 67 KB `PrelBase.hi` (`scripts/pb.sh`) |
| the C parser can be built from *source* (no shipped generated files) | **done** | `scripts/gen-parser.sh`; regenerated `hslexer.c`/`hsparser.tab.c` differ textually from the shipped ones (flex 2.5.4 + bison 1.25 vs the 1998 byacc output), but `hsc` produces byte-identical `PrelBase.hc` and `.hi` with either parser |
| the libraries compile with it | **done**: std 37/37, exts 13/13, concurrent 7/7, posix 9/9 when `misc` is built first (1/9 in the clean-room order: `PosixUtil` needs `misc`'s `PackedString`), misc 16/19 | `libbuild.pl`; the earlier simplifier miscompile was an nhc98 renamer bug, fixed by `patches/RenameWhereShadow.patch` — section 7 |
| 3.02 runtime system built, a Haskell program linked and run | **done** (rts, driver and `.hc`->`.o` stage built in the reference chroot with its gcc 2.7/perl 5.003; Haskell front end = nhc98-built `hsc`) | `scripts/cstage-libs.sh`, `scripts/link-hello.sh`: prints `Hello from nhc98-built GHC 3.02`; `scripts/compile-test-prog.sh`/`link-test-prog.sh`: Integer, Double, sort/nub, derived Show all correct |
| nhc98-built `hsc` output matches a reference compiler | **partly** | T12 `-ddump-simpl` matches the 2.10-built `hsc`; real programs run correctly; no full `.hc` diff yet |
| GHC 0.29 (binary) -> 2.05 and 2.10 (both built by 0.29); 2.10 -> 3.02 | **done** (with binaries, see 4) | `chain-0.29/` |
| 2.10 builds 3.02 `hsc` | **done** | `chain-0.29/build-302-with-210.sh`; the reference used to find the renamer bug |

The decision to target **3.02 and not 0.29** with nhc98 was made on evidence. 3.02: 44 of 206 modules untouched, then 130
of 144 merged modules after merging cycles and fixing a few root causes (146 of 156 in the end). 0.29: 5 of 117 after a
similar first round, with 102 blocked behind one cycle needing Haskell 1.2 library shims and Dialogue I/O; 0.29 is
Haskell 1.2 and ships its parser only as generated C. **2.x was never surveyed**: it is the same Haskell 1.3/1.4-plus-
extensions source as 3.02 (no easier for nhc98), 3.02 would still need 2.10 to build it, and 2.x has no source tarball
(git history only). The 0.29 -> 2.x -> 3.x chain is therefore only needed as a *reference* and to show a path exists;
nhc98 -> 3.02 skips it. Details: WRITEUP.md section 3.

## 2. Purity ledger (what is a seed, what is derived)

The rule we use: *deriving a file from source is fine; a prebuilt or generated artefact in the chain is not.*

| thing | kind | notes |
|---|---|---|
| Hugs98 / nhc98 1.22 sources | source | `../hugs98-plus-Sep2006`, `../nhc98-1.22` |
| gcc 2.95.4, perl, sed, flex, bison (Debian Woody i386 container) | **binary seed** | the same gap rekado had. Used to build nhc98 and the C parts. |
| Debian 1.3 "bo" userland (libc5, gcc 2.7.2.1, perl 5.003, flex 2.5.4, bison 1.25) | **binary seed** | only for the *reference* 0.29 chain and for `gen-parser.sh`; see `chain-0.29/mkbo.pl` |
| GHC 0.29 i386 binary | **binary seed** | reference chain only; not needed for nhc98 -> 3.02 |
| 3.02 `hslexer.c`, `hsparser.tab.c` (1998, byacc) | **shipped generated** | **no longer used**: regenerated by `scripts/gen-parser.sh` |
| ugen's own `lex.c`, `syntax.tab.c` | shipped generated | not used: regenerated by `gen-parser.sh` |
| `U_*.hs`, `binding.c` ... (`ugen` output) | derived | produced by `ugen` from `*.ugn` (`gen-parser.sh`) |
| `compiler/rename/ParseIface.hs` (Happy 1.5 output) | **shipped generated — STILL USED** | to do: regenerate from `ParseIface.y` with the nhc98-built Happy (`../happy.sh`; it already reads this grammar) |
| Happy 1.6 `src/Parser.hs` (Happy 1.3 output) | shipped generated | **not used**: `../happy.sh` builds Happy from the hand-written `../happy/Parser.lhs` and regenerates `Parser.hs`; the shipped file is only a reference |
| `ugenffi.h`, `ugenout.c`, `UgenEnums.hs`, rewritten `U_*.hs` | derived | `ugen2ffi.pl` reads the generated headers; nothing hand-typed |

Anything not in the table is hand-written source in the GHC tree.

## 3. Repository layout

```
depbuild.pl        unlit -> cpp -> deunbox -> compile every module of an old GHC's compiler/ with nhc98,
                   in import order, merging import cycles (Cyc_*), classifying every failure
deunbox.pl         rewrites GHC's unboxed syntax (Int#, I#, +#, (# #) ...) into Haskell 98
fixes/             per-module Perl s/// patches for 3.02 (one <Module>.pl each; RENAMES.txt = identifier renames)
fixes029/ shims029/  same for the GHC 0.29 survey (abandoned at 5/117 modules)
shims/             stand-in modules for what GHC's libraries gave (FastString, GlaExts, Word, ST, ...)
ugen2ffi.pl        rewrites ugen's generated Haskell glue from GHC `_ccall_` / ``enum'' into nhc98 foreign imports
shims/UgenUtil.hs  replacement for compiler/parser/UgenUtil.lhs (peekCString instead of Addr# primitives)
hspglue.c          prog_argc/prog_argv (GHC RTS) <- Argc/Argv (nhc98 RTS) for the C parser's hspmain()
libbuild.pl        compile lib/std with the nhc98-built hsc, in import order
scripts/           the driver scripts that were run by hand (paths are those of the build containers)
chain-0.29/        GHC 0.29 binary -> 2.05 and 2.10 (2.10 -> 3.02) in a libc5 chroot
```

## 4. The reference chain: GHC 0.29 binary -> 2.05 and 2.10  (`chain-0.29/`)

Goal: show a documented path from the oldest GHC upward, with the *real* compilers, not just nhc98's.

Facts from the GHC docs/history that decide the chain:
* 0.29 is the last Haskell 1.2 compiler; it builds from `.hc` files or with GHC/HBC, and a binary release exists.
  `downloads.haskell.org/~ghc/` only has 0.29, 3.02 and 3.03 as tarballs; **there is no 1.x release**.
* 2.05/2.10 docs: "can be compiled using 2.02, 2.07 or *the Good Old Compiler, GHC 0.29*".
* 3.02 needs GHC 2.10. `ghc/PATCHLEVEL` history: 2.10 = commit `aa9a0b5c64` (1997-12-16).
  (The tree in `/usr/src/ghc/ghc-2.03` is actually 2.05.)

What it took (all in `chain-0.29/` + `scripts/s029.sh`):
1. A libc5 userland: Debian 1.3 ("bo") packages from `archive.debian.org`, unpacked by hand into a chroot
   (`mkbo.pl`, `fixperl.pl`). The 0.29 binary is an i386 ELF linked against `/lib/ld-linux.so.1`.
2. Docker flags `--platform linux/386 --security-opt seccomp=unconfined` (default seccomp refuses the old `sigaction`).
3. A modern kernel breaks libc5's `malloc` (it needs `brk()` to return exactly the requested address and an
   unrandomised break; libc5 also clears `ADDR_NO_RANDOMIZE` via `personality(PER_LINUX)`).
   `brkfix2.c` is a ptrace wrapper that fixes both; run as `setarch i386 -R brkfix2 chroot /bo <cmd>` (`inbo`).
4. 0.29's driver is a perl script hard-coding `/local/fp/lib/ghc/0.29`; its mangler (`ghc-asm.prl`) only understands
   gcc 2.7 output and uses `$*` (removed in perl 5.30) — hence the bo chroot, not the host toolchain.
5. Happy 1.3 (from `haskell/happy` git at `1297d8b`, 1997-09-19) built by 0.29, `WithHappyHc = ghc-0.29`.
6. `build-ghc2.sh <tree>`: `configure i386-unknown-linux` (config.guess says x86_64), `-H40m` for `lib/`, `glafp-utils` first,
   then `utils driver includes`, `make boot`, `make depend` in `compiler`, `make all`. `inst.sh`: `make install` is
   incomplete (profiled libs only) so TopClosure.o, libHSrts.a and the `.hi` files are copied by hand and the driver's
   `bindir=` lines fixed.

Result: 0.29 built 2.05 and 2.10; the installed 2.10 compiled and ran `chain-0.29/H.hs` ("hello from GHC 2.10, built by GHC 0.29").
Caveats: the 2.10 driver still prints "version 2.09" (that commit did not bump the string); stage 2 (2.x rebuilding
itself) and 2.10 -> 3.02 were not run.

## 5. nhc98 -> GHC 3.02 `hsc`

Run order (see `scripts/`):
1. `gen-parser.sh` (in the bo chroot): build `ugen` from source; `ugen` the `*.ugn`; flex+bison the C parser.
2. `ugen2ffi.pl <parser dir>` -> `ffi/{U_*.hs, UgenEnums.hs, ugenffi.h, ugenout.c}`; put these with `shims/*` in one SHIMS dir.
3. `s302.sh` (`depbuild.pl compiler includes <out>`): compile all modules with nhc98.
4. `link302.sh`: compile the C parser into `libhsp.a`, link all `.o` + `libhsp.a` + `libHSbase.a` into `hsc`.
5. `pb.sh` / `libbuild.pl`: use it.

### What had to change, and why (everything is a script or a `fixes/` rule; none is a hand-edited generated file)

* **Parser glue.** ugen generates Haskell using GHC's `_ccall_ f p` and ``tbind'' enum literals. `ugen2ffi.pl` turns
  each accessor into `foreign import ccall "ugenffi.h ugn_f" c_f :: Addr -> IO (Int|Addr)` (result type read off how it is
  consumed: `rdU_long` -> Int, anything else -> pointer) and enum literals into `ugn_<name>` constants whose values come from
  the `typedef enum` in the generated headers. The C accessors are *macros* (`#define gx(p) (*Rgx(p))`) so `ugenout.c`
  holds one real function per accessor. Native `Addr#` becomes `Ptr ()`.
* **`UgenUtil`** is replaced by `shims/UgenUtil.hs` (strings via `peekCString`/`peekCStringLen`).
* **`ReadPrefix`** calls `hspmain` and reads the global `input_filename` — `fixes/ReadPrefix.pl` + `hsp_run` in `hspglue.c`.
* **`deunbox.pl` bug (important).** It rewrote *inside string literals*: `SLIT("Char#")` became `"Char"`, `"ord#"` became
  `"fromEnum"`, so the compiler's wired-in primitive names no longer matched Prelude source and `Failed to find interface
  decl for Char#` resulted. String contents are now protected. If you reuse `deunbox.pl`, keep that.
* **`SLIT(x)` macro** `(mkFastCharString# (x#))`: old `cpphs` drops the `#` after a macro argument — `fixes/HsVersions.h.pl`.
* **`Main`**: the `-dsource-stats` printer is stubbed (`fixes/Main.pl`): its local numeric-literal patterns need class
  contexts that nhc98's inference does not produce for local bindings.
* **Native code generators** (`Mach*`, `Stix*`, `AsmCodeGen`, 9 modules): not built. `-fvia-C` does not use them
  (`Main` compiles without them). Only the `MachRegs` module is "undefined names" (`OFFSET_*` from a C header).
* **nhc98 language gaps** met earlier (patches in `fixes/`, `fixes029/`): no `parse-error(t)` rule for an explicit `}`
  (patched in `nhc98-1.22/.../Lexical.hs`, see `../patches/`); no bare import of record fields or class methods
  (rewritten as `Type(field)`); monomorphism-restriction / class-context inference failures in large binding groups
  (explicit signatures added); the identifier `do` in 0.29's source; `_scc_`; record puns; the `foo#` -> `foo_hash` convention.
* **Import cycles.** GHC breaks them with `.hi-boot`; `depbuild.pl` merges each strongly-connected component into one module
  `Cyc_*` and rewrites imports (that is why you see `GenId(GenId(..))`-style names only if two runs share an output dir —
  **never run two `depbuild.pl` on the same output directory**).

### Gotchas that cost time
* A failed `cat > file` upload followed by `;` still ran the next command: two builds shared an output dir and produced
  nonsense errors. Use `&&`.
* Files created by `docker cp`/`scp` in the Woody container are root-owned: `rm` before overwriting.
* Old tools: no `sed -i`, `grep -m/-o/--include`, `ps`, `pgrep`, `free` in Woody/bo.
* Quoting through `ssh` + `docker exec` + `sh -c` mangles `$`, `\` and `&&`; write a script file and run that.

## 6. Reproducing the PrelBase test

```
sh scripts/s302.sh        # (in the Woody container) compile modules
sh scripts/link302.sh     # build libhsp.a, link /tmp/hsc302
sh scripts/pb.sh          # unlit+cpp PrelBase.lhs, run hsc on it
```
`hsc` is driven the way GHC's driver drives it: `hsc +RTS -H64M -RTS -fno-implicit-prelude -fglasgow-exts -i<dir>
-hifile=X.hi -C=X.hc ,-N < X.hs` (options starting with `,` are for the C parser). The driver also edits the
`_interface_ M 302` header to `_interface_ M <version> 302` (`ghc-iface.lprl`); `libbuild.pl` emulates just that.

## 7. The simplifier bug: an nhc98 renamer bug (solved)

Symptom: with the simplifier the nhc98-built `hsc` dropped constructor arguments (`x : []` became `\x2 -> x : x2`) and looped on
`PrelArr`. The driver *always* runs the simplifier (`@HsC_minusNoO_flags` in `driver/ghc.lprl`), so there is no way around it.

Root cause (found by building 3.02's `hsc` with the real GHC 2.10 and diffing `-ddump-occur-anal` / `-ddump-simpl-iterations`):
**nhc98's renamer (`Rename.hs`) renamed function-argument patterns after the `where` bindings were in scope**, so a `where`-bound
name captured a same-named pattern variable. Haskell 98 says the `where` scope covers only the right-hand side.
`g x = x + 1 where x = 10` segfaults in nhc98 1.22. `OccurAnal.occAnal`'s `Lam` clause has exactly this shape
(`occAnal env expr@(Lam (ValBinder binder) body) = ... where (binders, body) = collectValBinders expr`), so every constructor
unfolding template got an extra lambda.

Fixes:
* `patches/RenameWhereShadow.patch` — the real fix: `renameFun`, `renameDeclAlt`, `renameCaseAlt` rename patterns first.
  Rebuild nhc98's compiler with it (`hmake -hc=$N/script/nhc98 ... -H64M MainNhc98` in `src/compiler98`) and the 3.02 `hsc`
  works **without** any workaround. (Since re-run end to end with the patch: `bootstrap.sh all` passes, and nhc98 reaches its fixed point.)
* `fixes/OccurAnal.pl` (added in commit 53c8d76), an equivalent workaround on GHC's side, was still applied alongside the patch; removed as redundant.
* `fixes/UniqFM.pl` — `shiftR_` must floor like GHC's arithmetic shift (nhc98's `quot` truncates; `Int` is 32 bit). Fidelity fix.

Library flags: `libbuild.pl` reads `<Mod>_HC_OPTS` from the library Makefile (e.g. `PrelMain` needs `-fno-prune-tydecls`; the
reference compiler fails identically without it) and writes the C-stage flags (`-#include`, `-monly-N-regs`) to `<Mod>.cflags`.

## 7b. Running a program

In the chroot (`g029`, via `chain-0.29/inbo`), after `make` in `ghc/runtime` (`libHSrts.a`, `TopClosure.o`) and `ghc/driver`:
1. `scripts/cstage-libs.sh` — the 3.02 driver turns each `.hc` into `.o` (gcc `-O` + the evil mangler), using the `.cflags`.
2. `scripts/link-hello.sh` — compiles `lib/std/cbits/*.c`, links `Hello.o` + the std objects + cbits + `libHSrts` + `-lgmp`.
Known gaps: `misc/Regex`, `misc/Readline`, Socket need system libs; ~5 cbits files fail on `sigset_t` in `StgMacros.h` under
the old gcc; exts/concurrent/posix objects are compiled but not yet linked into a test.

## 8. Next steps, in order
1. Run nhc98's own bootstrap with `RenameWhereShadow.patch` (check nothing relied on the old behaviour).
2. Test exts/concurrent/posix programs; fix the `misc` failures and the `sigset_t` cbits.
3. Make the `.hc` -> `.o` -> link stage a single script not tied to the 2.10 chroot's driver beyond gcc/perl (the mangler).
4. Regenerate `ParseIface.hs` from `ParseIface.y` with the nhc98-built Happy (`../happy.sh` builds it from source; remove the last shipped generated input).
5. Compare against the reference: diff `.hc` from the nhc98-built and 2.10-built `hsc` across the libraries.
6. Use that 3.02 to build 3.02 itself (fixed point), then 3.03 and later.
7. Close the seed gaps: flex/bison/gcc/perl from source; i386 on x86_64.
