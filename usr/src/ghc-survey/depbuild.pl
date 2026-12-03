#!/usr/bin/perl -w
# depbuild.pl - try to compile every module of an old GHC's compiler/ with nhc98,
# in dependency order, and classify why each one fails.
#
# Unlike compiling files one at a time, this follows the import graph: a module
# whose (own-tree) dependency failed is reported BLOCKED rather than guessed at,
# so cascades do not hide the root causes.
#
# Like GHC's own driver it unlits first (LaTeX \begin{code} or bird tracks),
# then runs the C preprocessor, then compiles. nhc98's -cpp runs cpphs *before*
# unlit, which breaks LaTeX-literate sources, so we unlit ourselves.
#
# usage: depbuild.pl <compiler-dir> <includes-dir> <outdir>
#   env: NHC98   path to script/nhc98
#        CPPHS   path to a cpphs binary (for --unlit)
#        DEUNBOX=1  run deunbox.pl over every module first (unboxed syntax -> Haskell 98)
#        FIXES   directory of <Module>.pl hand fix-ups (Perl s/// over the module text in $_)
#        SHIMS   directory of extra modules (.hs) standing in for missing libraries
#        HFLAGS  runtime flags for nhc98comp, e.g. "+RTS -H64M -K8M -RTS"
use strict;
use POSIX ();
use File::Find;
use Cwd qw(abs_path);

my ($cdir, $incdir, $out) = @ARGV;
die "usage: $0 compiler-dir includes-dir outdir\n" unless $out;
system("mkdir -p $out/src");
$_ = abs_path($_) for ($cdir, $incdir, $out);
my $nhc   = $ENV{NHC98} || '/usr/src/nhc98-1.22/script/nhc98';
my $cpphs = $ENV{CPPHS} || '/usr/src/nhc98-1.22/lib/x86_64-Linux/cpphs';

# Own unlit: cpphs --unlit also swallows #include lines without expanding the
# macros they define, so the later -cpp pass sees undefined macros.
sub unlit {
    my ($in, $outf) = @_;
    open(I, $in) or return; my @l = <I>; close I;
    my $latex = grep { /^\\begin\{code\}/ } @l;
    open(O, ">$outf") or return; my $in_code = 0;
    for (@l) {
        if ($latex) {
            if (/^\\begin\{code\}/) { $in_code = 1; print O "\n"; next }
            if (/^\\end\{code\}/)   { $in_code = 0; print O "\n"; next }
            if ($in_code) { print O $_ } elsif (/^>(.*)$/s) { print O " $1" } else { print O "\n" }
        } else {
            if (/^>(\s*#.*)$/s) { print O $1 }            # keep cpp directives at column 0
            elsif (/^>(.*)$/s) { print O " $1" } else { print O "\n" }
        }
    }
    close O;
}

# ---- collect modules and unlit them into $out/src --------------------------
my (%file, @dirs, %hdr);
find(sub {
    push @dirs, $File::Find::name if -d $_;
    $hdr{$_} ||= $File::Find::name if /\.h$/ && -f $_;
    if (/^(.*)\.l?hs$/ && -f $_) { $file{$1} ||= $File::Find::name }
}, $cdir);
if ($ENV{SHIMS} && -d $ENV{SHIMS}) {
    opendir(D, $ENV{SHIMS}); for (grep { /^(.*)\.hs$/ } readdir D) { /^(.*)\.hs$/; $file{$1} = "$ENV{SHIMS}/$_" } closedir D;
    opendir(D, $ENV{SHIMS}); for (grep { /\.h$/ } readdir D) { $hdr{$_} = "$ENV{SHIMS}/$_" } closedir D;
}
# cpphs 1.x (as shipped with nhc98) does not expand zero-argument function-like
# macros: "#define A() x" then "A()" stays "A()". Rewrite such macros to
# object-like ones, in a patched copy of each header and in every call site.
my (%zero, %cppfail);
for my $h (keys %hdr) {
    open(H, $hdr{$h}) or next; my @l = <H>; close H;
    for (@l) { if (/^\s*#\s*define\s+(\w+)\(\)/) { $zero{$1} = 1 } }
}
for my $h (keys %hdr) {
    open(H, $hdr{$h}) or next; my $t = do { local $/; <H> }; close H;
    $t =~ s/^(\s*#\s*define\s+\w+)\(\)/$1/mg;
    for my $z (keys %zero) { $t =~ s/\b$z\(\)/$z/g }
    $t =~ s{^(\s*#\s*include\s+")(?:\.\./)+includes/}{$1}mg;      # find sibling headers through -I
    if ($ENV{FIXES} && -f "$ENV{FIXES}/$h.pl") {      # hand fix-ups for headers too
        local $_ = $t; my $code = do { local (@ARGV, $/) = ("$ENV{FIXES}/$h.pl"); <> };
        eval $code; warn "fix $h: $@" if $@; $t = $_;
    }
    open(H, ">$out/src/$h") or die; print H $t; close H;
}
# literate C headers (includes/*.lh) become plain .h files, as GHC's build does
for my $lh (glob "$incdir/*.lh") { (my $h = $lh) =~ s{.*/}{}; $h =~ s/\.lh$/.h/; next if -f "$incdir/$h" || -f "$out/src/$h"; unlit($lh, "$out/src/$h") }
# hi-boot files list what a {-# SOURCE #-} import is needed for
my %boot;
for my $d (@dirs) { for my $hb (glob "$d/*.hi-boot") {
    open(HB, $hb) or next; my $t = do { local $/; <HB> }; close HB;
    (my $mn = $hb) =~ s{.*/}{}; $mn =~ s/\.hi-boot$//;
    $t =~ s/_declarations_.*//s; $t =~ s/^_interface_[^\n]*\n_exports_//s;
    my @n = grep { /^[\w']+$/ } split(/[\s;]+/, $t); shift @n if @n && $n[0] eq $mn;   # first token is the module itself
    $boot{$mn} = [@n];
} }
for my $m (keys %file) {
    my $f = $file{$m};
    if ($f =~ /\.lhs$/) { unlit($f, "$out/src/$m.hs") }
    else                { system("cp $f $out/src/$m.hs") }
    { open(Z, "$out/src/$m.hs") or next; my $t = do { local $/; <Z> }; close Z;
      for my $z (keys %zero) { $t =~ s/\b$z\(\)/$z/g }
      # zero-argument macros defined in the module itself
      $t =~ s/^(\s*#\s*define\s+\w+)\(\)/$1/mg;
      { my %lz; $lz{$1}++ while $t =~ /^\s*#\s*define\s+(\w+)[ \t]/mg;
        for my $z (keys %lz) { $t =~ s/\b\Q$z\E\(\)/$z/g } }
      $t =~ s{^(\s*#\s*include\s+")(?:\.\./)+includes/}{$1}mg;   # headers are found via -I
      # a {-# SOURCE #-} import that is only needed by pragmas (e.g. SPECIALIZE) is dropped
      { (my $code = $t) =~ s/\{-#.*?#-\}//sg; $code =~ s/\{-.*?-\}//sg; $code =~ s/--[^\n]*//g; $code =~ s/^[ \t]*import[^\n]*//mg;
        $t =~ s{^[ \t]*import\s+\{-#\s*SOURCE\s*#-\}\s+(\w+)[^\n]*\n}{
            my $mod = $1; my @n = @{ $boot{$mod} || [] };
            (@n && !grep { $code =~ /(?<![\w'])\Q$_\E(?![\w'])/ } @n) ? "\n" : $&
        }mge; }
      # GHC 3's lexer took any "--" run as a comment; Haskell 98 does not when a symbol follows (--=====)
      $t =~ s{^([ \t]*)(--+)(?=[!#\$%&*+./<=>?\@\\^|~:])}{$1$2 }mg;
      # C-style comments at column 0 (left over from the C-preprocessor era)
      $t =~ s{^/\*(.*?)\*/}{ my $n = ($1 =~ tr/\n//); "\n" x $n }msge;
      # cpphs treats // as a C++ comment, which breaks the array operator: hide it from cpphs
      $t =~ s{^((?:(?!--).)*?)//}{$1HSSLASHSLASH}mg while $t =~ m{^(?:(?!--).)*?//}m;
      open(Z, ">$out/src/$m.hs"); print Z $t; close Z }
    {   # preprocess here (not inside nhc98) so the import scan below sees macro-generated imports
        my $inc = join ' ', ("-I$out/src", "-I$incdir", map {"-I$_"} @dirs);
        my $r = `$cpphs +RTS -H64M -K8M -RTS --cpp --noline -DREALLY_HASKELL_1_3 -DPROJECTVERSION=302 -Di386_TARGET_ARCH=1 -Dlinux_TARGET_OS=1 -DOMIT_NATIVE_CODEGEN=1 $ENV{CPPX} $inc $out/src/$m.hs 2>&1 > $out/src/$m.hs.cpp`;
        if ($? == 0) { rename("$out/src/$m.hs.cpp", "$out/src/$m.hs"); open(Z, "$out/src/$m.hs"); my $u = do { local $/; <Z> }; close Z; $u =~ s/HSSLASHSLASH/\/\//g; open(Z, ">$out/src/$m.hs"); print Z $u; close Z }
        else { $r =~ s/\s+/ /g; $cppfail{$m} = substr($r,0,160); unlink "$out/src/$m.hs.cpp" }
    }
    if ($m ne 'GhcCompat' && -f "$ENV{SHIMS}/GhcCompat.hs") {   # names GHC's own Prelude exported
        open(Z, "$out/src/$m.hs") or next; my $t = do { local $/; <Z> }; close Z;
                if ($ENV{DO_IDENT}) { $t =~ s{^(.*)$}{ my $x=$1; $x =~ s/(?<![\w'"])do(?![\w'"])/do_it/g unless $x =~ m{^\s*(--|#)}; $x }gem }  # Haskell 1.2: no do-notation, do is an ordinary name
                $t =~ s{_scc_\s+"[^"]*"}{}g;      # SCC annotations
                $t =~ s/(?<![\w'])__(?![\w'])/_ _/g;      # GHC read a lone __ pattern as two wildcards
                # record puns C {a, b} -> C {a = a, b = b}
                $t =~ s{([A-Z][\w']*\s*)\{\s*([a-z][\w']*(?:\s*,\s*[a-z][\w']*)*)\s*\}}{ my ($c,$l)=($1,$2); $c."{".join(", ", map { "$_ = $_" } split(/\s*,\s*/, $l))."}" }ge;
                $t =~ s/(?<![\w.'"])Text(?![\w.'"])/Show/g;      # Haskell 1.3 class Text is H98 Show
        open(Z, ">$out/src/$m.hs"); print Z $t; close Z;
        if ($t =~ /\b(fromInt|numerator|denominator|trace|zipWith4|chr|ord|isAlphanum|tagCmpFS|Void|minInt|maxInt)\b/ && $t !~ /^\s*import\s+GhcCompat/m) {
            unless ($t =~ s/^(\s*import\b)/import GhcCompat\n$1/m) {      # no imports yet: after the module header
                $t =~ s/^(\s*module\b.*?\bwhere\b)/$1\nimport GhcCompat\n/ms;
            }
            open(Z, ">$out/src/$m.hs"); print Z $t; close Z;
        }
    }
    if ($ENV{FIXES} && -f "$ENV{FIXES}/$m.pl") {   # hand-written per-module fix-ups (Perl over $_)
        open(Z, "$out/src/$m.hs") or next; local $_ = do { local $/; <Z> }; close Z;
        my $code = do { local (@ARGV, $/) = ("$ENV{FIXES}/$m.pl"); <> };
        eval $code; warn "fix $m: $@" if $@;
        open(Z, ">$out/src/$m.hs"); print Z $_; close Z;
    }
    if ($ENV{DEUNBOX}) {     # rewrite MagicHash/unboxed syntax to Haskell 98
        my $d = $ENV{DEUNBOX_PL}; unless ($d) { ($d = abs_path($0)) =~ s{[^/]*$}{}; $d .= "deunbox.pl" }
        system("perl $d < $out/src/$m.hs > $out/src/$m.hs.d && mv $out/src/$m.hs.d $out/src/$m.hs");
    }
}
my $incs = join ' ', ("-I$out/src", "-I$incdir", ($ENV{NO_SRC_INC} ? () : map {"-I$_"} @dirs));   # NO_SRC_INC: the tree ships GHC .hi files nhc98 would try to read

# ---- parse imports --------------------------------------------------------
my (%deps, %srcdeps);   # %srcdeps: imports marked {-# SOURCE #-} (need hi-boot)
sub parse_imports {
    (%deps, %srcdeps) = ();
    for my $m (sort keys %file) {
        open(F, "$out/src/$m.hs") or next;
        local $/; my $txt = <F>;       # slurp: "import" and the module name may be on different lines
        close F;
        while ($txt =~ /^import\s+(\{-#\s*SOURCE\s*#-\}\s*)?(qualified\s+)?([A-Z][\w.]*)/mg) {
            if ($1) { $srcdeps{$m}{$3} = 1 } else { $deps{$m}{$3} = 1 }
        }
    }
}
parse_imports();

# ---- same name defined by two modules that will be merged: rename one side ----
# RENAMES.txt: "Module old new" renames Module's own definition and every module
# that imports it (or all of it) unqualified, or mentions Module.old
if ($ENV{FIXES} && open(RN, "$ENV{FIXES}/RENAMES.txt")) {
    my @rn; while (<RN>) { next if /^\s*(#|$)/; push @rn, [split] } close RN;
    my $plist = qr/\((?:[^()]|\([^()]*\))*\)/;
    for my $m (sort keys %file) {
        open(Z, "$out/src/$m.hs") or next; my $t = do { local $/; <Z> }; close Z; my $o = $t;
        for my $r (@rn) {
            my ($def, $from, $to) = @$r;
            my $w = qr/(?<![\w'.])\Q$from\E(?![\w'])/;
            if ($m eq $def) { $t =~ s/$w/$to/g; next }
            my $uses = 0;
            while ($t =~ /^import\s+(?:\{-#\s*SOURCE\s*#-\}\s*)?(qualified\s+)?\Q$def\E\b\s*(hiding\s*)?($plist)?/mg) {
                my ($q, $h, $l) = ($1, $2, $3);
                next if $q;
                if (!defined $l) { $uses = 1 } elsif ($h) { $uses = 1 unless $l =~ $w } else { $uses = 1 if $l =~ $w }
            }
            if ($uses) { $t =~ s/$w/$to/g }
            $t =~ s/(?<![\w'.])\Q$def\E\.\Q$from\E(?![\w'])/$def.$to/g;
        }
        if ($t ne $o) { open(Z, ">$out/src/$m.hs"); print Z $t; close Z }
    }
    parse_imports();
}

# ---- merge import cycles (nhc98 has no hi-boot): every strongly connected
# component of the import graph (SOURCE edges included) becomes one module ----
my %mergedinto;      # member -> merged module name
my %fieldof;         # record field -> its data type (for import lists)
if ($ENV{MERGE}) {
    my (%idx, %low, %on, @stk, $n, @sccs);
    my $edges = sub { my $m = shift; grep { $file{$_} } (keys %{$deps{$m}||{}}, keys %{$srcdeps{$m}||{}}) };
    my $tj; $tj = sub {
        my $v = shift; $idx{$v} = $low{$v} = $n++; push @stk, $v; $on{$v} = 1;
        for my $w (sort $edges->($v)) {
            if (!defined $idx{$w}) { $tj->($w); $low{$v} = $low{$w} if $low{$w} < $low{$v} }
            elsif ($on{$w}) { $low{$v} = $idx{$w} if $idx{$w} < $low{$v} }
        }
        if ($low{$v} == $idx{$v}) { my @c; while (1) { my $w = pop @stk; $on{$w} = 0; push @c, $w; last if $w eq $v } push @sccs, [sort @c] if @c > 1 }
    };
    $tj->($_) for grep { !defined $idx{$_} } sort keys %file;
    my %imp_of;
    # split a module into (header, import statements, body)
    my $split = sub {
        my $t = shift;
        $t =~ s/^module\b.*?\bwhere[ \t]*\n//ms or $t =~ s/^module\b.*?\bwhere//ms;
        my (@imps, @body); my @l = split /^/, $t; my $i = 0;
        while ($i < @l) {
            if ($l[$i] =~ /^import\b/) {
                my $s = $l[$i++];
                while ($i < @l && ($l[$i] =~ /^[ \t]+\S/ || ($l[$i] =~ /^\s*$/ && do { my $j = $i; $j++ while $j < @l && $l[$j] =~ /^\s*$/; $j < @l && $l[$j] =~ /^[ \t]+\S/ }))) { $s .= $l[$i++] }
                push @imps, $s; push @body, "\n" x ($s =~ tr/\n//);
            } else { push @body, $l[$i++] }
        }
        return (\@imps, join('', @body));
    };
    for my $c (@sccs) {
        my $mn = "Cyc_$c->[0]"; my %mem = map { $_ => 1 } @$c;
        $mergedinto{$_} = $mn for @$c;
        my (@allimps, $bodies, @exps);
        for my $m (@$c) {
            open(Z, "$out/src/$m.hs") or die; my $t = do { local $/; <Z> }; close Z;
            my ($imps, $body) = $split->($t);
            if ($t =~ /^module\s+\w+\s*\((.*?)\)\s*where/ms) {      # collect the member's export list
                my $e = $1; $e =~ s/\{-.*?-\}//sg; $e =~ s/--[^\n]*//g;
                my ($d, $cur) = (0, '');
                for my $ch (split //, $e) {
                    if ($ch eq '(') { $d++ } elsif ($ch eq ')') { $d-- }
                    if ($ch eq ',' && $d == 0) { push @exps, $cur; $cur = '' } else { $cur .= $ch }
                }
                push @exps, $cur;
            }
            # record puns {a, b} -> {a = a, b = b}
            $body =~ s{([A-Z][\w']*\s*)\{\s*([a-z][\w']*(?:\s*,\s*[a-z][\w']*)*)\s*\}}{ my ($c,$l)=($1,$2); $c."{".join(", ", map { "$_ = $_" } split(/\s*,\s*/, $l))."}" }ge;
            $body =~ s/^#line[^\n]*\n/\n/mg;       # keep error line numbers = merged file lines
            $body =~ s{^#line[^\n]*\n}{\n}mg;
            for my $i (@$imps) {
                next if $i =~ /^import\s+(?:\{-#\s*SOURCE\s*#-\}\s*)?(?:qualified\s+)?(\w+)/ && $mem{$1};
                push @allimps, $i unless grep { $_ eq $i } @allimps;
            }
            $bodies .= "\n-- ==== from $m ====\n$body";
        }
        { my @blocks = split /^(?=data\s)/m, $bodies;       # record fields: nhc98 cannot import a field by its bare name
          for my $b (@blocks) { next unless $b =~ /^data\s+(?:\([^)]*\)\s*=>\s*)?([A-Z][\w']*)/; my $ty = $1; $b =~ s/\n(?=\S).*//s;
            while ($b =~ /[{,]\s*([a-z][\w']*(?:\s*,\s*[a-z][\w']*)*)\s*::/g) { $fieldof{$_} = $ty for split /\s*,\s*/, $1 } } }
        for my $m (@$c) { for my $q (@$c) { $bodies =~ s/(?<![\w.'])\Q$q\E\.(?=[\w(!\\|&<=>*+\/^~:%\$#@?-])//g } }
        # a data type exported abstractly in a member but whose fields other modules use: export it fully
        for (@exps) { if (/^\s*([A-Z][\w']*)\s*$/) { my $tn = $1; $_ = "$tn(..)" if $bodies =~ /^(?:data|newtype)\s+(?:\([^)]*\)\s*=>\s*)?\Q$tn\E\b/m } }
        my %seen; my @ex = grep { s/\s+/ /g; s/^ //; s/ $//; length($_) && !$seen{$_}++ && !(/^module (\w+)$/ && $mem{$1}) } @exps;
        open(Z, ">$out/src/$mn.hs") or die; print Z "module $mn (module $mn", (map { ", $_" } @ex), ") where\n", join('', @allimps), $bodies; close Z;
        delete $file{$_} for @$c; $file{$mn} = "$out/src/$mn.hs";
        print STDERR "merged $mn: @$c\n";
    }
    if (%mergedinto) {        # point every other module at the merged ones
        for my $m (keys %file) {
            open(Z, "$out/src/$m.hs") or next; my $t = do { local $/; <Z> }; close Z; my $o = $t;
            for my $q (keys %mergedinto) {
                my $mn = $mergedinto{$q};
                $t =~ s/^(import\s+(?:\{-#\s*SOURCE\s*#-\}\s*)?(?:qualified\s+)?)\Q$q\E\b/$1$mn/mg;
                $t =~ s/(?<![\w.'])\Q$q\E\.(?=[\w(!\\|&<=>*+\/^~:%\$#@?-])/$mn./g;
                $t =~ s/\bmodule\s+\Q$q\E\b/module $mn/g;
            }
            $t =~ s{^(import\s+Cyc_\w+\s*)(\((?:[^()]|\([^()]*\))*\))}{ my ($h, $l) = ($1, $2); $l =~ s/(?<![\w'.])([a-z][\w']*)(?![\w'(])/ $fieldof{$1} ? "$fieldof{$1}($1)" : $1 /ge; $h.$l }mge;
            if ($t ne $o) { open(Z, ">$out/src/$m.hs"); print Z $t; close Z }
        }
        # members that import each other no longer exist as modules; merged ones import externals only
        parse_imports();
        for my $m (keys %deps) { delete $deps{$m}{$_} for grep { $mergedinto{$_} } keys %{$deps{$m}}; delete $deps{$m}{$m} }
    }
}

# ---- nhc98 cannot import a record field or class method by its bare name (it wants
# T(field) / C(method)): find the owners and rewrite import lists to match ----
{
    my %own;     # module -> name -> owner
    for my $m (keys %file) {
        open(Z, "$out/src/$m.hs") or next; my $t = do { local $/; <Z> }; close Z;
        for my $b (split /^(?=(?:data|newtype|class)\b)/m, $t) {
            next unless $b =~ /^(data|newtype|class)\s+(?:\([^)]*\)\s*=>\s*)?(?:[A-Z][\w']*\s*(?:,\s*[A-Z][\w']*\s*)*=>\s*)?([A-Z][\w']*)/;
            my ($kw, $ow) = ($1, $2); $b =~ s/\n(?=\S).*//s;
            if ($kw eq 'class') { while ($b =~ /^[ \t]+([a-z][\w']*(?:\s*,\s*[a-z][\w']*)*)\s*::/mg) { $own{$m}{$_} = $ow for split /\s*,\s*/, $1 } }
            else { while ($b =~ /[{,]\s*([a-z][\w']*(?:\s*,\s*[a-z][\w']*)*)\s*::/g) { $own{$m}{$_} = $ow for split /\s*,\s*/, $1 } }
        }
    }
    my $plist = qr/\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\)/;
    for my $m (keys %file) {
        open(Z, "$out/src/$m.hs") or next; my $t = do { local $/; <Z> }; close Z; my $o = $t;
        $t =~ s{^(import\s+(?:qualified\s+)?)([A-Z][\w.]*)(\s*)($plist)}{
            my ($h, $mod, $sp, $l) = ($1, $2, $3, $4);
            if ($own{$mod} && $l !~ /^\(\s*\)$/) {
                my $in = substr($l, 1, -1); my ($d, $cur, @it) = (0, '');
                for my $ch (split //, $in) { if ($ch eq '(') { $d++ } elsif ($ch eq ')') { $d-- }
                    if ($ch eq ',' && $d == 0) { push @it, $cur; $cur = '' } else { $cur .= $ch } }
                push @it, $cur;
                for (@it) { if (/^(\s*)([a-z][\w']*)(\s*)$/ && $own{$mod}{$2}) { $_ = "$1$own{$mod}{$2}($2)$3" } }
                $l = "(" . join(",", @it) . ")";
            }
            $h.$mod.$sp.$l }mge;
        if ($t ne $o) { open(Z, ">$out/src/$m.hs"); print Z $t; close Z }
    }
}

# ---- topological order, noting import cycles ------------------------------
my (%state, @order, %incycle);
sub visit {
    my ($m, @stack) = @_;
    return if ($state{$m}||0) == 2;
    if (($state{$m}||0) == 1) {
        my $on = 0; for (@stack) { $on = 1 if $_ eq $m; $incycle{$_} = 1 if $on }
        return;
    }
    $state{$m} = 1;
    for my $d (sort keys %{$deps{$m}||{}}) { next unless $file{$d}; visit($d, @stack, $m) }
    $state{$m} = 2; push @order, $m;
}
visit($_) for sort keys %file;

# ---- compile --------------------------------------------------------------
my (%status, %why, %missing);
my $rts = ($ENV{HFLAGS} || '') . ' ' . (defined $ENV{PKGS} ? $ENV{PKGS} : '-package array');   # script/nhc98 wants +RTS .. -RTS as arguments
mkdir "$out/errors";
# JOBS modules compile at once. The result is the same as one at a time in @order: a module waits
# until every import before it in @order has its status, and an import after it in @order (an
# import cycle) blocks it, as it did when that import simply had no status yet.
my $jobs = $ENV{JOBS} || 1;
my %pos; @pos{@order} = (0 .. $#order);
my (%running, @todo); @todo = @order;
$| = 1;
while (@todo || %running) {
    my @rest;
    for my $m (@todo) {
        my @d = grep { $file{$_} } keys %{$deps{$m}||{}};
        if (keys(%running) >= $jobs || grep { $pos{$_} < $pos{$m} && !$status{$_} } @d) { push @rest, $m; next }
        my @bad = grep { !$status{$_} || $status{$_} ne 'COMPILED' } sort @d;   # no status yet = import cycle
        if (@bad) { $status{$m} = 'BLOCKED'; $why{$m} = "needs $bad[0]" . (@bad>1 ? " +".(@bad-1) : ""); next }
        if ($cppfail{$m}) { $status{$m} = 'CPP'; $why{$m} = $cppfail{$m}; next }
        my $pid = fork; die "fork: $!" unless defined $pid;
        if (!$pid) {
            my $o = `cd $out/src && $nhc $rts -c -o $out/$m.o $incs $out/src/$m.hs 2>&1 | head -150`;
            if (open(E, ">$out/errors/$m.txt")) { print E $o; close E }
            POSIX::_exit(0);
        }
        $running{$pid} = $m;
    }
    @todo = @rest;
    next unless %running;
    my $pid = waitpid(-1, 0);
    my $m = delete $running{$pid}; next unless defined $m;
    my $o = do { local $/; open(E, "$out/errors/$m.txt") ? <E> : '' }; $o = '' unless defined $o;
    $o =~ s/\\n\\nARGS ARE:[^\n]*//g; $o =~ s/\s+/ /g;
    if ($o !~ /\S/ || $o =~ /^\s*Warning[^:]*:[^=]*$/ && $o !~ /rror/) { $status{$m} = 'COMPILED'; $why{$m} = ''; }
    elsif ($o =~ /Errors when renaming/ && $o !~ /Can't open any of/) {
        my %id; $id{$1}++ while $o =~ /Error: (?:Identifier |Value |Constructor |Type constructor |Class |Type variable |Field )?(\S+) used at/g;
        $status{$m} = 'UNDEFINED_NAMES'; $why{$m} = join(' ', grep { defined } (sort keys %id)[0..4]); $why{$m} =~ s/\s+$//;
    }
    elsif ($o =~ /Can't open any of.*?when trying to read ([\w.]+?)\.?\s/) { $status{$m} = 'MISSING_IMPORT'; $why{$m} = $1; $missing{$1}++ }
    elsif ($o =~ /Found \(#|Found #\)|Found \(\)#|Found `\w+#|\w#\b.*but expected/) { $status{$m} = 'UNBOXED_SYNTAX'; $why{$m} = substr($o,0,140) }
    elsif ($o =~ /_ccall_|_casm_|Found _/) { $status{$m} = 'CCALL_SYNTAX'; $why{$m} = substr($o,0,140) }
    elsif ($o =~ /ran out of heap/) { $status{$m} = 'HEAP'; $why{$m} = 'increase -H' }
    elsif ($o =~ /Can't find file|#error|preprocessor/) { $status{$m} = 'CPP'; $why{$m} = substr($o,0,140) }
    else { $status{$m} = 'OTHER'; $why{$m} = substr($o,0,160) }
}
open(R, ">$out/results.txt") or die;
print R "$status{$_} $_ $why{$_}\n" for @order;
close R;

# ---- report ---------------------------------------------------------------
my %cnt; $cnt{$_}++ for values %status;
open(S, ">$out/summary.txt") or die;
printf S "modules: %d  (in import cycles: %d)\n", scalar(keys %file), scalar(keys %incycle);
printf S "  %-16s %d\n", $_, $cnt{$_} for sort keys %cnt;
printf S "modules with {-# SOURCE #-} (hi-boot) imports: %d\n", scalar(grep { keys %{$srcdeps{$_}} } keys %srcdeps);
print S "\nmissing imports (module not found by nhc98), by number of modules hit:\n";
printf S "  %-24s %d\n", $_, $missing{$_} for sort { $missing{$b} <=> $missing{$a} } keys %missing;
print S "\nroot-cause modules (not BLOCKED), non-COMPILED:\n";
for my $m (@order) { next if $status{$m} eq 'COMPILED' || $status{$m} eq 'BLOCKED'; printf S "  %-16s %-22s %s\n", $status{$m}, $m, $why{$m} }
close S;
print `cat $out/summary.txt`;
