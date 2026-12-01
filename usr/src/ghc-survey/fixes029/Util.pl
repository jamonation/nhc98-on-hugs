# Haskell 1.2 had no "do" keyword; the function is called do. Rename it.
s/= do \[\] xs/= do_it [] xs/;
s/^   do done/   do_it done/mg;
s/= do \(x:done\)/= do_it (x:done)/;
s/= do done xs/= do_it done xs/;
