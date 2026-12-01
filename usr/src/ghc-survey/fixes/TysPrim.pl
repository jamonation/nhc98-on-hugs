# see TysWiredIn.pl: keep the primitive type values polymorphic in the merged group
{ my %sig; $sig{$1} = 1 while /^(\w+Ty)\s*::/mg;
  s/^(\w+Ty)(\s*=\s*(?:mkTyConTy|mkListTy|mkStateTy|mkStatePrimTy)\b)/ $sig{$1} ? "$1$2" : "$1 :: GenType flexi\n$1$2" /mge; }
