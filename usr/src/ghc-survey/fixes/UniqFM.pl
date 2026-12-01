# UniqFM's non-GHC fallback shiftR_ used `quot` (truncates toward zero). GHC uses an arithmetic
# shift (floors). nhc98's Int is 32-bit and wraps, and uniques are tag*2^24 + n, so the
# intermediate node values go negative; with `quot` the tree puts keys in the wrong place and
# lookups/inserts silently lose entries (this broke OccurAnal and so the simplifier).
s/^shiftR_ n p = n `quot` \(2 \^ p\)/shiftR_ n p = if p >= 31 then (if n < 0 then (-1) else 0) else n `div` (2 ^ p)/m;
