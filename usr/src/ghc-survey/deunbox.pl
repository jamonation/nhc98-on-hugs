#!/usr/bin/perl -w
# deunbox.pl - crude source-to-source filter: turn GHC's MagicHash/unboxed syntax
# into plain Haskell 98 so an old GHC compiler can be fed to nhc98.
#
# It is a bootstrap hack, not a semantics-preserving transform: boxed values are
# lazier than unboxed ones, which is fine for compiling a compiler. Anything it
# does not know is left alone, so the compiler's own error shows what is missing.
#
# usage: deunbox.pl < in.hs > out.hs
use strict;

# primops whose boxed Haskell counterpart has the same meaning (3.x primops
# return Bool for comparisons, so these map directly)
my %op = (
  '+#' => '+', '-#' => '-', '*#' => '*',
  '==#' => '==', '/=#' => '/=', '<#' => '<', '<=#' => '<=', '>#' => '>', '>=#' => '>=',
  '+##' => '+', '-##' => '-', '*##' => '*', '/##' => '/',
  '==##' => '==', '/=##' => '/=', '<##' => '<', '<=##' => '<=', '>##' => '>', '>=##' => '>=',
);
my %fn = (
  'quotInt#' => 'quot', 'remInt#' => 'rem', 'negateInt#' => 'negate',
  'ord#' => 'fromEnum', 'chr#' => 'toEnum',
  'eqChar#' => '(==)', 'neChar#' => '(/=)', 'ltChar#' => '(<)', 'leChar#' => '(<=)',
  'gtChar#' => '(>)', 'geChar#' => '(>=)',
  'int2Word#' => 'fromIntegral', 'word2Int#' => 'fromIntegral',
  'int2Double#' => 'fromIntegral', 'double2Int#' => 'truncate',
);

while (my $l = <STDIN>) {
  # leave C preprocessor directives alone
  if ($l =~ /^\s*#\s*(include|define|undef|if|ifdef|ifndef|else|elif|endif|error|pragma|line)\b/) { print $l; next }
  # protect string and char literals' contents from the rewrites below only where
  # they are real literals; unboxed string literals "..."# become plain strings
  # protect pragma delimiters {-# ... #-} from the rewrites
  $l =~ s/\{-#/\x01PRAGMA_OPEN\x01/g; $l =~ s/#-\}/\x01PRAGMA_CLOSE\x01/g;
  $l =~ s/"((?:[^"\\]|\\.)*)"#/"$1"/g;
  $l =~ s/'((?:[^'\\]|\\.)+)'#/'$1'/g;
  # string literal contents (e.g. the wired-in name "Char#") must reach the compiler untouched
  my @strs; $l =~ s{"((?:[^"\\]|\\.)*)"}{ push @strs, $1; "\x02$#strs\x02" }ge;
  # numeric literals: 3#  3##  3.0#  3.0##
  $l =~ s/\b(\d+(?:\.\d+)?(?:[eE][-+]?\d+)?)##?(?![\w#])/$1/g;
  # unboxed tuples
  $l =~ s/\(#\s*#\)/()/g;
  $l =~ s/\(#(?![#\w])/(/g;
  $l =~ s/(?<![#\w])#\)/)/g;
  # operator primops (longest first)
  for my $o (sort { length($b) <=> length($a) } keys %op) {
    my $q = quotemeta($o);
    $l =~ s/(?<![!\$%&*+.\/<=>?\@\\^|~:#-])$q(?![!\$%&*+.\/<=>?\@\\^|~:#-])/$op{$o}/g;
  }
  # named primops
  for my $f (keys %fn) { my $q = quotemeta($f); $l =~ s/\b$q(?![\w#])/$fn{$f}/g }
  $l =~ s{`\(([^\s()`]+)\)`}{ $1 }g;     # `geChar#` -> `(>=)` -> plain infix >=
  # boxing constructors:  I# x  C# x  W# x  D# x  F# x   (pattern or expression)
  $l =~ s/\b[ICWDF]#(?=\s*[\w(\['"])\s*//g;
  $l =~ s/\b[ICWDF]#(?![\w#])/id/g;
  # unboxed types
  $l =~ s/\b(Int|Char|Word|Double|Float)#/$1/g;
  $l =~ s/\bAddr#/Addr/g;
  # any remaining trailing-# identifier becomes a plain name
  $l =~ s/\b([a-zA-Z_][A-Za-z0-9_']*)#(?![#\w])/$1_hash/g;
  $l =~ s{\x02(\d+)\x02}{ "\"$strs[$1]\"" }ge;
  $l =~ s/\x01PRAGMA_OPEN\x01/{-#/g; $l =~ s/\x01PRAGMA_CLOSE\x01/#-}/g;
  print $l;
}
