module Main where
import Data.List (sort)
import Data.IORef
data T = A | B Int deriving (Show, Eq, Ord)
main :: IO ()
main = do
  putStrLn "Hello from GHC 6.2.2"
  r <- newIORef (0::Int)
  mapM_ (\i -> readIORef r >>= writeIORef r . (+i)) [1..100000]
  readIORef r >>= print
  print (sort [B 3, A, B 1], product [1..25 :: Integer])
  print (sum (map fromIntegral [1..1000::Int]) / (3.0 :: Double))
  print (minBound :: Int, maxBound :: Int)
