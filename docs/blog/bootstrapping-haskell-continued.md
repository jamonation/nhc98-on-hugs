<!--
DRAFT. Notes for the author (delete before publishing):
- Every [TK: ...] is a number or output that the clean-room run will produce (BOOTSTRAP.md / logs/timings).
- Voice is first person singular, like rekado's post. Decide how you want to credit the AI-assisted parts of the work.
- Facts were checked against usr/src/ghc-survey/WRITEUP.md and the scripts. Change those, and this goes stale.
-->

# Bootstrapping Haskell, continued: from Hugs to GHC 4.02

In January 2017 Ricardo Wurmus (rekado) wrote
[Bootstrapping Haskell: part 1](https://elephly.net/posts/2017-01-09-bootstrapping-haskell-part-1.html).
It starts from an uncomfortable fact: the Glasgow Haskell Compiler is written in Haskell. To build GHC you need
GHC. To build *that* GHC you needed an older one, and so on, back to a binary that somebody compiled in the 1990s
and that everyone has trusted ever since.

His question was whether you could break that chain: start from a Haskell system written in something that
*isn't* Haskell, and climb up to GHC without ever downloading a GHC binary. His plan was to use Hugs, an
interpreter written in C, to run nhc98, a small Haskell compiler written in Haskell. nhc98 would then compile
itself, and eventually GHC.

His post ends with nhc98's tools segfaulting, and the words "that's where I'm at so far". I picked it up from
there. This post is about what came after: an nhc98 that compiles itself, a GHC 3.02 compiled by that nhc98, and
a GHC 4.02 compiled by *that*. Then this:

```
$ ./hello4
Hello from GHC 4.02, built by GHC 3.02, built by nhc98
([1,3,3,5,9],[A,B 3])
(15511210043330985984000000,705082704)
```

That GHC never had a GHC binary anywhere in its ancestry. (It did have a C compiler and a Linux distribution,
and I'll be honest about those further down.) It's slow, it's old, and it's the first link in a chain that
modern GHC already knows how to climb.

1. Why bother?
2. Where rekado left off
3. Finishing nhc98
4. Which GHC?
5. Teaching nhc98 to read GHC
6. It compiles! It's wrong.
7. Hello, world. Goodbye, garbage collector.
8. Up to GHC 4.02
9. How honest is this?
10. Try it yourself
11. What's next


## 1. Why bother?

If the only way to get a compiler is to run an older binary of the same compiler, then every copy of that
compiler inherits whatever the oldest binary does. That includes any mistake or backdoor in it, and they don't
have to appear anywhere in the source code. Ken Thompson described this in 1984 in
["Reflections on Trusting Trust"](https://www.cs.cmu.edu/~rdriley/487/papers/Thompson_1984_ReflectionsonTrustingTrust.pdf),
and the [Bootstrappable Builds](https://bootstrappable.org) project exists to make the problem go away. The rule is
that you should be able to build software from source, using tools you also built from source, starting from as
small a pile of pre-built binaries as possible.

Most compilers can be bootstrapped this way now. Haskell has been a notable exception.

There is also a less principled reason: it's a good excuse to run software from 1998, and to find out how much of
it still works.


## 2. Where rekado left off

rekado got Hugs to *interpret* nhc98's compiler. nhc98 normally compiles itself to a compact bytecode written out
as C, but here Hugs ran nhc98's Haskell source directly. That interpreted compiler then compiled nhc98's Prelude
(its standard library) into native code. It took over two hours. Then he tried to build `hmake`, nhc98's build
tool, and the resulting programs crashed. He traced it into pointer arithmetic in nhc98's runtime and noted that
Debian's own nhc98 package had used the ancient GCC 2.95 or 3.3.

So I used an ancient system. Everything in this post runs inside **Debian 3.0 "Woody"** from 2002, a 32-bit
userland with GCC 2.95, perl 5.6 and bash 2.05. It runs in a container on a modern 64-bit Linux kernel, which
still happily runs 32-bit binaries. `debootstrap` can still fetch Woody from `archive.debian.org`.

I never saw rekado's segfault. I suspect the old compiler is the reason, but I didn't go back to check.

The first part of the journey, from an empty directory to that Prelude, is in this repository's
[README](../../README.md) and follows rekado's steps closely.


## 3. Finishing nhc98

A Prelude isn't a compiler. To get a real, native nhc98 we still need its libraries (`base` and friends), its
compiler linked as a native program, and proof that the native compiler works. `build.sh` does all of this as a
list of named stages. Getting there meant a handful of small battles, and they're typical of this whole project:

**The tarball already contains the answer.** nhc98's source tarball ships 1,101 `.hc` files: nhc98's compiler,
libraries and tools already compiled to C. They're there so ordinary users can build nhc98 without a Haskell
compiler. For us they're poison. If they're present, `make` will happily use them, and you'll have "bootstrapped"
nhc98 from a pre-compiled nhc98 without Hugs doing anything at all. The first stage, `scrub`, deletes them all,
and a check refuses to continue if any reappear. (Hugs ships a generated `parser.c` too, and we regenerate that
with bison.)

**A circular dependency.** nhc98's `base` library needs a tool called `hsc2hs` for two of its modules, and
`hsc2hs` is a Haskell program that needs `base`. The way out is the same trick as before: `hsc2hs` is plain
Haskell, so Hugs can *run* it, and we let the interpreter play the compiled tool until the real one exists.

**Hugs looks in the current directory first.** While building `base` we are sitting inside `base`'s source
directory, and when Hugs needed its own `Data.List` it found nhc98's *unpreprocessed* one instead. The errors
looked like nonsense. The fix is two lines: the wrapper scripts `cd /` before starting Hugs.

**Hugs rejects non-ASCII text.** One comment in `Data.Monoid` contains the character `∈`. The preprocessing wrapper now
replaces bytes above 127 before Hugs sees them. It's a comment; nobody is hurt.

**2002's bash is not today's bash.** Woody's bash 2.05 has no `array+=(x)`, its `sed` has no `-i`, and its `find`
has no `-delete`. I found each of these the usual way.

With all that in place, the Hugs-interpreted nhc98 compiles nhc98 to a native compiler. That native compiler then
compiles nhc98 again, and the result is byte-for-byte identical to itself compiled once more. This is the
"fixed point" you want from a self-hosting compiler: it reproduces itself exactly. (The Hugs-built compiler
differs from the native ones by exactly three bytes, which encode a default heap size, and nothing else.)

From this point on, Hugs is out of the picture.


## 4. Which GHC?

GHC has been self-hosting since the early 1990s, so "build GHC with nhc98" really means "pick an old enough GHC
that nhc98 can understand it". The obvious candidate was GHC 0.29 (1996), the oldest release with a binary and
sources still on haskell.org. I tried it, and nhc98 compiled 5 of its 117 compiler modules. 0.29 is written in
Haskell 1.2 and leans on GHC-only features everywhere.

GHC 3.02 (1998) went much better. Before I changed anything, nhc98 compiled 146 of its 156 compiler modules. It's
written in Haskell 1.4, which is close to Haskell 98, the language nhc98 speaks. That settled it, and it also
meant the target was a compiler that GHC's own history connects to everything after it.


## 5. Teaching nhc98 to read GHC

"146 of 156" sounds close. It wasn't, quite. GHC's source is written in Haskell for GHC, and a few habits needed
translating. Every translation is a script that runs over the pristine source; nothing is edited by hand. That
matters, because a reader has to be able to check that the GHC we build is the GHC that was released.

- **Unboxed values.** GHC's own code uses types like `Int#`: raw machine integers, with operations like `+#`.
  They're a GHC extension that nhc98 has never heard of. `deunbox.pl` rewrites them into ordinary Haskell `Int` and
  `+`. That's slower, but correct. One early bug was a lesson in humility: the script also rewrote text *inside
  string literals*, so the compiler's built-in name `"Int#"` became `"Int"`, and nothing matched anything any more.
- **Import cycles.** GHC's modules import each other in circles, which GHC handles with hand-written interface
  files. nhc98 can't, so `depbuild.pl` finds every cycle and merges its modules into one big module.
- **The C parser.** GHC 3.02 parses Haskell with a parser written in C (flex and bison) and talks to it through
  glue code generated by a GHC-specific tool. `ugen2ffi.pl` turns that glue into ordinary foreign-function calls
  that nhc98 understands. We also rebuild the parser itself from its grammar, rather than using the generated C
  files that shipped in 1998.
- **Everything else.** About seventeen small per-module patches in `fixes/`, each a few Perl substitutions. They
  cover places where nhc98 is stricter or dumber than GHC: type-class inference in very large binding groups,
  importing record fields, and the monomorphism restriction.

GHC 3.02 also has native code generators for several CPUs. We skip them. GHC can always go through C instead.

At the end of all this there was a 2.6 MB program called `hsc`, GHC 3.02's compiler proper, built entirely by
nhc98. I fed it GHC's own Prelude source, and it produced C code and an interface file. It looked plausible.


## 6. It compiles! It's wrong.

It wasn't right. Compiling the next library module, `hsc` went into an infinite loop. Looking closer, the code it
produced for something as simple as

```haskell
y = x : []
```

came out as `\x2 -> x : x2`. The empty list had vanished and an extra argument had appeared. The bug was in GHC's
*simplifier*, the optimisation pass, and GHC's driver runs the simplifier even when you don't ask for optimisation.
There was no way around it.

A compiler with a bug somewhere in nearly a hundred thousand lines of 1998 code is not a fun thing to debug. What I needed
was a *correct* GHC 3.02 to compare against.

So I built one, the traditional way, as a reference only: nothing from it goes into the final chain. GHC 0.29's
1996 binary still exists. It needs a 1997 Linux, so I built a Debian 1.3 "bo" chroot with libc5 and GCC 2.7.2.
(Modern kernels place memory in ways libc5's `malloc` didn't expect, which needed a small `ptrace` helper that
lies to it about `brk()`.) 0.29 built GHC 2.05, the toolchain went on to GHC 2.10, and 2.10 built a second
GHC 3.02 `hsc`.

Now I had two `hsc` programs built from the same source by different compilers, one that worked and one that
didn't. GHC can dump each stage of its pipeline. I ran both on a five-line program and diffed the dumps. The
first difference was in the "occurrence analyser", and it came down to this line in GHC's
`OccurAnal.lhs`:

```haskell
occAnal env expr@(Lam (ValBinder binder) body) = ...
  where (binders, body) = collectValBinders expr
```

There are two things called `body` here: one in the pattern on the left, and one in the `where` clause. Haskell
says the `where` clause's `body` wins on the right-hand side. **nhc98 got this wrong.** Its renamer brought the
`where` bindings into scope *before* processing the function's arguments, so a `where`-bound name captured an
argument with the same name. The smallest version of the bug:

```haskell
g x = x + 1 where x = 10
```

That should return 11 for any argument. Compiled with nhc98, the program crashes.

So the bug wasn't in GHC at all, but in nhc98, and it had been sitting there for years. The fix is about fifty
lines in nhc98's `Rename.hs` and lives in `patches/RenameWhereShadow.patch`. The patched nhc98 still rebuilds itself
to a fixed point, and with it GHC 3.02's simplifier simply works.

Building that 1996-to-1998 reference chain felt like a detour at the time. Without it, I'd still be reading
`Simplify.lhs`.


## 7. Hello, world. Goodbye, garbage collector.

With a working `hsc`, the rest of GHC 3.02 followed. The libraries compiled almost completely: 37 of 37 standard
modules, all of the extensions, concurrency and POSIX libraries, and 16 of the 19 "misc" ones. GHC 3.02's runtime
system and driver are plain C and Perl, so Woody builds them natively after one rename (`struct sigcontext_struct`
became `struct sigcontext` in newer glibc). The driver feeds `hsc`'s C output through gcc and the famous "evil
mangler", a Perl script that edits gcc's assembly output to remove things GHC doesn't need, and links the result.

Hello world worked. Then anything that ran long enough to need a garbage collection died:

```
Heap exhausted; while trying to allocate 64957128 bytes in a 8000000-byte heap
```

That's a 65 MB request from a program that held 300 KB, and the runtime's statistics showed a *negative* number of
bytes allocated. The same Haskell compiled to C, run through GCC 2.7.2 in the 1997 chroot, asked for a perfectly
sensible 28 bytes.

GHC 3.02's generated C and its mangler were written for the GCC of their day, 2.7 and 2.8. Woody's 2.95 compiles
the heap-check code in a way the mangler doesn't expect, and somewhere a number gets lost. I didn't track down
exactly where, because the fix turned out to be a Debian package: Debian 2.2 "potato" shipped `gcc272`, GCC 2.7.2.3
packaged to install *alongside* the main compiler. A one-line wrapper puts it first on the `PATH` whenever the GHC
driver compiles C. Everything else, including nhc98 and the C parser, still uses 2.95.

After that, GHC 3.02, compiled by nhc98, compiled and ran programs that garbage-collect.


## 8. Up to GHC 4.02

GHC 4.02 (early 1999) is the step that joins us to the normal bootstrap path. From there on, every GHC was built
by the one before. Its build system expects a working GHC, and we have one now. It still needed a few nudges:

- **Happy.** 4.02 generates part of its parser with [Happy](https://github.com/haskell/happy), Haskell's parser
  generator, and doesn't ship the output. So first, our GHC 3.02 builds Happy 1.6, from a 1998 commit in Happy's git
  history. Because our 3.02 can't optimise (more on that later), Happy needs a big heap to run.
- **Lying to `configure`.** The kernel says it's 64-bit, so a tiny `uname` wrapper says `i686` instead.
- **bison 1.35** is stricter than the `byacc` GHC's grammar was written for and wants a `;` before some `}`. That's
  a one-line Perl fix.
- **Memory.** The 4.02 compiler we produce is itself unoptimised, so it needs `-H300m` (a 300 MB heap) to compile
  its own libraries. That was a lot in 1999. It's nothing now.

Then the 4.02 compiler builds its runtime and libraries, and compiles the program at the top of this post. It
sorts a list, derives `Show` for a data type, computes 25 factorial with arbitrary-precision `Integer`s, and
overflows a 32-bit `Int` exactly the way 1999 would have.


## 9. How honest is this?

The Bootstrappable Builds standard is strict, and it should be. Here is what this chain trusts, in plain terms.

**Not trusted: any GHC binary.** None is downloaded, and none is used. The reference chain from section 6 was
used only for comparison while debugging. It isn't part of the build, and you can delete it.

**Not trusted: generated files hidden in the source tarballs.** nhc98's pre-compiled C, Hugs' parser, GHC 3.02's C
parser and lexer, and GHC 4.02's parser-generator output are all deleted and regenerated. Each stage that does this
lists what it removed and fails if anything is left. GHC 4.02's runtime contains six `.hc` files that look generated
but aren't: they're hand-written C in GHC's own macro dialect, and they stay.

**Trusted:**

- **Debian Woody's binaries**: the C compiler, C library, perl, bash, make, flex and bison. This is the big one.
  Projects like [live-bootstrap](https://github.com/fosslinux/live-bootstrap) can build a full GCC-era userland
  from a few hundred bytes of hand-checked machine code. In principle this chain could sit on top of that
  instead; I haven't tried.
- **Debian potato's GCC 2.7.2.3 binary.** This one can be built from source with Woody's compiler, and I plan to.
- **Hugs**, built from its C source. It's the interpreter that gets everything started.
- **Two Happy-generated files.** GHC 3.02's interface parser shipped as generated code, because no Happy existed
  yet at that point in our chain. nhc98 can compile Happy, though, so this one can go too. Happy's own parser was
  generated by an older Happy, as Happy always is. That one stays, and is checked by having our Happy regenerate it.

Every input is pinned by hash, or for Happy by git commit and tree. I'm also adding checks that two independent
runs produce byte-identical compilers.


## 10. Try it yourself

You need a Linux x86-64 machine that can run 32-bit programs, root (or Docker), about [TK: disk] of disk,
[TK: RAM] of memory, and an afternoon. [TK: confirm total time from logs/timings.] The full copy-and-paste guide
is [BOOTSTRAP.md](../../BOOTSTRAP.md). The short version:

```bash
# on your machine: fetch and check every input, then build a Woody root
host$ git clone https://github.com/jamonation/nhc98-on-hugs && cd nhc98-on-hugs
host$ bash usr/src/fetch-sources.sh ~/nhc-src
host$ sudo bash usr/src/mkroot.sh /srv/woody ~/nhc-src
host$ sudo chroot /srv/woody /bin/bash
```

```bash
# inside Woody
woody# cd /usr/src
woody# bash bootstrap.sh nhc98     # Hugs -> nhc98            [TK: time]
woody# bash bootstrap.sh ghc302    # nhc98 -> GHC 3.02        [TK: time]
woody# bash bootstrap.sh ghc402    # GHC 3.02 -> GHC 4.02     [TK: time]
```

Each part ends by running `verify.sh`, which compiles real programs and checks their output. If a stage fails,
fix the cause and run the same command again: finished stages are skipped.

[TK: the PASS lines from the clean-room run.]


## 11. What's next

There's plenty left, roughly in order:

- **Shrink the trusted set**: build GCC 2.7.2.3 from source, and regenerate GHC 3.02's interface parser with an
  nhc98-built Happy.
- **Reproducibility**: build the whole chain twice, independently, and compare checksums.
- **Diverse double-compiling.** I now have two GHC 3.02s, one descended from nhc98 and one from the 1996 binary.
  If GHC 4.02 built by each of them, rebuilding itself, gives byte-identical compilers, that is strong evidence
  that neither path smuggled anything in. This is David A. Wheeler's
  [countermeasure](https://dwheeler.com/trusting-trust/) to Thompson's attack, and the pieces for it are already
  lying around.
- **Optimisation.** Our 3.02 can't compile with `-O` yet: it trips over an internal error on some modules. Without
  optimisation, everything downstream is slow and hungry.
- **Keep climbing.** 4.02 → 4.04 → 4.08 → 5.04 → 6.x and on towards a GHC that can build a modern one. Every one of
  those steps is the ordinary GHC build of its day. Only the old toolchains it expects need sorting out.
- **Upstream the nhc98 bug.** nhc98 isn't really maintained any more, but the `where`-scoping fix deserves to exist
  somewhere other than this repository.

Thanks to rekado, whose post made this look possible. Thanks too to everyone who kept `archive.debian.org` and the
old GHC releases online for a quarter of a century: none of this works without them.

If you try this and it breaks, I'd like to hear about it.
