-- Shim: GHC's hslibs "ST" module for nhc98 (whose base does not build
-- Control.Monad.ST). ST is just IO underneath; runST is not rank-2 here, so it
-- is not safe for general use, but it is enough to run a bootstrap compiler.
module ST
  ( ST, runST, fixST, unsafeInterleaveST, stToIO, ioToST
  , STRef, newSTRef, readSTRef, writeSTRef
  ) where

import System.IO (fixIO)
import Data.IORef
import System.IO.Unsafe (unsafePerformIO, unsafeInterleaveIO)

newtype ST s a = ST (IO a)

unST :: ST s a -> IO a
unST (ST m) = m

instance Functor (ST s) where
  fmap f (ST m) = ST (fmap f m)

instance Monad (ST s) where
  return x       = ST (return x)
  ST m >>= k     = ST (m >>= \a -> unST (k a))

ioToST :: IO a -> ST s a
ioToST = ST

runST :: ST s a -> a
runST (ST m) = unsafePerformIO m

fixST :: (a -> ST s a) -> ST s a
fixST f = ST (fixIO (\a -> unST (f a)))

unsafeInterleaveST :: ST s a -> ST s a
unsafeInterleaveST (ST m) = ST (unsafeInterleaveIO m)

stToIO :: ST s a -> IO a
stToIO (ST m) = m

newtype STRef s a = STRef (IORef a)

-- (no Eq instance: nhc98's IORef has none)

newSTRef :: a -> ST s (STRef s a)
newSTRef x = ST (fmap STRef (newIORef x))

readSTRef :: STRef s a -> ST s a
readSTRef (STRef r) = ST (readIORef r)

writeSTRef :: STRef s a -> a -> ST s ()
writeSTRef (STRef r) x = ST (writeIORef r x)
