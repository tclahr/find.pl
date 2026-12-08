
# find.pl - Powerful Perl-Based File Search Utility

[![GitHub License](https://img.shields.io/github/license/tclahr/find.pl?color=blue)](https://github.com/tclahr/find.pl/blob/main/LICENSE)

**`find.pl`** implements a commonly used subset of GNU `find` in Perl, for systems where `find` is missing or limited. For the supported options it aims to produce the same output and exit status as GNU `find`. It also has a built-in `stat_pl` command, so file metadata can be collected without creating one process per file.

## ⚙️ Usage

```bash
perl src/find.pl [-L] [-P] [starting-point...] [expression]
```

Run `perl src/find.pl --help` for the full description of each item.

| Kind | Supported |
|------|-----------|
| Options | `-L` `-P` |
| Global options | `-maxdepth` `-mindepth` `-xdev` |
| Tests | `-name` `-iname` `-path` `-ipath` `-type` `-size` `-perm` `-empty` `-atime` `-ctime` `-mtime` `-amin` `-cmin` `-mmin` `-newer` `-user` `-group` `-nouser` `-nogroup` |
| Actions | `-print` `-print0` `-prune` `-exec ... ;` `-exec ... {} +` |
| Operators | `( )` `!` `-not` `-a` `-and` `-o` `-or` |

Anything else is rejected with an error.

### Examples

```bash
# .log files modified in the last 2 days
perl src/find.pl /var/log -name "*.log" -mtime -2

# Details of files larger than 10 MiB
perl src/find.pl /data -type f -size +10M -exec stat_pl {} \;

# Empty directories
perl src/find.pl . -type d -empty

# Skip .git directories
perl src/find.pl . -name .git -prune -o -print
```

## 📄 stat_pl

`-exec stat_pl {} \;` (or `{} +`) is handled inside `find.pl`. It prints one line per file:

```
0|path[ -> link target]|inode|mode|uid|gid|size|atime|mtime|ctime|0
```

The fields follow `stat -c "0|%N|%i|%A|%u|%g|%s|%X|%Y|%Z|%W"` without the quotes around names; the birth time is always `0`. Symbolic links are never followed by `stat_pl`. Names containing `|` or newlines are printed as they are.

## ⚠️ Differences from GNU find

- `-perm` accepts octal modes only.
- Timestamps used by the age tests have a precision of one second.
- Patterns are matched byte by byte, as GNU `find` does in the `C` locale.
- Error messages are worded differently.
- Paths longer than the system's `PATH_MAX` cannot be visited.
- `-exec ... {} +` may split the paths into a different number of invocations.

## 🧰 Requirements

- Perl 5.8 or later, core modules only
- Unix-like system

## 🧪 Tests

The tests run GNU `find` and `find.pl` on the same files and compare the results. Set `GNU_FIND` if GNU `find` is not the `find` in your `PATH`.

```bash
prove tests/
```

## 🤝 Contributing

Contributions are welcome!

1. Fork this repository
2. Create a new branch: `git checkout -b feature/your-feature`
3. Make your changes and test thoroughly
4. Commit and push: `git commit -m "Add your feature"` then `git push origin feature/your-feature`
5. Open a pull request

If you'd like to suggest improvements or report bugs, feel free to [open an issue](https://github.com/tclahr/find.pl/issues).

## 📜 License

This project is licensed under the [Apache License 2.0](https://www.apache.org/licenses/LICENSE-2.0).
