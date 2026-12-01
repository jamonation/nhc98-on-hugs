# nhc98 will not infer class contexts for these members of a large recursive group
s/^(ppr_binds EmptyBinds = empty)/ppr_binds :: (NamedThing id, Outputable id, Outputable pat)\n           => HsBinds flexi id pat -> SDoc\n$1/m;
s/^(ppr_monobind EmptyMonoBinds = empty)/ppr_monobind :: (NamedThing id, Outputable id, Outputable pat)\n              => MonoBinds flexi id pat -> SDoc\n$1/m;
s/^(ppr_sig \(Sig var ty _\))/ppr_sig :: (NamedThing name, Outputable name) => Sig name -> SDoc\n$1/m;
