-- Shim: a tiny stand-in for GHC's GlaExts, covering the portable names the
-- compiler sources take from it. Primitive types/operations are NOT provided;
-- deunbox.pl rewrites most unboxed code to plain Haskell first.
module GlaExts (trace, unsafePerformIO, Word, Int, RealWorld, stToIO) where
import Debug.Trace (trace)
import System.IO.Unsafe (unsafePerformIO)
import Data.Word (Word)
import SST (RealWorld)
import ST (stToIO)
