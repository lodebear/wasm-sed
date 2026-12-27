#!/usr/bin/env bash
# Smoke test for the WASI sed component under the wasmtime CLI.
#
# Runs typical command lines on files in a temporary directory and compares
# the output, the exit status and the files that remain.
#
# Environment:
#   SED_WASM   component to test (default: build-wasip2/sed/sed)
#   WASMTIME   wasmtime CLI (default: wasmtime on PATH)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SED_WASM="$(realpath "${SED_WASM:-$ROOT/build-wasip2/sed/sed}")"
WASMTIME="${WASMTIME:-wasmtime}"

command -v "$WASMTIME" >/dev/null || { echo "Missing $WASMTIME"; exit 1; }
[[ -f "$SED_WASM" ]] || { echo "Missing $SED_WASM; run ./build-sed-wasi.sh"; exit 1; }

T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
mkdir "$T/work"
cd "$T/work"

failures=0
pass() { echo "PASS $*"; }
fail() { echo "FAIL $*"; failures=$((failures + 1)); }

# The time limit turns a hang into a failed check.
sed_wasm() { timeout 60 "$WASMTIME" run --dir . "$SED_WASM" "$@"; }

# same NAME ACTUAL EXPECTED
same() {
  if [[ "$2" == "$3" ]]; then pass "$1"; else fail "$1: got '$2', want '$3'"; fi
}

# check NAME STATUS OUTPUT ARGUMENT... : run sed and compare status and stdout.
# The error output stays in $T/err.
check() {
  local name="$1" want="status $2: $3" status=0 out
  shift 3
  out="$(sed_wasm "$@" 2>"$T/err")" || status=$?
  same "$name" "status $status: $out" "$want"
}

printf 'one\ntwo\nthree\nfour\n' >list.txt
printf 'k1=v1\nstart\nin\nend\nout\n' >conf.txt
printf 'Grüße 日本語 😀\n' >utf8.txt

check "print one line" 0 two -n 2p list.txt
check "substitute" 0 $'0ne\ntw0\nthree\nf0ur' 's/o/0/g' list.txt
check "extended groups" 0 v1=k1 -nE 's/^(\w+)=(\w+)$/\2=\1/p' conf.txt
check "several expressions" 0 $'1\n2\nfour' -e s/one/1/ -e s/two/2/ -e 3d list.txt
check "range of patterns" 0 $'start\nin\nend' -n '/start/,/end/p' conf.txt
check "delete a range and the last line" 0 one -e 2,3d -e '$d' list.txt
check "null data" 0 one,two,three,four, -z 's/\n/,/g' list.txt
check "separate files" 0 $'four\nout' -s -n '$p' list.txt conf.txt
check "UTF-8 characters" 0 'Gr__e 日本語 _' 's/[üß😀]/_/g' utf8.txt
check "quit with a status" 5 one 1q5 list.txt
version="$(sed_wasm --version)"
same "release number" "${version%%$'\n'*}" "sed (GNU sed) 4.10"

# Script files and the w command.
printf '# comment\ns/one/1/w changed.txt\n$a\\\nlast\n' >edit.sed
check "script file" 0 $'1\ntwo\nthree\nfour\nlast' -f edit.sed list.txt
same "file written by w" "$(cat changed.txt)" 1

# Standard input, with a 5 MB stream that must arrive complete.
same "standard input" "$(printf 'a\nb\n' | sed_wasm 's/b/c/')" $'a\nc'
same "5 MB through a pipe" "$(seq 700000 | sed_wasm 's/7/_/g' | cksum)" "$(seq 700000 | tr 7 _ | cksum)"

# In-place editing replaces the file and leaves no temporary file.
rm -f ./*
printf 'one\ntwo\n' >a.txt
cp a.txt b.txt
check "edit in place" 0 "" -i s/two/2/ a.txt
check "edit in place with a backup" 0 "" -i.bak s/two/2/ b.txt
same "no message from an edit in place" "$(cat "$T/err")" ""
same "edited files" "$(cat a.txt b.txt)" $'one\n2\none\n2'
same "backup file" "$(cat b.txt.bak)" $'one\ntwo'
same "no temporary file" "$(ls -A)" $'a.txt\nb.txt\nb.txt.bak'

# Errors: the message starts with the program name.
check "bad script" 1 "" s/a/b a.txt
same "bad script message" "$(cat "$T/err")" "sed: -e expression #1, char 5: unterminated 's' command"
check "missing file" 2 "" -n p missing.txt
same "missing file message" "$(cat "$T/err")" "sed: can't read missing.txt: No such file or directory"
check "e command" 4 "" -i '1e echo hi' a.txt
same "e command message" "$(cat "$T/err")" "sed: 'e' command not supported"
same "no temporary file after an error" "$(ls -A)" $'a.txt\nb.txt\nb.txt.bak'

if [[ $failures -ne 0 ]]; then
  echo "$failures check(s) failed"
  exit 1
fi
echo "All checks passed"
