# GHC-internal import; chr/ord come from GhcCompat
s/^import PrelBase\s*\([^\n]*\)\s*\n//mg;
# Word#/Int# bit twiddling -> plain Int arithmetic (tags are < 128, so 8 bits at the top of 32 fit)
s/^w2i x = word2Int# x.*?shiftr x y = shiftRA# x y\n/mkUnique c i = MkUnique (ord c * 16777216 + i)\n\nunpkUnique (MkUnique u) = (chr (u `div` 16777216), u `mod` 16777216)\n/ms;
# the base-62 digit table was a primitive ByteArray; use a String
s/^iToBase62 n\@\(I# n#\).*?fill_in ch_array \(i\+1\) lim str\n/iToBase62 n\n  = if n < 62 then char (chars62 !! n)\n    else case quotRem n 62 of (q, r) -> (<>) (iToBase62 q) (char (chars62 !! r))\n\nchars62 :: String\nchars62 = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"\n/ms;
