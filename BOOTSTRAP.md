# Bootstrapping GHC 4.02 from Hugs: copy-and-paste guide

You start with a Linux x86 machine, this repository and the internet. You end with a working nhc98, then a
working GHC 3.02 (compiled by that nhc98), then a working GHC 4.02 (compiled by that 3.02). No GHC binary is
involved at any point. Every command below is run exactly as written in a clean room (`woodyclean`) by the person
who wrote this guide; the "you should see" blocks are copied from that run.

Background and the story of the bugs: [`usr/src/ghc-survey/WRITEUP.md`](usr/src/ghc-survey/WRITEUP.md).

Every block starts with a prompt that says where to type it:

* `host$` is your own Linux machine.
* `woody#` is inside the Debian Woody root (a 2002 userland: old tools, see "Woody quirks" at the end).

## 0. What you need

* A Linux **x86_64** host with IA32 emulation (any ordinary distribution kernel), root access, about 5 GB of
  disk (the root and all build trees measured well under 2 GB), 4 GB of RAM (the GHC 4.02 libraries need about 2 GB per
  compile), and about 1.5 hours (87 minutes measured on a 12-core server; one core is slower but the work is mostly serial).
  `bootstrap.sh` prints a warning if the root has under 2 GB. arm64 and Apple Silicon hosts would have to run
  Woody under QEMU user-mode emulation: untested, and much slower.
* `git`, `curl`, `tar`, and either `debootstrap` or Docker.
* Not under `/tmp` on many systems: the Woody root must live on a filesystem that is not mounted `nodev` or
  `noexec` (debootstrap refuses otherwise). `/var/tmp` or your home directory are fine.

What is *not* built from source, honestly (the "seeds"):

| Seed | Why it is acceptable here |
|---|---|
| Debian Woody (3.0) i386 userland: gcc 2.95, perl 5.6, bash 2.05, binutils, flex, bison, make | distribution packages from `archive.debian.org`, not bootstrapped from nothing; replacing them (live-bootstrap style) is out of scope |
| Debian potato `gcc272` 2.7.2.3 (`.deb`) | GHC 3.x/4.x's C output only works with gcc 2.7 (see Troubleshooting); building it from source is a planned follow-up |
| Hugs98 (Sep 2006), built from C source | the interpreter that starts nhc98. Its `parser.c` is regenerated with bison; the `configure` scripts shipped in the tarballs are autoconf output |
| GHC 3.02's shipped `compiler/rename/ParseIface.hs` | Happy output; 3.02 has no Happy available. 4.02 does not ship it: there we build Happy 1.6 ourselves |
| Happy 1.6's `src/Parser.hs` | Happy-generated, as Happy's own parser has always been |

Everything else that ships *generated or compiled* inside a source tarball is deleted by a `scrub` stage before
anything is built: 1101 `.hc` files and 131 `.o`/`.a` files in nhc98 and Hugs' `parser.c`, the lexer and parser
C files in GHC 3.02 and 4.02.

## The short way: Docker

If you have Docker on an x86_64 Linux host (or Docker Desktop on an Intel Mac or PC), the repository's `Dockerfile`
does sections 1 and 2 for you. It runs `fetch-sources.sh`, so every input is hash-checked. It then debootstraps
Woody from `archive.debian.org`, without `--privileged`, and copies the scripts and inputs into `/usr/src`. The image
contains no Haskell binary. The compilers are built when you run `bootstrap.sh`:

```
host$ git clone https://github.com/jamonation/nhc98-on-hugs && cd nhc98-on-hugs
host$ docker build -t nhc98-on-hugs .                          # about 2 minutes
host$ docker run -it --name woody nhc98-on-hugs bash bootstrap.sh all  # about 90 minutes
```

You should see, among the stage lines:

```
PASS scrubbed: no shipped compiled code left; Hugs parser.c regenerated; hugs evaluates 1+1
PASS nhc98: nhc98comp is a fixpoint (stage 1 = stage 2, md5 b71f17022e2422dc48109af003f79bc5); rebuilt with native libraries, stage 3 = stage 4 (md5 934ba6f598a820ab13c0da060cda5ba9); Hugs-built stage 0 differs in 3 bytes
PASS ghc302: install program, GC-heavy program (gcc 2.7)
PASS ghc402: GHC 4.02 compiles and runs a program
```

To watch progress from another shell, use
`docker exec woody tail -f /usr/src/logs/timings`. If a stage fails, `docker start -ai woody` reruns `bootstrap.sh all`
in the same container, and the finished stages are skipped. For a shell in the finished root, run
`docker commit woody nhc98-on-hugs:done && docker run -it --rm nhc98-on-hugs:done`. To bake the compilers into a
local image in one step, run `docker build --target built -t nhc98-on-hugs:built .`.

The rest of this guide does the same thing by hand, one step at a time.

## 1. Get the sources

`fetch-sources.sh` downloads the six inputs, builds `happy-1.6.tar.gz` from a pinned git tree, checks every
hash against `usr/src/SHA256SUMS` and `usr/src/MD5SUMS`, and proves that the repository's unpacked nhc98 and Hugs
trees are identical to their tarballs.

```
host$ git clone https://github.com/jamonation/nhc98-on-hugs && cd nhc98-on-hugs
host$ bash usr/src/fetch-sources.sh ~/nhc-src
```

You should see:

```
fetch ghc-3.02-src.tar.gz
fetch ghc-4.02-src.tar.gz
fetch gcc272.deb
fetch hugs98-plus-Sep2006.tar.gz
fetch nhc98src-1.22.tar.gz
build happy-1.6.tar.gz from git d6cc549548f30a0f4100d0041dc75fc48d7f6d1e
== hashes
ghc-3.02-src.tar.gz: OK
ghc-4.02-src.tar.gz: OK
gcc272.deb: OK
hugs98-plus-Sep2006.tar.gz: OK
nhc98src-1.22.tar.gz: OK
(the same five again, for MD5SUMS)
== repo trees are pristine
OK: all inputs fetched into /home/you/nhc-src and the repo trees match the tarballs
```

## 2. Make the Woody root

Pick **one** of the two routes. Both end with a shell inside the root, in `/usr/src`.

### Route A: chroot (the host has `debootstrap`)

```
host$ sudo bash usr/src/mkroot.sh /srv/woody ~/nhc-src
host$ sudo mount -t proc proc /srv/woody/proc
host$ sudo chroot /srv/woody /bin/bash
woody# cd /usr/src && ls
```

### Route B: Docker (no debootstrap on the host)

The `Dockerfile` makes the same root as `mkroot.sh`. It repeats section 1's fetch and hash checks inside the build,
so it doesn't use `~/nhc-src`.

```
host$ docker build -t nhc98-on-hugs .
host$ docker run -it --name woody nhc98-on-hugs
woody# cd /usr/src && ls
```

(`mkroot.sh` also runs inside a privileged Debian container, if you'd rather have the root as a directory on the
host. See the comment at the top of the script.)

You should see, in `/usr/src`:

```
MD5SUMS               ghc-3.02-src.tar.gz   happy-1.6.tar.gz            nhc98-1.22
SHA256SUMS            ghc-4.02-src.tar.gz   hugs98-plus-Sep2006         nhc98src-1.22.tar.gz
bootstrap.sh          ghc-survey            hugs98-plus-Sep2006.tar.gz  patches
build.sh              ghc302.sh             mkroot.sh                   tools
fetch-sources.sh      ghc402.sh             verify.sh
gcc272.deb
```

If `mkroot.sh` says `this host cannot run i386 binaries`, your kernel has no IA32 emulation (or the host is not x86):
see Troubleshooting.

## Part A: Hugs to GHC 3.02

### A1. The one-liner

```
woody# cd /usr/src
woody# bash bootstrap.sh nhc98 && bash bootstrap.sh ghc302
```

This runs every stage below in order. Each stage writes `/usr/src/logs/<script>.<stage>.log`; on success it
touches `/usr/src/stamps/<script>.<stage>` and records its seconds in `/usr/src/logs/timings`. A stage with a
stamp is skipped, so after any failure you fix the cause and type the same line again. Each part ends with a check
(`verify.sh`): you should see `PASS nhc98: ...` and then `PASS ghc302: ...`.

```
inputs: md5 ok
[build scrub] done in 1s
[build hugs] done in 72s
PASS scrubbed: no shipped compiled code left; Hugs parser.c regenerated; hugs evaluates 1+1
[build runtime] done in 2s
  ...
[build prelude] done in 2053s
[build hmake] done in 100s
[build compiler] done in 677s
[build base] done in 324s
[build selfhost] done in 270s
[build fullself] done in 581s
PASS nhc98: nhc98comp is a fixpoint (stage 1 = stage 2, md5 b71f17022e2422dc48109af003f79bc5); rebuilt with native libraries, stage 3 = stage 4 (md5 934ba6f598a820ab13c0da060cda5ba9); Hugs-built stage 0 differs in 3 bytes
...
[ghc302 hsc] done in 342s
[ghc302 libs] done in 245s
  ...
NOTE ghc302: canary program built with gcc version 2.95.4 20011002 (Debian prerelease) printed: 500000
PASS ghc302: install program, GC-heavy program (gcc 2.7)
```

Measured on a 12-core x86_64 server (32 GB RAM) in a Docker container: **nhc98 about 59 minutes** (the Prelude, compiled by
Hugs-interpreted nhc98, is 34 of them), **GHC 3.02 about 10 minutes**, GHC 4.02 about 18 minutes (below).
Part A and B together: 87 minutes (`bootstrap.sh all`).

(The `NOTE` line is informational. The old gcc 2.95 bug lives in the runtime and library objects built with it; a program
module compiled with 2.95 against our gcc-2.7-built runtime still runs, so the canary cannot catch it.
What the GC-heavy program does catch is a broken 2.7-built runtime.)

To watch from a second shell: `tail -f /usr/src/logs/timings`.

### A2. The same thing, stage by stage

Use this to understand what happens, or to rerun one stage. Each command is what `bootstrap.sh` runs for that stage
(`bash build.sh STAGE` writes to your terminal instead of a log). Stages of one script must run in this order.

**nhc98 (`build.sh`)**

```
woody# bash build.sh scrub
```
`scrub`: deletes everything compiled that ships in the tarballs: nhc98's 1101 `.hc` files (the compiler, Prelude and
libraries as bytecode-in-C: keeping them would mean building nhc98 from its own binary, with Hugs never involved), its
`.o`/`.a` files, and Hugs' generated `parser.c`.

```
woody# bash build.sh hugs
woody# bash verify.sh scrubbed
```
`hugs`: patches Hugs' compile-time limits (`patches/hugs-bigger-limits.patch`: it must interpret a whole compiler),
builds and installs it, and regenerates `parser.c` with Woody's `bison -y`. `verify.sh scrubbed` proves no shipped
compiled file survived and `hugs` works.

```
woody# bash build.sh runtime wrappers patches
```
`runtime` configures nhc98 and builds its C runtime (without `-m32`: gcc 2.95 does not know it). `wrappers` writes
`hugs-nhc`, `hugs-cpphs` and `hugs-greencard`: scripts that run nhc98's compiler, cpphs and GreenCard *interpreted
by Hugs*. `patches` applies five patches to nhc98 itself, including `LexicalRCurl` and `RenameWhereShadow` (an nhc98
renamer bug that later miscompiled GHC's simplifier). Rerunning it prints `already applied: ...`.

```
woody# bash build.sh preprocess script
```
`preprocess` runs GreenCard, `GcodeLowC` and the `filepath` sources through cpphs once, in place. `script` points
nhc98's driver script at the Hugs-based helpers.

```
woody# bash build.sh prelude
```
`prelude`: the slow one (hours). nhc98's compiler, interpreted by Hugs, compiles nhc98's own Prelude to native code.

```
woody# bash build.sh hmake hmakerc compiler
```
`hmake` builds the build tool with that Prelude; `hmakerc` configures it; `compiler` compiles nhc98's compiler
with itself, still interpreted by Hugs (its final link fails until the libraries exist: expected).

```
woody# bash build.sh hsc2hs base libs link
```
`hsc2hs` is run under Hugs (a compiled one needs `base`, and `base` needs it). `base` and `libs` build the libraries;
`link` produces the first native `nhc98comp`.

```
woody# bash build.sh selfhost fullself
woody# bash verify.sh nhc98
```
`selfhost` rebuilds the compiler twice with a native `nhc98comp` (no Hugs): stage 1 is built by the compiler `link`
produced, stage 2 by stage 1, and the two must be byte-identical (a fixpoint). The Hugs-built compiler differs from
both in exactly 3 bytes, the default heap size embedded by the stock build flags, which Hugs cannot take; the stage
reports that number.

`fullself` removes what is left of Hugs' work. It rebuilds the Prelude, `hmake` and the four libraries with the
native compiler (keeping the hand-written `src/prelude/Main.hi`), and compares every new object with the Hugs-built
one by content: code, data, relocations and symbols. Expect `Prelude: 761 objects, 739 identical, 22 differ only in an
embedded source path, 0 other`, and every `hmake` and library object identical. (`hugs-nhc` passes absolute file
names, and nhc98 puts the file name into pattern-match error messages.) Then it builds stage 3 with stage 2 against
the native libraries, and stage 4 with stage 3. The two must be byte-identical. Only `hsc2hs`, a preprocessor that
Hugs runs over two `base` modules, still involves Hugs. `verify.sh nhc98` repeats both comparisons.

You should see:

```
PASS nhc98: nhc98comp is a fixpoint (stage 1 = stage 2, md5 b71f17022e2422dc48109af003f79bc5); rebuilt with native libraries, stage 3 = stage 4 (md5 934ba6f598a820ab13c0da060cda5ba9); Hugs-built stage 0 differs in 3 bytes
```

**GHC 3.02 (`ghc302.sh`)**

```
woody# bash ghc302.sh gcc27 unpack scrub
```
`gcc27` installs potato's gcc 2.7.2.3 next to gcc 2.95, behind a `gcc` shim in `/opt/gcc27bin`; only the stages
that compile what GHC's driver produces put that directory first in `PATH`. `unpack` extracts GHC 3.02 (and refuses
to run over an existing tree). `scrub` deletes the lexer and parser C files that ship in the tarball.

```
woody# bash ghc302.sh tools parser glue
```
`tools` installs a stand-in `happy` (GHC's `configure` insists on one) and checks for flex and bison. `parser` builds
`ugen`, the C lexer and the C parser from their flex/bison sources. `glue` turns ugen's output (which uses GHC's
`_ccall_`) into nhc98 foreign imports with `ugen2ffi.pl` and adds the shims in `ghc-survey/shims/`.

```
woody# bash ghc302.sh cpphs hsc
```
`cpphs` builds a native cpphs. `hsc` compiles GHC 3.02's compiler (`hsc`) **with nhc98**: `depbuild.pl` preprocesses
every module (`deunbox.pl` rewrites GHC's unboxed `Int#` syntax into Haskell 98; `fixes/<Module>.pl` are small perl
`s///` patches for nhc98 language gaps), merges import cycles into one module each, and compiles them in order.
(Long: about an hour.)

```
woody# bash ghc302.sh libs rts cstage
```
`libs` compiles GHC's libraries to `.hc` with that `hsc`. `rts` builds the runtime system and the perl driver
(gcc 2.7). `cstage` turns every `.hc` into an object with the driver's gcc and perl "evil mangler".
(`FAIL Readline` and `FAIL Regex` are expected: they need system libraries.)

```
woody# bash ghc302.sh install hello
woody# bash verify.sh ghc302
```
`install` makes the in-tree 3.02 usable (`ghc -o t Main.hs`) and runs a first program. `hello` links Hello by hand.
`verify.sh ghc302` compiles three programs with the driver, including one that exercises the garbage collector.

You should see:

```
NOTE ghc302: canary program built with gcc version 2.95.4 20011002 (Debian prerelease) printed: 500000
PASS ghc302: install program, GC-heavy program (gcc 2.7)
```

## Part B: GHC 3.02 to GHC 4.02

### B1. The one-liner

```
woody# cd /usr/src
woody# bash bootstrap.sh ghc402
```

You should see `PASS ghc402: ...`.

```
[ghc402 unpack] done in 0s
[ghc402 scrub] done in 0s
[ghc402 config] done in 2s
[ghc402 happy] done in 50s
[ghc402 compiler] done in 943s
[ghc402 rts] done in 3s
[ghc402 libs] done in 61s
[ghc402 hello] done in 0s
PASS ghc402: GHC 4.02 compiles and runs a program
```

Part B took about 18 minutes (the 4.02 compiler, built by our 3.02, is 16 of them).

(`bash bootstrap.sh all` runs Part A and Part B in one go.)

### B2. The same thing, stage by stage

```
woody# bash ghc402.sh unpack scrub config
```
`unpack` extracts GHC 4.02 and Happy 1.6 (refusing an existing tree). `scrub` deletes ugen's pre-generated lexer and
parser (the ugen Makefile regenerates them) and lists the six `ghc/rts/*.hc` files it keeps: in 4.x they are
hand-written C-- with STG macros, not compiler output. `config` configures 4.02 for i386 with our 3.02 as its compiler.
It also installs two shims in `/usr/local/bin`: a `uname` that answers `i686` (the kernel is x86_64, the userland is
i386, and `config.guess` believes `uname -m`) and a `ghc` that drops `-Rghc-timing` (our nhc98-built `hsc` cannot
write the statistics file the flag asks for). It makes the `cpp` symlink gcc 2.95 needs.

```
woody# bash ghc402.sh happy
```
`happy`: 4.02 does not ship its Haskell interface-file parser, it generates it with Happy. This builds Happy 1.6
(git commit `d6cc549`, 1998) with our 3.02 and installs a wrapper that gives it the large heap and stack it needs
when compiled without `-O`.

```
woody# bash ghc402.sh compiler rts libs
```
`compiler` builds 4.02's `hsc` with our 3.02; `rts` builds its runtime; `libs` compiles all 4.02 libraries with the new
`hsc`, `-H300m` per module (so 2 GB of RAM). `PosixTTY` runs out of heap and is not needed.

```
woody# bash ghc402.sh hello
woody# bash verify.sh ghc402
```
`hello` compiles and runs a program with the 4.02 driver. You should see:

```
Hello from GHC 4.02, built by GHC 3.02, built by nhc98
([1,3,3,5,9],[A,B 3])
(15511210043330985984000000,705082704)
PASS ghc402: GHC 4.02 compiles and runs a program
```

(`705082704` is `sum [1..100000]` in 32-bit `Int`.) That is the end of the chain.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `this host cannot run i386 binaries` | arm64, or an x86_64 kernel without IA32 emulation | use an x86_64 host (kernel option `IA32_EMULATION`; on some distros boot with `ia32_emulation=1`) |
| debootstrap: `target mounted with noexec or nodev` | `ROOT` is under `/tmp` (tmpfs) | choose a directory on a normal filesystem |
| `Heap exhausted; while trying to allocate 64957128 bytes in a 8000000-byte heap` from a GHC 3/4 program | gcc 2.95 compiled GHC's C output (its mangler was written for gcc 2.7) | gcc 2.7 must come first in `PATH`: `export PATH=/opt/gcc27bin:$PATH` (the stage scripts do this themselves) |
| `Could not find valid interface file`, or dozens of "identifier not defined", after a rerun | stale `.hi` files from the failed run | `build.sh` base/libs/selfhost delete theirs. For the GHC stages: delete the stage's output tree (`rm -rf /usr/src/ghc302-build` and the stamps `ghc302.*`) and restart that script |
| `Insufficient heap memory` from `hmake` or `nhc98comp` | the default 400 KB heap | pass `+RTS -H64M -K8M -RTS` (the scripts already do) |
| `Exec format error` inside the root | the host kernel cannot run i386 | see the first row |
| `cpphs could not resolve an #include` | a cpphs wrapper ran on a copy of the file | rerun `build.sh` `wrappers` and `preprocess` from a fresh tree: `preprocess` edits files in place |
| `ghc302.sh unpack` says `rm -rf /usr/src/ghc302-build first` | a tree from an earlier run exists | do as it says, and delete `stamps/ghc302.*` if you want `bootstrap.sh` to redo the stages |
| `make: ... /lib/ix86-Linux/config: No such file` in a 3.02 stage | the 4.02 `uname` shim is in `/usr/local/bin` and nhc98 now thinks it is `ix86` | only after a 4.02 run: `rm /usr/local/bin/uname` before rerunning 3.02 stages |
| `WARNING: GHC 4.02's libraries need ~2 GB` | little RAM | add swap or RAM; with too little, `compiler`/`libs` die with `out of memory` |
| a stage failed | | `bootstrap.sh` prints the log's last 20 lines. Fix the cause, run the same `bash bootstrap.sh PART` again: stamped stages are skipped |
| `mv: cannot overwrite directory ../hugsdir/programs/cpphs` while building Hugs | Hugs' own packaging step is not rerunnable over a finished tree | `build.sh hugs` now starts with `make distclean`; just rerun the stage |
| `Hunk #1 FAILED` from `build.sh patches` | you ran `patches` again *after* `preprocess` rewrote a patched file in place | do not rerun it by hand; `bootstrap.sh` skips stamped stages. To redo from the start, use a fresh root |
| `FAIL: stage 1 and stage 2 differ` from `selfhost` | the native compiler is not a fixpoint: a real bug, or a changed source between the two rounds | keep `/usr/src/logs/build.selfhost.log` and compare `nhc98comp.stage1` with `nhc98comp` (`cmp -l`) |
| `DIFFERS: ...` or `FAIL: stage 3 and stage 4 differ` from `fullself` | an object compiled by the native nhc98 is not the one Hugs-interpreted nhc98 produced, or the all-native compiler is not a fixpoint | keep `/usr/src/logs/build.fullself.log`; the Hugs-built objects are kept in `/usr/src/nhc98-1.22/hugs-built` for `objdump -s -r` comparison |
| `hsc missing after make ...; retry 1` in the ghc402 log | our nhc98-built 3.02 `hsc` occasionally crashes on one module (`Trying to get tag from unevaluated node`, `Ix.Int.index: Index out of range`), about one full 4.02 compiler build in five, a different module each time | none: `ghc402.sh compiler` reruns `make` up to three times; the crashed modules are listed in `/usr/src/logs/c402.retries.log` |
| `FAIL PosixTTY`, `FAIL Readline`, `FAIL Regex` in the logs | expected: they need system libraries or more heap than the build gives them; the chain does not use them | none |

## Woody quirks for people editing the scripts

Everything that runs inside the root must work with Woody's tools:

* bash 2.05: no `arr+=(x)`, no `[[ =~ ]]`, no `set -o pipefail`, no `${v,,}`, no `mapfile`.
* GNU sed 3.02 has no `-i` (use the `sedi` helper in `build.sh`); grep 2.4 has no `-o` or `--include`; find 4.1 has no
  `-delete`; tar 1.13 has no `--strip-components`; there is no `timeout`, `sha256sum`, `file` or `ps`. `md5sum` exists.
* Hugs searches the current directory, so `hugs-nhc` and `hugs-cpphs` run from `/` when building libraries (relative paths made
  absolute), but not for the prelude build, whose Makefiles pass relative `-P` and `-o` paths.
* Quoting through `ssh`, `docker exec` and `sh -c` mangles `$`, `\` and `&&`: write a script file and run that.
* Run `bash usr/src/tools/woody-lint.sh FILE...` (on the host) before committing a script that runs in the root. It
  prints `FILE:LINE: <construct>` and exits 1 for each non-Woody construct. Add `# woody-lint: host` to a line that
  only ever runs on the host.
