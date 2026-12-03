#!/bin/sh
# On the x86-64 target (etch64): compile and run each hsc2hs program cross.sh queued, with the
# target's gcc and headers, in the same directory as on the i386 side (run.sh copies the tree's
# headers across). Each queue/<key>.args holds the directory, then the arguments hsc2hs gave hsc-cc.
Q=/usr/src/ghc622-x64/hsc
mkdir -p $Q/out
n=0; bad=0
for args in $Q/queue/*.args; do
  key=`basename $args .args`
  dir=`head -1 $args`
  set --
  while IFS= read -r a; do set -- "$@" "$a"; done <<EOT
`sed 1d $args`
EOT
  c=; for a do case "$a" in *_hsc_make.c) c=$a;; esac; done
  o=${c%.c}.o; p=${c%.c}
  if ( mkdir -p $dir/`dirname $c` && cd $dir && cp $Q/queue/$key.c $c && gcc "$@" && gcc $o -o $p && ./$p > $Q/out/$key.out ); then
    cp $Q/queue/$key.c $Q/out/$key.c; n=$((n+1))
  else echo "FAILED: $dir/$c"; bad=$((bad+1)); fi
done
echo "==> $n hsc2hs programs run on `uname -m`, $bad failed"
[ $bad = 0 ]
