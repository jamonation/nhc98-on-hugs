-- Shim: UgenUtil for nhc98. Same interface as ghc's parser/UgenUtil.lhs, but
-- the C parser's strings are read with foreign imports (peekCString) instead
-- of Addr# primitives and _ccall_.
module UgenUtil (module UgenUtil, Addr) where

import Foreign.Ptr
import Foreign.C.String (peekCString, peekCStringLen)
import Name
import SrcLoc		( mkSrcLoc, noSrcLoc, SrcLoc )
import FastString	( FastString, mkFastString, unpackFS )

type Addr = Ptr ()

foreign import ccall "ugenffi.h get_hstring_len"   c_get_hstring_len   :: Addr -> IO Int
foreign import ccall "ugenffi.h get_hstring_bytes" c_get_hstring_bytes :: Addr -> IO Addr

type UgnM a
  = (FastString,Module,SrcLoc)	   -- file, module and src_loc carried down
  -> IO a

returnUgn x stuff = return x

thenUgn x y stuff
  = x stuff	>>= \ z ->
    y z stuff

initUgn :: UgnM a -> IO a
initUgn action = action (mkFastString "",mkFastString "",noSrcLoc)

ioToUgnM :: IO a -> UgnM a
ioToUgnM x stuff = x

type ParseTree = Addr

type U_VOID_STAR = Addr
rdU_VOID_STAR ::  Addr -> UgnM U_VOID_STAR
rdU_VOID_STAR x = returnUgn x

type U_long = Int
rdU_long ::  Int -> UgnM U_long
rdU_long x = returnUgn x

type U_stringId = FastString
rdU_stringId :: Addr -> UgnM U_stringId
rdU_stringId s
  = ioToUgnM (peekCString (castPtr s)) `thenUgn` \ str ->
    returnUgn (mkFastString str)

type U_numId = Int
rdU_numId :: Addr -> UgnM U_numId
rdU_numId i = rdU_stringId i `thenUgn` \ y -> returnUgn ((read (unpackFS y))::Int)

type U_hstring = FastString
rdU_hstring :: Addr -> UgnM U_hstring
rdU_hstring x
  = ioToUgnM (c_get_hstring_len   x)  `thenUgn` \ len ->
    ioToUgnM (c_get_hstring_bytes x)  `thenUgn` \ bytes ->
    ioToUgnM (peekCStringLen (castPtr bytes, len)) `thenUgn` \ str ->
    returnUgn (mkFastString str)

setSrcFileUgn :: FastString -> UgnM a -> UgnM a
setSrcFileUgn file action stuff@(_,mod,loc) = action (file,mod,loc)

getSrcFileUgn :: UgnM FastString
getSrcFileUgn stuff@(file,mod,loc) = returnUgn file stuff

setSrcModUgn :: Module -> UgnM a -> UgnM a
setSrcModUgn mod action stuff@(file,_,loc) = action (file,mod,loc)

getSrcModUgn :: UgnM Module
getSrcModUgn stuff@(file,mod,loc) = returnUgn mod stuff

mkSrcLocUgn :: U_long -> (SrcLoc -> UgnM a) -> UgnM a
mkSrcLocUgn ln action (file,mod,_)
  = action loc (file,mod,loc)
  where
    loc = mkSrcLoc file ln

getSrcLocUgn :: UgnM SrcLoc
getSrcLocUgn stuff@(file,mod,loc) = returnUgn loc stuff
