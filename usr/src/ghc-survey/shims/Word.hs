-- Shim: GHC's hslibs "Word" module, on top of nhc98's Data.Word, plus the
-- bit-twiddling helpers GHC's version exported (used by compiler/utils/BitSet).
module Word (module Data.Word, bitAnd, bitOr, bitXor, bitCompl, bitLsh, bitRsh) where
import Data.Word
import Data.Bits

bitAnd, bitOr, bitXor :: Word32 -> Word32 -> Word32
bitAnd = (.&.)
bitOr  = (.|.)
bitXor = xor

bitCompl :: Word32 -> Word32
bitCompl = complement

bitLsh, bitRsh :: Word32 -> Int -> Word32
bitLsh = shiftL
bitRsh = shiftR
