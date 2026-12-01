#!/usr/bin/perl -w
# libbuild.pl <libdir> <outdir> <hsc> <ghc-tree>
# Compile every module of a GHC 3.02 library directory (lib/std) with the given hsc
# (the one nhc98 built), in import order, the way GHC's driver does: unlit, cpp,
# hsc -fglasgow-exts -C=<M>.hc -hifile=<M>.hi. Reports per-module OK / FAIL and
# blocks modules whose (non-SOURCE) imports failed.
use strict;
my ($lib, $out, $hsc, $tree) = @ARGV or die "usage\n";
mkdir $out;
my (%src, %imp, %opts);
for my $f (glob "$lib/*.lhs $lib/*.hs") {
    (my $m = $f) =~ s{.*/}{}; $m =~ s/\.l?hs$//;
    $src{$m} = $f;
}
sub unlit {
    my ($f, $o) = @_; open I, $f or die; open O, ">$o" or die; my $c = 0;
    my $tex = 0; { local $/; open T, $f; my $t = <T>; close T; $tex = $t =~ /^\\begin\{code\}/m; }
    while (<I>) {
        if ($f =~ /\.hs$/) { print O; next }
        if ($tex) { if (/^\\begin\{code\}/) { $c = 1; print O "\n"; next } if (/^\\end\{code\}/) { $c = 0; print O "\n"; next } print O ($c ? $_ : "\n") }
        else { if (/^>(.*)$/s) { print O " $1" } else { print O "\n" } }
    }
    close I; close O;
}
for my $m (keys %src) {
    unlit($src{$m}, "$out/$m.raw");
    open R, "$out/$m.raw"; local $/; my $t = <R>; close R; $/ = "\n";
    my %seen;
    while ($t =~ /^import\s+(\{-#\s*SOURCE\s*#-\}\s*)?(?:qualified\s+)?([A-Z]\w*)/mg) { $imp{$m}{$2} = 1 unless $1 || $2 eq 'PrelGHC' }
    my $o = ''; while ($t =~ /\{-#\s*OPTIONS\s+(.*?)#-\}/gs) { $o .= " $1" }
    # flags for the C stage of the driver (-#include, -m*) are not hsc flags: keep them in <M>.cflags
    my @cf; push @cf, "-#include$1" while $o =~ /-#include\s*("[^"]*"|<[^>]*>)/g;
    $o =~ s/-#include\s*(?:"[^"]*"|<[^>]*>)//g;
    # per-module flags from the library Makefile: <Mod>_HC_OPTS += ... (driver-only -m*, -recomp etc. are dropped)
    if (open MK, "$lib/Makefile") { while (<MK>) { next unless /^(?:\S+\/)?\Q$m\E_HC_OPTS\s*\+?=\s*(.*)/; (my $v = $1) =~ s/'?-\\?#include"[^"]*"'?//g; $v =~ s/\s#.*//; $_ = "x=$v"; /^x=(.*)/; (my $x = $1) =~ s{-m\S+}{}g; $o .= " $x" } close MK }
    if (open MK2, "$lib/Makefile") { while (<MK2>) { next unless /^(?:\S+\/)?\Q$m\E_HC_OPTS\s*\+?=\s*(.*)/; my $v = $1; push @cf, "-#include$1" while $v =~ /-\\?#include\s*("[^"]*"|<[^>]*>)/g; push @cf, $1 while $v =~ /(-m\S+)/g } close MK2 }
    open CF, ">$out/$m.cflags"; print CF join("\n", @cf), "\n"; close CF;
    $opts{$m} = $o;
}
my (%state, @order);
sub visit { my $m = shift; return if $state{$m}; $state{$m} = 1; visit($_) for grep { $src{$_} } sort keys %{$imp{$m}||{}}; push @order, $m }
visit($_) for sort keys %src;
my %ok; my ($nok, $nfail, $nblock) = (0, 0, 0);
for my $m (@order) {
    my @bad = grep { $src{$_} && !$ok{$_} } keys %{$imp{$m}||{}};
    if (@bad) { print "BLOCKED $m (needs @bad)\n"; $nblock++; next }
    my $inc = "-I/tmp/stubs -I$tree/includes -I$tree/compiler";
    system("gcc -E -P -traditional -x c $inc -D__HASKELL1__=4 -D__GLASGOW_HASKELL__=302 $out/$m.raw > $out/$m.hs 2>$out/$m.cpperr");
    my $simpl = "-fsimplify [ -ffloat-lets-exposing-whnf -ffloat-primops-ok -fcase-of-case -fdo-case-elim -freuse-con -fpedantic-bottoms -fmax-simplifier-iterations4 ]";   # driver ghc.lprl @HsC_minusNoO_flags: run even without -O
    my $h = ($opts{$m} =~ /-H(\d+m)/ ? $1 : '400M'); (my $flags = $opts{$m}) =~ s/-H\d+m//g;
    my $cmd = "cd $out && $hsc +RTS -H$h -K64M -RTS -fglasgow-exts $simpl $flags -i$out -hifile=$out/$m.hi -C=$out/$m.hc ,-N < $out/$m.hs > $out/$m.log 2>&1";
    my $rc = system($cmd);
    # GHC's driver post-processes hsc's interface (ghc-iface.lprl, constructNewHiFile) for a module with no
    # old .hi: header gets module version 1, every declaration gets a leading "1 ". Same classification as the driver.
    if (-s "$out/$m.hi") {
        open HI, "$out/$m.hi"; my @l = <HI>; close HI; my ($ind, @o) = (0);
        for (@l) {
            if (/^_interface_ (\S+) 302/) { push @o, "_interface_ $1 1 302\n"; next }
            if (/^_([a-z_]+)_$/) { $ind = ($1 eq 'declarations'); push @o, $_; next }
            if ($ind && (/^\S+\s+_:_\s+/ || /^type\s+\S+/ || /^(newtype|data)\s+(.*\s+=>\s+)?\S+\s+/ || /^class\s+(\{[^{}]*\}\s+=>\s+)?\S+\s+/)) { push @o, "1 $_" }
            else { push @o, $_ }
        }
        open HI, ">$out/$m.hi"; print HI @o; close HI;
    }
    my $log = do { local $/; open L, "$out/$m.log"; <L> };
    if ($rc == 0 && -s "$out/$m.hc" && $log !~ /Compilation had errors|panic|Failed|Could not/i) { $ok{$m} = 1; $nok++; print "OK      $m\n" }
    else { $nfail++; (my $e = $log) =~ s/\s+/ /g; print "FAIL    $m: ", substr($e, 0, 260), "\n" }
}
print "summary: $nok ok, $nfail fail, $nblock blocked of ", scalar(@order), "\n";
