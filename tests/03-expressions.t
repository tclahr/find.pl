use strict;
use warnings;
use FindBin qw($Bin);
use lib "$Bin/lib";
use Test::More;
use FindTest;

mkdir $_ or die "$_: $!" for qw(tree tree/sub);
mkfile('tree/a', 1);
mkfile('tree/b', 0);
mkfile('tree/sub/c', 2000);

my @a = ('-name', 'a');
my @b = ('-name', 'b');
my @f = ('-type', 'f');

same_as_gnu('tree', @f, @a);
same_as_gnu('tree', @f, '-a', @a);
same_as_gnu('tree', @f, '-and', @a);
same_as_gnu('tree', @a, '-o', @b);
same_as_gnu('tree', @a, '-or', @b);
same_as_gnu('tree', '(', @a, '-o', @b, ')', @f);
same_as_gnu('tree', @a, '-o', @b, '-empty');
same_as_gnu('tree', '!', @a);
same_as_gnu('tree', '-not', @a);
same_as_gnu('tree', '!', '!', @a);
same_as_gnu('tree', '!', '(', @a, '-o', @b, ')');
same_as_gnu('tree', '!', '-path', '*sub*');
same_as_gnu('tree', '!', '-size', '1c');
same_as_gnu('tree', '!', '-mtime', '+5');
same_as_gnu('tree', @a, '-print');
same_as_gnu('tree', '-print', @a);
same_as_gnu('tree', @a, '-print', '-o', @b, '-print');
same_as_gnu('tree', @a, '-o', @b, '-print');
same_as_gnu('tree', '-print', '-print');
same_as_gnu('tree', '!', '-print');
same_as_gnu('tree', '-name', 'sub', '-prune', '-o', @f, '-print');
same_as_gnu('tree', @a, '-print0');

# Syntax and argument errors: nothing on stdout, non-zero status, a message.
for my $args (
    ['-bogus'], ['-type', 'z'], ['-type'], ['-name'], ['-maxdepth', '-1'], ['-maxdepth', 'x'],
    ['-mtime', 'x'], ['-size', '1x'], ['-perm', '9'], ['-perm', '17777'], ['-newer'],
    ['-exec', 'echo', '{}'], ['-exec', ';'], ['-exec', 'echo', '{}', '{}', '+'],
    ['(', '-name', 'a'], ['-name', 'a', ')'], ['(', ')'], ['!'], ['-o', '-name', 'a'],
    ['-name', 'a', '-o'], ['-name', 'a', '-a'], ['-name', 'a', 'extra'],
) {
    same_as_gnu('tree', @$args);
}

done_testing;
