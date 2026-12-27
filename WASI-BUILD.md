# WASI build

This branch builds GNU sed 4.10 as a WebAssembly component for WASI Preview 2
(`wasm32-wasip2`), for the Lodebear sandbox. It is upstream sed plus a small
support layer in `wasi/`. No upstream source file is changed.

## Toolchain

Set `WASI_SDK_PATH` to wasi-sdk 35. Check out `lodebear/wasi-libc` alongside
this repository and build its Preview 2 sysroot:

```sh
../wasi-libc/build-wasi-libc.sh
```

The sysroot defaults to `../wasi-libc/sysroot-wasip2`. Export an absolute
`WASI_SYSROOT` to use a different one.

A git checkout has no `configure` script. The first build fetches the pinned
gnulib submodule and runs `./bootstrap`, which needs the programs that
`bootstrap.conf` lists under `buildreq` (autoconf, automake, gettext, texinfo
and others). Delete `configure` to run this step again.

## Build

```sh
WASI_SDK_PATH=/path/to/wasi-sdk ./build-sed-wasi.sh
```

The result is `build-wasip2/sed/sed`. Other settings:

| Variable | Default | Meaning |
| --- | --- | --- |
| `WASI_SYSROOT` | `../wasi-libc/sysroot-wasip2` | Preview 2 sysroot |
| `SED_BUILD_DIR` | `build-wasip2` | Out-of-tree build directory |
| `JOBS` | `8` | Parallel make jobs |
| `CFLAGS` | `-O2` | Compiler flags |

The configure step runs once per build directory. Delete the directory after
changing the toolchain, the compiler flags or the configure options.

## What is changed

- `wasi/include/`: headers that include the wasi-libc header of the same name
  and declare the POSIX functions that it leaves out. sed needs `umask()`.
- `wasi/compat.c`: those functions, plus wrappers for libc functions that fail
  in a way the program cannot handle. The build script lists the wrapped
  functions in `WRAP` and gives them to the linker with `--wrap`, so calls from
  gnulib go through the wrapper too. sed needs `fchmod()`: without the wrapper
  `sed -i` reports an error for every file, because WASI cannot set permission
  bits.
- `wasi/config.site`: answers for configure tests that a cross build cannot
  run. To measure a value, configure once with a `CC` script that replaces each
  linked program by a script that starts wasmtime, and pass the same triplet
  to `--build` and `--host`.

## Runtime contract

The component imports only standard WASI 0.2 interfaces: `wasi:cli`,
`wasi:io`, `wasi:clocks` and `wasi:filesystem`. It needs:

- write access to the directory of the file for `-i`, because sed creates the
  new file there and renames it;
- a host that supports `wasi:cli/exit.exit-with-code` for the statuses 2
  (missing input file), 4 (input or output error) and those of `q` and `Q`.

Text is UTF-8 when the environment has no locale variables. `LC_ALL=C` selects
single bytes. No other character sets exist.

Not available in this build:

- the `e` command and the `e` flag of the `s` command: a guest cannot start a
  shell. sed stops with a message and status 4;
- file permissions: `-i` replaces the file, and the new file gets the default
  permissions of the host. An executable script loses its executable bit on the
  host;
- script text on the command line that is not valid UTF-8, because WASI passes
  arguments as Unicode strings. Write `\xHH` or use `-f`;
- regular expressions with more than about 500 nested groups: the runtime
  limits the call depth and stops the program;
- translated messages, SELinux contexts and access control lists.

`\U` and `\u` use the case tables of the libc, which map `ß` to `ẞ`. glibc
leaves `ß` unchanged.

## Test

`wasi/test-sed-wasi.sh` runs the component under the wasmtime CLI in a
temporary directory. It checks printing, substitution, ranges, script files,
UTF-8, a 5 MB pipe, in-place editing with and without a backup, left-over
temporary files, messages and exit statuses.

```sh
WASMTIME=/path/to/wasmtime ./wasi/test-sed-wasi.sh
```

The upstream test suite can check the component as well. Configure and build
sed natively in another directory, replace its `sed/sed` with a script that
starts the component under wasmtime, and run `make check`.
