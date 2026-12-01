# a pattern-bound numeric literal needs its type (nhc98 does not default here)
s/^(\s+)tbl = \[\n(\s+\(charPrimTyCon)/$1tbl :: [(TyCon, (Id, TyCon, Int))]\n$1tbl = [\n$2/m;
# Without hi-boot the module's value names sit in one recursive group with their users, so a
# signature-less "xxxTy = mkTyConTy ..." is no longer generalised: say it is polymorphic.
{ my %sig; $sig{$1} = 1 while /^(\w+Ty)\s*::/mg;
  s/^(\w+Ty)(\s*=\s*(?:mkTyConTy|mkListTy|mkStateTy|mkStatePrimTy)\b)/ $sig{$1} ? "$1$2" : "$1 :: GenType flexi\n$1$2" /mge; }
