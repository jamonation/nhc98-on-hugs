# Happy from source (no generated parser) — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build Happy 1.6 with no Happy-generated input, using two independent compilers (nhc98, MicroHs) that both trace back to Hugs, and show both builds reach a fixed point and agree byte-for-byte on every output.

**Architecture:** A hand-written Haskell 98 replacement for Happy's `src/Parser.hs` builds a first Happy (happy0). happy0 generates `Parser.hs` from `Parser.ly`, which builds happy1. happy1 regenerates `Parser.hs`, which must be identical (fixed point). The shipped 1998 `Parser.hs` (Happy 1.3 output) is used only as a reference to compare against, never to build the chain's Happy. The nhc98 side runs in the Woody root as a new `happy` part between `nhc98` and `ghc302`. The MicroHs side runs in a modern Debian container (its runtime needs a C99 compiler).

**Tech Stack:** nhc98 1.22 (our build), Happy 1.6 (git d6cc549, `happy-1.6.tar.gz`), MicroHs (git, bootstrapped by Hugs Sep2006 + augustss's overflow patch), bash 2.05 / perl 5.6 in Woody.

**Spec:** this conversation's agreed outline (2026-12-02): hand-written parser; nhc98 and MicroHs each build happy0 → happy1 → fixed point; outputs of all Happys compared on a grammar corpus.

## Global Constraints

- No Happy-generated file may be compiled into the chain's Happy. The shipped `src/Parser.hs` is reference-only.
- Woody tools only on the nhc98 side: bash 2.05 (no `+=`, `[[ =~ ]]`, `pipefail`), perl 5.6, no `sed -i`, no `grep -m/-o`.
- Every source edit is a script that dies when its pattern does not match (no silent no-op edits).
- Haskell 98 only in the hand-written parser and harness (must compile with nhc98 and MicroHs).
- "Same Happy" means byte-identical output files, not identical binaries.
- Commit only on request; never push.

## Review Focus

1. Line numbers recorded per production (used in `mangler`'s error messages): must equal the LALR parser's (line after the lookahead token). Pinned by the prefix/deletion differential test (Task 1).
2. Parse and lexical error messages on malformed grammars: same text and line as the generated parser. Pinned by the same test.
3. `hmake` silently reruns whatever `happy` is on PATH when `Parser.ly` sits next to the sources. Build dirs must not contain `Parser.ly` (Task 2 checks the build log for a `happy` line).
4. `%monad` with one vs three code blocks, empty `ids`, optional `;`, header/footer code present/absent: covered by corpus + mutations.
5. Grammar files with CRLF or tabs after `>`: `deLitify` handles `>\t`; corpus has tabbed files (Parser.ly).

---

### Task 1: Hand-written parser + differential test

**Status (2026-12-02): done.** 6286 variants of 14 grammars agree (3477 parse, 2809 fail).

**Files:**
- Create: `usr/src/happy/Parser.lhs` — module `Parser (ourParser, AbsSyn)`; `ourParser :: P AbsSyn`
- Create: `usr/src/happy/ParseCmp.hs` — harness: imports `Parser` (hand-written) and `SeedParser` (shipped `Parser.hs` with its module line renamed), compares results

**Interfaces:**
- Consumes: Happy's `ParseMonad` (`P`, `thenP`, `returnP`, `failP`, `ParseResult(OkP, FailP)`), `Lexer` (`lexer :: (Token -> P a) -> P a`, `Token(..)`, `TokenId(..)`), `AbsSyn`.
- Produces: `ourParser :: P AbsSyn`, called by Happy's Main as `ourParser file 1`.

- [x] Step 1: Write `Parser.lhs`: lazily lex into `[Tok Token Int | LexErr String]` (line = line after the token, as the `%lexer` parser sees it); recursive descent over the grammar in `Parser.ly`; production line = line of the token after the production; parse error = `show l ++ ": Parse error\n"` with `l` of the offending token.
- [x] Step 2: Write `ParseCmp.hs`: for each file argument (de-literated when `.ly`, same `deLitify` as Main), compare both parsers on (a) the whole file, (b) every prefix of k lines, (c) the file with line k deleted. Print `SAME n` / `DIFF file variant` and exit 1 on any difference.
- [x] Step 3: Build with nhc98 and run on the corpus (Happy's `Parser.ly`, `Test.ly`, `Test2.ly`, `examples/*.ly`, `examples/*.y`, 3.02 and 4.02 `ParseIface.y`). Expected: no `DIFF`.

### Task 2: `happy.sh` — the nhc98 side

**Status (2026-12-02): done.** `bootstrap.sh happy` PASS in 6 min; fixed point md5 13ccbef4…; 216 output files identical. Also done here, from Task 3: `ghc402.sh happy` builds Happy with 3.02 from `Parser.hs.1` (not the shipped file), and `verify.sh ghc402` checks its `ParseIface.hs` equals the nhc98-built Happy's.

**Files:**
- Create: `usr/src/happy/fixes.pl` — the five source fixes (perl, dies on no match): `[0..]`→`[(0::Int)..]` in `LALR.propLookaheads`; `isAlphanum`→`isAlphaNum`; tabs in Main's usage string → `\t`; `sCC = id` → `sCC _ x = x`; non-GHC `calcLookaheads` adapted to the GHC interface (`Set Name` input, `accumArray` result).
- Create: `usr/src/happy.sh` — stages `unpack fix seed boot self compare`
- Modify: `usr/src/bootstrap.sh` (new part `happy`, `all` = nhc98 happy ghc302 ghc402), `usr/src/verify.sh` (`check_happy`)

**Interfaces:**
- Produces: `$SRC/happy-build/bin/happy` (happy1 driver script with `--template`), used later by `ghc302.sh` (Task 3).

- [x] Step 1: `unpack`: Happy into `$SRC/happy-build/src`; corpus into `$SRC/happy-build/corpus` (incl. `ParseIface.y` from both GHC tarballs).
- [x] Step 2: `fix`: run `fixes.pl`.
- [x] Step 3: `seed` (reference only): nhc98 builds happyS from the shipped `Parser.hs`.
- [x] Step 4: `boot`: nhc98 builds happy0 from `happy/Parser.lhs`; run `ParseCmp` (Task 1) on the corpus.
- [x] Step 5: `self`: happy0 generates `Parser.hs`₁ from `Parser.ly`; nhc98 builds happy1 from it; happy1 generates `Parser.hs`₂; require `cmp Parser.hs₁ Parser.hs₂`.
- [x] Step 6: `compare`: happyS, happy0, happy1 on corpus × modes (plain, `-g`, `-a`, `-g -c`, plus `-i` info file): all byte-identical.
- [x] Step 7: `verify.sh happy`: re-check fixed point and that no build log ran `happy`; print PASS line with md5 of `Parser.hs`₁.
- [x] Step 8: run `bootstrap.sh happy` in a container from the finished e2e snapshot; then docs (BOOTSTRAP.md part list + troubleshooting, WRITEUP, ghc-survey README purity table).

### Task 3 (later): use it in GHC 3.02

- [ ] `ghc302.sh scrub` deletes `rename/ParseIface.hs`; a new step regenerates it with happy1 (plain mode, like the shipped file).
- [ ] Check: 3.02's libraries compile to the same `.hc` output as with the shipped file.
- [x] `verify.sh ghc402`: 3.02-built Happy and nhc98-built happy1 give identical `ParseIface.hs` for 4.02. (done with Task 2)

### Task 4 (later): the MicroHs side

Optional, cheap: also run happy0 under Hugs (interpreted, slow) on the small grammars as a third, C-based implementation.

- [ ] Bookworm container: build patched Hugs Sep2006 (github.com/augustss/hugs98-plus-Sep2006), `make bin/hmhs`, `make testhugs` (MicroHs fixed point without `generated/mhs.c`).
- [x] Haskell 98 module shims for mhs (`Array`, `Char`, `IO`, `System`, `List`, `Maybe`, `Ix`): `usr/src/happy/mhs/shims/`.
- [x] Same happy0 → happy1 → fixed point with mhs; same corpus comparison; outputs must equal the nhc98 side's byte for byte: `usr/src/happy/mhs/mhs.sh` (MicroHs a67e2c4 built from its shipped `generated/mhs.c`; all pass, 2026-12-02).
