# Clean-room bootstrap (Hugs → nhc98 → GHC 3.02 → GHC 4.02): implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A person with a Linux x86 host and this repository can paste the commands from one document and end up with nhc98, then a working GHC 3.02, then a working GHC 4.02. Nothing comes from our hand-built containers, and every script stage is used exactly as committed.

**Architecture:** Three layers.
1. **Host scripts (modern Linux, root):** fetch and hash-check the sources (`fetch-sources.sh`), then build a Debian Woody i386 root filesystem with this repo's `usr/src` copied in (`mkroot.sh`).
2. **Inside Woody:** the three existing stage scripts (`build.sh`, `ghc302.sh`, `ghc402.sh`), plus a resumable driver (`bootstrap.sh`) and a milestone checker (`verify.sh`).
3. **Docs:** `BOOTSTRAP.md` holds the human copy-paste version of the same steps, in two parts: (A) Hugs to GHC 3.02, (B) GHC 3.02 to GHC 4.02.

The plan is proven by one end-to-end run in a brand-new root on 10.0.1.1 that follows `BOOTSTRAP.md` literally.

**Tech Stack:** bash 2.05 / perl 5.6.1 / gcc 2.95.4 + gcc 2.7.2.3 / Hugs98 Sep2006 / nhc98 1.22 (Woody), debootstrap + Docker on the host.

**Spec:** the user's request, 2026-12-01: *"reproduce what we've done in a clean tree, starting from scratch with hugs+nhc98, with copy and paste commands, woody syntax aware, etc. for humans. we need a script that can take us from interpreted hugs/nhc98, hc removals, perl patches etc. etc. all the way to a working 3.x ghc. then we need instructions for humans and script to bootstrap to 4.x."* Background is in `usr/src/ghc-survey/WRITEUP.md` and `usr/src/ghc-survey/README.md`.

## Global Constraints

- Everything that runs inside the root must work with Woody's tools. That means: bash 2.05 (no `arr+=()`, no `[[ =~ ]]`, no `pipefail`, no `${v,,}`, no `mapfile`), GNU sed 3.02 (no `-i`), grep 2.4 (no `-o`, no `--include`), find 4.1 (no `-delete`), tar 1.13 (no `--strip-components`), and no `timeout`, `sha256sum`, `file` or `ps`. `md5sum` is available.
- Host-side scripts (`fetch-sources.sh`, `mkroot.sh`, `tools/woody-lint.sh`) may use a modern bash and coreutils. Mark them `# runs on the HOST` on line 2.
- Generated files and compiled code that ship inside source tarballs count as binaries (bootstrappable.org). Every one of them is deleted by a `scrub` stage, or listed as a named seed.
- Today's seeds are the Woody archive, potato `gcc272`, Hugs Sep2006, 3.02's shipped `ParseIface.hs`, and Happy 1.6's `Parser.hs`. Tasks B1 and B2 remove `ParseIface.hs` and `gcc272`. Nothing else generated or prebuilt may be used.
- Pinned inputs:

  | Input | Pin |
  |---|---|
  | `ghc-3.02-src.tar.gz` | sha256 `d4a10cc20e209f6cf63b744c5e4706666f89b7102708c206045a042b4b1f4ab2`, md5 `badddf101004fddb70ee88045e4e3a4f` |
  | `ghc-4.02-src.tar.gz` | sha256 `29e354915e5e723966cf2366fe1b16468692dc6d684a5f707a5f319a81cdfd95`, md5 `b3ff9ad45b25e9f4a13a9d5119c481af` |
  | `gcc272.deb` | `gcc272_2.7.2.3-15.deb` from archive.debian.org potato, md5 `cb0068b1ba5ac10cafd73e1e72a5596a` |
  | Happy 1.6 | git commit `d6cc549` of github.com/haskell/happy, verified by tree id rather than tarball hash |

- Inside the root, sources live in `/usr/src`, logs in `/usr/src/logs`, and stage stamps in `/usr/src/stamps`.
- Commit at the end of each task (the user has asked for progress to be committed).

## Review Focus

1. **Re-running after a failure.** A human reruns a stage that died halfway. It must either redo that stage cleanly or say what to delete. It must never fail later on stale `.hi` files or patches applied twice. Tests are in Task 5.
2. **A host that cannot run i386 binaries** (arm64, or a kernel without IA32 emulation). `mkroot.sh` must stop with one clear sentence and not end in a chroot "Exec format error". Test is in Task 6.
3. **Too little memory.** The 4.02 libraries need `-H300m` per compile. With under 2 GB, `bootstrap.sh` must warn before starting. Test is in Task 5.
4. **Pasting a block into the wrong shell** (host vs Woody). Every block in BOOTSTRAP.md carries a `host$` or `woody#` prompt and the blocks stay short. Checked by review in Task 7.
5. **The gcc 2.95 / 2.7 mix.** nhc98 and the C parser are built with 2.95. Everything the 3.02/4.02 driver compiles uses 2.7. A wrong `PATH` reproduces the "Heap exhausted … 64 MB" GC bug. `verify.sh ghc302` includes a GC-heavy program. Tests are in Tasks 3 and 4.

---

## File map

| File | Status | Responsibility |
|---|---|---|
| `usr/src/fetch-sources.sh` | create | HOST: download all inputs into a directory, check them against the hash files, and build `happy-1.6.tar.gz` from git |
| `usr/src/SHA256SUMS`, `usr/src/MD5SUMS` | create | hashes for the host and for Woody |
| `usr/src/mkroot.sh` | create | HOST: debootstrap Woody i386 into `$ROOT`, set the archive sources, install packages, copy in `usr/src` and the downloads; optional `--docker-import NAME` |
| `usr/src/tools/woody-lint.sh` | create | HOST: fail on non-Woody shell syntax in scripts that run inside the root |
| `usr/src/bootstrap.sh` | create | WOODY: run all stages in order with stamps, logs and timings; `bootstrap.sh nhc98\|ghc302\|ghc402\|all` |
| `usr/src/verify.sh` | create | WOODY: milestone checks with exact expected output; `verify.sh nhc98\|ghc302\|ghc402` |
| `usr/src/build.sh` | modify | idempotent `patches` and `hugs` stages; fixpoint check that fails loudly |
| `usr/src/ghc302.sh` | modify | gcc 2.7 only where the GHC driver compiles C; new `scrub` stage; `tools` no longer runs apt |
| `usr/src/ghc402.sh` | modify | `cpp` symlink; `scrub` stage for ugen's shipped generated files; idempotent `unpack` |
| `BOOTSTRAP.md` | create | the human guide (part A: to 3.02, part B: to 4.02) |
| `README.md`, `usr/src/ghc-survey/WRITEUP.md` §9 | modify | point to `BOOTSTRAP.md` |

---

### Task 1: Pinned sources (`fetch-sources.sh`, hash files)

**Files:**
- Create: `usr/src/fetch-sources.sh`, `usr/src/SHA256SUMS`, `usr/src/MD5SUMS`

**Interfaces:**
- Produces: `fetch-sources.sh DIR` writes `DIR/{ghc-3.02-src.tar.gz, ghc-4.02-src.tar.gz, happy-1.6.tar.gz, gcc272.deb, hugs98-plus-Sep2006.tar.gz, nhc98src-1.22.tar.gz}`. It exits 0 only if every hash matches. Task 6 consumes `DIR`.

- [ ] **Step 1: Write the expected hashes first.** `SHA256SUMS` and `MD5SUMS` use `sha256sum -c` / `md5sum -c` format. Use the values from Global Constraints. For `gcc272.deb`, `hugs98-plus-Sep2006.tar.gz` and `nhc98src-1.22.tar.gz`, compute the sha256 from a first download and record it. Happy has no line in these files.
- [ ] **Step 2: Run `sha256sum -c usr/src/SHA256SUMS` in an empty directory.** Expected: every line fails with "No such file".
- [ ] **Step 3: Implement `fetch-sources.sh DIR`.**
  - Sources: the GHC tarballs come from `https://downloads.haskell.org/~ghc/<v>/`. `gcc272.deb` comes from `http://archive.debian.org/debian/dists/potato/main/binary-i386/devel/gcc272_2.7.2.3-15.deb`. Hugs and nhc98 come from the URLs in README.md.
  - Happy: `git clone` → `git -C happy rev-parse d6cc549^{tree}` must equal a pinned tree id. Record that id in the script. Then `git archive --format=tar d6cc549 | gzip -n > happy-1.6.tar.gz`, with no prefix: `ghc402.sh unpack` extracts it inside `happy/`.
  - Finish with `sha256sum -c`.
- [ ] **Step 4: Prove the repo's unpacked trees are pristine.** The script unpacks the Hugs and nhc98 tarballs into a temp directory and runs `diff -r` against `usr/src/hugs98-plus-Sep2006` and `usr/src/nhc98-1.22`. Expected: no differences, because `build.sh` applies all patches at run time. If something differs, fix the repo tree, not the check.
- [ ] **Step 5: Run `bash usr/src/fetch-sources.sh /tmp/src`.** Expected: every hash says `OK` and the diff is empty.
- [ ] **Step 6: Commit** (`fetch-sources.sh: pinned, hash-checked inputs`).

### Task 2: Woody syntax lint (`tools/woody-lint.sh`)

**Files:**
- Create: `usr/src/tools/woody-lint.sh`
- Modify: whatever it flags in `build.sh`, `ghc302.sh`, `ghc402.sh` and `ghc-survey/scripts/*.sh`

**Interfaces:**
- Produces: `woody-lint.sh FILE...` prints `FILE:LINE: <construct>` for each hit and exits 1 if there are any. Tasks 3–7 run it as their syntax test.

- [ ] **Step 1: Write a fixture `usr/src/tools/woody-lint.bad.sh`.** One line per forbidden construct from Global Constraints: `a+=(x)`, `[[ $x =~ y ]]`, `set -o pipefail`, `${v,,}`, `mapfile`, `sed -i`, `grep -o`, `grep --include`, `find . -delete`, `tar --strip-components`, `timeout 5`, `sha256sum`.
- [ ] **Step 2: Run `woody-lint.sh tools/woody-lint.bad.sh`.** Expected: exit 1 with one hit per fixture line (12 hits). Comment lines are ignored.
- [ ] **Step 3: Run it over the in-root scripts:** `woody-lint.sh build.sh ghc302.sh ghc402.sh ghc-survey/scripts/*.sh`. Fix real hits. If something is safe because it runs on the host, add `# woody-lint: host` on that line, and the lint skips it.
- [ ] **Step 4: Run it again.** Expected: exit 0. Also run `bash -n` on each script: exit 0.
- [ ] **Step 5: Commit.**

### Task 2b: `build.sh scrub`: remove nhc98's shipped compiled code, regenerate Hugs' parser

This is the most important bootstrappability fix. `nhc98src-1.22.tar.gz` ships **1101 `.hc` files**: nhc98's bytecode-in-C for the compiler, Prelude, libraries, hmake, cpphs, greencard and hsc2hs. Building from those would be building nhc98 from its own binary, with Hugs never involved. The clean room (`nhcfresh`) deleted them by hand when it was set up, and no script does it. The tarball also ships `src/libraries/Cabal/dist/build/**/*.o`, and Hugs ships `src/parser.c` (generated by bison from `parser.y`).

**Files:**
- Modify: `usr/src/build.sh` (new `stage_scrub`, which runs first; `stage_hugs` regenerates `parser.c`)

**Interfaces:**
- Produces: the `build.sh` stage list `scrub hugs runtime wrappers patches preprocess script prelude hmake hmakerc compiler hsc2hs base libs link selfhost`. Task 5's `bootstrap.sh nhc98` runs it.

- [ ] **Step 1: Write the test, `verify.sh scrubbed`.**
  - In `nhc98-1.22`, `find \( -name '*.hc' -o -name '*.o' -o -name '*.a' -o -name '*.so' \) ! -newer $SRC/stamps/build.scrub` must find nothing. Only files created after the scrub are allowed.
  - `hugs98-plus-Sep2006/src/parser.c` must be newer than the scrub stamp.
- [ ] **Step 2: Run it on a freshly unpacked tree.** Expected: FAIL listing 1101 `.hc` files.
- [ ] **Step 3: Implement `stage_scrub`.**
  - Run `find $NHCDIR \( -name '*.hc' -o -name '*.o' -o -name '*.a' -o -name '*.so' \) -exec rm -f {} \;` and `rm -rf $NHCDIR/src/libraries/Cabal/dist`, then `rm -f $HUGSSRC/src/parser.c`.
  - Print the counts that were removed.
  - Check that Hugs' Makefile regenerates `parser.c` with Woody's `bison -y`. If `configure` does not find yacc, pass `YACC="bison -y"`.
- [ ] **Step 4: Run `build.sh scrub hugs`, then `verify.sh scrubbed`.** Expected: PASS, and `hugs -98` starts and evaluates `1+1`.
- [ ] **Step 5: Commit.**

### Task 3: `ghc302.sh`: scope gcc 2.7, scrub generated files, no network

**Files:**
- Modify: `usr/src/ghc302.sh`

**Interfaces:**
- Consumes: `/usr/src/gcc272.deb` (Task 6 puts it there).
- Produces: stage list `gcc27 unpack scrub tools parser glue cpphs hsc libs rts cstage install hello`. Task 5 runs exactly this list.
- Produces: the shell function `use_gcc27()`, which prepends `/opt/gcc27bin` to `PATH`.

- [ ] **Step 1: Remove the global `export PATH=/opt/gcc27bin:…`.** Add `use_gcc27()` and call it first thing in `stage_rts`, `stage_cstage`, `stage_install` and `stage_hello`. `stage_hsc` and `stage_parser` keep Woody's gcc 2.95: nhc98's runtime was built with 2.95, and that combination is the one already verified.
- [ ] **Step 2: Add `stage_scrub`.**
  - It deletes the shipped generated files: `compiler/parser/{hslexer.c,hsparser.tab.c,hsparser.tab.h}` and `utils/ugen/{lex.c,syntax.tab.c,syntax.tab.h}`.
  - It prints `KEEP (seed) compiler/rename/ParseIface.hs`.
  - It then fails if `find $T \( -name '*.hc' -o -name '*.o' -o -name '*.a' -o -name '*.tab.c' \)` finds anything. The 3.02 tarball contains zero `.hc` files; the inventory was checked on 2026-12-01.
  - `gen-parser.sh` keeps its own `rm -f` lines, which become harmless no-ops.
- [ ] **Step 3: Remove `apt-get` from `stage_tools`.** If `flex` or `bison` is missing, print "run mkroot.sh (installs flex bison)" and exit 1.
- [ ] **Step 4: Make `stage_unpack` refuse to run over a tree that exists.** It prints `rm -rf /usr/src/ghc302-build first` and exits 1, so a rerun never mixes old and new trees.
- [ ] **Step 5: Test on a snapshot.**
  - On 10.0.1.1: `docker commit nhcfresh nhcsnap && docker run -d --name nhcsnap nhcsnap sleep 1000000`.
  - In that container, run `rm -rf /usr/src/ghc302-build && bash ghc302.sh unpack scrub tools parser glue cpphs hsc libs rts cstage install`.
  - Expected: the `install` stage ends with `[1,2,3]` and `built by the 3.02 driver`.
  - `woody-lint.sh ghc302.sh` exits 0.
- [ ] **Step 6: Commit.**

### Task 4: `ghc402.sh`: missing `cpp` symlink, scrub ugen output, idempotent unpack

**Files:**
- Modify: `usr/src/ghc402.sh`

**Interfaces:**
- Produces: stage list `unpack scrub config happy compiler rts libs hello`.

- [ ] **Step 1: In `stage_config`, add the `cpp` symlink** that was made by hand during the 4.02 work and is missing from the script:
  ```
  [ -e /usr/lib/gcc-lib/i386-linux/2.95.4/cpp ] || ln -s /usr/bin/cpp-2.95 /usr/lib/gcc-lib/i386-linux/2.95.4/cpp
  ```
- [ ] **Step 2: Add `stage_scrub`.**
  - It deletes `ghc/utils/ugen/{lex.c,syntax.tab.c,syntax.tab.h}`, which 4.02 ships pre-generated. The ugen Makefile regenerates them with flex/bison; confirm this in `logs/utils402.log`.
  - It leaves `ghc/rts/*.hc` (6 files) in place and prints `KEEP (hand-written source) ghc/rts/<f>.hc`. In 4.x these files are hand-written C-- with STG macros, not compiler output. Confirm by checking that each file has a hand-written header comment, and note this in WRITEUP §1.
  - It fails if `ParseIface.hs` or any `hsparser.tab.c` exists before `stage_happy`.
- [ ] **Step 3: Make `stage_unpack` refuse an existing `/usr/src/ghc402-build`**, the same way as Task 3 Step 4.
- [ ] **Step 4: Test on the snapshot.**
  - In `nhcsnap`, run `rm -rf /usr/src/ghc402-build /usr/local/bin/{ghc,happy,uname} /usr/lib/gcc-lib/i386-linux/2.95.4/cpp`, then `bash ghc402.sh unpack scrub config happy compiler rts libs hello`.
  - Expected last three lines:
    ```
    Hello from GHC 4.02, built by GHC 3.02, built by nhc98
    ([1,3,3,5,9],[A,B 3])
    (15511210043330985984000000,705082704)
    ```
- [ ] **Step 5: Commit.**

### Task 5: `verify.sh`, `bootstrap.sh`, and idempotent `build.sh`

**Files:**
- Create: `usr/src/verify.sh`, `usr/src/bootstrap.sh`
- Modify: `usr/src/build.sh` (`stage_hugs`, `stage_patches`, `stage_selfhost`)

**Interfaces:**
- Consumes: the stage lists from Tasks 3 and 4, and the `build.sh` list `hugs runtime wrappers patches preprocess script prelude hmake hmakerc compiler hsc2hs base libs link selfhost`.
- Produces: `bootstrap.sh PART` with `PART` one of `nhc98`, `ghc302`, `ghc402` or `all`.
  - Each stage `S` of script `X` writes `/usr/src/logs/X.S.log`. On success it touches `/usr/src/stamps/X.S` and records `X S <seconds>` in `/usr/src/logs/timings`.
  - A stamped stage is skipped. A failed stage prints the log's last 20 lines and the line `fix, then rerun: bash bootstrap.sh PART`, then exits 1.
  - After each part it runs `verify.sh PART`.
- Produces: `verify.sh PART` prints `PASS PART: …` or `FAIL PART: …` and exits to match.

- [ ] **Step 1: Write the checks in `verify.sh`.**
  - **`nhc98`:** `$LIB/nhc98comp` and `$LIB/nhc98comp.hugs` both exist and are non-empty, and `cmp` says they are equal. Missing files are a FAIL, never "identical".
  - **`ghc302`:** compile and run three programs through `$T/driver/ghc` with gcc 2.7 on `PATH`:
    - the install program, which must print `[1,2,3]` and `built by the 3.02 driver`;
    - a GC test, `main = print (length (filter even [1..1000000::Int]))` run with `+RTS -H4m -RTS`, which must print `500000`;
    - with gcc 2.95 first in `PATH`, the same GC test must *not* print `500000`. This canary proves the check can tell the two compilers apart. Record it as `NOTE`, not as a FAIL.
  - **`ghc402`:** the three lines from Task 4 Step 4.
- [ ] **Step 2: Run `verify.sh nhc98; verify.sh ghc302; verify.sh ghc402` in `nhcsnap`.** Expected: three PASS lines. If the gcc 2.95 canary does not reproduce the bug, raise the iteration count until it does, and record the number.
- [ ] **Step 3: Make `build.sh` idempotent.**
  - `stage_patches` skips a patch for which `patch -p1 -R --dry-run -s` succeeds, and prints `already applied: P`. Do the same for `stage_hugs`'s `hugs-bigger-limits.patch`.
  - `stage_selfhost`: if `cmp` fails, the stage itself fails (exit 1), instead of logging nothing.
  - Before compiling, `stage_base`, `stage_libs` and `stage_selfhost` delete their own `.hi`/object directories, because a stale `.hi` named `Main` broke reruns before.
- [ ] **Step 4: Implement `bootstrap.sh`.**
  - Before anything else, check that the six inputs exist and pass `md5sum -c /usr/src/MD5SUMS`; Happy has no md5 line.
  - Read `MemTotal` from `/proc/meminfo`. If it is under 2097152 kB, print `WARNING: GHC 4.02's libraries need ~2 GB` and continue.
  - Time each stage with `date +%s`.
- [ ] **Step 5: Test the resume behaviour in `nhcsnap`.**
  - Delete `stamps/ghc402.hello` and run `bash bootstrap.sh ghc402`. Expected: every earlier stage is reported `skip (stamped)`, then `hello` runs, then `PASS ghc402`.
  - Then `chmod -x /usr/src/ghc402-build/fptools/ghc/compiler/hsc`, delete `stamps/ghc402.hello`, and run it again. Expected: exit 1, the log tail, and the `fix, then rerun` line. Restore with `chmod +x`.
  - Run `bash build.sh patches` twice. Expected: the second run prints `already applied` five times.
- [ ] **Step 6: `woody-lint.sh` and `bash -n` both exit 0. Commit.**

### Task 6: `mkroot.sh` (Woody root from nothing)

**Files:**
- Create: `usr/src/mkroot.sh`

**Interfaces:**
- Consumes: `fetch-sources.sh`'s `DIR`.
- Produces: `mkroot.sh ROOT SRCDIR [--docker-import IMAGE]`. It leaves a Woody root at `ROOT` with `ROOT/usr/src` populated (repo `usr/src` plus the downloads). With `--docker-import`, it also creates the image `IMAGE`.
- Produces: `MKROOT_IN_DOCKER=1`. When `debootstrap` is missing, documentation tells the user to run the script inside `docker run --rm --privileged -v "$PWD":/repo -v ROOT:/root-out debian:bookworm`. 10.0.1.1 has no debootstrap, so it uses this path.

- [ ] **Step 1: Test the i386 check first.** Simulate a host without i386 support by pointing `MKROOT_TEST_BIN` at a binary for a foreign architecture (or no binary at all). Expected: exit 1 with `this host cannot run i386 binaries (need an x86_64 kernel with IA32 emulation, or real i386)`, before debootstrap runs.
- [ ] **Step 2: Implement.** In order:
  1. `debootstrap --arch=i386 --no-check-gpg woody ROOT http://archive.debian.org/debian`
  2. `echo 'deb http://archive.debian.org/debian woody main' > ROOT/etc/apt/sources.list`
  3. `chroot ROOT apt-get update && chroot ROOT apt-get -y install build-essential flex bison`
  4. `git -C <repo> archive HEAD usr/src | tar -x -C ROOT`, so that only committed files are copied, never local scratch.
  5. `cp SRCDIR/* ROOT/usr/src/`
  6. With `--docker-import`, run `tar --numeric-owner -C ROOT -c . | docker import -c 'CMD ["/bin/bash"]' - IMAGE`.
- [ ] **Step 3: Run it on 10.0.1.1 (Docker path).** Expected: image `woody-bootstrap:clean` exists, and `docker run --rm woody-bootstrap:clean sh -c 'cat /etc/debian_version; gcc --version; ls /usr/src'` prints `3.0`, `2.95.4`, and the scripts plus the six inputs.
- [ ] **Step 4: Commit.**

### Task 7: `BOOTSTRAP.md` (the human guide)

**Files:**
- Create: `BOOTSTRAP.md`
- Modify: `README.md` (add a link at the top: "the full chain to GHC 4.02 is in BOOTSTRAP.md"), `usr/src/ghc-survey/WRITEUP.md` §9 (replace its commands with a link)

**Interfaces:**
- Consumes: every interface above. The guide calls only `fetch-sources.sh`, `mkroot.sh`, `bootstrap.sh`, `verify.sh`, and the stage scripts.

Required structure: each command block is at most about 6 lines, starts with `host$` or `woody#`, and is followed by "you should see" output copied from a real run.
- **0. What you need.** A Linux x86_64 host with IA32 emulation, root, about 10 GB of disk and 4 GB of RAM, and a few hours. arm64 or Apple Silicon hosts would need QEMU emulation; say this is untested and slow. List the seed table from WRITEUP §1.
- **1. Get the sources** (`fetch-sources.sh`).
- **2. Make the Woody root:** the chroot route or the Docker route. Give the command to enter it, either `chroot ROOT /bin/bash` or `docker run -it …`.
- **Part A: Hugs to GHC 3.02.**
  - **A1:** the one-liner, `bash bootstrap.sh nhc98 && bash bootstrap.sh ghc302`.
  - **A2:** the same thing stage by stage, one block per stage. Each block gets one sentence on what the stage does and why, naming the hc removals (`scrub`), the perl patches (`fixes/*.pl`, `deunbox.pl`), Hugs interpreting nhc98, and the `RenameWhereShadow` patch.
- **Part B: GHC 3.02 to GHC 4.02.** Same two forms, including why gcc 2.7, why Happy, and the shims (`uname`, `ghc`).
- **Troubleshooting table.** Symptom, then cause, then fix. Cover: "Heap exhausted … 64 MB" means gcc 2.95 is on `PATH`; "Could not find valid interface file" after a rerun means stale `.hi` files; `Insufficient heap memory` in `hmake`; `Exec format error`; low memory; a stage failed, so how to rerun it.
- **Woody quirks for people editing the scripts.** The list from Global Constraints, plus "run `tools/woody-lint.sh`".

- [ ] **Step 1: Write the guide.** Use placeholders only for expected output that Task 8 will capture.
- [ ] **Step 2: Check it.** Every script name and stage name in the guide must exist. `grep -o 'bash [a-z0-9]*\.sh [a-z0-9 ]*' BOOTSTRAP.md` is cross-checked against the stage functions with `grep '^stage_'`. Expected: no stage in the guide is missing from a script.
- [ ] **Step 3: Commit.**

### Task 8: Clean-room run, following the guide literally

**Files:**
- Modify: `BOOTSTRAP.md` (real outputs and timings), and any script a failure exposes

- [ ] **Step 1: Follow `BOOTSTRAP.md` on 10.0.1.1.** Start in a fresh directory with a fresh `git clone` at HEAD. Make a new container named `woodyclean`; do not use `nhcfresh` or `nhcsnap`. Run Part A with the one-liner in the background, and watch `/usr/src/logs/timings` with a Monitor.
- [ ] **Step 2: Handle failures in the script, never by hand in the container.** On any failure, fix the script in the repo, commit, and copy only that script in. Rerun `bootstrap.sh`; the stamps resume it. Record each failure and its fix for the troubleshooting table.
- [ ] **Step 3: Run Part B the same way.** Expected: `PASS nhc98`, `PASS ghc302`, `PASS ghc402`.
- [ ] **Step 4: Test the stage-by-stage route.** In a second fresh container, run the Part B stage-by-stage blocks by copy and paste. Expected: the same `PASS ghc402`.
- [ ] **Step 5: Fill in the guide's placeholders.** Paste the real "you should see" outputs and the per-part timings from `logs/timings` into `BOOTSTRAP.md`, and correct WRITEUP §9's time estimates.
- [ ] **Step 6: Commit and tag** `clean-room-4.02`. Clean up the containers `nhcsnap`, `nhcpar` and `woodyclean`, but only after asking the user.

---

## Bootstrappability (bootstrappable.org) follow-ups

These are ordered by value per effort. Tasks B1 and B2 shrink the seed list. B3 and B4 add evidence.

### Task B1: Regenerate 3.02's `ParseIface.hs` with a Happy built by nhc98 (removes a seed)

The only reason 3.02's shipped `ParseIface.hs` is a seed is that we had no Happy before 3.02. nhc98 can supply one.

- [ ] **Step 1:** Compile Happy 1.6 (`happy/src/*.lhs`) with nhc98 using `hmake`. Expected: a `happy` binary that runs `happy --version`.
- [ ] **Step 2:** Run that binary on `fptools/ghc/compiler/rename/ParseIface.y` to regenerate `ParseIface.hs`. Add this to `ghc302.sh` as stage `happy`, between `parser` and `hsc`. `scrub` then deletes the shipped `ParseIface.hs`.
- [ ] **Step 3:** Rebuild `hsc`, then run `verify.sh ghc302`. Expected: PASS. Then compare `lib/*.hi` against the previous build. Expected: identical. If there are differences, record them and explain them.

### Task B2: Build gcc 2.7.2.3 from source instead of potato's binary `gcc272.deb`

- [ ] **Step 1:** Add `gcc-2.7.2.3.tar.gz` (GNU FTP) to `fetch-sources.sh` and the hash files.
- [ ] **Step 2:** `ghc302.sh gcc27` configures with `--prefix=/opt/gcc27`, builds with Woody's gcc 2.95, and installs. The `/opt/gcc27bin/gcc` shim points at it.
- [ ] **Step 3:** Run `verify.sh ghc302`, including the gcc 2.95 GC canary. Expected: PASS. Remove `gcc272.deb` from the inputs and from WRITEUP §1.

### Task B3: Reproducibility check (two runs, identical outputs)

- [ ] **Step 1:** Add a manifest to `verify.sh`. It writes `logs/manifest.md5` with the md5 of `nhc98comp`, the 3.02 `hsc`, the 3.02 `lib/*.hi`/`*.hc`, `happy`, the 4.02 `hsc` and the 4.02 `lib/std/*.hi`.
- [ ] **Step 2:** In Task 8, compare the manifest of `woodyclean` against a second fresh container run (Step 4's container, extended to the full chain). Expected: identical. Any difference is either fixed or listed in BOOTSTRAP.md with its cause; candidates are embedded timestamps and paths in `.hi` files.

### Task B4 (stretch, separate plan): diverse double-compiling

Wheeler's check. 4.02 must first rebuild itself.
1. Build 4.02 twice: once with the nhc98-built 3.02, and once with the 3.02 built by the GHC 0.29 → 2.10 reference chain (`chain-0.29/build-302-with-210.sh`).
2. Have each resulting 4.02 build 4.02.
3. If the two stage-2 compilers are byte-identical, the nhc98 path is shown not to depend on anything in the old GHC binaries.

### Accepted seeds after B1 and B2

| Seed | Note |
|---|---|
| Debian Woody's binary userland | glibc, gcc 2.95, binutils, perl, bash, flex, bison, make |
| Hugs | built from C source, with `parser.c` regenerated |
| Happy 1.6's `src/Parser.hs` | Happy-generated (by Happy 1.3); Happy has always parsed its grammar files with a Happy-generated parser. Check consistency by regenerating it with the built Happy and comparing |
| `configure` scripts in the tarballs | autoconf output. Optional: regenerate with Woody's autoconf 2.13 |

The Woody userland is the large one. Replacing it with a live-bootstrap-style chain from a tiny seed is out of scope; say so in BOOTSTRAP.md.

## Self-review notes

- **Coverage of the request:**
  - "from scratch with hugs+nhc98": Tasks 1, 6, 5 and 8.
  - "hc removals": `scrub` stages in Tasks 3 and 4.
  - "perl patches": already in `ghc302.sh hsc`, and explained in Task 7 A2.
  - "working 3.x": `verify.sh ghc302`.
  - "instructions for humans and script to 4.x": Task 7 Part B and `bootstrap.sh ghc402`.
  - "woody syntax aware": Task 2 lint plus Global Constraints.
- **Known uncertainty.** Task 3 Step 1 keeps gcc 2.95 for building `hsc`. That is the combination that was verified, but the committed script currently puts 2.7 first for every stage, which has never been run for `hsc`. Task 3 Step 5 settles it.
- **Not in scope:** `-O` support, `PosixTTY`/Regex/Readline/Socket, a GHC fixpoint, and versions after 4.02 (WRITEUP §8).
