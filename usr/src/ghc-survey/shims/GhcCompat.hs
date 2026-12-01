-- Shim: names that GHC 2.x's own Prelude/libraries exported but Haskell 98's
-- Prelude does not. depbuild.pl injects "import GhcCompat" into the modules that
-- mention any of them (see @compat in depbuild.pl).
module GhcCompat (fromInt, numerator, denominator, trace, zipWith4,
                  chr, ord, isAlphanum, tagCmpFS, Void, minInt, maxInt) where
import Ratio (numerator, denominator)
import Debug.Trace (trace)
import List (zipWith4)
import Char (chr, ord)
import qualified Char

fromInt :: Num a => Int -> a
fromInt = fromIntegral

isAlphanum :: Char -> Bool
isAlphanum = Char.isAlphaNum

tagCmpFS :: Ord a => a -> a -> Ordering
tagCmpFS = compare

-- GHC's hslibs Void: an uninhabited placeholder type
data Void = Void_

minInt, maxInt :: Int
minInt = minBound
maxInt = maxBound
