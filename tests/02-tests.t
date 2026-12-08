use strict;
use warnings;
use FindBin qw($Bin);
use lib "$Bin/lib";
use Test::More;
use FindTest;
use IO::Socket::UNIX;
use POSIX qw(mkfifo);

mkdir $_ or die "$_: $!" for qw(tree tree/Sub tree/emptydir);
mkfile("tree/$_", 1) for 'a.txt', 'B.TXT', 'a|b', 'x{1}', 'q$x', 'at@y', '[br]', 'back\\slash',
    'star*', '1', '.dot', 'Sub/c.log';
mkfile('tree/empty', 0);
my %sizes = (s511 => 511, s512 => 512, s513 => 513, k1 => 1024, k1p => 1025, M1p => 1048577);
mkfile("tree/$_", $sizes{$_}) for keys %sizes;
my %modes = (m600 => 0600, m755 => 0755, m100 => 0100, m022 => 022, suid => 04755,
    sgid => 02750, sticky => 01777, m000 => 0);
mkfile("tree/$_", 1, $modes{$_}) for keys %modes;
symlink 'a.txt', 'tree/link' or die $!;
mkfifo('tree/fifo', 0644) or die "mkfifo: $!";
my $sock = IO::Socket::UNIX->new(Local => 'tree/sock', Listen => 1) or die "socket: $!";

my $now = time;
# Offsets stay a few seconds away from the day/minute boundaries.
my %ages = (min2 => 90, min10 => 590, day1 => 86400 + 100, day2 => 2 * 86400 + 100,
    day10 => 10 * 86400 + 100, future => -86400);
for my $name (keys %ages) {
    mkfile("tree/$name", 1);
    utime $now - $ages{$name}, $now - $ages{$name}, "tree/$name" or die $!;
}

for my $pattern ('*.txt', '?.txt', '*', '.*', '[!a]*', '[^a]*', '[a-c]*', '[[:digit:]]', 'a|b',
    'x{1}', 'q$x', 'at@y', '[br]', '\\[br]', 'back\\\\slash', 'star\\*', '[', 'a.t', 'tree') {
    same_as_gnu('tree', '-name', $pattern);
}
same_as_gnu('tree', '-iname', '*.txt');
same_as_gnu('tree', '-iname', 'SUB');
same_as_gnu('tree/', '-name', 'tree');
same_as_gnu('.', '-name', '.');
same_as_gnu('tree', '-path', '*Sub*');
same_as_gnu('tree', '-path', 'tree/?ub');
same_as_gnu('tree', '-ipath', '*SUB/C*');

same_as_gnu('tree', '-type', $_) for 'f', 'd', 'l', 'p', 's', 'b', 'c';
SKIP: {
    # Lists of types need GNU find 4.7 or later.
    my (undef, undef, $unsupported) = run_gnu('tree', '-type', 'f,d');
    skip 'this GNU find does not accept -type lists', 1 if $unsupported;
    same_as_gnu('tree', '-type', 'f,d');
}
# Devices are given as starting points: in containers /dev entries may be bind
# mounts, for which GNU find trusts the file type reported by readdir().
same_as_gnu('/dev/null', '/dev/zero', '-type', $_) for qw(c f);
same_as_gnu('tree', '-empty');

for my $size (qw(0 1 +1 -1 2 511c 512c +512c -512c 256w 1b 1k +1k -1k 2k 1M +1M -2M 1G -1G)) {
    same_as_gnu('tree', '-type', 'f', '-size', $size);
}

for my $perm (qw(644 0644 600 4755 -600 -4000 -111 -0 /111 /100 /022 /4000 /6000 /1000 0)) {
    same_as_gnu('tree', '-perm', $perm);
}

# GNU find warns about /000, so only the matches are compared.
{
    my ($want) = run_gnu('tree', '-perm', '/000');
    my ($got)  = run_pl('tree', '-perm', '/000');
    is($got, $want, '-perm /000 matches everything');
}

for my $test (qw(-mtime -atime)) {
    same_as_gnu('tree', $test, $_) for qw(0 1 2 10 +0 +1 +5 -1 -2 -11);
}
same_as_gnu('tree', '-ctime', $_) for qw(0 +0 -1);
for my $test (qw(-mmin -amin)) {
    same_as_gnu('tree', $test, $_) for qw(1 2 10 +1 +2 +10 -1 -2 -10);
}
same_as_gnu('tree', '-cmin', $_) for qw(+5 -5);

same_as_gnu('tree', '-newer', 'tree/day1');
same_as_gnu('tree', '-newer', 'tree/future');
same_as_gnu('tree', '-newer', 'missing');

my $user  = getpwuid($<);
my $group = getgrgid((split ' ', $()[0]);
same_as_gnu('tree', '-user', $user);
same_as_gnu('tree', '-user', $<);
same_as_gnu('tree', '-user', 'root');
same_as_gnu('tree', '-group', $group);
same_as_gnu('tree', '-user', 'no-such-user-here');
same_as_gnu('tree', '-nouser');
same_as_gnu('tree', '-nogroup');

done_testing;
