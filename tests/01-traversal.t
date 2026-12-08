use strict;
use warnings;
use FindBin qw($Bin);
use lib "$Bin/lib";
use Test::More;
use FindTest;

mkdir $_ or die "$_: $!" for qw(tree tree/sub tree/sub/deep tree/emptydir outside loop loop/a);
mkfile('tree/a.txt', 10);
mkfile('tree/.hidden', 1);
mkfile('tree/sub/c.log', 1);
mkfile('tree/sub/deep/d.txt', 1);
mkfile('outside/linked.txt', 1);
mkfile("tree/with space", 1);
mkfile("tree/new\nline", 1);
symlink '../outside',   'tree/dirlink'  or die $!;
symlink 'a.txt',        'tree/filelink' or die $!;
symlink 'does-not-exist', 'tree/broken' or die $!;
symlink '..',           'loop/a/up'     or die $!;
symlink 'tree',         'rootlink'      or die $!;

same_as_gnu();
same_as_gnu('tree');
same_as_gnu('tree/');
same_as_gnu("$ROOT/tree");
same_as_gnu('tree', 'outside');
same_as_gnu('tree/a.txt');
same_as_gnu('tree/broken');
same_as_gnu('rootlink');
same_as_gnu('rootlink/');
same_as_gnu('-print');
same_as_gnu('-P', 'tree');
same_as_gnu('-L', 'tree');
same_as_gnu('-L', 'rootlink');
same_as_gnu('-L', 'tree', '-type', $_) for qw(f d l);
same_as_gnu('-L', 'loop');
same_as_gnu('-L', '-P', 'tree');

for my $n (0 .. 3) {
    same_as_gnu('tree', '-maxdepth', $n);
    same_as_gnu('tree', '-mindepth', $n);
    same_as_gnu('-L', 'tree', '-maxdepth', $n);
}
same_as_gnu('tree', '-mindepth', 1, '-maxdepth', 2);
same_as_gnu('tree', '-name', '*.txt', '-maxdepth', 1);

same_as_gnu('tree', '-name', 'sub', '-prune', '-o', '-print');
same_as_gnu('tree', '(', '-path', 'tree/sub', '-o', '-name', 'empty*', ')', '-prune', '-o', '-print');
same_as_gnu('tree', '-name', 'sub', '-prune');
same_as_gnu('/dev', '-xdev', '-type', 'd');

same_as_gnu('does-not-exist');
same_as_gnu('does-not-exist', 'tree');

SKIP: {
    skip 'root can read any directory', 2 unless $>;
    mkdir 'locked' or die $!;
    mkdir 'locked/closed' or die $!;
    chmod 0000, 'locked/closed' or die $!;
    same_as_gnu('locked');
    same_as_gnu('locked', '-empty');
    chmod 0755, 'locked/closed';
}

done_testing;
