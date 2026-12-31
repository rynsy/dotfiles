#!/usr/bin/env perl
# Open the link under a plain left click. Called by the MouseUp1Pane binding in tmux.conf.
# Usage: open-link.pl PANE X Y SCROLL_POSITION [OSC8_URL]
use strict;
use warnings;
use open qw(:std :encoding(UTF-8));

my ($pane, $x, $y, $scroll, $url) = @ARGV;
$url = url_at() unless $url;
exit 1 unless $url;

my $opener = $^O eq 'darwin' ? 'open' : 'xdg-open';
if ($url =~ m{^(?:https?://|mailto:)}i) {
    exec $opener, $url;
} elsif ($^O eq 'darwin' && $url =~ m{^file://[^/]*(/.*)}i) {
    # Reveal, don't launch: one stray click must not run a .command or .app.
    (my $path = $1) =~ s/[?#].*//;
    $path =~ s/%([0-9A-Fa-f]{2})/chr hex $1/ge;
    utf8::decode($path);
    exec 'open', '-R', $path;
}

# Plain-text URL covering the clicked cell, rejoined if it wraps over several rows.
# ponytail: counts characters, so a double-width emoji earlier in the row shifts the
# hit area by one column.
sub url_at {
    my $width = `tmux display-message -p -t '$pane' '#{pane_width}'`;
    my $first = -($scroll || 0);
    my $last  = $first + `tmux display-message -p -t '$pane' '#{pane_height}'` - 1;
    my @rows  = split /\n/, `tmux capture-pane -p -t '$pane' -S $first -E $last`, -1;
    return unless defined $rows[$y];

    # Row $i runs into the next one: wrapped by tmux at full width, or by Claude Code
    # up to 3 columns short of it with the continuation indented.
    my $wraps = sub {
        my $i = shift;
        return 0 if $i < 0 || $i >= $#rows;
        my $len = length $rows[$i];
        return $len >= $width
            || ($len >= $width - 3 && $rows[$i] =~ /\S$/ && $rows[$i + 1] =~ /^\s+\S/);
    };
    my ($from, $to) = ($y, $y);
    $from-- while $wraps->($from - 1);
    $to++   while $wraps->($to);

    my ($text, $click) = ('', -1);
    for my $i ($from .. $to) {
        my $row = $rows[$i];
        my $cut = 0;
        if ($i > $from && length $rows[$i - 1] < $width) {
            $row =~ s/^(\s+)// and $cut = length $1;
        }
        $click = length($text) + $x - $cut if $i == $y && $x >= $cut;
        $text .= $row;
    }
    while ($text =~ m{(https?://[^\s<>"'`|\\\x{2500}-\x{257f}]+)}g) {
        my ($start, $u) = ($-[1], $1);
        1 while $u =~ s/[.,;:!?*\]}]$// || (($u =~ tr/)//) > ($u =~ tr/(//) && $u =~ s/\)$//);
        return $u if $click >= $start && $click < $start + length $u;
    }
    return;
}
