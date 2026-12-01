-- Shim: GHC's SST (strict state transformer) for nhc98. GHC threads a primitive
-- State# token; here the token is an ordinary constructor, and every primitive
-- forces the incoming token before doing its effect (via unsafePerformIO), so
-- effects stay sequenced by data dependence exactly as in the original.
module SST
  ( SST, SST_R(..), FSST, FSST_R(..)
  , State_hash(..), realWorld_hash, RealWorld
  , runSST, sstToST, stToSST, ioToSST
  , thenSST, thenSST_, returnSST, fixSST
  , thenFSST, thenFSST_, returnFSST, failFSST
  , recoverFSST, recoverSST, fixFSST
  , unsafeInterleaveSST
  , newMutVarSST, readMutVarSST, writeMutVarSST
  , SSTRef
  ) where

import ST
import Data.IORef
import System.IO.Error (try)
import System.IO.Unsafe (unsafePerformIO)

data State_hash s = S_hash
type RealWorld = ()

realWorld_hash :: State_hash s
realWorld_hash = S_hash

type SST  s r     = State_hash s -> SST_R s r
type FSST s r err = State_hash s -> FSST_R s r err

data SST_R s r = SST_R r (State_hash s)

data FSST_R s r err
  = FSST_R_OK   r   (State_hash s)
  | FSST_R_Fail err (State_hash s)

-- run an IO action when (and only when) the incoming token has been forced
act :: State_hash s -> IO a -> a
act s io = s `seq` unsafePerformIO io

sstToST :: SST s r -> ST s r
sstToST sst = ioToST (return () >>= \_ -> case sst S_hash of SST_R r s' -> s' `seq` return r)

stToSST :: ST s r -> SST s r
stToSST st s = act s (stToIO st >>= \r -> return (SST_R r S_hash))

ioToSST :: IO a -> SST RealWorld (Either IOError a)
ioToSST io s = act s (try io >>= \r -> return (SST_R r S_hash))

runSST :: SST RealWorld r -> r
runSST m = case m realWorld_hash of SST_R r _ -> r

unsafeInterleaveSST :: SST s r -> SST s r
unsafeInterleaveSST m s = SST_R r s
  where SST_R r _ = m s

returnSST :: r -> SST s r
returnSST r s = SST_R r s

fixSST :: (r -> SST s r) -> SST s r
fixSST m s = result
  where result = m loop s
        SST_R loop _ = result

thenSST  :: SST s r -> (r -> State_hash s -> b) -> State_hash s -> b
thenSST m k s = case m s of SST_R r s' -> k r s'

thenSST_ :: SST s r -> (State_hash s -> b) -> State_hash s -> b
thenSST_ m k s = case m s of SST_R _ s' -> k s'

failFSST    :: err -> FSST s r err
fixFSST     :: (r -> FSST s r err) -> FSST s r err
recoverFSST :: (err -> FSST s r err) -> FSST s r err -> FSST s r err
recoverSST  :: (err -> SST s r) -> FSST s r err -> SST s r
returnFSST  :: r -> FSST s r err
thenFSST    :: FSST s r err -> (r -> FSST s r' err) -> FSST s r' err
thenFSST_   :: FSST s r err -> FSST s r' err -> FSST s r' err

thenFSST m k s = case m s of
  FSST_R_OK r s'     -> k r s'
  FSST_R_Fail err s' -> FSST_R_Fail err s'

thenFSST_ m k s = case m s of
  FSST_R_OK _ s'     -> k s'
  FSST_R_Fail err s' -> FSST_R_Fail err s'

returnFSST r s = FSST_R_OK r s
failFSST err s = FSST_R_Fail err s

recoverFSST recovery m s = case m s of
  FSST_R_OK r s'     -> FSST_R_OK r s'
  FSST_R_Fail err s' -> recovery err s'

recoverSST recovery m s = case m s of
  FSST_R_OK r s'     -> SST_R r s'
  FSST_R_Fail err s' -> recovery err s'

fixFSST m s = result
  where result = m loop s
        FSST_R_OK loop _ = result

newtype SSTRef s a = SSTRef (IORef a)

newMutVarSST   :: a -> SST s (SSTRef s a)
readMutVarSST  :: SSTRef s a -> SST s a
writeMutVarSST :: SSTRef s a -> a -> SST s ()

newMutVarSST x s = act s (newIORef x >>= \r -> return (SST_R (SSTRef r) S_hash))
readMutVarSST (SSTRef r) s = act s (readIORef r >>= \x -> return (SST_R x S_hash))
writeMutVarSST (SSTRef r) v s = act s (writeIORef r v >>= \_ -> return (SST_R () S_hash))
