# Argv read the C globals prog_argv/prog_argc through inline C (``..'' casm literals).
# nhc98 has getArgs. (The command line is a list of FastStrings, as in GHC.)
$_ = "module Argv ( argv ) where\nimport System (getArgs)\nimport System.IO.Unsafe (unsafePerformIO)\nimport FastString\n\nargv :: [FastString]\nargv = map mkFastString (unsafePerformIO getArgs)\n";
