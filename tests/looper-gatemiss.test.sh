#!/usr/bin/env bash
# Copyright (c) 2026 Jody Scott
# SPDX-License-Identifier: Apache-2.0
#
# looper-gatemiss (looper#253): a red full check of main, its record as the
# nightly publishes it, and a clone of main whose merges since the last green
# are the merger's. With the managers retired (looper#273) no land records its
# gate set, so nothing is filed and it says why: a red held logs each merge
# since green as a possible miss (not the looper's own HISTORY.md record) and the
# bisect's culprit; a flake (red once), a green check, no green and a culprit
# that is no commit are said so. GitHub is never called.
# Run: tests/looper-gatemiss.test.sh
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

fail() { echo "FAIL $NAME: $*" >&2; exit 1; }
pass() { echo "ok $NAME"; }
has() { grep -qF -- "$2" <<<"$1" || fail "expected \"$2\" in: $1"; }
lacks() { ! grep -qF -- "$2" <<<"$1" || fail "unexpected \"$2\" in: $1"; }

# gh: every call logged in $TMP/gh.log, and refused.
mkdir -p "$TMP/bin"
printf '#!/usr/bin/env bash\necho "gh $*" >> "%s/gh.log"\nexit 1\n' "$TMP" > "$TMP/bin/gh"
chmod +x "$TMP/bin/gh"

# main: green, then the merger's merges (a merge commit each, looper#251), HISTORY.md between.
C="$TMP/clone"; git init -q -b main "$C"
g() { git -C "$C" -c user.name=t -c user.email=t@t "$@"; }
commit() { # file
  mkdir -p "$C/$(dirname "$1")"; echo "$RANDOM" >> "$C/$1"; g add -A; g commit -q -m "$1"; g rev-parse HEAD
}
merge() { # n file...: merge request #n of its files, merged into main
  local n="$1" f; shift
  g checkout -q -b "looper/mr-demo-$n"; for f in "$@"; do commit "$f" >/dev/null; done
  g checkout -q main; g merge -q --no-ff -m "Merge pull request #$n from tacplus-dev/looper/mr-demo-$n" "looper/mr-demo-$n"
  g rev-parse HEAD
}
GREEN="$(commit core)"
M1="$(merge 1 looper-vm)"
commit HISTORY.md >/dev/null
M2="$(merge 2 README.md NOTES.md)"
D="$TMP/record"; mkdir -p "$D"
record() { # result reds [culprit]
  { printf 'repo demo\nkind nightly\nchecked %s\nresult %s\nwhy just gates exited 1: FAIL vm: the VM did not start\n' "$(g rev-parse HEAD)" "$1"
    printf 'green %s\nreds %s\ngate vm\nrun https://gitlab.example/tacplus-dev/build/-/pipelines/7\n' "$GREEN" "$2"
    [[ -z "${3:-}" ]] || printf 'culprit %s\n' "$3"; } > "$D/record"
  printf 'ok a\nFAIL vm: the VM did not start\n' > "$D/log-tail"
}
run() {
  : > "$TMP/gh.log"
  OUT="$(env -i PATH="$TMP/bin:$PATH" HOME="$TMP" "$ROOT/looper-gatemiss" file "$D" tacplus-dev/demo "$C" 2>&1)" || fail "looper-gatemiss failed: $OUT"
  [[ ! -s "$TMP/gh.log" ]] || fail "GitHub called: $(cat "$TMP/gh.log")"
}

NAME="a red held since green logs each merge as a possible miss, files nothing and says why"
record fail 2
run
has "$OUT" "a possible miss: ${M1:0:7} Merge pull request #1 from tacplus-dev/looper/mr-demo-1"
has "$OUT" "a possible miss: ${M2:0:7} Merge pull request #2 from tacplus-dev/looper/mr-demo-2"
lacks "$OUT" "HISTORY.md"
has "$OUT" "red at $(g rev-parse --short=7 HEAD) since ${GREEN:0:7} (2 merge(s)): nothing filed: the gate sets a merge ran are unrecorded since the managers were retired (looper#273)"
lacks "$OUT" "culprit by bisect"
pass

NAME="a bisect's culprit is named"
record fail 2 "$M2"
run
has "$OUT" "the culprit by bisect: ${M2:0:7}, vm broke"
has "$OUT" "nothing filed"
record fail 2 "not-a-commit"
run
has "$OUT" "the record's culprit 'not-a-commit' is no commit: nothing filed"
pass

NAME="a flake (red once) and a green check file nothing"
record fail 1
run
has "$OUT" "a flake until it is red again"
lacks "$OUT" "a possible miss"
record pass 0
run
has "$OUT" "is pass: no miss to find"
pass

NAME="a red with no green full check to count from files nothing"
record fail 2
sed -i '/^green /d' "$D/record"
run
has "$OUT" "no green full check"
lacks "$OUT" "a possible miss"
pass
