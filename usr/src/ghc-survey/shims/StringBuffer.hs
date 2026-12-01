-- Shim: GHC's StringBuffer (malloc'd char array + fread via _ccall_). Same
-- interface and semantics, backed by an immutable Array. Names follow
-- deunbox.pl: foo# becomes foo_hash and Int#/Char# become Int/Char.
module StringBuffer
  ( StringBuffer
  , hGetStringBuffer, freeStringBuffer
  , currentChar, currentChar_hash, indexSBuffer, indexSBuffer_hash
  , lookAhead, lookAhead_hash
  , setCurrentPos_hash, incLexeme, decLexeme
  , stepOn, stepOnBy_hash, stepOnTo_hash, stepOnUntil, stepOverLexeme
  , scanNumLit, expandWhile, expandUntilMatch
  , bufferExhausted, emptyLexeme
  , prefixMatch, untilEndOfString_hash, untilEndOfChar_hash, untilChar_hash
  , lexemeToString, lexemeToByteArray, lexemeToFastString, lexemeToBuffer
  , FastString, ByteArray
  ) where

import Data.Array
import Data.Char (isDigit, ord)
import System.IO
import FastString

data ByteArray ix = ByteArray

-- buffer, length, lexeme start, current position
data StringBuffer = SB (Array Int Char) Int Int Int

instance Show StringBuffer where
  showsPrec _ _ = showString ""

hGetStringBuffer :: FilePath -> IO StringBuffer
hGetStringBuffer fname =
  openFile fname ReadMode >>= \h ->
  hGetContents h >>= \s ->
  let n = length s in
  n `seq` hClose h >>
  if n == 0 then ioError (userError ("hGetStringBuffer: failed to slurp in interface file " ++ fname))
  else return (SB (listArray (0, n-1) (init s ++ "\NUL")) n 0 0)

freeStringBuffer :: StringBuffer -> IO ()
freeStringBuffer _ = return ()

at :: Array Int Char -> Int -> Char
at a i = if inRange (bounds a) i then a ! i else '\NUL'

currentChar_hash :: StringBuffer -> Char
currentChar_hash (SB a _ _ c) = at a c
currentChar :: StringBuffer -> Char
currentChar = currentChar_hash

indexSBuffer_hash :: StringBuffer -> Int -> Char
indexSBuffer_hash (SB a _ _ _) i = at a i
indexSBuffer :: StringBuffer -> Int -> Char
indexSBuffer = indexSBuffer_hash

lookAhead_hash :: StringBuffer -> Int -> Char
lookAhead_hash (SB a _ _ c) i = at a (c + i)
lookAhead :: StringBuffer -> Int -> Char
lookAhead = lookAhead_hash

setCurrentPos_hash :: StringBuffer -> Int -> StringBuffer
setCurrentPos_hash (SB a l s c) i = SB a l s (c + i)

incLexeme, decLexeme, stepOn, stepOverLexeme :: StringBuffer -> StringBuffer
incLexeme (SB a l s c) = SB a l s (c + 1)
decLexeme (SB a l s c) = SB a l s (c - 1)
stepOn (SB a l s _) = SB a l (s + 1) (s + 1)
stepOverLexeme (SB a l _ c) = SB a l c c

stepOnBy_hash :: StringBuffer -> Int -> StringBuffer
stepOnBy_hash (SB a l s _) i = SB a l (s + i) (s + i)

stepOnTo_hash :: StringBuffer -> Int -> StringBuffer
stepOnTo_hash (SB a l _ _) s = SB a l s s

stepOnUntil :: (Char -> Bool) -> StringBuffer -> StringBuffer
stepOnUntil p (SB a l _ c0) = loop c0
  where loop c = let ch = at a c in
                 if p ch then SB a l c c
                 else if ch == '\NUL' && c >= l then SB a l l l
                 else loop (c + 1)

expandWhile :: (Char -> Bool) -> StringBuffer -> StringBuffer
expandWhile p (SB a l s c0) = loop c0
  where loop c = let ch = at a c in
                 if p ch then loop (c + 1)
                 else if ch == '\NUL' && c >= l then SB a l l l
                 else SB a l s c

scanNumLit :: Int -> StringBuffer -> (Int, StringBuffer)
scanNumLit acc0 (SB a l s c0) = loop acc0 c0
  where loop acc c = let ch = at a c in
                     if isDigit ch then loop (acc * 10 + (ord ch - ord '0')) (c + 1)
                     else if ch == '\NUL' && c >= l then (acc, SB a l l l)
                     else (acc, SB a l s c)

expandUntilMatch :: StringBuffer -> String -> StringBuffer
expandUntilMatch (SB a l s c0) str = loop c0 str
  where loop c [] = SB a l s c
        loop c (x:xs) = if at a c == x then loop (c + 1) xs else loop (c + 1) str

bufferExhausted :: StringBuffer -> Bool
bufferExhausted (SB _ l _ c) = c >= l

emptyLexeme :: StringBuffer -> Bool
emptyLexeme (SB _ _ s c) = s == c

prefixMatch :: StringBuffer -> String -> Maybe StringBuffer
prefixMatch (SB a l s c0) str = loop c0 str
  where loop c [] = Just (SB a l s c)
        loop c (x:xs) = if at a c == x then loop (c + 1) xs else Nothing

untilEndOfString_hash :: StringBuffer -> StringBuffer
untilEndOfString_hash (SB a l s c0) = loop c0
  where
    loop c = case at a c of
      '"' -> case at a (c - 1) of
               '\\' -> if oddSlashes True (c - 2) then loop (c + 1) else SB a l s c
               _    -> SB a l s c
      '\NUL' -> if c >= l then SB a l l l else loop (c + 1)
      _ -> loop (c + 1)
    oddSlashes flg i = case at a i of
      '\\' -> oddSlashes (not flg) (i - 1)
      _    -> flg

untilEndOfChar_hash :: StringBuffer -> StringBuffer
untilEndOfChar_hash (SB a l s c0) = loop c0
  where
    loop c = case at a c of
      '\'' -> case at a (c - 1) of
                '\\' -> case at a (c - 2) of
                          '\\' -> SB a l s c
                          _    -> loop (c + 1)
                _    -> SB a l s c
      '\NUL' -> if c >= l then SB a l l l else loop (c + 1)
      _ -> loop (c + 1)

untilChar_hash :: StringBuffer -> Char -> StringBuffer
untilChar_hash (SB a l s c0) x = loop c0
  where loop c = if at a c == x then SB a l s c
                 else if c >= l then SB a l l l        -- (original has no end test)
                 else loop (c + 1)

lexemeToString :: StringBuffer -> String
lexemeToString (SB a _ s c) = [ at a i | i <- [s .. c - 1] ]

lexemeToByteArray :: StringBuffer -> ByteArray Int
lexemeToByteArray _ = error "lexemeToByteArray"

lexemeToFastString :: StringBuffer -> FastString
lexemeToFastString sb = mkFastString (lexemeToString sb)

-- the lexeme as a buffer of its own; its last character becomes the sentinel NUL
lexemeToBuffer :: StringBuffer -> StringBuffer
lexemeToBuffer sb@(SB a l s c)
  | s == c    = SB a 0 s c
  | otherwise = let str = lexemeToString sb
                    n   = length str
                in SB (listArray (0, n - 1) (init str ++ "\NUL")) n 0 0
