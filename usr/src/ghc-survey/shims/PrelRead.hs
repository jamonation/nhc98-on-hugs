-- Shim: GHC-internal PrelRead; Lex uses its readRational__ (a non-standard export).
module PrelRead (readRational__) where
import Numeric (readFloat)
import Ratio

readRational__ :: String -> Rational
readRational__ s = case readFloat s of { ((x,_):_) -> x; _ -> 0 }
