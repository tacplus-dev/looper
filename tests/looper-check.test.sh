#!/usr/bin/env bash
# Copyright (c) 2026 Jody Scott
# SPDX-License-Identifier: Apache-2.0
#
# looper-check (looper#249): the rolling check of main and its fixed recovery.
# The scenarios the issue names, each from a fresh origin: green (main-green
# moves, and main unmoved builds nothing), a flake (run again, green, nothing
# reverted), one culprit (bisected, its revert green on the failed group and
# proposed, its issue ready again with the failure), no single culprit and a
# revert that conflicts (one "fix main" issue each, merging closed), a red no
# change caused (red on main-green too: nothing reverted, nothing frozen), a
# build with no verdict (nothing decided); what the merger reads (looper#251):
# the status looper/rolling-check on main's heads, red through the recovery,
# on each new head too, naming the recovery's own branch, and the gate it asks
# of a merge request: a reverted change refused until it comes back as a
# revert of the revert.
# A bare repository is the origin; a stub builder plays the gates (red when
# the tree has a file named broken*; $FIX/outside: red everywhere; a sha in
# $FIX/flaky: red once; $FIX/noverdict: no verdict); a stub gh plays GitHub's
# statuses, pull requests and issues, recording each write in $FIX/calls.
# Run: tests/looper-check.test.sh
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/hermetic.sh"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
mkdir -p "$TMP/bin"

# The stub builder, as looper-vm build is called: --repo --dir --sha --gates --log.
cat > "$TMP/bin/build" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
while (( $# )); do case "$1" in --first) echo "$sha" >> "$FIX/first"; shift; continue ;; --dir) dir="$2" ;; --sha) sha="$2" ;; --gates) gates="$2" ;; --log) logf="$2" ;; --queued) echo "$sha $2" >> "$FIX/queued" ;; esac; shift 2; done
[[ ! -e "$FIX/noverdict" ]] || { echo "build $sha $gates none" >> "$FIX/builds"; exit 3; }
# $FIX/waiting names a sha whose build waits for a build slot (looper-vm build's line) until stopped.
if [[ "$(cat "$FIX/waiting" 2>/dev/null)" == "$sha" ]]; then
  trap 'echo "build $sha $gates stopped" >> "$FIX/builds"; exit 143' TERM
  echo "waiting for a build slot: all 1 of this looper VM's (LOOPER_VM_BUILDS) are taken: beta 1234567" > "$logf"
  echo "build $sha $gates waiting" >> "$FIX/builds"
  # $FIX/queue: its place in the machine's queue, said as looper-vm build says it
  # (looper#348); $FIX/slotted: it has its slot, and waits on as a build under way.
  q=""
  while :; do
    n="$(cat "$FIX/queue" 2>/dev/null)" || n=""
    [[ -z "$n" || "$n" == "$q" ]] || { echo "in the queue: $n repositories ahead of it (beta, gamma)" >> "$logf"; q="$n"; }
    [[ ! -e "$FIX/slotted" || -n "$(grep '^took build slot' "$logf")" ]] || echo "took build slot 1 of 1 after 3s waiting" >> "$logf"
    sleep 0.1
  done
fi
v=pass
if [[ -e "$FIX/outside" ]] || git -C "$dir" ls-tree --name-only "$sha" | grep -q '^broken'; then v=fail; fi
if grep -qx "$sha" "$FIX/flaky" 2>/dev/null && ! grep -q "^build $sha " "$FIX/builds" 2>/dev/null; then v=fail; fi
echo "build $sha $gates $v" >> "$FIX/builds"
echo "the gates $gates of ${sha:0:7}: $v" > "$logf"
[[ "$v" == pass ]]
EOF
# The stub gh: the calls looper-check and looper-lib.sh make.
cat > "$TMP/bin/gh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
jqf=""; args=()
while (( $# )); do case "$1" in --jq) jqf="$2"; shift 2 ;; *) args+=("$1"); shift ;; esac; done
set -- "${args[@]}"
out() { if [[ -n "$jqf" ]]; then jq -r "$jqf"; else cat; fi; }
field() { local k="$1" a; shift; for a in "$@"; do [[ "$a" == "$k="* ]] && { echo "${a#*=}"; return; }; done; }
opt() { local k="$1" p=""; shift; for a in "$@"; do [[ "$p" == "$k" ]] && { echo "$a"; return; }; p="$a"; done; }
case "$1 $2" in
  "auth setup-git") exit 0 ;;
  "label list") echo '[]' | out ;;
  "label create") exit 0 ;;
  "api -X")
    path="$4"; [[ "$path" =~ statuses/([0-9a-f]{40})$ ]] || { echo "stub gh: $*" >&2; exit 1; }
    [[ ! -e "$FIX/no-post" ]] || { echo "stub gh: a status refused" >&2; exit 1; }
    n=$(( $(wc -l < "$FIX/statuses" 2>/dev/null || echo 0) + 1 ))
    jq -nc --arg sha "${BASH_REMATCH[1]}" --arg st "$(field state "$@")" --arg c "$(field context "$@")" --arg d "$(field description "$@")" \
      --arg login "${STUB_LOGIN:-looper-check[bot]}" --argjson n "$n" --arg at "$(date -u -d "-${STUB_AGO:-0} minutes" +%FT%TZ)" \
      '{sha: $sha, state: $st, context: $c, description: $d, id: $n, created_at: $at, updated_at: $at, creator: {login: $login}}' >> "$FIX/statuses"
    echo "status ${BASH_REMATCH[1]:0:7} $(field context "$@") $(field state "$@") $(field description "$@")" >> "$FIX/calls"; echo '{}' ;;
  api\ *)
    path="$2"
    if [[ "$path" =~ commits/([0-9a-f]{40})/statuses ]]; then
      jq -sc --arg s "${BASH_REMATCH[1]}" 'map(select(.sha == $s)) | sort_by(-.id)' "$FIX/statuses"
    elif [[ "$path" =~ commits/([0-9a-f]{40})/pulls ]]; then
      cat "$FIX/pulls-${BASH_REMATCH[1]}" 2>/dev/null || echo '[]'
    else echo "stub gh: $*" >&2; exit 1; fi | out ;;
  "pr list")
    # The open pull requests into main, as $FIX/open-prs has them (looper#365).
    [[ -z "$(opt --base "$@")" ]] || { cat "$FIX/open-prs" 2>/dev/null || echo '[]'; } | out
    [[ -z "$(opt --base "$@")" ]] || exit 0
    h="$(opt --head "$@")"; grep -h "^pr " "$FIX/calls" 2>/dev/null | awk -v h="$h" '$3 == h { print $2 }' | jq -Rsc 'split("\n") | map(select(. != "") | {number: tonumber})' | out ;;
  "pr create")
    n=$(( 100 + $(grep -c '^pr ' "$FIX/calls" 2>/dev/null || true) ))
    echo "pr $n $(opt --head "$@") base=$(opt --base "$@") label=$(opt --label "$@") title=$(opt --title "$@")" >> "$FIX/calls"
    opt --body "$@" > "$FIX/pr-$n.body"
    echo "https://github.com/tacplus-dev/alpha/pull/$n" ;;
  "issue view")
    f="$FIX/issue-$3.json"; [[ -f "$f" ]] || { echo "no issue $3" >&2; exit 1; }; out < "$f" ;;
  "issue list")
    grep -h '^created ' "$FIX/calls" 2>/dev/null | while read -r _ n labels title; do
      grep -q "^closed $n$" "$FIX/calls" || jq -nc --argjson n "$n" --arg t "$title" --arg l "$labels" '{number: $n, title: $t, labels: ($l | split(",") | map({name: .}))}'
    done | jq -sc '.' | out ;;
  "issue create")
    n=$(( 200 + $(grep -c '^created ' "$FIX/calls" 2>/dev/null || true) ))
    ls=(); p=""; for a in "$@"; do [[ "$p" == --label ]] && ls+=("$a"); p="$a"; done
    l="$(IFS=,; echo "${ls[*]}")"
    echo "created $n $l $(opt --title "$@")" >> "$FIX/calls"; opt --body "$@" > "$FIX/issue-$n.body"; opt --repo "$@" > "$FIX/issue-$n.repo"
    echo "https://github.com/tacplus-dev/alpha/issues/$n" ;;
  "issue reopen") echo "reopen $3" >> "$FIX/calls" ;;
  "issue edit") echo "edit $3 ${*:6}" >> "$FIX/calls" ;;
  "issue comment") echo "comment $3" >> "$FIX/calls"; opt --body "$@" >> "$FIX/comment-$3" ;;
  "issue close") echo "closed $3" >> "$FIX/calls" ;;
  *) echo "stub gh: unknown $*" >&2; exit 1 ;;
esac
EOF
# The stub gate set, as repo-looper --gate-set is called (--repo NAME
# --gate-set BASE HEAD): docs when every path BASE..HEAD changes is a .md, else full.
cat > "$TMP/bin/gateset" <<'EOF'
#!/usr/bin/env bash
echo "gate-set $*" >> "$FIX/gatesets"
if git -C "$FIX/origin.git" diff --name-only "$4" "$5" | grep -qv '\.md$'; then echo full; else echo docs; fi
EOF
chmod +x "$TMP/bin/build" "$TMP/bin/gh" "$TMP/bin/gateset"
export PATH="$TMP/bin:$PATH" LOOPER_CHECK_GATE_SET="$TMP/bin/gateset"

fail() { echo "FAIL $NAME: $*" >&2; for f in "$FIX/out" "$FIX/calls" "$FIX/builds"; do [[ -f "$f" ]] && { echo "--- $f" >&2; cat "$f" >&2; }; done; exit 1; }
pass() { echo "ok $NAME"; }
has() { grep -qF -- "$2" <<<"$1" || fail "expected \"$2\" in: $1"; }
hasnt() { ! grep -qF -- "$2" <<<"$1" || fail "did not expect \"$2\" in: $1"; }

# A fresh origin with main at one green commit (a gates.yaml whose full is 10
# minutes), and a work clone W to push merges from.
fixture() { # name
  NAME="$1"; FIX="$TMP/$1"; mkdir -p "$FIX"; : > "$FIX/calls"; : > "$FIX/builds"; : > "$FIX/statuses"
  git init -q --bare -b main "$FIX/origin.git"
  W="$FIX/work"; git init -q -b main "$W"
  printf 'full:\n  run: true\n  minutes: 10\n' > "$W/gates.yaml"; echo 0 > "$W/f"
  echo 'build_image: "ghcr.io/x/build@sha256:0"' > "$W/build.lock"
  git -C "$W" add -A; git -C "$W" commit -q -m "the first (#1)"
  git -C "$W" remote add origin "$FIX/origin.git"; git -C "$W" push -q origin main
}
# A commit on main, pushed: the file given created (or removed, -FILE), its subject given.
merge() { # subject file...
  local s="$1" f; shift
  for f in "$@"; do if [[ "$f" == -* ]]; then git -C "$W" rm -q "${f#-}"; else echo "$s" > "$W/$f"; git -C "$W" add "$f"; fi; done
  git -C "$W" commit -q -m "$s"; git -C "$W" push -q origin main
  git -C "$W" rev-parse HEAD
}
check() { # [once|gate ...] [VAR=value...] : looper-check's output in $FIX/out; its exit in RC
  local sub=once; case "${1:-}" in once) shift ;; gate|needed) sub="$1"; shift ;; loop) sub=""; shift ;; esac
  local a=() e=(); while (( $# )); do if [[ "$1" == *=* && "$1" != --* ]]; then e+=("$1"); else a+=("$1"); fi; shift; done
  RC=0
  env FIX="$FIX" LOOPER_CHECK_REMOTE="$FIX/origin.git" LOOPER_CHECK_DIR="$FIX/check" LOOPER_CHECK_BUILD="$TMP/bin/build" \
    LOOPER_CHECK_LOGIN="looper-check[bot]" \
    "${e[@]+"${e[@]}"}" "$ROOT/looper-check" ${sub:+"$sub"} --repo alpha "${a[@]+"${a[@]}"}" > "$FIX/out" 2>&1 || RC=$?
  OUT="$(cat "$FIX/out")"
}
green_ref() { git -C "$FIX/origin.git" rev-parse -q --verify refs/heads/main-green || true; }
main_ref() { git -C "$FIX/origin.git" rev-parse refs/heads/main; }
# The state the check published last, as the merger reads it: "sha7 state description".
state() { jq -sr 'map(select(.context == "looper/rolling-check")) | last | "\(.sha[:7]) \(.state) \(.description)"' "$FIX/statuses"; }
# An issue's JSON as gh issue view reads it.
issue() { # n state [label...]
  local n="$1" st="$2"; shift 2
  jq -nc --arg st "$st" '{state: $st, labels: ($ARGS.positional | map({name: .}))}' --args "$@" > "$FIX/issue-$n.json"
}

# --- green ------------------------------------------------------------------------
# main's head, built on the full gates, green: main-green moves to it, its
# verdict, open, is posted on it; main unmoved, the next pass builds nothing.
fixture green
c0="$(main_ref)"
check once
(( RC == 0 )) || fail "exit $RC"
[[ "$(green_ref)" == "$c0" ]] || fail "main-green is not main's head ${c0:0:7}"
has "$(cat "$FIX/builds")" "build $c0 full pass"
has "$(cat "$FIX/calls")" "status ${c0:0:7} looper/rolling-check pending checking ${c0:0:7}"
has "$(state)" "${c0:0:7} success open: green ${c0:0:7}"
check once
(( $(wc -l < "$FIX/builds") == 1 )) || fail "main unmoved, built again"
has "$OUT" "unmoved"
c1="$(merge "a change (#2)" a)"
check once
[[ "$(green_ref)" == "$c1" ]] || fail "main-green did not move on to ${c1:0:7}"
has "$(state)" "${c1:0:7} success open: green ${c1:0:7}"
pass

# --- the check's records lost (looper#295) ---------------------------------------------
# A check machine on a new disk (its VM replaced) has none of its records: a
# main unmoved since main-green is checked all the same, by main-green, and
# builds nothing; the "checking" a check cut off left on it gives way to its
# green again, so needed says no. A main that moved since main-green builds.
fixture records-lost
c0="$(main_ref)"
check once
rm -rf "$FIX/check"
FIX="$FIX" gh api -X POST "repos/x/alpha/statuses/$c0" -f state=pending -f context=looper/rolling-check -f "description=checking ${c0:0:7}" >/dev/null
check once
(( RC == 0 )) || fail "exit $RC: $OUT"
(( $(wc -l < "$FIX/builds") == 1 )) || fail "main unmoved at main-green, built again: $(cat "$FIX/builds")"
has "$OUT" "main ${c0:0:7} is main-green: checked green, nothing to build"
has "$(state)" "${c0:0:7} success open: green ${c0:0:7}"
check needed
(( RC == 1 )) || fail "main-green's head still needed: exit $RC: $OUT"
n="$(wc -l < "$FIX/statuses")"
rm -rf "$FIX/check"; check once
(( $(wc -l < "$FIX/statuses") == n )) || fail "its green posted again with the green there: $(tail -n 1 "$FIX/statuses")"
c1="$(merge "a change (#2)" a)"
rm -rf "$FIX/check"; check once
has "$(cat "$FIX/builds")" "build $c1 full pass"
[[ "$(green_ref)" == "$c1" ]] || fail "main moved since main-green, not checked"
pass

# --- a head superseded while its build waits for a slot (looper#295) --------------------
# The check's build of main's head waits for one of the machine's build slots
# and main moves on: the waiting build is stopped and the newer head is
# checked instead, not the old one first. A build under way is not stopped.
fixture superseded
check once
m1="$(merge "one (#81)" a)"; echo "$m1" > "$FIX/waiting"
( check once LOOPER_CHECK_POLL=1; echo "$RC" > "$FIX/rc" ) &
bg=$!
for (( i = 0; i < 100; i++ )); do grep -q "^build $m1 full waiting" "$FIX/builds" && break; sleep 0.1; done
grep -q "^build $m1 full waiting" "$FIX/builds" || { kill "$bg"; fail "its build never waited"; }
m2="$(merge "two (#82)" b)"
for (( i = 0; i < 100; i++ )); do [[ -s "$FIX/rc" ]] && break; sleep 0.1; done
[[ -s "$FIX/rc" ]] || { kill "$bg"; fail "the check did not end"; }
wait "$bg" || true
OUT="$(cat "$FIX/out")"
[[ "$(cat "$FIX/rc")" == 0 ]] || fail "exit $(cat "$FIX/rc"): $OUT"
has "$(cat "$FIX/builds")" "build $m1 full stopped"
has "$(cat "$FIX/builds")" "build $m2 full pass"
hasnt "$(cat "$FIX/builds")" "build $m1 full pass"
has "$OUT" "main moved to ${m2:0:7} while the build of ${m1:0:7} waited for a build slot: ${m2:0:7} instead"
[[ "$(green_ref)" == "$m2" ]] || fail "main-green is not the newer head ${m2:0:7}"
has "$(state)" "${m2:0:7} success open: green ${m2:0:7}"
# The "checking" left on the head main moved on from ends as the newer head is
# checked (looper#365: cluster's never resolved, and the gate read it).
has "$(cat "$FIX/calls")" "status ${m1:0:7} looper/rolling-check error superseded: main moved on to ${m2:0:7}, checked there"
pass
# The gate reads past a superseded state, as if the head had none; needed
# counts a check pending past two gates' age on a head main left as none
# started (looper#365: a stale "checking" hid a check down).
fixture superseded-read
c0="$(main_ref)"; check once
m1="$(merge "left (#83)" a)"
FIX="$FIX" STUB_AGO=25 gh api -X POST "repos/x/alpha/statuses/$m1" -f state=pending -f context=looper/rolling-check -f "description=checking ${m1:0:7}" >/dev/null
m2="$(merge "head (#84)" b)"
check needed
(( RC == 0 )) || fail "not needed: exit $RC: $OUT"
has "$OUT" "needed: main ${m2:0:7} has no verdict of the check (main waiting 0m since main-green ${c0:0:7}, none started)"
FIX="$FIX" gh api -X POST "repos/x/alpha/statuses/$m1" -f state=error -f context=looper/rolling-check -f "description=superseded: main moved on to ${m2:0:7}, checked there" >/dev/null
check gate --branch looper/alpha-5 --sha "$m2"
(( RC == 0 )) || fail "a superseded state closed the gate: $OUT"
hasnt "$OUT" "red"
has "$OUT" "the check's state: open: green ${c0:0:7}"
pass
# A repository with a green merge request waiting (looper#365: the merger held
# 14 green ones behind checks nobody waited on) has its check's builds go first
# in the machine's queue (--first); one with none, or none green, does not.
fixture first
check once
m1="$(merge "waited on (#85)" a)"
echo '[{"number": 7, "headRefOid": "0000000", "statusCheckRollup": [{"context": "looper/gates", "state": "PENDING"}]}]' > "$FIX/open-prs"
check once
(( RC == 0 )) || fail "exit $RC: $OUT"
[[ ! -s "$FIX/first" ]] || fail "first with no green merge request: $(cat "$FIX/first")"
m2="$(merge "waited on again (#86)" b)"
echo '[{"number": 7, "headRefOid": "0000000", "statusCheckRollup": [{"context": "looper/gates", "state": "SUCCESS"}]}]' > "$FIX/open-prs"
check once
(( RC == 0 )) || fail "exit $RC: $OUT"
has "$(cat "$FIX/first")" "$m2"
has "$OUT" "a green merge request waits on main ${m2:0:7} (#7): its builds go first"
pass

# --- a repository that pins no build image ------------------------------------------
# Nothing to build it in: not checked, no status, main-green not made.
fixture unpinned
git -C "$W" rm -q build.lock; git -C "$W" commit -q -m "no pin"; git -C "$W" push -q origin main
check once
(( RC == 0 )) || fail "exit $RC"
has "$OUT" "pins no build image"
[[ ! -s "$FIX/builds" && ! -s "$FIX/statuses" && -z "$(green_ref)" ]] || fail "an unpinned main built or marked"
check needed
(( RC == 1 )) || fail "an unpinned main needed a check: exit $RC: $OUT"
pass

# --- a flake ------------------------------------------------------------------------
# Red once, run again green: main-green moves, nothing reverted, nothing filed.
fixture flake
check once
c1="$(merge "a change (#3)" a)"; echo "$c1" > "$FIX/flaky"
check once
(( RC == 0 )) || fail "exit $RC"
[[ "$(green_ref)" == "$c1" ]] || fail "main-green did not move to the flake's ${c1:0:7}"
(( $(grep -c "^build $c1 full" "$FIX/builds") == 2 )) || fail "not run again exactly once"
has "$(state)" "${c1:0:7} success open: green ${c1:0:7} (a flake in full"
hasnt "$(cat "$FIX/calls")" "pr "
hasnt "$(cat "$FIX/calls")" "created "
has "$(cat "$FIX/check/alpha.flakes")" "${c1:0:7} full"
pass

# --- one culprit ---------------------------------------------------------------------
# Three merges since main-green, the second (a merge commit, its pull request's
# branch looper/alpha-7) red. Bisected to it; its revert on main's head green on
# the failed group: proposed as a pull request (looper:revert), its build
# statuses of the check's; merging closed but for that branch, on main's head
# and on the next head too; issue 7 reopened, approved, with the failure. The
# revert merged, the next check is green and merging reopens. A branch that
# still builds on the reverted merge is refused until it reverts the revert.
fixture culprit
g="$(main_ref)"; check once
m1="$(merge "first (#5)" a)"
git -C "$W" checkout -q -b looper/alpha-7; echo bad > "$W/broken"; git -C "$W" add broken; git -C "$W" commit -q -m "the bad change (7)"
p7="$(git -C "$W" rev-parse HEAD)"
git -C "$W" checkout -q main; git -C "$W" merge -q --no-ff -m "Merge pull request #50 from tacplus-dev/looper/alpha-7" looper/alpha-7
git -C "$W" push -q origin main; m2="$(git -C "$W" rev-parse HEAD)"
echo '[{"number": 50, "head": {"ref": "looper/alpha-7"}}]' > "$FIX/pulls-$m2"
m3="$(merge "third (#6)" b)"
issue 7 CLOSED
check once
(( RC == 1 )) || fail "a red handled exits 1, not $RC"
[[ "$(green_ref)" == "$g" ]] || fail "main-green moved on a red"
has "$(cat "$FIX/calls")" "status ${m3:0:7} looper/rolling-check failure red: full"
has "$(cat "$FIX/builds")" "build $g full pass"            # main-green itself, again: green, so a merge caused it
has "$(cat "$FIX/builds")" "build $m2 full fail"
has "$OUT" "the culprit: ${m2:0:7}"
rb="looper/revert-${m2:0:7}"
r="$(git -C "$FIX/origin.git" rev-parse "refs/heads/$rb")" || fail "no revert branch $rb"
[[ "$(git -C "$FIX/origin.git" rev-parse "$r^")" == "$m3" ]] || fail "the revert is not on main's head"
git -C "$FIX/origin.git" ls-tree --name-only "$r" | grep -q '^broken$' && fail "the revert still has the bad change"
git -C "$FIX/origin.git" log -1 --format=%B "$r" | grep -q "This reverts commit $m2" || fail "the revert does not say what it reverts"
has "$(cat "$FIX/builds")" "build $r full pass"
has "$(cat "$FIX/calls")" "status ${r:0:7} looper/gates success"
has "$(cat "$FIX/calls")" "status ${r:0:7} looper/rolling-check success"
has "$(cat "$FIX/calls")" "pr 100 $rb base=main label=looper:revert"
has "$(state)" "${m3:0:7} failure reverting ${m2:0:7}: allow $rb"
has "$(cat "$FIX/calls")" "reopen 7"
has "$(cat "$FIX/calls")" "edit 7 --add-label approved --remove-label looper:landing --remove-label looper:stuck"
c="$(cat "$FIX/comment-7")"
has "$c" "${m2:0:7}"; has "$c" "the gates full of ${m2:0:7}: fail"; has "$c" "revert of the revert"; has "$c" "#100"
check gate --branch "$rb" --sha "$r"
(( RC == 0 )) || fail "the revert refused by the gate: $OUT"
# Run again, main unmoved: nothing done twice.
check once
(( $(grep -c '^pr ' "$FIX/calls") == 1 )) || fail "the revert proposed twice"
# The revert merged: the new head is closed before it is built, its build
# green, merging reopens.
git -C "$W" fetch -q origin; git -C "$W" merge -q --ff-only "origin/$rb"; git -C "$W" push -q origin main
check once
(( RC == 0 )) || fail "the reverted main not green: $OUT"
[[ "$(green_ref)" == "$r" ]] || fail "main-green not the revert"
has "$(cat "$FIX/calls")" "status ${r:0:7} looper/rolling-check failure reverting ${m2:0:7}: allow $rb"
hasnt "$(cat "$FIX/calls")" "status ${r:0:7} looper/rolling-check pending"
has "$(state)" "${r:0:7} success open: green ${r:0:7}"
# The reverted change's branch, as it was plus a fix, still builds on its reverted commit: refused.
git -C "$W" checkout -q looper/alpha-7; echo fixed > "$W/c"; git -C "$W" add c; git -C "$W" commit -q -m "a fix"; git -C "$W" push -q origin looper/alpha-7
check gate --branch looper/alpha-7 --sha "$(git -C "$W" rev-parse HEAD)"
(( RC == 1 )) || fail "the reverted change merged again unchanged: $OUT"
has "$OUT" "revert of the revert"
# Its work back as a revert of the revert, on main-green: open.
git -C "$W" checkout -q -B looper/alpha-7 "origin/main"; git -C "$W" fetch -q origin; git -C "$W" reset -q --hard origin/main
git -C "$W" revert --no-edit "$r" >/dev/null; git -C "$W" rm -q broken; git -C "$W" commit -q -m "the change, fixed (7)"
git -C "$W" push -q -f origin looper/alpha-7
check gate --branch looper/alpha-7 --sha "$(git -C "$W" rev-parse HEAD)"
(( RC == 0 )) || fail "a revert of the revert refused: $OUT"
pass

# --- an old revert on main (looper#350) ---------------------------------------------------
# A commit main reverted long ago is an ancestor of every branch cut from main
# since, the revert too: such a branch does not carry the reverted work and is
# open. A branch cut between the commit and its revert is held, its line
# saying to rebase onto main; once it merges main (the revert in it), open.
fixture old-revert
x="$(merge "temporary (#20)" t)"
git -C "$W" checkout -q -b between; echo w > "$W/w"; git -C "$W" add w; git -C "$W" commit -q -m "between (21)"
git -C "$W" checkout -q main; git -C "$W" revert --no-edit "$x" >/dev/null; git -C "$W" push -q origin main
rv="$(git -C "$W" rev-parse HEAD)"
merge "later (#22)" a >/dev/null; merge "later still (#23)" b >/dev/null
check once
(( RC == 0 )) || fail "main not green: $OUT"
git -C "$W" checkout -q -b after; echo n > "$W/n"; git -C "$W" add n; git -C "$W" commit -q -m "after (24)"
git -C "$W" push -q origin after between
check gate --branch after --sha "$(git -C "$W" rev-parse after)"
(( RC == 0 )) || fail "a branch cut after the revert held: $OUT"
check gate --branch between --sha "$(git -C "$W" rev-parse between)"
(( RC == 1 )) || fail "a branch cut before the revert open: $OUT"
has "$OUT" "builds on ${x:0:7}, which main reverted (${rv:0:7})"
has "$OUT" "rebase it onto main"
git -C "$W" checkout -q between; git -C "$W" merge -q --no-edit main; git -C "$W" push -q origin between
check gate --branch between --sha "$(git -C "$W" rev-parse between)"
(( RC == 0 )) || fail "a branch that merged main after the revert held: $OUT"
pass

# --- no single culprit ------------------------------------------------------------------
# Two merges each red: bisected to the first, whose revert is still red on the
# failed group. No revert: one "fix main" issue (bug, approved, priority:high),
# merging closed but for its branch; a second red files no second issue.
fixture no-culprit
g="$(main_ref)"; check once
m1="$(merge "one (#11)" broken-1)"
m2="$(merge "two (#12)" broken-2)"
check once
(( RC == 1 )) || fail "exit $RC"
has "$OUT" "the culprit: ${m1:0:7}"
hasnt "$(cat "$FIX/calls")" "pr "
has "$(cat "$FIX/calls")" "created 200 bug,approved,priority:high,looper:main-check fix main:"
b="$(cat "$FIX/issue-200.body")"
has "$b" "${m1:0:7}"; has "$b" "${m2:0:7}"; has "$b" "still red with ${m1:0:7}, the first red merge, reverted"
has "$(state)" "${m2:0:7} failure fix-main #200: allow looper/alpha-200"
m3="$(merge "three (#13)" c)"
check once
(( $(grep -c '^created ' "$FIX/calls") == 1 )) || fail "a second fix main issue"
has "$(cat "$FIX/calls")" "comment 200"
[[ "$(green_ref)" == "$g" ]] || fail "main-green moved"
has "$(state)" "${m3:0:7} failure fix-main #200: allow looper/alpha-200"
pass

# --- a revert that conflicts -------------------------------------------------------------
# The culprit's revert does not apply to main's head (a later merge changed its
# lines): no revert, one "fix main" issue.
fixture conflict
check once
m1="$(merge "bad (#21)" broken f)"
m2="$(merge "on top (#22)" f)"
check once
(( RC == 1 )) || fail "exit $RC"
has "$OUT" "the culprit: ${m1:0:7}"
hasnt "$(cat "$FIX/calls")" "pr "
has "$(cat "$FIX/calls")" "fix main:"
has "$(cat "$FIX/issue-200.body")" "does not apply to main"
has "$(state)" "${m2:0:7} failure fix-main #200"
pass

# --- a red no change caused ----------------------------------------------------------------
# Red on main-green too (an image re-pin's findings): nothing reverted, nothing
# frozen; one issue; main-green moves on so the bound does not freeze merging.
fixture outside
g="$(main_ref)"; check once
m1="$(merge "fine (#31)" a)"
: > "$FIX/outside"
check once
(( RC == 1 )) || fail "exit $RC"
has "$(cat "$FIX/builds")" "build $g full fail"
hasnt "$(cat "$FIX/calls")" "pr "
hasnt "$(cat "$FIX/calls")" "fix main:"
has "$(cat "$FIX/calls")" "created 200 bug,approved,priority:high,looper:main-check main is red, no change caused it:"
[[ "$(green_ref)" == "$m1" ]] || fail "main-green did not move on"
has "$(state)" "${m1:0:7} success outside #200"
pass

# --- no verdict ------------------------------------------------------------------------------
# A build with no verdict decides nothing: no status but checking, main-green
# kept, and the next pass builds again.
fixture noverdict
g="$(main_ref)"; check once
m1="$(merge "a change (#41)" a)"
: > "$FIX/noverdict"
check once
(( RC == 2 )) || fail "no verdict exits 2, not $RC"
[[ "$(green_ref)" == "$g" ]] || fail "main-green moved"
hasnt "$(cat "$FIX/calls")" "status ${m1:0:7} looper/rolling-check success"
hasnt "$(cat "$FIX/calls")" "status ${m1:0:7} looper/rolling-check failure"
rm "$FIX/noverdict"
check once
[[ "$(green_ref)" == "$m1" ]] || fail "not built again"
pass

# --- the gate's bound (looper#251: the merger asks it of each clean merge) ------------------
# Closed with no main-green, main-green off main's first-parent line, or no
# state of the check by its login; open while it is green or checking, at most
# 3 merges unchecked and the oldest younger than one gate's age (full's
# minutes in main's gates.yaml); closed at 4, or older; red, open for the
# recovery's own branch alone, past the bound too.
fixture gate-bound
h="$(main_ref)"
check gate --branch looper/alpha-1 --sha "$h"
(( RC == 1 )) || fail "open with no main-green: $OUT"
has "$OUT" "closed: alpha has no main-green: the rolling check is down or has never run"
check once
check gate --branch looper/alpha-1 --sha "$h" --dir "$FIX/merger-clone"
(( RC == 0 )) || fail "closed on a green main: $OUT"
has "$OUT" "open: 0 merge(s) unchecked (at most 4), the check's state: open: green ${h:0:7}"
[[ -d "$FIX/merger-clone/.git" ]] || fail "the gate did not clone into --dir"
check gate --branch looper/alpha-1 --sha "$h" LOOPER_CHECK_LOGIN="tacplus-looper[bot]"
(( RC == 1 )) || fail "a state by another login counted: $OUT"
has "$OUT" "no looper/rolling-check status by tacplus-looper[bot] on main since main-green"
# The login it read is not the check's (looper#295: the merger read tacplus-manager[bot]'s
# while the check posted as tacplus-check[bot], and held every merge): the gate names whose it found.
has "$OUT" "its statuses there are looper-check[bot]'s: LOOPER_CHECK_LOGIN is not the check's login"
m1="$(merge "one (#71)" a)"; m2="$(merge "two (#72)" b)"; m3="$(merge "three (#73)" c)"
check gate --branch looper/alpha-1 --sha "$h"
(( RC == 0 )) || fail "closed at 3 unchecked: $OUT"
has "$OUT" "open: 3 merge(s) unchecked (at most 4), the check's state: open: green ${h:0:7}"
m4="$(merge "four (#74)" d)"
check gate --branch looper/alpha-1 --sha "$h"
(( RC == 1 )) || fail "open at 4 unchecked: $OUT"
has "$OUT" "closed: 4 merges on main are unchecked (at most 4)"
# None of them has a state of the check (looper#331: tacplus's check had not
# started for two days, and the held line read as a slow one): it says so.
has "$OUT" "none of them has a state of the check since main-green ${h:0:7}: the check is down, not slow"
check gate --branch looper/alpha-1 --sha "$h" LOOPER_CHECK_MAX_UNCHECKED=5
(( RC == 0 )) || fail "LOOPER_CHECK_MAX_UNCHECKED not read: $OUT"
# One gate's age: full's 10 minutes in main's gates.yaml.
pass
fixture gate-age
check once
m1="$(GIT_COMMITTER_DATE="$(date -d '-11 minutes' -R)" merge "old (#75)" a)"
check gate --branch looper/alpha-1 --sha "$m1"
(( RC == 1 )) || fail "open with the oldest unchecked merge 11m old: $OUT"
has "$OUT" "closed: main's oldest unchecked merge, ${m1:0:7}, is 11m old (one gate's age, 10m); none of them has a state of the check"
# Checking it, the check is slow, not down.
FIX="$FIX" gh api -X POST "repos/x/alpha/statuses/$m1" -f state=pending -f context=looper/rolling-check -f "description=checking ${m1:0:7}" >/dev/null
check gate --branch looper/alpha-1 --sha "$m1"
(( RC == 1 )) || fail "open with the oldest unchecked merge 11m old and checking: $OUT"
hasnt "$OUT" "the check is down"
check gate --branch looper/alpha-1 --sha "$m1" LOOPER_CHECK_MAX_AGE=20
(( RC == 0 )) || fail "LOOPER_CHECK_MAX_AGE not read: $OUT"
# Checking (pending) holds nothing; red holds all but the branch it allows.
pass
fixture gate-red
check once
m1="$(merge "bad (#76)" broken)"
FIX="$FIX" STUB_LOGIN="looper-check[bot]" gh api -X POST "repos/x/alpha/statuses/$m1" -f state=pending -f context=looper/rolling-check -f "description=checking ${m1:0:7}" >/dev/null
check gate --branch looper/alpha-1 --sha "$m1"
(( RC == 0 )) || fail "closed while checking: $OUT"
has "$OUT" "the check's state: checking ${m1:0:7}"
check once
check gate --branch looper/alpha-1 --sha "$(main_ref)"
(( RC == 1 )) || fail "open while red: $OUT"
has "$OUT" "closed: the rolling check is red on ${m1:0:7} (reverting ${m1:0:7}: allow looper/revert-${m1:0:7}): merging reopens with its next green check"
r="$(git -C "$FIX/origin.git" rev-parse "refs/heads/looper/revert-${m1:0:7}")"
check gate --branch "looper/revert-${m1:0:7}" --sha "$r" LOOPER_CHECK_MAX_UNCHECKED=1
(( RC == 0 )) || fail "the recovery's own branch held: $OUT"
has "$OUT" "open: the recovery's own branch, while the check is red (reverting ${m1:0:7}"
# main-green off main's first-parent line: the check is down.
pass
fixture gate-offline
check once
git -C "$W" checkout -q -b side; echo s > "$W/s"; git -C "$W" add s; git -C "$W" commit -q -m "side"
s1="$(git -C "$W" rev-parse HEAD)"; git -C "$W" checkout -q main
git -C "$W" merge -q --no-ff -m "Merge side" side; git -C "$W" push -q origin main
git -C "$W" push -q -f origin "$s1:refs/heads/main-green"
check gate --branch looper/alpha-1 --sha "$s1"
(( RC == 1 )) || fail "open with main-green off main's first-parent line: $OUT"
has "$OUT" "closed: main-green ${s1:0:7} is not on main's first-parent line: the rolling check is down"
pass

# --- a machine only while there is something to check (cloud#111) ----------------------------
# `needed`, the orchestrator's question (the merger's always-on machine, which
# starts the check's): main's head with no verdict of the check yet (none, or
# pending) needs one. `--until-idle`, the check machine's: the check back to
# back, ending once main is unmoved, a verdict GitHub refused posted again first.
fixture idle
check needed
(( RC == 0 )) || fail "main unchecked, not needed: exit $RC: $OUT"
check once
check needed
(( RC == 1 )) || fail "main checked green, still needed: exit $RC: $OUT"
m1="$(merge "a change (#61)" a)"
check needed
(( RC == 0 )) || fail "main moved, not needed: exit $RC: $OUT"
check loop --until-idle LOOPER_CHECK_POLL=0
(( RC == 0 )) || fail "--until-idle: exit $RC: $OUT"
[[ "$(green_ref)" == "$m1" ]] || fail "--until-idle did not check main's head"
has "$OUT" "nothing to check"
check needed
(( RC == 1 )) || fail "checked, still needed: exit $RC: $OUT"
# A verdict GitHub refused: needed still; the idle check posts it again, building nothing.
m2="$(merge "another (#62)" b)"
: > "$FIX/no-post"; check once; rm "$FIX/no-post"
check needed
(( RC == 0 )) || fail "a verdict never posted, not needed: exit $RC"
n="$(wc -l < "$FIX/builds")"
check loop --until-idle LOOPER_CHECK_POLL=0
(( RC == 0 && $(wc -l < "$FIX/builds") == n )) || fail "the idle check built again or failed: exit $RC: $OUT"
has "$(state)" "${m2:0:7} success open: green ${m2:0:7}"
check needed
(( RC == 1 )) || fail "the verdict posted again, still needed: exit $RC"
pass

# --- a check that is down, lost or cut off (looper#331) ---------------------------------------
# tacplus's check machine did not start for two days while needed said
# "needed" every minute, and a re-pin's replaced machine cut off checks under
# way, their "checking" left. needed's line says how long main has waited for
# its check and, over one gate's age with none started, that the check is
# down; a check pending over LOOPER_CHECK_LOST minutes (two gates' age) is
# lost. needed's exit stays 0 either way: the orchestrator starts it.
fixture down
c0="$(main_ref)"; check once
m1="$(merge "fresh (#91)" a)"
check needed
(( RC == 0 )) || fail "main unchecked, not needed: exit $RC: $OUT"
has "$OUT" "needed: main ${m1:0:7} has no verdict of the check (main waiting 0m since main-green ${c0:0:7}, none started)"
hasnt "$OUT" "down"
# One of main's merges since main-green has a state: a check started, on an
# older head (looper#365: "none started" is what tells the orchestrator a
# running machine that checks nothing).
FIX="$FIX" gh api -X POST "repos/x/alpha/statuses/$m1" -f state=pending -f context=looper/rolling-check -f "description=checking ${m1:0:7}" >/dev/null
m2="$(merge "fresher (#98)" b)"
check needed
(( RC == 0 )) || fail "main moved past a check under way, not needed: exit $RC: $OUT"
has "$OUT" "needed: main ${m2:0:7} has no verdict of the check (main waiting 0m since main-green ${c0:0:7})"
hasnt "$OUT" "none started"
pass
fixture down-old
c0="$(main_ref)"; check once
m1="$(GIT_COMMITTER_DATE="$(date -d '-11 minutes' -R)" merge "old (#92)" a)"
m2="$(merge "newer (#93)" b)"
check needed
(( RC == 0 )) || fail "a check down, not needed: exit $RC: $OUT"
has "$OUT" "needed: main ${m2:0:7} has no verdict of the check, and main has waited 11m since main-green ${c0:0:7} (its oldest unchecked merge ${m1:0:7}), over one gate's age (10m), none started: the check is down"
pass
fixture lost
check once
m1="$(merge "checked (#94)" a)"
FIX="$FIX" STUB_AGO=5 gh api -X POST "repos/x/alpha/statuses/$m1" -f state=pending -f context=looper/rolling-check -f "description=checking ${m1:0:7}" >/dev/null
check needed
(( RC == 0 )) || fail "pending, not needed: exit $RC: $OUT"
has "$OUT" "needed: main ${m1:0:7} has a check pending 5m (checking ${m1:0:7})"
hasnt "$OUT" "lost"
FIX="$FIX" STUB_AGO=25 gh api -X POST "repos/x/alpha/statuses/$m1" -f state=pending -f context=looper/rolling-check -f "description=checking ${m1:0:7}" >/dev/null
check needed
(( RC == 0 )) || fail "a lost check, not needed: exit $RC: $OUT"
has "$OUT" "needed: main ${m1:0:7} has a check pending 25m (checking ${m1:0:7}), over two gates' age (20m): it is lost, to be checked again"
check needed LOOPER_CHECK_LOST=30
has "$OUT" "needed: main ${m1:0:7} has a check pending 25m"
hasnt "$OUT" "lost"
pass
# --alarm, the orchestrator's (looper#365): tacplus main went three merges
# without a state of the check, its machine idle, until someone looked. A check
# down or lost files one issue (bug, priority:high, looper:main-check) in
# LOOPER_CHECK_ALARM_REPO (default looper, the check's own), a comment on it
# when main's head moves on and it is still so, nothing more while the head is
# the same (the orchestrator asks every minute), and once main is checked
# again a comment and the issue closed. A check merely waiting files nothing.
fixture alarm
c0="$(main_ref)"; check once
m1="$(merge "fresh (#121)" a)"
check needed --alarm
(( RC == 0 )) || fail "main unchecked, not needed: exit $RC: $OUT"
hasnt "$(cat "$FIX/calls")" "created"
pass
fixture alarm-down
c0="$(main_ref)"; check once
m1="$(GIT_COMMITTER_DATE="$(date -d '-11 minutes' -R)" merge "old (#122)" a)"
check needed
hasnt "$(cat "$FIX/calls")" "created"
check needed --alarm
(( RC == 0 )) || fail "a check down, not needed: exit $RC: $OUT"
has "$OUT" "none started: the check is down"
has "$(cat "$FIX/calls")" "created 200 bug,priority:high,looper:main-check The rolling check of alpha is not running: main ${m1:0:7} unchecked 11m"
hasnt "$(cat "$FIX/calls")" "approved"
[[ "$(cat "$FIX/issue-200.repo")" == tacplus-dev/looper ]] || fail "filed in $(cat "$FIX/issue-200.repo"), not tacplus-dev/looper"
has "$(cat "$FIX/issue-200.body")" "none started: the check is down"
has "$(cat "$FIX/issue-200.body")" "looper-vm kick-lines --group check-alpha"
has "$OUT" "the check is down: filed #200"
[[ "$(tail -n 1 <<<"$OUT")" == "needed: main ${m1:0:7} "* ]] || fail "needed's own line is not its last (the orchestrator logs that): $OUT"
check needed --alarm
(( $(grep -c '^created' "$FIX/calls") == 1 )) || fail "filed again for the same head"
hasnt "$(cat "$FIX/calls")" "comment 200"
m2="$(merge "newer (#123)" b)"
check needed --alarm
(( $(grep -c '^created' "$FIX/calls") == 1 )) || fail "filed again for a newer head"
has "$(cat "$FIX/calls")" "comment 200"
has "$(cat "$FIX/comment-200")" "Still not running: needed: main ${m2:0:7} has no verdict of the check"
# The record lost (a new disk): the open issue is found, not filed again.
rm "$FIX/check/alpha.alarm"; m3="$(merge "newest (#124)" c)"
check needed --alarm LOOPER_CHECK_ALARM_REPO=cloud
(( $(grep -c '^created' "$FIX/calls") == 1 )) || fail "filed again with its record lost"
(( $(grep -c '^comment 200' "$FIX/calls") == 2 )) || fail "no comment on #200 for ${m3:0:7}"
check once
check needed --alarm
(( RC == 1 )) || fail "checked, still needed: exit $RC: $OUT"
has "$(cat "$FIX/calls")" "closed 200"
has "$(cat "$FIX/comment-200")" "Checked again: not needed: main ${m3:0:7} is checked (success)"
check needed --alarm
(( $(grep -c '^closed 200' "$FIX/calls") == 1 )) || fail "closed twice"
pass
# A lost check (pending over two gates' age) files too, in LOOPER_CHECK_ALARM_REPO.
fixture alarm-lost
check once
m1="$(merge "checked (#125)" a)"
FIX="$FIX" STUB_AGO=25 gh api -X POST "repos/x/alpha/statuses/$m1" -f state=pending -f context=looper/rolling-check -f "description=checking ${m1:0:7}" >/dev/null
check needed --alarm LOOPER_CHECK_ALARM_REPO=cloud
has "$(cat "$FIX/calls")" "created 200 bug,priority:high,looper:main-check The rolling check of alpha is not running: main ${m1:0:7} pending 25m"
[[ "$(cat "$FIX/issue-200.repo")" == tacplus-dev/cloud ]] || fail "filed in $(cat "$FIX/issue-200.repo"), not tacplus-dev/cloud"
has "$OUT" "it is lost, to be checked again"
pass
# SIGTERM (its machine stopped, or replaced by a re-pin) while it checks main's
# head: the loss is said on the head, still pending (needed says yes, the gate
# reads checking), and the next start checks it again at once.
fixture cut-off
check once
m1="$(merge "under way (#95)" a)"; echo "$m1" > "$FIX/waiting"
env FIX="$FIX" LOOPER_CHECK_REMOTE="$FIX/origin.git" LOOPER_CHECK_DIR="$FIX/check" LOOPER_CHECK_BUILD="$TMP/bin/build" \
  LOOPER_CHECK_POLL=1 "$ROOT/looper-check" --repo alpha > "$FIX/out" 2>&1 &
bg=$!
for (( i = 0; i < 100; i++ )); do grep -q "^build $m1 full waiting" "$FIX/builds" && break; sleep 0.1; done
grep -q "^build $m1 full waiting" "$FIX/builds" || { kill "$bg"; fail "its build never started"; }
kill -TERM "$bg"; RC=0; wait "$bg" || RC=$?
OUT="$(cat "$FIX/out")"
(( RC == 0 )) || fail "SIGTERM: exit $RC: $OUT"
has "$OUT" "SIGTERM: stopped"
has "$(state)" "${m1:0:7} pending checking ${m1:0:7}: cut off (SIGTERM: its machine stopped or replaced), checked again at its next start"
check needed
(( RC == 0 )) || fail "a cut-off check, not needed: exit $RC: $OUT"
rm -f "$FIX/waiting"; check once
has "$(state)" "${m1:0:7} success open: green ${m1:0:7}"
# A red state is not reopened by a cut-off: a closed check stays closed.
m2="$(merge "bad (#96)" broken)"; check once
st="$(state)"
m3="$(merge "next (#97)" c)"; echo "$m3" > "$FIX/waiting"
env FIX="$FIX" LOOPER_CHECK_REMOTE="$FIX/origin.git" LOOPER_CHECK_DIR="$FIX/check" LOOPER_CHECK_BUILD="$TMP/bin/build" \
  LOOPER_CHECK_POLL=1 "$ROOT/looper-check" --repo alpha > "$FIX/out" 2>&1 &
bg=$!
for (( i = 0; i < 100; i++ )); do grep -q "^build $m3 full waiting" "$FIX/builds" && break; sleep 0.1; done
kill -TERM "$bg"; wait "$bg" || true
has "$(state)" "${m3:0:7} failure ${st#* failure }"
hasnt "$(cat "$FIX/calls")" "status ${m3:0:7} looper/rolling-check pending"
pass

# --- a check scaled to its diff, and its place in the queue (looper#348) ------------------
# On 2026-12-01 the org's check queued fifteen repositories' heads, one-line
# ROADMAP.md and STATE.md merges among them, each on the full gates behind the
# others. A head whose changes since main-green map to a lighter gate set
# (repo-looper --gate-set, as a merge request's build is chosen) is checked on
# that set alone, as a merge request's gate is; one that calls for full, or
# LOOPER_CHECK_GROUPS set, on those. Each build is queued by the time of
# main's oldest unchecked merge (--queued), so the machine's slots take the
# oldest wait first, a head cut off by a replaced machine among them.
fixture scaled
g0="$(main_ref)"; check once
m1="$(GIT_COMMITTER_DATE="$(date -d '-5 minutes' -R)" merge "a ROADMAP line (#101)" ROADMAP.md)"
m2="$(merge "STATE (#102)" STATE.md)"
check once
(( RC == 0 )) || fail "exit $RC: $OUT"
has "$(cat "$FIX/gatesets")" "gate-set --repo alpha --gate-set $g0 $m2"
has "$(cat "$FIX/builds")" "build $m2 docs pass"
hasnt "$(cat "$FIX/builds")" "build $m2 full"
has "$(cat "$FIX/calls")" "status ${m2:0:7} looper/rolling-check pending checking ${m2:0:7} on docs"
has "$(state)" "${m2:0:7} success open: green ${m2:0:7} on docs (every change since main-green ${g0:0:7} maps to it)"
[[ "$(green_ref)" == "$m2" ]] || fail "main-green did not move to the docs-checked ${m2:0:7}"
has "$(cat "$FIX/queued")" "$m2 $(git -C "$W" log -1 --format=%ct "$m1")"
m3="$(merge "code (#103)" a README.md)"
check once
has "$(cat "$FIX/builds")" "build $m3 full pass"
has "$(state)" "${m3:0:7} success open: green ${m3:0:7}"
m4="$(merge "docs again (#104)" CONTRIBUTING.md)"
check once LOOPER_CHECK_GROUPS="g1 g2"
has "$(cat "$FIX/builds")" "build $m4 g1 pass"; has "$(cat "$FIX/builds")" "build $m4 g2 pass"
hasnt "$(cat "$FIX/builds")" "build $m4 docs"
pass
# While its build waits for one of the machine's slots, its pending state says
# how many repositories are ahead of it, and once it has its slot, that it
# builds; the gate's held line names the queue, so the hub tells behind from down.
fixture queue
check once
m1="$(GIT_COMMITTER_DATE="$(date -d '-11 minutes' -R)" merge "waits (#111)" a)"
echo "$m1" > "$FIX/waiting"; echo 3 > "$FIX/queue"
env FIX="$FIX" LOOPER_CHECK_REMOTE="$FIX/origin.git" LOOPER_CHECK_DIR="$FIX/check" LOOPER_CHECK_BUILD="$TMP/bin/build" \
  LOOPER_CHECK_POLL=1 "$ROOT/looper-check" --repo alpha > "$FIX/bg.out" 2>&1 &
bg=$!
waits() { local i; for (( i = 0; i < 100; i++ )); do [[ "$(state)" == "$1" ]] && return 0; sleep 0.1; done; kill "$bg"; fail "the state is not \"$1\": $(state)"; }
waits "${m1:0:7} pending checking ${m1:0:7}: waiting for a build slot behind 3 repositories"
check gate --branch looper/alpha-1 --sha "$m1"
(( RC == 1 )) || fail "open with the oldest unchecked merge 11m old: $OUT"
has "$OUT" "closed: main's oldest unchecked merge, ${m1:0:7}, is 11m old (one gate's age, 10m); the check is 3 repositories behind (${m1:0:7} waits for a build slot)"
hasnt "$OUT" "down"
echo 1 > "$FIX/queue"
waits "${m1:0:7} pending checking ${m1:0:7}: waiting for a build slot behind 1 repository"
: > "$FIX/slotted"
waits "${m1:0:7} pending checking ${m1:0:7}: building"
check gate --branch looper/alpha-1 --sha "$m1"
has "$OUT" "is 11m old (one gate's age, 10m); the check is building ${m1:0:7}, no repository ahead of it"
kill -TERM "$bg"; wait "$bg" || true
has "$(state)" "${m1:0:7} pending checking ${m1:0:7}: cut off (SIGTERM"
pass
