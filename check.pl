use strict;
use warnings;
use JSON::PP;

binmode STDIN, ":raw";
open my $file, '<:raw', 'email.regex' or die $!;
my $source = do { local $/; <$file> };
$source =~ s/\\g<(\w+)>/(?&$1)/g;
my $json = JSON::PP->new->utf8->allow_nonref;
my %patterns;
my ($rows, $failed) = (0, 0);
while (<STDIN>) {
    s/\r?\n\z//;
    ++$rows;
    my ($sign, $mode, @fields) = split /\t/, $_, -1;
    die "invalid row $rows\n" unless defined $mode && $sign =~ /\A[+-]\z/
        && $mode =~ /\A(?:addr|mailbox|legacy|app)\z/
        && (@fields == 1 || ($sign eq '+' && @fields == 4));
    unless ($patterns{$mode}) {
        my $pattern = $source;
        if ($mode ne 'addr') {
            $pattern =~ s/\(\?<$mode>\)\{0\}/(?<$mode>){1}/ or die "missing profile";
        }
        $patterns{$mode} = qr/$pattern/x;
    }
    my @values;
    for my $field (@fields) {
        die "invalid string at $rows\n" unless $field =~ /\A".*"\z/
            || (@values == 3 && $field eq 'null');
        push @values, $json->decode($field);
    }
    my $subject = shift @values;
    my $ok = ($subject =~ $patterns{$mode}) == ($sign eq '+');
    if ($ok && @values) {
        my @actual = @+{qw(local_part domain display_name)};
        $ok = $+{addr_spec} eq "$values[0]\@$values[1]"
           && $json->encode(\@actual) eq $json->encode(\@values);
    }
    print ($ok ? "ok $rows\n" : "FAIL $rows\n");
    $failed ||= !$ok;
}
die "empty corpus\n" unless $rows;
exit($failed ? 1 : 0);
