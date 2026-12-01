module Main where
main :: IO ()
main = do
  putStrLn "hello from GHC 2.10, built by GHC 0.29"
  print (sum [1..100 :: Int])
