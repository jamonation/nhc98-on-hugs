-- Shim: GHC's FastString (hash-consed C strings) for nhc98. A newtype over
-- String, so that instance declarations on FastString stay legal in Haskell 98
-- (a type synonym for String would not be). Names follow deunbox.pl: foo# is foo_hash.
module FastString where

import qualified System.IO

newtype FastString = FS String

instance Eq FastString where
  FS a == FS b = a == b

instance Ord FastString where
  compare (FS a) (FS b) = compare a b
  FS a <= FS b = a <= b
  FS a <  FS b = a <  b
  FS a >= FS b = a >= b
  FS a >  FS b = a >  b

instance Show FastString where
  showsPrec p (FS s) = showsPrec p s

mkFastString, mkFastCharString, mkFastString_hash, mkFastCharString_hash :: String -> FastString
mkFastString = FS
mkFastCharString = FS
mkFastString_hash = FS
mkFastCharString_hash = FS

mkFastCharString2 :: String -> Int -> FastString
mkFastCharString2 s n = FS (take n s)

mkFastSubString :: String -> Int -> Int -> FastString
mkFastSubString s start len = FS (take len (drop start s))

unpackFS :: FastString -> String
unpackFS (FS s) = s

lengthFS :: FastString -> Int
lengthFS (FS s) = length s

nullFastString :: FastString -> Bool
nullFastString (FS s) = null s

appendFS :: FastString -> FastString -> FastString
appendFS (FS a) (FS b) = FS (a ++ b)

concatFS :: [FastString] -> FastString
concatFS l = FS (concat [ s | FS s <- l ])

consFS :: Char -> FastString -> FastString
consFS c (FS s) = FS (c : s)

headFS :: FastString -> Char
headFS (FS s) = head s

tailFS :: FastString -> FastString
tailFS (FS s) = FS (tail s)

hPutFS :: System.IO.Handle -> FastString -> IO ()
hPutFS h (FS s) = System.IO.hPutStr h s

uniqueOfFS :: FastString -> Int
uniqueOfFS (FS s) = foldl (\h c -> (h * 31 + fromEnum c) `mod` 1000003) 7 s
