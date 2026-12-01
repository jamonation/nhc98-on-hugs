# GHC-internal IO representation and the C genSym counter
s/^import IOBase\s*\([^\n]*\)\s*\n/import Data.IORef\nimport System.IO.Unsafe (unsafePerformIO, unsafeInterleaveIO)\n/m;
s/^w2i x = [^\n]*\n//m; s/^i2w x = [^\n]*\n//m; s/^i2w_s x = [^\n]*\n//m;
s/^mkSplitUniqSupply \(C# c#\).*?^    mk_supply#\n/mkSplitUniqSupply c\n  = let\n\tmask = fromEnum c * 16777216\n\tmk_supply\n\t  = unsafeInterleaveIO (\n\t\tmk_unique   >>= \\ uniq ->\n\t\tmk_supply   >>= \\ s1 ->\n\t\tmk_supply   >>= \\ s2 ->\n\t\treturn (MkSplitUniqSupply uniq s1 s2)\n\t    )\n\tmk_unique = readIORef genSymCounter >>= \\ u -> writeIORef genSymCounter (u+1) >> return (mask + u)\n    in\n    mk_supply\n\ngenSymCounter :: IORef Int\ngenSymCounter = unsafePerformIO (newIORef 0)\n/ms;
