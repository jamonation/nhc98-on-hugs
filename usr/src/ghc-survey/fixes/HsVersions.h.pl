# CHK_Ubiq() is "debugging consistency check" only: in the non-GHC branch it imports
# Ubiq (which re-exports Unique/UniqFM), creating the import cycle
#   Ubiq -> UniqFM -> Outputable -> CmdLineOpts -> Argv -> Ubiq
# that GHC broke with hi-boot files. Keep its other import (FastString).
s/^(\s*#\s*define\s+CHK_Ubiq)\s+IMPORT_DELOOPER\(Ubiq\)\s*;\s*(import FastString)/$1 $2/mg;
# The Ordering constructors are only #defined in the GHC branches of HsVersions.h.
s/^(\s*#\s*define\s+CCALL_THEN\s+thenPrimIO\s*\n)/$1# define _CMP_TAG Ordering\n# define _tagCmp compare\n# define _LT LT\n# define _EQ EQ\n# define _GT GT\n/m;
# GHC's ST/array type and function names, which the compiler spells with a leading underscore.
s/^(\s*#\s*define\s+CCALL_THEN\s+thenPrimIO\s*\n)/$1# define _runST runST\n# define _ST ST\n# define _MutableArray MutableArray\n# define _RealWorld ()\n/m;
# Use the FastString module (a newtype over String in our shim) everywhere, not just when
# __GLASGOW_HASKELL__ >= 23: instances on FastString and the SLIT/_PK_/_UNPK_ macros must agree.
s/^#if __GLASGOW_HASKELL__ >= 23\s*\n/#if 1\n/m;
# SLIT(x) is "(mkFastCharString# (x#))": the unboxed-literal suffix `x#` is lost by cpphs, which
# strips the '#' of names like "Char#" and "ord#" (so wired-in primitive names would not match).
s/\(FastString\.mkFastCharString# \(x#\)\)/(FastString.mkFastCharString_hash (x))/;
