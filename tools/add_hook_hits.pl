#!/usr/bin/env perl
# Adds BH_HIT(); as the first statement of every hooked method in Tweak.x, so Diagnostics -> Test
# Mode can count which hooks TikTok actually calls. Uses the same method matching as
# gen_hook_manifest.pl (%hook blocks only, %new methods skipped). Safe to run again: methods that
# already start with BH_HIT() are left alone. Run it after adding hooks:
#
#   perl tools/add_hook_hits.pl Tweak.x
use strict;
use warnings;

my ($path) = @ARGV;
die "usage: $0 Tweak.x\n" unless $path;

open(my $in, '<', $path) or die "cannot read $path: $!\n";
my @lines = <$in>;
close($in);

my (@out, $class, $skip_next, $added);
for (my $i = 0; $i < @lines; $i++) {
    my $line = $lines[$i];
    push @out, $line;

    if ($line =~ /^\s*%hook\s+\w+/) { $class = 1; next; }
    if ($line =~ /^\s*%end\b/)      { undef $class; next; }
    next unless $class;
    if ($line =~ /^\s*%new\b/) {
        # "%new - (void)method {" on one line, or %new alone with the method on the next line
        $skip_next = 1 unless $line =~ /^\s*%new\s*[-+]/;
        next;
    }
    next unless $line =~ /^\s*[-+]\s*\([^)]*\)\s*[^{;]*?\s*\{(.*)$/;
    my $rest = $1;
    if ($skip_next) { undef $skip_next; next; }

    if ($rest =~ /\S/) {
        # code after the brace on the same line: put the counter right after the brace
        next if $rest =~ /^\s*BH_HIT\(\);/;
        $out[-1] =~ s/\{/{ BH_HIT();/;
        $added++;
        next;
    }
    my $j = $i + 1;
    $j++ while $j < @lines && $lines[$j] =~ /^\s*$/;
    next if $j < @lines && $lines[$j] =~ /^\s*BH_HIT\(\);/;
    push @out, "    BH_HIT();\n";
    $added++;
}

open(my $fh, '>', $path) or die "cannot write $path: $!\n";
print $fh @out;
close($fh);
printf STDERR "add_hook_hits: %d hooked methods counted\n", $added // 0;
