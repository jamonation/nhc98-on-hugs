# -dsource-stats printer: its local numeric-pattern helpers hit nhc98's missing
# class-context inference for local bindings; the statistics are debug output only.
s/^ppSourceStats \(HsModule.*\z/ppSourceStats _ = text "(source statistics not available in this build)"\n/ms;
