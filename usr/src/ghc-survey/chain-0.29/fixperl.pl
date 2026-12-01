local $^I = '';
for my $f (@ARGV) {
  open(F, $f) or die; my @l = <F>; close F;
  for (@l) { s/local\(\$\*\)\s*=\s*1;//; s/^\s*\$\*\s*=\s*1;.*$//; }
  open(F, ">$f") or die; print F @l; close F;
}
