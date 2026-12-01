-- Shim: hbc's Word library (as used by GHC 0.29's BitSet) over nhc98's Data.Word/Data.Bits.
module Word (Word, bitAnd, bitOr, bitXor, bitCompl, bitLsh, bitRsh) where
import Data.Word (Word)
import Data.Bits

bitAnd, bitOr, bitXor :: Word -> Word -> Word
bitAnd = (.&.)
bitOr  = (.|.)
bitXor = xor

bitCompl :: Word -> Word
bitCompl = complement

bitLsh, bitRsh :: Word -> Int -> Word
bitLsh = shiftL
bitRsh = shiftR
