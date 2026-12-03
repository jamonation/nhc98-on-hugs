-- Differential test: the hand-written Parser (happy/Parser.lhs) against the
-- parser Happy 1.6 ships (src/Parser.hs, Happy 1.3 output, renamed SeedParser).
-- For each grammar file it compares the two parsers on the whole file, on every
-- prefix of k lines, and on the file with line k deleted, so the error paths and
-- the line numbers are checked as well as the successful parses.
-- Usage: ParseCmp file.y|file.ly ...   Prints one line per file; exits 1 on a difference.
module Main where

import qualified Parser
import qualified SeedParser
import ParseMonad
import AbsSyn
import System (getArgs, exitWith, ExitCode(..))
import List (isSuffixOf)

main :: IO ()
main = getArgs >>= \files -> mapM checkFile files >>= \oks ->
       if and oks then putStrLn "ParseCmp: no differences"
                  else putStrLn "ParseCmp: DIFFERENCES" >> exitWith (ExitFailure 1)

checkFile :: String -> IO Bool
checkFile f =
  readFile f >>= \txt ->
  let src  = if ".ly" `isSuffixOf` f then deLitify txt else txt
      ls   = lines src
      n    = length ls
      vars = ("whole", src)
           : [ ("first " ++ show k ++ " lines", unlines (take k ls)) | k <- [0..n] ]
          ++ [ ("line " ++ show k ++ " deleted", unlines (take (k-1) ls ++ drop k ls)) | k <- [1..n] ]
      res  = [ (name, a, b) | (name, s) <- vars,
                              let a = render (Parser.ourParser s 1),
                              let b = render (SeedParser.ourParser s 1) ]
      bad  = [ (name, a, b) | (name, a, b) <- res, a /= b ]
      oks  = length [ () | (_, a, _) <- res, take 3 a == "OkP" ]
  in case bad of
       [] -> putStrLn (f ++ ": " ++ show (length res) ++ " variants agree ("
                       ++ show oks ++ " parse, " ++ show (length res - oks) ++ " fail)") >> return True
       ((name, a, b) : _) ->
             putStrLn (f ++ ": DIFF on " ++ name ++ " (" ++ show (length bad) ++ " variants differ)")
          >> putStrLn ("  hand-written: " ++ take 300 a)
          >> putStrLn ("  shipped:      " ++ take 300 b)
          >> return False

render :: ParseResult AbsSyn -> String
render (FailP e) = "FailP " ++ show e
render (OkP (AbsSyn hd dirs rules tl)) =
  "OkP " ++ show hd ++ " " ++ concatMap dir dirs ++ " " ++ show rules ++ " " ++ show tl

dir :: Directive String -> String
dir (TokenType t)      = "[tokentype " ++ show t ++ "]"
dir (TokenSpec s)      = "[token " ++ show s ++ "]"
dir (TokenName n)      = "[name " ++ show n ++ "]"
dir (TokenLexer a b)   = "[lexer " ++ show a ++ " " ++ show b ++ "]"
dir (TokenMonad a b c) = "[monad " ++ show a ++ " " ++ show b ++ " " ++ show c ++ "]"

-- Happy's Main.deLitify, unchanged
deLitify :: String -> String
deLitify = deLit
 where
      deLit ('>':' ':r)  = deLit1 r
      deLit ('>':'\t':r) = '\t' : deLit1 r
      deLit ('>':r)      = error "Error when de-litify-ing"
      deLit ('\n':r)     = '\n' : deLit r
      deLit r            = deLit2 r
      deLit1 ('\n':r)    = '\n' : deLit r
      deLit1 (c:r)       = c : deLit1 r
      deLit1 []          = []
      deLit2 ('\n':r)    = '\n' : deLit r
      deLit2 (c:r)       = deLit2 r
      deLit2 []          = []
