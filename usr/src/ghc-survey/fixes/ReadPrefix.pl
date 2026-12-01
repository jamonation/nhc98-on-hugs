# parser entry and the lexer's input_filename global via foreign imports (see ugen2ffi.pl / ugenffi.h)
s/_ccall_ hspmain\s*>>= \\ pt -> -- call the Yacc parser!/c_hsp_run >>= \\ pt -> c_input_filename >>= \\ fnp -> peekCString fnp >>= \\ fnstr ->/;
s/mkFastCharString ``input_filename''/mkFastCharString fnstr/;
s/^(import qualified FastString)/import Foreign.C.String (peekCString)\nimport Foreign.Ptr (Ptr)\n$1/m;
$_ .= "\nforeign import ccall \"ugenffi.h hsp_run\" c_hsp_run :: IO (Ptr ())\nforeign import ccall \"ugenffi.h hsp_input_filename\" c_input_filename :: IO (Ptr a)\n";
