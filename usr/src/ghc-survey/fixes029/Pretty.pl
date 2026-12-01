# pattern binding under a class context trips nhc98; use snd instead
s/let \(_, u\) = floatRange x/let u = snd (floatRange x)/;
