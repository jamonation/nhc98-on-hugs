# nhc98 resolves a `where`-bound name to the *pattern* variable of the same name (Haskell 98 says
# the where binding shadows it).  occAnal's Lam clause binds `body` in the pattern AND in
# `(binders,body) = collectValBinders expr`, so nhc98 analysed the wrong body and the lambda
# came out with an extra binder (\x1 x2 -> C  became  \x1 x2 -> \x2 -> C).
s/^occAnal env expr\@\(Lam \(ValBinder binder\) body\)\n/occAnal env expr\@(Lam (ValBinder _) _)\n/m;
