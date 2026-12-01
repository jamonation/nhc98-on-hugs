cd /tmp/lib302G
cat > H2.hs <<'HS'
module Main where
import List (sort, nub)
data T = A | B Int deriving (Show, Eq)
fac :: Integer -> Integer
fac n = if n < 2 then 1 else n * fac (n-1)
main :: IO ()
main = do
  print (sum [1..100 :: Int])
  print (fac 25)
  print (sort [5,3,9,1,3 :: Int], nub [1,1,2,3,2 :: Int])
  print [A, B 3]
  print (show 3.14159, map (*2) [1.5, 2.5 :: Double])
  putStrLn (concatMap show "ab")
HS
/tmp/hsc302G +RTS -H32m -K64M -RTS -fglasgow-exts -fsimplify [ -ffloat-lets-exposing-whnf -ffloat-primops-ok -fcase-of-case -fdo-case-elim -freuse-con -fpedantic-bottoms -fmax-simplifier-iterations4 ] -i/tmp/lib302G -hifile=/tmp/lib302G/H2.hi -C=/tmp/lib302G/H2.hc ,-N < H2.hs; echo rc=$?
