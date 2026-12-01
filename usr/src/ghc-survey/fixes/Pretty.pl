# Pretty.rational used a hand-written Rational->RealFloat conversion whose local
# pattern bindings nhc98's type checker rejects ("Context for RealFloat needed in
# left hand pattern"). Only Double is ever needed, so use the Prelude's.
s/^rational n = .*$/rational n = text (show (fromRational n :: Double))/m;
s/^fromRationalX ::.*?(?=^-- Compute the discrete log)//ms;
s/^huge ::.*\z//ms;
