use strict;
# build a Debian 1.3 (bo) chroot at /bo from archive.debian.org
my (%pkg, $cur);
open(P, "/w/bo.Packages") or die;
{ local $/ = ""; while (my $para = <P>) { my %f; for my $l (split /\n/, $para) { $f{$1} = $2 if $l =~ /^(\S+):\s*(.*)$/ } $pkg{$f{Package}} = \%f if $f{Package} } }
my @want = qw(libc5 ldso gcc cpp binutils libc5-dev make perl sed time bash fileutils textutils grep findutils diff gzip tar base-files);
my %seen; my @order;
sub need { my $n = shift; return if $seen{$n}++; my $p = $pkg{$n} or do { print "no pkg $n\n"; return };
  for my $d (split /,/, ($p->{"Pre-Depends"} // "") . "," . ($p->{Depends} // "")) { $d =~ s/^\s+//; my ($first) = split /\|/, $d; $first =~ s/\s*\(.*//; $first =~ s/\s+$//; need($first) if $first }
  push @order, $n }
need($_) for @want;
print "packages: @order\n";
system("mkdir -p /bo /w/debs");
for my $n (@order) {
  my $fn = $pkg{$n}{Filename}; (my $base = $fn) =~ s{.*/}{};
  system("cd /w/debs && [ -f $base ] || curl -sO http://archive.debian.org/debian/$fn") == 0 or print "fetch fail $n\n";
  system("cd /w/debs && rm -rf x_$n && mkdir x_$n && cd x_$n && ar x ../$base && tar xzf data.tar.gz -C /bo 2>&1 | head -2") == 0 or print "extract fail $n\n";
}
