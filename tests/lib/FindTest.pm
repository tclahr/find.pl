# Shared helpers: run GNU find and src/find.pl on the same tree and compare.
package FindTest;

use strict;
use warnings;
use Test::More;
use Exporter qw(import);
use File::Temp qw(tempdir);
use File::Basename qw(dirname);
use File::Spec;

our @EXPORT = qw($ROOT $SCRIPT run_pl run_gnu same_as_gnu mkfile slurp);

our $SCRIPT = File::Spec->rel2abs(dirname(__FILE__) . '/../../src/find.pl');
our $GNU    = $ENV{GNU_FIND} || 'find';
our $ROOT;

# Pattern matching and error messages depend on the locale.
$ENV{LC_ALL} = 'C';

my $version = qx($GNU --version 2>/dev/null);
plan skip_all => 'GNU find is required (set GNU_FIND)'
    unless defined $version && $version =~ /GNU findutils/;

$ROOT = tempdir(CLEANUP => 1);
my $io = tempdir(CLEANUP => 1);
chdir $ROOT or die "chdir $ROOT: $!";

END { chdir '/' }

sub slurp {
    my ($file) = @_;
    open my $fh, '<', $file or die "$file: $!";
    binmode $fh;
    local $/;
    my $data = <$fh>;
    return defined $data ? $data : '';
}

sub mkfile {
    my ($path, $size, $mode) = @_;
    open my $fh, '>', $path or die "$path: $!";
    print {$fh} 'x' x ($size || 0);
    close $fh;
    chmod defined $mode ? $mode : 0644, $path or die "chmod $path: $!";
}

# Returns (stdout, stderr, exit status).
sub _run {
    my @cmd = @_;
    my $pid = fork();
    die "fork: $!" unless defined $pid;
    if (!$pid) {
        open STDIN,  '<', '/dev/null' or die;
        open STDOUT, '>', "$io/out"   or die;
        open STDERR, '>', "$io/err"   or die;
        exec { $cmd[0] } @cmd;
        die "exec $cmd[0]: $!";
    }
    waitpid $pid, 0;
    return (slurp("$io/out"), slurp("$io/err"), $? >> 8);
}

sub run_pl  { return _run($^X, $SCRIPT, @_) }
sub run_gnu { return _run($GNU, @_) }

# Same output (including order), same exit status, and an error message
# whenever GNU find prints one.
sub same_as_gnu {
    my @args = @_;
    my ($gout, $gerr, $gcode) = run_gnu(@args);
    my ($out,  $err,  $code)  = run_pl(@args);
    my $name = "@args";
    local $Test::Builder::Level = $Test::Builder::Level + 1;
    return is_deeply(
        { out => $out,  status => $code,  error => ($err  ne '' ? 1 : 0) },
        { out => $gout, status => $gcode, error => ($gerr ne '' ? 1 : 0) },
        $name
    ) || diag("find.pl stderr: $err\nGNU stderr: $gerr");
}

1;
