-----------------------------------------------------------------------------
A hand-written parser for Happy's grammar files, replacing src/Parser.hs.

Happy 1.6 ships src/Parser.hs, which Happy 1.3 generated from src/Parser.ly:
every Happy release since 0.8 (1996) ships a parser made by an earlier Happy.
This module parses the same language (the grammar in Parser.ly) by recursive
descent, so a first Happy can be built without any Happy-generated input. That
Happy then generates Parser.hs from Parser.ly in the usual way.

It is plain Haskell 98, compiled by nhc98 (and meant for MicroHs too). It uses
Happy's own lexer and data types, unchanged: everything after this step in
Happy (the LALR tables, the code it writes) is Happy's original code.

How to check this file
----------------------

1. "The grammar" at the end has one function per rule of src/Parser.ly, with
   the same name and the rule quoted above it (with its line in Parser.ly).
   Put the two side by side. Parser.ly writes lists left-recursively and
   reverses them; here many0/many1 build them in order: the result is the same.

2. Everything before it is small machinery: the token stream (Tokens), a parser
   type that allows do-notation (Parse), and helpers that look at or consume
   the next token (Looking and consuming). Every choice in the grammar looks at
   the next token only; nothing backs up.

3. Reading cannot settle the two places where this parser must copy the
   generated one's exact behaviour: the line number stored with each production,
   and the text of error messages (both explained below). ParseCmp.hs checks
   them: it runs this parser and the shipped generated one on every grammar in
   the corpus, on every prefix of each, and on each with one line deleted, and
   requires identical results. happy.sh boot runs it; it must report no
   differences for all 14 grammars.

Line numbers and errors: the generated parser takes tokens from Happy's lexer
(%lexer) one at a time and always reads one token past what it has shifted. So:
 * the line it sees at any point is the line after the most recently lexed
   token (the lexer counts newlines inside {code} blocks too);
 * a production's line ({% \s l -> ... } in Parser.ly) is the line after the
   token that follows the production;
 * a parse error is reported at the line after the offending token;
 * a lexical error surfaces when the parser asks for the bad token.
-----------------------------------------------------------------------------

> module Parser (ourParser, AbsSyn) where

> import Control.Applicative (Applicative(..))
> import ParseMonad (P, ParseResult(..))
> import AbsSyn (AbsSyn(..), Directive(..))
> import Lexer (lexer, Token(..), TokenId(..))

From Happy's own modules: P a = String -> Int -> ParseResult a (input and line
in, OkP result or FailP message out); Token is TokenInfo text id, TokenKW id or
TokenEOF; TokenId names the kinds of token (TokId, TokCodeQuote, TokColon, ...).

> ourParser :: P AbsSyn
> ourParser s l =
>       case run parser (tokens s l) of
>         Left err     -> FailP err
>         Right (a, _) -> OkP a

-----------------------------------------------------------------------------
Tokens

The whole input as a lazy list of tokens, each with the line after it. A
lexical error ends the list; it is reported only if the parser reaches it.

> data Lexed = Tok Token Int | LexErr String

> tokens :: String -> Int -> [Lexed]
> tokens s l =
>       case lexer (\t s' l' -> OkP (t, s', l')) s l of
>         FailP e                -> [LexErr e]
>         OkP (TokenEOF, _, l')  -> [Tok TokenEOF l']
>         OkP (t, s', l')        -> Tok t l' : tokens s' l'

The kind of the next token (Nothing at end of input or at a lexical error).

> kindOf :: [Lexed] -> Maybe TokenId
> kindOf (Tok (TokenInfo _ i) _ : _) = Just i
> kindOf (Tok (TokenKW i) _ : _)     = Just i
> kindOf _                           = Nothing

The error for the remaining input, worded as the generated parser words it.

> failAt :: [Lexed] -> Either String b
> failAt (LexErr err : _) = Left err
> failAt (Tok _ l : _)    = Left (show l ++ ": Parse error\n")
> failAt []               = Left "Parse error at end of input\n" -- not reached: the
>                                                   -- list ends in TokenEOF or LexErr

-----------------------------------------------------------------------------
Parse

A parser takes the remaining tokens and returns a result with the tokens left
over, or an error message. The instances only make do-notation available
(Monad; Functor and Applicative because MicroHs requires them for Monad). All
four Applicative methods are defined here: nhc98 does not link Happy with its
base library, where the default *> and <* live.

> newtype Parse a = Parse ([Lexed] -> Either String (a, [Lexed]))

> run :: Parse a -> [Lexed] -> Either String (a, [Lexed])
> run (Parse p) = p

> instance Monad Parse where
>     return a = Parse (\ts -> Right (a, ts))
>     p >>= k  = Parse (\ts -> case run p ts of
>                                Left err       -> Left err
>                                Right (a, ts') -> run (k a) ts')

> instance Functor Parse where
>     fmap f p = p >>= \a -> return (f a)

> instance Applicative Parse where
>     pure      = return
>     pf <*> pa = pf >>= \f -> pa >>= \a -> return (f a)
>     pa *> pb  = pa >>= \_ -> pb
>     pa <* pb  = pa >>= \a -> pb >>= \_ -> return a

-----------------------------------------------------------------------------
Looking and consuming

> nextKind :: Parse (Maybe TokenId)
> nextKind = Parse (\ts -> Right (kindOf ts, ts))

> lookingAt :: TokenId -> Parse Bool
> lookingAt i = do
>     k <- nextKind
>     return (k == Just i)

> parseError :: Parse a
> parseError = Parse failAt

A keyword token of the given kind (or an error).

> kw :: TokenId -> Parse ()
> kw i = Parse f
>   where f (Tok (TokenKW j) _ : rest) | i == j = Right ((), rest)
>         f ts                                  = failAt ts

A keyword token of the given kind, if it is next.

> optKw :: TokenId -> Parse ()
> optKw i = do
>     present <- lookingAt i
>     if present then kw i else return ()

The text of a token of the given kind (an identifier or a {code} block).

> info :: TokenId -> Parse String
> info i = Parse f
>   where f (Tok (TokenInfo s j) _ : rest) | i == j = Right (s, rest)
>         f ts                                      = failAt ts

> ident :: Parse String
> ident = info TokId

> code :: Parse String
> code = info TokCodeQuote

> eof :: Parse ()
> eof = Parse f
>   where f ts@(Tok TokenEOF _ : _) = Right ((), ts)
>         f ts                      = failAt ts

The line after the next token, without consuming it: a production's line.
Asking for it is where a lexical error in that token shows up, as in the
generated parser.

> lineAfterNext :: Parse Int
> lineAfterNext = Parse f
>   where f ts@(Tok _ l : _) = Right (l, ts)
>         f ts               = failAt ts

One or more / zero or more p, continuing while start says so.

> many1 :: Parse Bool -> Parse a -> Parse [a]
> many1 start p = do
>     x  <- p
>     xs <- many0 start p
>     return (x : xs)

> many0 :: Parse Bool -> Parse a -> Parse [a]
> many0 start p = do
>     more <- start
>     if more then many1 start p else return []

-----------------------------------------------------------------------------
The grammar (Parser.ly, rule by rule)

parser : optCode tokInfos "%%" rules optCode                    (lines 42-44)
tokInfos : one or more tokInfo                                  (lines 64-66)
rules    : one or more rule                                     (lines 46-48)

> parser :: Parse AbsSyn
> parser = do
>     hd    <- optCode
>     dirs  <- many1 lookingAtDirective tokInfo
>     kw TokDoublePercent
>     rules <- many1 (lookingAt TokId) rule
>     tl    <- optCode
>     eof
>     return (AbsSyn hd dirs rules tl)

> lookingAtDirective :: Parse Bool
> lookingAtDirective = do
>     k <- nextKind
>     return (k `elem` map Just [TokSpecId_TokenType, TokSpecId_Token,
>                                TokSpecId_Name, TokSpecId_Lexer, TokSpecId_Monad])

rule : id "::" code ":" prods                                   (lines 50-53)
     | id "::" code id ":" prods        (the second id is read and ignored)
     | id ":" prods

> rule :: Parse (String, [([String],String,Int)], Maybe String)
> rule = do
>     name  <- ident
>     typed <- lookingAt TokDoubleColon
>     if typed
>         then do
>             kw TokDoubleColon
>             ty    <- code
>             extra <- lookingAt TokId
>             if extra then ident >> return () else return ()
>             kw TokColon
>             ps <- prods
>             return (name, ps, Just ty)
>         else do
>             kw TokColon
>             ps <- prods
>             return (name, ps, Nothing)

prods : prod "|" prods | prod                                   (lines 56-58)

> prods :: Parse [([String],String,Int)]
> prods = do
>     p    <- prod
>     more <- lookingAt TokBar
>     if more
>         then do
>             kw TokBar
>             ps <- prods
>             return (p : ps)
>         else return [p]

prod : ids code ";" | ids code     (with the line, see the top) (lines 60-62)
ids  : zero or more id                                          (lines 84-86)

> prod :: Parse ([String],String,Int)
> prod = do
>     ids <- many0 (lookingAt TokId) ident
>     c   <- code
>     optKw TokSemiColon
>     l   <- lineAfterNext
>     return (ids, c, l)

tokInfo : spec_tokentype code                                   (lines 68-74)
        | spec_token tokenSpecs   (tokenSpecs: one or more tokenSpec, 76-79)
        | spec_name id
        | spec_lexer code code
        | spec_monad code
        | spec_monad code code code

> tokInfo :: Parse (Directive String)
> tokInfo = do
>     k <- nextKind
>     case k of
>       Just TokSpecId_TokenType -> do
>           kw TokSpecId_TokenType
>           t <- code
>           return (TokenType t)
>       Just TokSpecId_Token -> do
>           kw TokSpecId_Token
>           specs <- many1 (lookingAt TokId) tokenSpec
>           return (TokenSpec specs)
>       Just TokSpecId_Name -> do
>           kw TokSpecId_Name
>           n <- ident
>           return (TokenName n)
>       Just TokSpecId_Lexer -> do
>           kw TokSpecId_Lexer
>           a <- code
>           b <- code
>           return (TokenLexer a b)
>       Just TokSpecId_Monad -> do
>           kw TokSpecId_Monad
>           a     <- code
>           three <- lookingAt TokCodeQuote
>           if three
>               then do
>                   b <- code
>                   c <- code
>                   return (TokenMonad a b c)
>               else return (TokenMonad a ">>=" "return")
>       _ -> parseError

tokenSpec : id code                                             (lines 81-82)

> tokenSpec :: Parse (String, String)
> tokenSpec = do
>     i <- ident
>     c <- code
>     return (i, c)

optCode : code | <empty>                                        (lines 91-93)

> optCode :: Parse (Maybe String)
> optCode = do
>     present <- lookingAt TokCodeQuote
>     if present
>         then do
>             c <- code
>             return (Just c)
>         else return Nothing
