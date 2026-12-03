#!/usr/bin/perl
# Source fixes so that Happy 1.6 builds with a Haskell 98 compiler other than GHC (nhc98, MicroHs).
# Usage: perl fixes.pl <happy src dir>
# Each edit must match exactly the expected number of times, or the script dies: a fix that
# silently stops applying would otherwise show up much later as a confusing compile error.
use strict;
my $dir = shift or die "usage: fixes.pl <happy src dir>\n";

sub edit { # <file> <description> <expected count> <code that edits $_ and returns the count>
  my ($file, $what, $want, $sub) = @_;
  my $path = "$dir/$file";
  open(F, "<$path") or die "$path: $!\n";
  local $/; $_ = <F>; close F;
  my $n = &$sub;
  $n = 0 if $n eq '';
  die "fixes.pl: $file: $what: expected $want change(s), made $n\n" unless $n == $want;
  open(F, ">$path") or die "$path: $!\n"; print F $_; close F;
  print "fixed $file: $what\n";
}

# nhc98 cannot resolve the class context of a pattern binding from its use site; pin the type.
edit('LALR.lhs', 'type of the state numbers in propLookaheads', 1,
     sub { s/zipWith propLASet sets \[0\.\.\]/zipWith propLASet sets [(0::Int)..]/g });

# isAlphanum is the Haskell 1.4 name; Haskell 98 calls it isAlphaNum.
edit('Lexer.lhs', 'isAlphanum -> isAlphaNum', 2, sub { s/\bisAlphanum\b/isAlphaNum/g });

# A literal tab inside a string literal (Haskell 98 wants \t; the string is unchanged).
edit('Main.lhs', 'tabs in the usage message', 1,
     sub { s/^(>\s+")\t\t(\s+\[-1\.2\] \[--template)/$1\\t\\t$2/m });

# Without GHC, sCC (GHC's _scc_ cost centre) must ignore its label: sCC "Prop" e = e.
# Happy has sCC = id, a type error that shows the non-GHC branch had not been compiled.
edit('Main.lhs', 'sCC ignores its label', 1, sub { s/^> sCC = id$/> sCC _ x = x/m });

# Happy's non-GHC calcLookaheads predates the interface Main uses (that of GHC's version):
# the spontaneous lookaheads now come as sets, and the result is an array indexed by state.
# Keep its pure algorithm; adapt its input and output.
edit('LALR.lhs', 'non-GHC calcLookaheads input type', 1,
     sub { s/-> \[\(Int, Lr0Item, Name\)\](\s*-- spontaneous lookaheads)/-> [(Int, Lr0Item, Set Name)]$1/ });
edit('LALR.lhs', 'non-GHC calcLookaheads result type', 1,
     sub { s/(-- propagated lookaheads\n>\s*)-> \[\(Int, Lr0Item, Set Name\)\]\n/$1-> Array Int [(Lr0Item, Set Name)]\n/ });
edit('LALR.lhs', 'non-GHC calcLookaheads body', 1, sub {
  s/= fst \(mkClosure \(\\\(_,new\) _ -> null new\) propagate\n>\s*\(\[\], foldr addLookahead \[\]\n>\s*\[ \(i,item,singletonSet t\) \| \(i,item,t\) <- spont\]\)\)\n>\s*where\n/= toArray (fst (mkClosure (\\(_,new) _ -> null new) propagate
>	   ([], foldr addLookahead [] spont)))
>	where

>	  toArray las = accumArray (flip (:)) [] (0,n_states)
>			[ (i,(item,s)) | (i,item,s) <- reverse las ]
/ });
