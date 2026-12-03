# GHC 6.2.2 for x86-64

The chain in `usr/src` ends with an i386 GHC 6.2.2 that rebuilds itself to a fixed point. This
directory carries it to x86-64 Linux the way GHC's developers ported to a new machine in 2004:
an unregisterised build from intermediate C ("Cross-compiling to produce an unregisterised GHC"
in 6.2.2's `docs/building/building.sgml`). No GHC binary from outside the chain is used.

```
i386 (Woody, our 6.2.2)                         x86-64 (Debian etch, gcc 3.4)
                                                 target.sh: configure, DerivedConstants.h
cross.sh: GHC 6.2.2 -> C for x86-64     <------  target-x86_64.tar
          hsc2hs programs  ------------------->  run-target.sh: measure structs, constants
          .hc bundle  ------------------------>  hc-build.sh: an x86-64 GHC 6.2.2, then the
                                                   RTS and libraries rebuilt from source by it
                                                 selfhost.sh: trees 2, 3, 4; tree 3 = tree 4
```

`run.sh` does all of it from the Docker host, given the Woody container that ran
`bootstrap.sh` through `ghc622`. On 8 cores the cross build, hc-build and three self-rebuilds take
34 minutes, after a few minutes making the etch image.

## What it needs

- **A kernel that runs 2007 binaries.** Etch's glibc calls the vsyscall page, which current
  kernels leave out (`vsyscall=none`). Boot the host with `vsyscall=emulate` and run
  `X64_DOCKER=docker ./run.sh`, or let `vm.sh start` make a small KVM guest that is booted
  that way (Debian 13 cloud image, Docker inside), which `run.sh` then uses by default.
- **`--ulimit nofile=1024:1024`** on the etch container: its tools close every descriptor up
  to the limit, and Docker's is about a billion (tar spins for minutes per package).

## What changes, and why

GHC 6.2.2's source is used as released, with one patch, and its build system with three
workarounds:

- **The megablock map (patch).** 6.2.2's 64-bit RTS keys its heap map on the low 32 bits of an
  address; under ASLR about one process in 400 takes a static closure for a heap object and
  dies. `patches/mblock-map-window.patch` is ghc-bootstrap's fix (their D50), taken unchanged
  (BSD-3-Clause, `patches/LICENSE.ghc-bootstrap`). It changes only the RTS's C, not what GHC
  generates.
- **GMP.** 6.2.2 ships GMP 3.1.1, which predates x86-64. The RTS links GMP 4.2.1 instead (the
  version etch shipped), built from source in `Dockerfile.etch`; 6.2.2's configure picks it up
  by itself (`HaveLibGmp=YES`). ghc-bootstrap does the same with GMP 6.1.2 (their D52).
- **hc-build's link line.** `mk/bootstrap.mk` is read before `mk/build.mk`, so it still sees
  GHCi switched on and links GHCi's libraries; and with GHCi off it drops parsec's `-L` but
  keeps `-lHSparsec`. Both are fixed on make's command line (`hc-build.sh`).
- **What the porting guide leaves out.** `DerivedConstants.h` and the libraries' `.hsc` files
  are made by compiling and running C programs, so they must be made on x86-64: `target.sh`
  makes the first, and `hsc2hs-cross` sends the second across and replays the results.

gcc 3.4 needs none of ghc-bootstrap's newer-gcc workarounds: no `-fwrapv`, no `-std=gnu89`, no
casts-as-lvalues rewritten.

## The fixed point

Tree 3 (built by tree 2's compiler) and tree 4 (built by tree 3's) are identical: both compiler
stages, the 13 libraries, and all 661 interface files. The debug RTS is compared without its
DWARF sections, because gcc 3.4's debug info depends on the directory it ran in. In some runs an
interface file or two differs in bytes while `--show-iface` prints the same for both
(`Data/Bits.hi` and `GHC/Word.hi` in the clean run); `selfhost.sh` lists these separately.
