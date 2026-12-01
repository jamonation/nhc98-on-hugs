#!/bin/bash
# Fixture for woody-lint.sh: one forbidden construct per line (12 hits expected).
a+=(x)
[[ $x =~ y ]]
set -o pipefail
echo ${v,,}
mapfile -t lines < f
sed -i 's/a/b/' f
grep -o abc f
grep --include='*.c' -r x .
find . -name '*.o' -delete
tar xzf f --strip-components=1
timeout 5 sleep 9
sha256sum f
