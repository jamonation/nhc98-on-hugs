# Lex memoised character classes in ByteArrays; plain predicates do the same.
s/^id_arr ::.*?\n\s+1#? -> True[ \t]*\n/is_id_char c = isAlphanum c || is_sym c\n/ms;
s/^mod_arr ::.*?\n\s+1#? -> True[ \t]*\n/is_mod_char c = isAlphanum c || c == '_' || c == '\\''\n/ms;
# FastString is abstract here (newtype), so don't take it apart
s/l\@\(FastString u# l# ba#\)/l/g;
s/FastString u# l# ba#/l/g;
