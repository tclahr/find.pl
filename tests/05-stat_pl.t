# stat_pl is a find.pl extension: its reference is GNU find's -printf.
use strict;
use warnings;
use FindBin qw($Bin);
use lib "$Bin/lib";
use Test::More;
use FindTest;

mkdir $_ or die "$_: $!" for qw(tree tree/sub);
mkfile('tree/sub/file', 2000, 0755);
mkfile('tree/sub/suid', 1, 04755);
mkfile('tree/sgid', 1, 02640);
mkfile('tree/with space', 1);
chmod 01777, 'tree/sub' or die $!;
symlink 'sub/file', 'tree/link' or die $!;

# 0|name[ -> target]|inode|mode|uid|gid|size|atime|mtime|ctime|0
# GNU prints fractional timestamps, so they are removed before comparing.
sub expected {
    my @args = @_;
    my ($out) = run_gnu(@args, '(', '-type', 'l', '-printf', '0|%p -> %l|%i|%M|%U|%G|%s|%A@|%T@|%C@|0\n',
        '-o', '-printf', '0|%p|%i|%M|%U|%G|%s|%A@|%T@|%C@|0\n', ')');
    $out =~ s/(\|\d+)\.\d+/$1/g;
    return $out;
}

# Reading a directory or a link may update its access time (relatime), which
# would make both runs differ. Read everything once before comparing.
expected('tree');

for my $end (';', '+') {
    my ($out, $err, $status) = run_pl('tree', '-exec', 'stat_pl', '{}', $end);
    is($out, expected('tree'), "stat_pl {} $end");
    is($err, '', 'no error output');
    is($status, 0, 'exit status');
}
{
    local $ENV{PATH} = '';
    my ($out) = run_pl('tree', '-name', 'file', '-exec', 'stat_pl', '{}', ';', '-print');
    like($out, qr{^0\|tree/sub/file\|.*\ntree/sub/file\n$}, 'stat_pl is built in and returns true');
}

done_testing;
