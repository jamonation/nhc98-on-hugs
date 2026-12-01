-- Shim: GHC 2.0x's PreludeGlaST (ST monad, mutable arrays and variables) on top of
-- the ST shim and nhc98's own IOArray/IORef. Not rank-2 safe; fine for bootstrapping.
module PreludeGlaST
  ( module ST
  , thenST, thenST_, seqST, returnST, thenStrictlyST, returnStrictlyST
  , MutableVar, newVar, readVar, writeVar
  , MutableArray, newArray, readArray, writeArray, boundsOfArray
  ) where

import ST
import Data.IORef
import Data.Array

thenST :: ST s a -> (a -> ST s b) -> ST s b
thenST = (>>=)

thenST_ :: ST s a -> ST s b -> ST s b
thenST_ m k = m >>= \_ -> k

seqST :: ST s a -> ST s b -> ST s b
seqST = thenST_

returnST :: a -> ST s a
returnST = return

thenStrictlyST :: ST s a -> (a -> ST s b) -> ST s b
thenStrictlyST = (>>=)

returnStrictlyST :: a -> ST s a
returnStrictlyST = return

newtype MutableVar s a = MutableVar (IORef a)

newVar :: a -> ST s (MutableVar s a)
newVar x = ioToST (newIORef x >>= \r -> return (MutableVar r))

readVar :: MutableVar s a -> ST s a
readVar (MutableVar r) = ioToST (readIORef r)

writeVar :: MutableVar s a -> a -> ST s ()
writeVar (MutableVar r) x = ioToST (writeIORef r x)

-- immutable array in an IORef: writes are O(n), which is fine for bootstrap-sized graphs
newtype MutableArray s i e = MutableArray (IORef (Array i e))

newArray :: Ix i => (i, i) -> e -> ST s (MutableArray s i e)
newArray b x = ioToST (newIORef (listArray b (repeat x)) >>= \r -> return (MutableArray r))

readArray :: Ix i => MutableArray s i e -> i -> ST s e
readArray (MutableArray r) i = ioToST (readIORef r >>= \a -> return (a ! i))

writeArray :: Ix i => MutableArray s i e -> i -> e -> ST s ()
writeArray (MutableArray r) i x = ioToST (readIORef r >>= \a -> writeIORef r (accum (\_ new -> new) a [(i, x)]))

boundsOfArray :: Ix i => MutableArray s i e -> (i, i)
boundsOfArray _ = error "boundsOfArray: not supported by the shim"
