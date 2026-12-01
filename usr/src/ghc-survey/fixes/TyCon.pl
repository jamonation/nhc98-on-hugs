# GHC's lexer read "__" as two wildcards; Haskell 98 reads one identifier
s/PrimTyCon _ __  _ rep/PrimTyCon _ _ _ _ rep/;
