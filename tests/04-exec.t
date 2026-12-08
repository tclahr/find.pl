use strict;
use warnings;
use FindBin qw($Bin);
use lib "$Bin/lib";
use Test::More;
use FindTest;

mkdir $_ or die "$_: $!" for qw(tree tree/sub);
mkfile('tree/a', 1);
mkfile('tree/b', 0);
mkfile('tree/sub/c d', 1);
mkfile("tree/sub/it's", 1);

same_as_gnu('tree', '-exec', 'echo', 'got', '{}', ';');
same_as_gnu('tree', '-exec', 'echo', 'pre-{}-post', '{}', ';');
same_as_gnu('tree', '-type', 'f', '-exec', 'test', '-s', '{}', ';', '-print');
same_as_gnu('tree', '-exec', 'false', ';', '-o', '-print');
same_as_gnu('tree', '-exec', 'echo', '{}', '+');
same_as_gnu('tree', '-exec', 'echo', 'x', '{}', '+', '-print');
same_as_gnu('tree', '-name', 'nothing', '-exec', 'echo', '{}', '+');
same_as_gnu('tree', '-exec', 'false', '{}', '+');
same_as_gnu('tree', '-exec', 'no-such-command-here', '{}', ';');
same_as_gnu('tree', '-maxdepth', 0, '-exec', 'echo a; echo injected', ';');
same_as_gnu('tree', '-maxdepth', 0, '-exec', 'echo', '+', '\\', "'); die; #", ';');

# Many arguments are split into several invocations without losing any.
mkdir 'many' or die $!;
mkfile(sprintf('many/%04d-%s', $_, 'n' x 100), 0) for 1 .. 600;
{
    my ($want) = run_gnu('many', '-type', 'f');
    my ($got, $err, $status) = run_pl('many', '-type', 'f', '-exec', 'printf', '%s\\n', '{}', '+');
    is($got, $want, '-exec + passes every file, in order');
    is($status, 0, '-exec + exit status');
}

# Arguments are data, never Perl code.
same_as_gnu('tree', '-path', '@{[ mkdir q{pwned} ]}');
same_as_gnu('tree', '-name', '@{[ mkdir q{pwned} ]}');
ok(!(grep { -e "$_/pwned" } '.', 'tree', 'tree/sub'), 'patterns are not executed');

done_testing;
