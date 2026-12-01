#!/bin/bash
# runs on the HOST
# Usage: woody-lint.sh FILE...
# Flags shell constructs that Debian Woody's userland (bash 2.05, sed 3.02,
# grep 2.4, find 4.1, tar 1.13) cannot run. Prints FILE:LINE: <construct>;
# exits 1 if anything was found. Comment lines and lines containing
# "woody-lint: host" are skipped.
NAMES=(); RES=()
add() { NAMES[${#NAMES[@]}]=$1; RES[${#RES[@]}]=$2; }
add 'array append a+=(...)'        '[A-Za-z_0-9]\+=\('
add '[[ =~ ]]'                     '\[\[.*=~'
add 'pipefail'                     'pipefail'
add 'case-changing ${v,,} ${v^^}'  '\$\{[A-Za-z_0-9]+(,,|\^\^)'
add 'mapfile/readarray'            '(^|[^A-Za-z_0-9])(mapfile|readarray)([^A-Za-z_0-9]|$)'
add 'sed -i (Woody sed 3.02 has no -i)' '(^|[^A-Za-z_0-9])sed +(-[A-Za-z]+ +|-e +[^ ]+ +)*(-[A-Za-z]*i|--in-place)'
add 'sed -i (trailing)'            '(^|[^A-Za-z_0-9])sed .* -i( |$)'
add 'grep -o (Woody grep 2.4)'     '(^|[^A-Za-z_0-9])grep +(-[A-Za-z]+ +)*(-[A-Za-z]*o|--only-matching)'
add 'grep --include'               'grep .*--include'
add 'find -delete'                 '(^|[^A-Za-z_0-9])find .* -delete'
add 'tar --strip-components'       '--strip-components'
add 'timeout (not on Woody)'       '(^|[;&|( ])timeout +[0-9]'
add 'sha256sum (not on Woody)'     'sha256sum'
add 'ps (not on Woody)'            '(^|[;&|(] *)ps( |$)'
add 'file(1) (not on Woody)'       '(^|[;&|(] *)file +[^=]'
rc=0
for f in "$@"; do
  n=0
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n+1))
    case $line in *"woody-lint: host"*) continue;; esac
    case $line in [[:space:]]*"#"*|"#"*) t=${line#"${line%%[![:space:]]*}"}; case $t in "#"*) continue;; esac;; esac
    i=0
    while [ $i -lt ${#RES[@]} ]; do
      if [[ $line =~ ${RES[$i]} ]]; then echo "$f:$n: ${NAMES[$i]}"; rc=1; break; fi
      i=$((i+1))
    done
  done < "$f"
done
exit $rc
