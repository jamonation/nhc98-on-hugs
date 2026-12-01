# Haskell 1.2 had no Maybe in its Prelude; GHC 0.29 defines its own. Use the Prelude's.
s/^data Maybe a\s*\n\s*=\s*Nothing\s*\n\s*\|\s*Just a\s*\n//m;
