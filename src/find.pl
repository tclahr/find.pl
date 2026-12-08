#!/usr/bin/env perl
# SPDX-License-Identifier: Apache-2.0
#
# A subset of GNU find written in Perl, with a built-in "stat_pl" command.
# It must run on old systems: Perl 5.8 and core modules only.

use strict;
use warnings;
no warnings 'recursion';    # directory trees may be deeper than 100 levels
use POSIX ();

my $VERSION = '2.0.0';

# Upper bound for the arguments of one "-exec ... {} +" invocation. Kept low
# because some old systems have a small ARG_MAX.
my $EXEC_BATCH_BYTES = 20_000;

# File type bits of st_mode.
my %TYPE_BITS = (
    p => 0010000, c => 0020000, d => 0040000, b => 0060000,
    f => 0100000, l => 0120000, s => 0140000,
);

my $follow    = 0;            # -L
my $max_depth;                # -maxdepth
my $min_depth = 0;            # -mindepth
my $xdev      = 0;            # -xdev
my $has_action = 0;           # an explicit action disables the implicit -print
my $prune     = 0;            # set by -prune for the current file
my $status    = 0;            # exit status
my @batches;                  # pending "-exec ... {} +" actions
my @args;                     # expression arguments still to be parsed

sub usage {
    print <<"USAGE";
find.pl version $VERSION

Usage: find.pl [-L] [-P] [starting-point...] [expression]

Search for files in a directory hierarchy. The default starting point is the
current directory and the default action is -print.

OPTIONS
    -L  Follow symbolic links.
    -P  Never follow symbolic links (default).

GLOBAL OPTIONS
    -maxdepth LEVELS    Descend at most LEVELS directories below the starting points.
    -mindepth LEVELS    Ignore files less than LEVELS below the starting points.
    -xdev               Do not descend into directories on other file systems.

TESTS
    Numeric arguments N can be +N (greater than N), -N (less than N) or N.

    -amin N  -cmin N  -mmin N      Access, status change, modification N minutes ago.
    -atime N -ctime N -mtime N     Same, in 24 hour periods.
    -empty                         Empty regular file or directory.
    -group NAME|GID                File belongs to group.
    -user NAME|UID                 File is owned by user.
    -nogroup                       No group has the file's group ID.
    -nouser                        No user has the file's user ID.
    -name PATTERN  -iname PATTERN  Base name matches the glob pattern.
    -path PATTERN  -ipath PATTERN  Whole path matches the glob pattern.
    -newer FILE                    Modified more recently than FILE.
    -perm MODE                     Permission bits are exactly MODE (octal).
    -perm -MODE                    All the bits in MODE are set.
    -perm /MODE                    Any of the bits in MODE are set.
    -size N[bcwkMG]                Size in units, rounded up. Default: 512 byte blocks.
    -type [bcdflps][,...]          File type.

ACTIONS
    -print                  Print the path followed by a newline.
    -print0                 Print the path followed by a null character.
    -prune                  Do not descend into this directory.
    -exec COMMAND ;         Run COMMAND, replacing {} with the path. True if it exits 0.
    -exec COMMAND {} +      Run COMMAND with as many paths as possible at once.
    -exec stat_pl {} ;      Built-in (no process is created). Prints:
                            0|path[ -> target]|inode|mode|uid|gid|size|atime|mtime|ctime|0

OPERATORS (in decreasing order of precedence)
    ( EXPR )
    ! EXPR, -not EXPR
    EXPR EXPR, EXPR -a EXPR, EXPR -and EXPR
    EXPR -o EXPR, EXPR -or EXPR
USAGE
}

sub warning {
    my ($message) = @_;
    print STDERR "find.pl: $message\n";
    $status = 1;
}

# stat() following symbolic links only with -L; broken links are reported as links.
sub file_stat {
    my ($path) = @_;
    if ($follow) {
        my @st = stat($path);
        return @st if @st;
    }
    return lstat($path);
}

sub is_type {
    my ($st, $type) = @_;
    return ($st->[2] & 0170000) == $TYPE_BITS{$type};
}

# Convert a shell pattern to a regular expression, as fnmatch(3) would match it.
sub glob_to_regex {
    my ($glob, $ignore_case) = @_;
    my $regex = '';
    pos($glob) = 0;
    while (pos($glob) < length $glob) {
        if    ($glob =~ /\G\*/gc)    { $regex .= '.*' }
        elsif ($glob =~ /\G\?/gc)    { $regex .= '.' }
        elsif ($glob =~ /\G\\(.)/gcs) { $regex .= quotemeta $1 }
        elsif ($glob =~ /\G\\/gc)    { $regex .= '(?!)' }
        elsif ($glob =~ /\G\[([!^]?)(\]?(?:\[:[a-z]+:\]|\\.|[^\]\\])*)\]/gcs && length $2) {
            my ($negate, $body) = ($1, $2);
            my $class = '';
            while ($body =~ /\G(\[:(?:alnum|alpha|blank|cntrl|digit|graph|lower|print|punct|space|upper|xdigit):\]|\\.|.)/gcs) {
                my $item = $1;
                if    (length($item) > 2)  { $class .= $item }
                elsif ($item eq '-')       { $class .= '-' }
                else                       { $class .= quotemeta substr($item, -1) }
            }
            $regex .= '[' . ($negate ? '^' : '') . $class . ']';
        }
        elsif ($glob =~ /\G(.)/gcs) { $regex .= quotemeta $1 }
    }
    # An invalid range such as [z-a] matches nothing.
    my $compiled = eval { $ignore_case ? qr/\A$regex\z/si : qr/\A$regex\z/s };
    return $compiled || qr/(?!)/;
}

sub argument {
    my ($option) = @_;
    die "missing argument to '$option'\n" unless @args;
    return shift @args;
}

# Parse "+N", "-N" or "N" and return a comparison sign and the number.
sub numeric {
    my ($option, $value) = @_;
    $value =~ /\A([+-]?)(\d+)\z/ or die "invalid argument '$value' to '$option'\n";
    return ($1, $2);
}

sub compare {
    my ($sign, $value, $n) = @_;
    return $sign eq '+' ? $value > $n : $sign eq '-' ? $value < $n : $value == $n;
}

# -atime and friends: the age is truncated to whole days.
sub days_test {
    my ($option, $index) = @_;
    my ($sign, $n) = numeric($option, argument($option));
    return sub {
        my $age = $^T - $_[2][$index];
        return $age >= ($n + 1) * 86400 if $sign eq '+';
        return $age < $n * 86400        if $sign eq '-';
        return $age >= $n * 86400 && $age < ($n + 1) * 86400;
    };
}

# -amin and friends: unlike days, GNU find rounds minutes up. Timestamps are in
# whole seconds here, so a file touched this very second counts as minute 1.
sub minutes_test {
    my ($option, $index) = @_;
    my ($sign, $n) = numeric($option, argument($option));
    return sub {
        my $age = $^T - $_[2][$index];
        return $age >= $n * 60 if $sign eq '+';
        return $age < $n * 60  if $sign eq '-';
        return $age >= ($n - 1) * 60 && $age < $n * 60;
    };
}

# Modification time with sub-second precision when the system provides it.
sub precise_mtime {
    my ($path, $st) = @_;
    my $is_link = ($st->[2] & 0170000) == $TYPE_BITS{l};
    if (!$is_link) {
        my @precise = eval { require Time::HiRes; Time::HiRes::stat($path) };
        return $precise[9] if @precise;
    }
    return $st->[9];
}

sub owner_test {
    my ($option, $index, $lookup) = @_;
    my $name = argument($option);
    my $id = $lookup->($name);
    if (!defined $id) {
        $name =~ /\A\d+\z/ or die "'$name' is not a known name or ID for '$option'\n";
        $id = $name;
    }
    return sub { $_[2][$index] == $id };
}

sub perm_test {
    my $value = argument('-perm');
    my ($kind, $digits) = $value =~ /\A([-\/]?)([0-7]+)\z/;
    die "invalid mode '$value'\n" unless defined $digits && oct($digits) <= 07777;
    my $mode = oct $digits;
    return sub { ($_[2][2] & $mode) == $mode } if $kind eq '-';
    return sub { !$mode || ($_[2][2] & $mode) != 0 } if $kind eq '/';
    return sub { ($_[2][2] & 07777) == $mode };
}

sub size_test {
    my $value = argument('-size');
    my %unit = (c => 1, w => 2, b => 512, k => 1024, M => 1024**2, G => 1024**3);
    my ($sign, $n, $suffix) = $value =~ /\A([+-]?)(\d+)([cwbkMG]?)\z/
        or die "invalid argument '$value' to '-size'\n";
    my $unit = $unit{ $suffix || 'b' };
    return sub { compare($sign, POSIX::ceil($_[2][7] / $unit), $n) };
}

sub type_test {
    my $value = argument('-type');
    $value =~ /\A[bcdflps](?:,[bcdflps])*\z/ or die "unknown argument to -type: $value\n";
    my @types = split /,/, $value;
    return sub {
        my $st = $_[2];
        return scalar grep { is_type($st, $_) } @types;
    };
}

sub is_empty {
    my ($path, undef, $st) = @_;
    return $st->[7] == 0 if is_type($st, 'f');
    return 0 unless is_type($st, 'd');
    if (!opendir(my $dir, $path)) {
        warning("'$path': $!");
        return 0;
    }
    else {
        my @entries = grep { $_ ne '.' && $_ ne '..' } readdir $dir;
        closedir $dir;
        return !@entries;
    }
}

# Bodyfile line for one file. Same fields as: stat -c "0|%N|%i|%A|%u|%g|%s|%X|%Y|%Z|%W"
sub stat_pl {
    my ($path, undef, $cached) = @_;
    # Reuse the traversal's lstat so that times are those seen before reading.
    my @st = $follow ? lstat($path) : @$cached;
    if (!@st) {
        warning("'$path': $!");
        return 0;
    }
    my $mode = $st[2];
    my @rwx  = qw(--- --x -w- -wx r-- r-x rw- rwx);
    my @perms = @rwx[ ($mode >> 6) & 7, ($mode >> 3) & 7, $mode & 7 ];
    $perms[0] =~ s/([-x])\z/$1 eq 'x' ? 's' : 'S'/e if $mode & 04000;
    $perms[1] =~ s/([-x])\z/$1 eq 'x' ? 's' : 'S'/e if $mode & 02000;
    $perms[2] =~ s/([-x])\z/$1 eq 'x' ? 't' : 'T'/e if $mode & 01000;

    my %letter = map { $TYPE_BITS{$_} => $_ } keys %TYPE_BITS;
    my $type = $letter{ $mode & 0170000 };
    $type = '?' unless defined $type;
    $type = '-' if $type eq 'f';

    my $name = $path;
    if ($type eq 'l') {
        my $target = readlink $path;
        $name .= " -> $target" if defined $target;
    }
    print join('|', 0, $name, $st[1], join('', $type, @perms), @st[4, 5, 7, 8, 9, 10], 0), "\n";
    return 1;
}

# Run a command and return true if it exited with status 0.
sub run_command {
    my @command = @_;
    # Flush our output so that it stays ordered with the command's output.
    my $selected = select STDOUT;
    $| = 1;
    $| = 0;
    select $selected;

    my $pid = fork();
    if (!defined $pid) {
        warning("cannot fork: $!");
        return 0;
    }
    if ($pid == 0) {
        { exec { $command[0] } @command }
        print STDERR "find.pl: '$command[0]': $!\n";
        POSIX::_exit(127);
    }
    waitpid $pid, 0;
    return $? == 0;
}

sub run_batch {
    my ($batch) = @_;
    return unless @{ $batch->{paths} };
    $status = 1 unless run_command(@{ $batch->{command} }, @{ $batch->{paths} });
    @{ $batch->{paths} } = ();
    $batch->{bytes} = 0;
}

sub exec_action {
    my (@command, $plus);
    while (@args) {
        my $arg = shift @args;
        if ($arg eq ';') { $plus = 0; last }
        if ($arg eq '+' && @command && $command[-1] eq '{}') { $plus = 1; last }
        push @command, $arg;
    }
    die "missing argument to '-exec'\n" unless defined $plus && @command;
    $has_action = 1;

    return \&stat_pl if @command == 2 && $command[0] eq 'stat_pl' && $command[1] eq '{}';

    if ($plus) {
        pop @command;
        die "only one instance of {} is supported with -exec ... +\n"
            if !@command || grep { index($_, '{}') >= 0 } @command;
        my $batch = { command => \@command, paths => [], bytes => 0 };
        push @batches, $batch;
        return sub {
            my ($path) = @_;
            push @{ $batch->{paths} }, $path;
            $batch->{bytes} += length($path) + 1;
            run_batch($batch) if $batch->{bytes} >= $EXEC_BATCH_BYTES;
            return 1;
        };
    }
    return sub {
        my ($path) = @_;
        my @words = @command;
        s/\{\}/$path/g for @words;
        return run_command(@words);
    };
}

# Every test and action is a function of (path, base name, stat fields).
sub primary {
    die "expected an expression\n" unless @args;
    my $token = shift @args;
    my $true = sub { 1 };

    if ($token eq '(') {
        die "empty parentheses\n" if @args && $args[0] eq ')';
        my $inner = or_expression();
        die "missing ')'\n" unless @args && shift(@args) eq ')';
        return $inner;
    }
    if ($token eq '-name' || $token eq '-iname') {
        my $regex = glob_to_regex(argument($token), $token eq '-iname');
        return sub { $_[1] =~ $regex };
    }
    if ($token eq '-path' || $token eq '-ipath') {
        my $regex = glob_to_regex(argument($token), $token eq '-ipath');
        return sub { $_[0] =~ $regex };
    }
    if ($token eq '-maxdepth' || $token eq '-mindepth') {
        my $value = argument($token);
        $value =~ /\A\d+\z/ or die "expected a non-negative integer for $token, got '$value'\n";
        if ($token eq '-maxdepth') { $max_depth = $value }
        else                       { $min_depth = $value }
        return $true;
    }
    if ($token eq '-xdev') {
        $xdev = 1;
        return $true;
    }
    return type_test() if $token eq '-type';
    return size_test() if $token eq '-size';
    return perm_test() if $token eq '-perm';
    return \&is_empty  if $token eq '-empty';
    return days_test($token, 8)     if $token eq '-atime';
    return days_test($token, 9)     if $token eq '-mtime';
    return days_test($token, 10)    if $token eq '-ctime';
    return minutes_test($token, 8)  if $token eq '-amin';
    return minutes_test($token, 9)  if $token eq '-mmin';
    return minutes_test($token, 10) if $token eq '-cmin';
    return owner_test($token, 4, sub { scalar getpwnam($_[0]) }) if $token eq '-user';
    return owner_test($token, 5, sub { scalar getgrnam($_[0]) }) if $token eq '-group';

    if ($token eq '-nouser' || $token eq '-nogroup') {
        my %known;
        my $index = $token eq '-nouser' ? 4 : 5;
        my $lookup = $token eq '-nouser'
            ? sub { defined scalar getpwuid($_[0]) }
            : sub { defined scalar getgrgid($_[0]) };
        return sub {
            my $id = $_[2][$index];
            $known{$id} = $lookup->($id) unless exists $known{$id};
            return !$known{$id};
        };
    }
    if ($token eq '-newer') {
        my $reference = argument($token);
        my @st = file_stat($reference);
        die "'$reference': $!\n" unless @st;
        my $mtime = precise_mtime($reference, \@st);
        return sub { precise_mtime($_[0], $_[2]) > $mtime };
    }
    if ($token eq '-prune') {
        return sub { $prune = 1 };
    }
    if ($token eq '-print' || $token eq '-print0') {
        $has_action = 1;
        my $end = $token eq '-print' ? "\n" : "\0";
        return sub { print $_[0], $end };
    }
    return exec_action() if $token eq '-exec';

    die "unknown predicate '$token'\n";
}

sub not_expression {
    if (@args && ($args[0] eq '!' || $args[0] eq '-not')) {
        shift @args;
        my $operand = not_expression();
        return sub { !$operand->(@_) };
    }
    return primary();
}

sub and_expression {
    my $left = not_expression();
    while (@args && $args[0] !~ /\A(?:-o|-or|\))\z/) {
        shift @args if $args[0] eq '-a' || $args[0] eq '-and';
        my ($first, $second) = ($left, not_expression());
        $left = sub { $first->(@_) && $second->(@_) };
    }
    return $left;
}

sub or_expression {
    my $left = and_expression();
    while (@args && ($args[0] eq '-o' || $args[0] eq '-or')) {
        shift @args;
        my ($first, $second) = ($left, and_expression());
        $left = sub { $first->(@_) || $second->(@_) };
    }
    return $left;
}

sub parse_expression {
    # Options such as -L apply to -newer, so they must be parsed before this.
    my $expression;
    if (@args) {
        $expression = or_expression();
        die "unexpected '$args[0]'\n" if @args;
    }
    return sub { print $_[0], "\n" } unless $expression;
    return $expression if $has_action;
    return sub { print $_[0], "\n" if $expression->(@_) };
}

# Pre-order traversal. %$ancestors detects symbolic link loops with -L.
sub visit {
    my ($expression, $path, $name, $depth, $device, $ancestors) = @_;
    my @st = file_stat($path);
    if (!@st) {
        warning("'$path': $!");
        return;
    }
    $device = $st[0] unless defined $device;

    my $is_dir = is_type(\@st, 'd');
    my $id = "$st[0]:$st[1]";
    if ($is_dir && $ancestors->{$id}) {
        warning("file system loop detected at '$path'");
        return;
    }

    $prune = 0;
    $expression->($path, $name, \@st) if $depth >= $min_depth;

    return unless $is_dir && !$prune;
    return if defined $max_depth && $depth >= $max_depth;
    return if $xdev && $st[0] != $device;

    my $dir;
    if (!opendir($dir, $path)) {
        warning("'$path': $!");
        return;
    }
    my @entries = grep { $_ ne '.' && $_ ne '..' } readdir $dir;
    closedir $dir;

    local $ancestors->{$id} = 1;
    my $prefix = $path =~ m{/\z} ? $path : "$path/";
    for my $entry (@entries) {
        visit($expression, $prefix . $entry, $entry, $depth + 1, $device, $ancestors);
    }
}

sub base_name {
    my ($path) = @_;
    $path =~ s{(?<=[^/])/+\z}{};
    return $path =~ m{\A/+\z} ? '/' : $path =~ m{([^/]*)\z} ? $1 : $path;
}

sub main {
    @args = @ARGV;
    if (@args && ($args[0] eq '--help' || $args[0] eq '-help')) {
        usage();
        return 0;
    }
    while (@args && ($args[0] eq '-L' || $args[0] eq '-P')) {
        $follow = shift(@args) eq '-L' ? 1 : 0;
    }
    my @starting_points;
    while (@args && $args[0] !~ /\A(?:-.|[!(),]\z)/s) {
        push @starting_points, shift @args;
    }
    push @starting_points, '.' unless @starting_points;

    my $expression = eval { parse_expression() };
    if (!$expression) {
        warning(do { my $error = $@; chomp $error; $error });
        return $status;
    }

    for my $start (@starting_points) {
        visit($expression, $start, base_name($start), 0, undef, {});
    }
    run_batch($_) for @batches;

    close STDOUT or warning("write error: $!");
    return $status;
}

exit main();
