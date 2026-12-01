# nhc98 loses constructors imported selectively from a module that is also imported qualified
s/^import Pretty\s*\(\s*Doc,\s*Mode\(\.\.\),\s*TextDetails\(\.\.\),\s*fullRender\s*\)/import Pretty ( Doc, fullRender )\nimport PrettyCons ( Mode(..), TextDetails(..) )/m;
