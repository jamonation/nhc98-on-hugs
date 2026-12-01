# GHC-internal Array constructors; nhc98 only needs the ordinary Array type
s/^import (?:Arr|PrelArr)Base?\s*\(\s*Array\(\.\.\)\s*\)\s*\n//mg;
s/^import PrelArr\s*\(\s*Array\(\.\.\)\s*\)\s*\n//mg;
# the primitive indexArray# lookup becomes ordinary indexing
s/import Array\s*\(\s*array,\s*\(\/\/\)\s*\)/import Array ( array, (\/\/), (!), Array )/;
s/case sw_tbl of \{\s*(?:ARRAY|Array) bounds_who_needs_'em stuff ->\s*\\ switch ->\s*case \(indexArray# stuff \(([^\n]*?)\)\) of\s*(?:LIFT|Lift) v -> v\s*\}/\\ switch -> sw_tbl ! ($1)/s;
