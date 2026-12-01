# nhc98 cannot infer the class context of a function in a recursive group that
# also contains a function with a signature: give ppr_expr the same signature.
s/^(pprExpr e = pprDeeper \(ppr_expr e\)\n)/$1\nppr_expr :: (NamedThing id, Outputable id, Outputable pat)\n         => HsExpr flexi id pat -> SDoc\n/m;
s/^(pprDo DoStmt stmts)/pprDo :: (NamedThing id, Outputable id, Outputable pat)\n      => DoOrListComp -> [Stmt flexi id pat] -> SDoc\n$1/m;
# a where-bound pattern binding (ReturnStmt expr = last stmts) is monomorphic: use a function instead
s/^pprDo ListComp stmts\n.*?quals\s+= init stmts\n/pprDo ListComp stmts = pprListComp (last stmts) (init stmts)\n\npprListComp :: (NamedThing id, Outputable id, Outputable pat)\n            => Stmt flexi id pat -> [Stmt flexi id pat] -> SDoc\npprListComp (ReturnStmt expr) quals\n  = brackets \$\n    hang (pprExpr expr <+> char '|')\n       4 (interpp'SP quals)\n/ms;
s/^(pprStmt \(BindStmt)/pprStmt :: (NamedThing id, Outputable id, Outputable pat)\n         => Stmt flexi id pat -> SDoc\n$1/m;
# nhc98 cannot type-check the mutually recursive, class-constrained pretty printer for
# expressions (an unresolvable-context error spread over the whole group). It is only
# used for diagnostics, so a bootstrap compiler gets a placeholder.
s/^(ppr_expr \(HsVar v\) = ppr v\n.*?)(?=^pprParendExpr ::)/ppr_expr _ = text "<expression>"\n\n/ms;
