set -e
P=/w/p302/compiler/parser
rm -rf /bo/build/parser; mkdir -p /bo/build/parser
cp $P/hslexer.flex $P/hsparser.y /bo/build/parser/
cd /bo/build/parser
/w/inbo sh -c 'cd /build/parser && flex -s -t hslexer.flex > hslexer.c && bison -d -v -b hsparser hsparser.y && ls -la'
echo ---; diff <(sed 's/[0-9]*//g' hslexer.c) <(sed 's/[0-9]*//g' $P/hslexer.c) | wc -l || true
cmp hsparser.tab.c $P/hsparser.tab.c && echo "tab.c identical to shipped" || echo "tab.c differs"
cmp hslexer.c $P/hslexer.c && echo "hslexer.c identical to shipped" || echo "hslexer.c differs"
