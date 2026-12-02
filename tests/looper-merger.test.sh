#!/usr/bin/env bash
# Copyright (c) 2026 Jody Scott
# SPDX-License-Identifier: Apache-2.0
#
# looper-merger (looper#251): a clean, green merge request merged at once,
# unbuilt, at its green head; a conflicting one sent back to its issue, once
# per head; a clean merge only while the rolling check's gate is open
# (looper#249's `looper-check gate`, asked for each one, a stub here: its line
# says why); only a trusted login's status read; the shadow compile measured,
# never required; a pull request into a release line (looper#317) merged on
# its own checks, up to date with its line, its main issue closed, and closed
# with the reason (an unsupported line, its fix on the line already, a
# duplicate, a conflict or red checks sent back to a redo issue) otherwise.
# A stub gh plays GitHub:
# `gh api PATH` answers $FIX/api/<PATH less repos/ORG/REPO/, / as _, no query>,
# else HTTP 404; every write is a line of $FIX/calls; $FIX/refuse-comment-N
# refuses a comment on N, as GitHub refuses a token without its permission.
# Run: tests/looper-merger.test.sh
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/hermetic.sh"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin"

cat > "$TMP/bin/gh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
case "$1 $2" in
  "issue comment") [[ ! -e "$FIX/refuse-comment-$3" ]] || { echo "GraphQL: Resource not accessible by integration (addComment)" >&2; exit 1; }
                   echo "comment $3 $(head -1 <<<"$7")" >> "$FIX/calls"; [[ "$7" != *"<!-- looper-merger"* ]] || echo "mark $3 $(tail -1 <<<"$7")" >> "$FIX/calls"; exit 0 ;;
  "issue edit") echo "edit $3 ${*:6}" >> "$FIX/calls"; exit 0 ;;
  "issue create") [[ ! -e "$FIX/refuse-create" ]] || { echo "HTTP 403: Resource not accessible by integration" >&2; exit 1; }
                  echo "create ${*:3}" >> "$FIX/calls"; echo "https://github.com/tacplus-dev/${4#*/}/issues/900"; exit 0 ;;
esac
[[ "$1" == api ]] || { echo "stub gh: $*" >&2; exit 1; }
shift; method=GET; jq=""; path=""; fields=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    -X) method="$2"; shift 2 ;;
    --jq) jq="$2"; shift 2 ;;
    -H) shift 2 ;;
    --paginate) shift ;;
    -f) fields+=("$2"); shift 2 ;;
    --paginate) shift ;;
    *) path="$1"; shift ;;
  esac
done
key="${path#repos/tacplus-dev/alpha/}"; key="${key%%\?*}"; key="${key//\//_}"
if [[ "$method" == PUT ]]; then
  echo "merge $key ${fields[*]}" >> "$FIX/calls"
  [[ ! -e "$FIX/refuse" ]] || { echo "HTTP 405: not mergeable" >&2; exit 1; }
  out="{\"sha\": \"merge-of-${key}\"}"
elif [[ "$method" != GET ]]; then
  echo "$method $key ${fields[*]}" >> "$FIX/calls"; out='{}'
else
  [[ -f "$FIX/api/$key" ]] || { echo "HTTP 404: Not Found ($path)" >&2; exit 1; }
  out="$(cat "$FIX/api/$key")"
fi
if [[ -n "$jq" ]]; then jq -r "$jq" <<<"$out"; else printf '%s\n' "$out"; fi
EOF
chmod +x "$TMP/bin/gh"
# A shadow compile: records its arguments, fails with $FIX/shadow-red.
cat > "$TMP/bin/compile" <<'EOF'
#!/usr/bin/env bash
echo "shadow $*" >> "$FIX/calls"; [[ ! -e "$FIX/shadow-red" ]]
EOF
chmod +x "$TMP/bin/compile"
# The rolling check's gate: records its arguments; answers with $FIX/gate-<branch,
# / as _>, else $FIX/gate ("EXIT LINE", default open). $FIX/gate-opens N: open
# the first N times it is asked, closed after (the merges a pass made count).
cat > "$TMP/bin/check-gate" <<'EOF'
#!/usr/bin/env bash
echo "gate $*" >> "$FIX/calls"
[[ "$1" == gate ]] || exit 3
b=""; while (( $# )); do [[ "$1" != --branch ]] || b="$2"; shift; done
if [[ -f "$FIX/gate-opens" ]]; then
  n="$(cat "$FIX/gate-opens")"; echo $((n - 1)) > "$FIX/gate-opens"
  if (( n > 0 )); then echo "open: $((4 - n)) merge(s) unchecked (at most 4)"; exit 0; fi
  echo "closed: 4 merges on main are unchecked (at most 4)"; exit 1
fi
f="$FIX/gate-${b//\//_}"; [[ -f "$f" ]] || f="$FIX/gate"
read -r rc line < "$f" 2>/dev/null || { rc=0; line="open: 0 merge(s) unchecked (at most 4), the check's state: open: green g"; }
echo "$line"; exit "$rc"
EOF
chmod +x "$TMP/bin/check-gate"

fail() { echo "FAIL $NAME: $*" >&2; for f in "$FIX/out" "$FIX/calls"; do [[ -f "$f" ]] && { echo "--- $f" >&2; cat "$f" >&2; }; done; exit 1; }
pass() { echo "ok $NAME"; }
has() { grep -qF -- "$2" "$1" || fail "expected \"$2\" in $1"; }
hasnt() { ! grep -qF -- "$2" "$1" || fail "did not expect \"$2\" in $1"; }
NOW="$(date +%s)"
iso() { date -u -d "@$1" +%Y-%m-%dT%H:%M:%SZ; } # epoch

# A fixture: no merge request yet; the gate open unless told otherwise.
fixture() { # name
  NAME="$1"; FIX="$TMP/$1"; mkdir -p "$FIX/api"; : > "$FIX/calls"
  echo '[]' > "$FIX/api/pulls"
}
# A commit status, newest first in its list; CREATOR default the trusted login.
status() { # sha context state [creator]
  local f="$FIX/api/commits_$1_statuses" old='[]'
  [[ ! -f "$f" ]] || old="$(cat "$f")"
  jq -c --arg c "$2" --arg s "$3" --arg l "${4:-tacplus-reader[bot]}" '[{context: $c, state: $s, creator: {login: $l}}] + .' <<<"$old" > "$f"
}
# An open merge request N from looper/alpha-ISSUE at head hN, green unless STATE, mergeable MERGEABLE.
mr() { # n issue [mergeable [state [labels-json [created]]]]
  local n="$1"
  jq -c --argjson n "$n" --arg ref "looper/alpha-$2" --argjson labels "${5:-[]}" --arg at "${6:-2026-11-26T00:00:0${n}Z}" \
    '. + [{number: $n, title: "t\($n)", draft: false, created_at: $at, labels: $labels, body: "",
           base: {ref: "main", sha: "b\($n)"}, head: {sha: "h\($n)", ref: $ref, repo: {full_name: "tacplus-dev/alpha"}}}]' "$FIX/api/pulls" > "$FIX/api/pulls.new"
  mv "$FIX/api/pulls.new" "$FIX/api/pulls"
  echo "{\"mergeable\": ${3:-true}}" > "$FIX/api/pulls_$n"
  echo '[{"filename": "notes.md"}]' > "$FIX/api/pulls_${n}_files"
  echo '[]' > "$FIX/api/issues_${n}_comments"
  [[ "${4:-success}" == none ]] || status "h$n" looper/gates "${4:-success}"
}
merger() { # [VAR=value...] [-- args...]
  local rc=0 env=()
  while [[ $# -gt 0 && "$1" != -- ]]; do env+=("$1"); shift; done
  [[ $# -eq 0 ]] || shift
  env PATH="$TMP/bin:$PATH" FIX="$FIX" HOME="$FIX/home" LOOPER_MERGER_TRUSTED='tacplus-reader[bot]' LOOPER_MERGER_GATE="$TMP/bin/check-gate gate" "${env[@]}" \
    "$ROOT/looper-merger" pass --repo alpha "$@" > "$FIX/out" 2>&1 || rc=$?
  echo "$rc"
}

# --- a clean, green merge request merges at once, unbuilt, at its green head ----
fixture clean-merges
mr 7 41
[[ "$(merger)" == 0 ]] || fail "exit"
has "$FIX/calls" "merge pulls_7_merge sha=h7 merge_method=merge"
has "$FIX/calls" "gate gate --repo alpha --branch looper/alpha-41 --sha h7 --dir $FIX/home/looper-merger/clones/alpha"
has "$FIX/calls" "comment 41 The merger merged #7 (h7, its looper/gates green) into main as merge-o, unbuilt"
has "$FIX/calls" "edit 41 --remove-label looper:landing --remove-label looper:merge-request"
has "$FIX/out" "#7: merged h7 as merge-o, unbuilt (the rolling check's gate: open: 0 merge(s) unchecked"
pass

# --- a VM report's merge request (looper#250): its issue is its branch's, looper/mr-NAME-N
fixture mr-branch 1
mr 8 0 && mr 9 0 false
jq -c 'map(if .number == 8 then .head.ref = "looper/mr-alpha-81" else .head.ref = "looper/mr-alpha-91" end)' "$FIX/api/pulls" > "$FIX/p" && mv "$FIX/p" "$FIX/api/pulls"
[[ "$(merger)" == 0 ]] || fail "exit"
has "$FIX/calls" "merge pulls_8_merge sha=h8"
has "$FIX/calls" "comment 81 The merger merged #8 (h8"
has "$FIX/calls" "edit 81 --remove-label looper:landing --remove-label looper:merge-request"
has "$FIX/calls" "comment 91 The merger sent back #9"
has "$FIX/calls" "edit 91 --remove-label looper:landing --remove-label looper:merge-request"
pass

# --- only a green status of a trusted login merges -----------------------------
fixture not-green
mr 1 11 true pending
mr 2 12 true none; status h2 looper/gates success tacplus-looper[bot]
mr 3 13 true failure
mr 4 14 true none; status h4 other/ctx success
[[ "$(merger)" == 0 ]] || fail "exit"
hasnt "$FIX/calls" "merge "
has "$FIX/out" "#1: not green at h1 (looper/gates pending): waits"
has "$FIX/out" "#2: not green at h2 (looper/gates none): waits"
has "$FIX/out" "#3: not green at h3 (looper/gates failure): waits"
has "$FIX/out" "#4: not green at h4 (looper/gates none): waits"
pass

fixture no-trusted
mr 1 11
[[ "$(merger LOOPER_MERGER_TRUSTED=)" == 2 ]] || fail "merged with no trusted login"
has "$FIX/out" "LOOPER_MERGER_TRUSTED names no login"
hasnt "$FIX/calls" "merge "
pass

# --- a conflict goes back to its issue, once per head ---------------------------
fixture conflict
mr 5 51 false
mr 6 61
[[ "$(merger)" == 0 ]] || fail "exit"
has "$FIX/calls" "comment 5 The merger sent this back: it conflicts with main at h5"
has "$FIX/calls" "mark 5 <!-- looper-merger: sent back h5 -->"
has "$FIX/calls" "comment 51 The merger sent back #5: it conflicts with main at h5."
has "$FIX/calls" "edit 51 --remove-label looper:landing --remove-label looper:merge-request"
hasnt "$FIX/calls" "merge pulls_5"
has "$FIX/calls" "merge pulls_6_merge sha=h6"
echo '[]' > "$FIX/api/pulls"; mr 5 51 false; : > "$FIX/calls"
jq -n '[{body: "The merger sent this back\n<!-- looper-merger: sent back h5 -->"}]' > "$FIX/api/issues_5_comments"
[[ "$(merger)" == 0 ]] || fail "exit"
[[ ! -s "$FIX/calls" ]] || fail "sent back twice"
has "$FIX/out" "#5: conflicts with main; sent back already at h5"
pass

# A send-back GitHub refuses (looper#314: the app's token without pull
# requests write) is said, and the pass goes on to the next merge request.
fixture conflict-refused
mr 5 51 false
mr 6 61
touch "$FIX/refuse-comment-5"
[[ "$(merger)" == 0 ]] || fail "exit"
has "$FIX/out" "#5: conflicts with main; could not send back: GraphQL: Resource not accessible by integration (addComment)"
hasnt "$FIX/calls" "comment 51 "
hasnt "$FIX/calls" "edit 51 "
has "$FIX/calls" "merge pulls_6_merge sha=h6"
pass

# Its issue's comment refused, the issue is freed all the same.
fixture conflict-issue-refused
mr 5 51 false
touch "$FIX/refuse-comment-51"
[[ "$(merger)" == 0 ]] || fail "exit"
has "$FIX/calls" "mark 5 <!-- looper-merger: sent back h5 -->"
has "$FIX/out" "#51: could not comment: GraphQL: Resource not accessible by integration (addComment)"
has "$FIX/calls" "edit 51 --remove-label looper:landing --remove-label looper:merge-request"
pass

fixture not-computed
mr 3 31 null
[[ "$(merger)" == 0 ]] || fail "exit"
[[ ! -s "$FIX/calls" ]] || fail "acted on an uncomputed mergeability"
has "$FIX/out" "#3: GitHub has not computed its mergeability yet"
pass

# --- the bound: a clean merge only while the rolling check's gate is open -----
# Closed (no main-green, the check red or recovering, 4 unchecked, its age:
# looper-check's to say), nothing merges and its line says why; a conflict
# still goes back; the gate is not asked for what would not merge anyway.
fixture gate-closed
echo "1 closed: there is no main-green: the check has found no head of main green" > "$FIX/gate"
mr 1 11; mr 2 21 false; mr 3 31 true pending
[[ "$(merger)" == 0 ]] || fail "exit"
has "$FIX/out" "#1: clean and green at h1: held, closed: there is no main-green"
hasnt "$FIX/calls" "merge "
has "$FIX/calls" "comment 2 The merger sent this back"
[[ "$(grep -c '^gate ' "$FIX/calls")" == 1 ]] || fail "the gate was asked for more than the clean, green one"
pass

# Asked again for each clean merge: the pass's own merges count against it.
fixture gate-per-merge
echo 3 > "$FIX/gate-opens"
mr 1 11; mr 2 21; mr 3 31; mr 4 41
[[ "$(merger)" == 0 ]] || fail "exit"
[[ "$(grep -c '^merge ' "$FIX/calls")" == 3 ]] || fail "merged $(grep -c '^merge ' "$FIX/calls"), not 3"
hasnt "$FIX/calls" "merge pulls_4_merge"
has "$FIX/out" "#4: clean and green at h4: held, closed: 4 merges on main are unchecked (at most 4)"
pass

# While the check recovers, the gate opens for its own branch alone (looper-check's answer).
fixture gate-recovery
echo "1 closed: reverting abc1234: allow looper/revert-abc1234" > "$FIX/gate"
echo "0 open: looper/revert-abc1234 is the recovery's own branch (reverting abc1234: allow looper/revert-abc1234)" > "$FIX/gate-looper_revert-abc1234"
mr 1 11
mr 2 0; jq '.[1].head.ref = "looper/revert-abc1234"' "$FIX/api/pulls" > "$FIX/p" && mv "$FIX/p" "$FIX/api/pulls"
[[ "$(merger)" == 0 ]] || fail "exit"
has "$FIX/calls" "merge pulls_2_merge sha=h2"
hasnt "$FIX/calls" "merge pulls_1_merge"
has "$FIX/out" "#1: clean and green at h1: held, closed: reverting abc1234"
pass

# A gate that cannot be asked (no looper-check, GitHub unreadable) is closed.
fixture gate-missing
mr 1 11
[[ "$(merger LOOPER_MERGER_GATE="$TMP/no-such-looper-check gate")" == 0 ]] || fail "exit"
hasnt "$FIX/calls" "merge "
has "$FIX/out" "#1: clean and green at h1: held, the rolling check's gate could not be asked (exit 127)"
echo "2 " > "$FIX/gate"
[[ "$(merger)" == 0 ]] || fail "exit"
hasnt "$FIX/calls" "merge "
has "$FIX/out" "#1: clean and green at h1: held, the rolling check's gate could not be asked (exit 2)"
pass

# --- order, forks, refusals and the dry run -----------------------------------
fixture order
echo 2 > "$FIX/gate-opens"
mr 1 11 true success '[]' 2026-11-25T00:00:00Z
mr 2 21 true success '[{"name": "priority:high"}]' 2026-11-26T00:00:00Z
mr 3 31 true success '[]' 2026-11-24T00:00:00Z
[[ "$(merger)" == 0 ]] || fail "exit"
[[ "$(grep '^merge ' "$FIX/calls" | cut -d' ' -f2 | tr '\n' ' ')" == "pulls_2_merge pulls_3_merge " ]] || fail "order"
pass

fixture fork
mr 1 11
jq '.[0].head.repo.full_name = "someone/alpha"' "$FIX/api/pulls" > "$FIX/p" && mv "$FIX/p" "$FIX/api/pulls"
[[ "$(merger)" == 0 ]] || fail "exit"
has "$FIX/out" "#1: from a fork: never merged"
hasnt "$FIX/calls" "merge "
pass

fixture refused
mr 1 11
touch "$FIX/refuse"
[[ "$(merger)" == 0 ]] || fail "exit"
has "$FIX/out" "#1: GitHub refused its merge at h1: the next pass"
hasnt "$FIX/calls" "comment "
pass

fixture dry-run
mr 1 11; mr 2 21 false
[[ "$(merger -- --dry-run)" == 0 ]] || fail "exit"
! grep -qv '^gate ' "$FIX/calls" || fail "a dry run wrote"   # the gate reads, and writes nothing on GitHub
has "$FIX/out" "#1: would merge h1, unbuilt"
has "$FIX/out" "#2: would send back (conflicts with main) to #21"
pass

# --- the shadow compile: measured, never required ------------------------------
fixture shadow
mr 1 11; mr 2 21
touch "$FIX/shadow-red"
[[ "$(merger LOOPER_MERGER_SHADOW="$TMP/bin/compile")" == 0 ]] || fail "exit"
has "$FIX/calls" "merge pulls_1_merge"
has "$FIX/calls" "merge pulls_2_merge"
has "$FIX/calls" "shadow alpha merge-of-pulls_1_merge"
has "$FIX/calls" "shadow alpha merge-of-pulls_2_merge"
[[ "$(cut -f2- "$FIX/home/looper-merger/shadow.tsv" | cut -f1-5)" == "alpha	1	h1	merge-of-pulls_1_merge	1
alpha	2	h2	merge-of-pulls_2_merge	1" ]] || fail "shadow.tsv: $(cat "$FIX/home/looper-merger/shadow.tsv")"
has "$FIX/out" "#1: shadow compile of merge-o: exit 1"
pass

# --- pull requests into a release line (looper#317) ----------------------------
# Nothing merged them: tacplus#390 held 25 issues for three weeks. A line's
# .0 dated DAYS ago (none: no .0 tag, a line not released yet).
line() { # x.y days
  [[ "$2" == none ]] || jq -n --arg d "$(iso $((NOW - $2 * 86400)))" '{commit: {committer: {date: $d}}}' > "$FIX/api/commits_v$1.0"
}
# An open backport N of issue ISSUE into release/LINE, from backport/ISSUE-release-LINE:
# mergeable MERGEABLE, its checks CHECKS (green, pending, red, none), BEHIND
# commits behind its line, its main issue STATE, its merge's tree TREE (on:
# its line's tree, its fix already there).
bp() { # n issue line [mergeable [checks [behind [state [tree]]]]]
  local n="$1" runs='[]' st='{"state": "pending", "statuses": []}'
  jq -c --argjson n "$n" --arg ref "backport/$2-release-$3" --arg base "release/$3" --arg at "2026-11-2${n: -1}T00:00:00Z" \
    '. + [{number: $n, title: "Backport of #\($n)", draft: false, created_at: $at, labels: [], body: "",
           base: {ref: $base}, head: {sha: "h\($n)", ref: $ref, repo: {full_name: "tacplus-dev/alpha"}}}]' "$FIX/api/pulls" > "$FIX/api/pulls.new"
  mv "$FIX/api/pulls.new" "$FIX/api/pulls"
  jq -n --argjson m "${4:-true}" --arg n "$n" --arg b "b${3//./}" '{mergeable: $m, merge_commit_sha: "m\($n)", base: {sha: $b}, head: {sha: "h\($n)"}}' > "$FIX/api/pulls_$n"
  echo '[]' > "$FIX/api/issues_${n}_comments"
  case "${5:-green}" in
    green) runs='[{"name": "ci", "status": "completed", "conclusion": "success"}, {"name": "lint", "status": "completed", "conclusion": "skipped"}]' ;;
    pending) runs='[{"name": "ci", "status": "in_progress", "conclusion": null}]' ;;
    red) runs='[{"name": "ci", "status": "completed", "conclusion": "failure"}]' ;;
  esac
  [[ "${5:-green}" == none ]] || st='{"state": "success", "statuses": [{"context": "x", "state": "success"}]}'
  echo "{\"check_runs\": $runs}" > "$FIX/api/commits_h${n}_check-runs"
  echo "$st" > "$FIX/api/commits_h${n}_status"
  echo "{\"behind_by\": ${6:-0}}" > "$FIX/api/compare_b${3//./}...h$n"
  echo "{\"object\": {\"sha\": \"b${3//./}\"}}" > "$FIX/api/git_ref_heads_release_$3"
  echo "{\"state\": \"${7:-closed}\"}" > "$FIX/api/issues_$2"
  echo "{\"tree\": {\"sha\": \"t-b${3//./}\"}}" > "$FIX/api/git_commits_b${3//./}"
  if [[ "${8:-}" == on ]]; then echo "{\"tree\": {\"sha\": \"t-b${3//./}\"}}" > "$FIX/api/git_commits_m$n"
  else echo "{\"tree\": {\"sha\": \"t-m$n\"}}" > "$FIX/api/git_commits_m$n"; fi
}

fixture release-merges
line 2.6 30
bp 1 368 2.6
mr 2 41
[[ "$(merger)" == 0 ]] || fail "exit"
has "$FIX/calls" "merge pulls_1_merge sha=h1 merge_method=merge"
has "$FIX/calls" "merge pulls_2_merge sha=h2"
[[ "$(grep -c '^gate ' "$FIX/calls")" == 1 ]] || fail "the rolling check of main was asked for a release line's merge"
has "$FIX/calls" "comment 368 The merger merged #1, its backport to release/2.6"
has "$FIX/out" "#1 (release/2.6): merged h1 as merge-o, on its checks"
pass

fixture release-no-dot-zero
line 2.8 none
bp 1 368 2.8
[[ "$(merger)" == 0 ]] || fail "exit"
has "$FIX/calls" "merge pulls_1_merge sha=h1"
pass

fixture release-waits
line 2.6 30
bp 6 11 2.6 true pending
bp 2 12 2.6 true none
bp 3 13 2.6 true green 0 open
bp 4 14 2.6 null
bp 5 15 2.6; jq '.[-1].body = "" | .[-1].title = "a fix" | .[-1].head.ref = "fix-it"' "$FIX/api/pulls" > "$FIX/p" && mv "$FIX/p" "$FIX/api/pulls"
[[ "$(merger)" == 0 ]] || fail "exit"
[[ ! -s "$FIX/calls" ]] || fail "acted on one that waits"
has "$FIX/out" "#6 (release/2.6): its checks are not done at h6: waits, its line's next"
has "$FIX/out" "#2 (release/2.6): no check at h2: waits"
has "$FIX/out" "#3 (release/2.6): its main issue #13 is open (the fix is not on main): waits"
has "$FIX/out" "#4 (release/2.6): GitHub has not computed its mergeability yet"
has "$FIX/out" "#5 (release/2.6): names no main issue"
pass

fixture release-behind
line 2.6 30
bp 1 11 2.6 true green 2
[[ "$(merger)" == 0 ]] || fail "exit"
has "$FIX/calls" "POST merges base=backport/11-release-2.6 head=b26 commit_message=Merge release/2.6 into backport/11-release-2.6 (the merger, looper#317)"
hasnt "$FIX/calls" "merge pulls_1_merge"
has "$FIX/out" "#1 (release/2.6): 2 commits behind its line: brought up to date, its checks run again"
pass

fixture release-unsupported
line 2.0 400
bp 1 11 2.0
[[ "$(merger)" == 0 ]] || fail "exit"
has "$FIX/calls" "mark 1 <!-- looper-merger: closed; replaced by none -->"
has "$FIX/calls" "PATCH issues_1 state=closed"
hasnt "$FIX/calls" "merge pulls_"
has "$FIX/out" "#1 (release/2.0): closed: release/2.0 is not supported"
pass

# A line Jody retired before its year (main's release-lines.yaml, tacplus docs/VERSIONING.md) takes no backport.
fixture release-retired
line 0.1 30; line 0.2 30
printf '# retired lines\nretired:\n  release/0.1: "2026-11-29, Jody: v0.3.0 carries it"\nother:\n  release/0.2: x\n' > "$FIX/api/contents_release-lines.yaml"
bp 1 11 0.1; bp 2 12 0.2
[[ "$(merger)" == 0 ]] || fail "exit"
has "$FIX/calls" "mark 1 <!-- looper-merger: closed; replaced by none -->"
has "$FIX/out" "#1 (release/0.1): closed: release/0.1 is retired (main's release-lines.yaml: 2026-11-29, Jody: v0.3.0 carries it)"
has "$FIX/calls" "merge pulls_2_merge sha=h2"
pass

fixture release-on-line
line 2.6 30
bp 1 11 2.6 true green 0 closed on
[[ "$(merger)" == 0 ]] || fail "exit"
has "$FIX/calls" "mark 1 <!-- looper-merger: closed; replaced by none -->"
has "$FIX/calls" "PATCH issues_1 state=closed"
has "$FIX/out" "#1 (release/2.6): closed: its fix is on release/2.6 already"
pass

fixture release-duplicate
line 2.6 30
bp 1 11 2.6 false
bp 2 11 2.6
bp 3 11 2.7
line 2.7 30
[[ "$(merger)" == 0 ]] || fail "exit"
# A backport holds no issue (looper#342): what was Blocked-by it is not repointed to another.
has "$FIX/calls" "mark 1 <!-- looper-merger: closed; replaced by none -->"
has "$FIX/calls" "PATCH issues_1 state=closed"
hasnt "$FIX/calls" "create "
has "$FIX/calls" "merge pulls_2_merge sha=h2"
has "$FIX/calls" "merge pulls_3_merge sha=h3"
has "$FIX/out" "#1 (release/2.6): closed: a duplicate of #2 (the same fix, #11, into release/2.6)"
pass

fixture release-conflict
line 2.6 30
bp 1 368 2.6 false
bp 2 12 2.6 true red
bp 3 13 2.6 true green 1
bp 4 368 2.7 false; line 2.7 30
[[ "$(merger)" == 0 ]] || fail "exit"
has "$FIX/calls" "create --repo tacplus-dev/alpha --title Backport #368 again: #1 into release/2.6 conflicts with the line --body"
has "$FIX/calls" "--label bug --label approved"
# A backport holds no issue (looper#342): what was Blocked-by it is not repointed to the new issue, and the new
# issue's run ends on Depends-on lines, never Blocked-by.
has "$FIX/calls" "mark 1 <!-- looper-merger: closed; replaced by none -->"
has "$FIX/calls" "\`Depends-on: #<pull request>\`"; hasnt "$FIX/calls" "End the run with a \`Blocked-by"
has "$FIX/calls" "PATCH issues_1 state=closed"
has "$FIX/calls" "create --repo tacplus-dev/alpha --title Backport #12 again: #2 into release/2.6 has red checks --body"
# One issue a fix: #368's backport into release/2.7 goes back to the same one.
[[ "$(grep -c '^create .*Backport #368' "$FIX/calls")" == 1 ]] || fail "a second issue for #368"
has "$FIX/calls" "comment 900 The merger sent back #4, the backport of #368 to \`release/2.7\`, too: it conflicts with release/2.7 at h4"
has "$FIX/calls" "mark 4 <!-- looper-merger: closed; replaced by none -->"
has "$FIX/calls" "PATCH issues_2 state=closed"
hasnt "$FIX/calls" "merge pulls_"
has "$FIX/out" "#1 (release/2.6): closed: it conflicts with release/2.6 at h1; sent back to #900"
pass

# A check that no other pull request into the line passes is the line's (the recap's line-red), not the fix's: it waits.
fixture release-red-line
line 2.6 30
bp 1 11 2.6 true red
bp 2 12 2.6 true red
[[ "$(merger)" == 0 ]] || fail "exit"
hasnt "$FIX/calls" "create "
hasnt "$FIX/calls" "PATCH "
has "$FIX/out" "#1 (release/2.6): ci failed at h1, and no other pull request into release/2.6 passes it: the line's to mend, not the fix's: waits"
pass

fixture release-dry-run
line 2.6 30; line 2.0 400
bp 1 11 2.6; bp 2 12 2.6 false; bp 3 13 2.0; bp 4 14 2.6 true green 3
[[ "$(merger -- --dry-run)" == 0 ]] || fail "exit"
[[ ! -s "$FIX/calls" ]] || fail "a dry run wrote"
has "$FIX/out" "#1 (release/2.6): would merge h1, on its checks"
has "$FIX/out" "#2 (release/2.6): would close: it conflicts with release/2.6 at h2; sent back to a new issue"
has "$FIX/out" "#3 (release/2.0): would close: release/2.0 is not supported"
has "$FIX/out" "#4 (release/2.6): would bring it up to date (3 commits behind its line)"
has "$FIX/out" "release lines: 4 open pull requests: 2 wanted (1 to merge, 1 waiting), 2 to close (1 unsupported, 0 on the line, 0 duplicates, 1 sent back)"
pass

# A line takes one at a time: after a merge the next is brought up to date on the new head, and the rest wait behind it.
fixture release-queue
line 2.6 30
bp 1 11 2.6; bp 2 12 2.6; bp 3 13 2.6; bp 4 14 2.7; line 2.7 30
echo '{"behind_by": 1}' > "$FIX/api/compare_merge-of-pulls_1_merge...h2"
[[ "$(merger)" == 0 ]] || fail "exit"
has "$FIX/calls" "merge pulls_1_merge sha=h1"
has "$FIX/calls" "POST merges base=backport/12-release-2.6 head=merge-of-pulls_1_merge"
hasnt "$FIX/calls" "merge pulls_2_merge"
hasnt "$FIX/calls" "merge pulls_3_merge"
has "$FIX/out" "#3 (release/2.6): behind #2, its line's next: waits"
has "$FIX/calls" "merge pulls_4_merge sha=h4"
pass

# Checks running on the line's oldest ready one hold the line.
fixture release-pending-holds
line 2.6 30
bp 1 11 2.6 true pending; bp 2 12 2.6
[[ "$(merger)" == 0 ]] || fail "exit"
hasnt "$FIX/calls" "merge "
has "$FIX/out" "#1 (release/2.6): its checks are not done at h1: waits, its line's next"
has "$FIX/out" "#2 (release/2.6): behind #1, its line's next: waits"
pass

# A line's pass costs about 7 requests a pull request: every RELEASE_EVERY, not every pass.
fixture release-every
line 2.6 30
bp 1 11 2.6 true pending
[[ "$(merger)" == 0 ]] || fail "exit"
has "$FIX/out" "release lines: 1 open pull requests"
[[ "$(merger)" == 0 ]] || fail "exit"
hasnt "$FIX/out" "release lines:"
[[ "$(merger LOOPER_MERGER_RELEASE_EVERY=0)" == 0 ]] || fail "exit"
has "$FIX/out" "release lines: 1 open pull requests"
pass

# --- the relock of tacplus main pins (looper#344): a merge request with no issue --
# From looper/relock-main, its body carrying its tacplus range. Green, merged as
# any, no issue told; red, closed (the repository stays on its pin), its range
# reported on tacplus-dev/tacplus as one bug a range (a later repository red on
# it comments there), said on the merge request once per head; conflicting or
# its build an error, closed for the next night's scan to make again.
O="$(printf '1%.0s' {1..40})"; N="$(printf '2%.0s' {1..40})"
relock_mr() { # n [mergeable [state]]
  mr "$1" 0 "${2:-true}" "${3:-success}"
  jq -c --argjson n "$1" --arg b "The nightly relock.
<!-- looper-relock-main old=$O new=$N -->" 'map(if .number == $n then .head.ref = "looper/relock-main" | .body = $b else . end)' "$FIX/api/pulls" > "$FIX/p" && mv "$FIX/p" "$FIX/api/pulls"
  [[ "${3:-success}" == success ]] || { jq -c '.[0] += {description: "the gates full exited 1 (gates.log): FAIL test_widget; make: *** [gates] Error 1", target_url: "https://gitlab.com/tacplus-dev/build/-/pipelines/77"}' \
    "$FIX/api/commits_h$1_statuses" > "$FIX/s" && mv "$FIX/s" "$FIX/api/commits_h$1_statuses"; }
  echo '[]' > "$FIX/api/repos_tacplus-dev_tacplus_issues"
}
fixture relock-green
relock_mr 7
[[ "$(merger)" == 0 ]] || fail "exit"
has "$FIX/calls" "merge pulls_7_merge sha=h7"
hasnt "$FIX/calls" "comment "; hasnt "$FIX/calls" "edit "; hasnt "$FIX/calls" "create "
pass

fixture relock-red
relock_mr 7 true failure
[[ "$(merger)" == 0 ]] || fail "exit"
hasnt "$FIX/calls" "merge "
has "$FIX/calls" "create --repo tacplus-dev/tacplus --title tacplus main 111111111111...222222222222 breaks a consumer's gates (the relock, alpha) --body"
has "$FIX/calls" "The range: https://github.com/tacplus-dev/tacplus/compare/$O...$N"
has "$FIX/calls" "- tacplus-dev/alpha is red on the relock to tacplus main \`222222222222\`: [#7](https://github.com/tacplus-dev/alpha/pull/7) at h7, \`looper/gates\` the gates full exited 1 (gates.log): FAIL test_widget; make: *** [gates] Error 1 (https://gitlab.com/tacplus-dev/build/-/pipelines/77)."
has "$FIX/calls" "<!-- looper-relock-red $O...$N --> --label bug"
has "$FIX/calls" "comment 7 The relock to tacplus main \`222222222222\` broke alpha's gates (\`looper/gates\` the gates full exited 1 (gates.log): FAIL test_widget"
has "$FIX/calls" "reported as tacplus-dev/tacplus#900"
has "$FIX/calls" "mark 7 <!-- looper-merger: relock red h7 -->"
has "$FIX/calls" "PATCH issues_7 state=closed"
has "$FIX/out" "#7: the relock to tacplus main 222222222222 is red at h7: closed, its range reported on tacplus-dev/tacplus#900"
# Reported already at this head (its close refused then): closed alone, nothing reported again.
: > "$FIX/calls"; echo '[{"body": "The relock broke it.\n<!-- looper-merger: relock red h7 -->"}]' > "$FIX/api/issues_7_comments"
[[ "$(merger)" == 0 ]] || fail "exit"
hasnt "$FIX/calls" "create "; hasnt "$FIX/calls" "comment "
has "$FIX/calls" "PATCH issues_7 state=closed"
pass

# Another repository red on the same range: a comment on its open bug, none filed.
fixture relock-red-again
relock_mr 8 true failure
jq -n --arg b "A consumer is red.
<!-- looper-relock-red $O...$N -->" '[{number: 54, body: "another range <!-- looper-relock-red 9...8 -->"}, {number: 55, body: $b}]' > "$FIX/api/repos_tacplus-dev_tacplus_issues"
[[ "$(merger)" == 0 ]] || fail "exit"
hasnt "$FIX/calls" "create "
has "$FIX/calls" "comment 55 tacplus-dev/alpha is red on the relock to tacplus main \`222222222222\`: [#8]"
has "$FIX/calls" "reported as tacplus-dev/tacplus#55"
has "$FIX/calls" "PATCH issues_8 state=closed"
pass

# The bug refused (the merger's App not on tacplus): said, the merge request left open for the next pass.
fixture relock-red-refused
relock_mr 8 true failure; touch "$FIX/refuse-create"
[[ "$(merger)" == 0 ]] || fail "exit"
hasnt "$FIX/calls" "PATCH "; hasnt "$FIX/calls" "comment "
has "$FIX/out" "#8: red; no bug could be filed on tacplus-dev/tacplus (HTTP 403: Resource not accessible by integration): the next pass"
pass

# tacplus unreadable: nothing closed nor said, the next pass.
fixture relock-red-unread
relock_mr 8 true failure; rm "$FIX/api/repos_tacplus-dev_tacplus_issues"
[[ "$(merger)" == 0 ]] || fail "exit"
[[ ! -s "$FIX/calls" ]] || fail "acted with tacplus unread"
has "$FIX/out" "#8: red; tacplus-dev/tacplus's open bugs could not be read: the next pass"
pass

fixture relock-conflict
relock_mr 9 false; relock_mr 10 true error
[[ "$(merger)" == 0 ]] || fail "exit"
has "$FIX/calls" "comment 9 The merger closed this relock of tacplus main: it conflicts with main at h9"
has "$FIX/calls" "mark 9 <!-- looper-merger: relock closed h9 -->"
has "$FIX/calls" "PATCH issues_9 state=closed"
has "$FIX/calls" "comment 10 The merger closed this relock of tacplus main: its build errored at h10"
hasnt "$FIX/calls" "create "; hasnt "$FIX/calls" "edit "; hasnt "$FIX/calls" "merge "
pass

fixture relock-dry-run
relock_mr 7 true failure; relock_mr 9 false
[[ "$(merger -- --dry-run)" == 0 ]] || fail "exit"
[[ ! -s "$FIX/calls" ]] || fail "a dry run wrote"
has "$FIX/out" "#7: would close: the relock to tacplus main 222222222222 is red, its range reported on tacplus-dev/tacplus"
has "$FIX/out" "#9: would close: it conflicts with main at h9 (a relock of tacplus main)"
pass

# --- ROADMAP.md is Jody's: merged only as repo-looper --roadmap-allowed says (looper#273)
# The check: records its arguments; $FIX/roadmap holds "EXIT LINE" (default 0).
cat > "$TMP/bin/roadmap" <<'EOF'
#!/usr/bin/env bash
echo "roadmap $*" >> "$FIX/calls"
read -r rc line < "$FIX/roadmap" 2>/dev/null || rc=0
[[ -z "${line:-}" ]] || echo "$line"
exit "$rc"
EOF
chmod +x "$TMP/bin/roadmap"
roadmap_mr() { mr "$@"; echo '[{"filename": "notes.md"}, {"filename": "ROADMAP.md"}]' > "$FIX/api/pulls_${1}_files"; }
RM=(LOOPER_MERGER_ROADMAP="$TMP/bin/roadmap")

# A merge request that does not change ROADMAP.md is not asked about.
fixture roadmap-untouched
mr 7 41
[[ "$(merger "${RM[@]}")" == 0 ]] || fail "exit"
hasnt "$FIX/calls" "roadmap "; has "$FIX/calls" "merge pulls_7_merge sha=h7"
pass

# Allowed (its issue at Jody's request, or its inherited line): merged.
fixture roadmap-allowed
roadmap_mr 7 41
[[ "$(merger "${RM[@]}")" == 0 ]] || fail "exit"
has "$FIX/calls" "roadmap --repo alpha --roadmap-allowed 41 b7 h7"
has "$FIX/calls" "merge pulls_7_merge sha=h7"; has "$FIX/out" "#7: changes ROADMAP.md, as #41 may"
pass

# Refused: held, said on the merge request and the issue once per head, the
# issue needs-decision; never merged, and the gate not asked.
fixture roadmap-refused
roadmap_mr 7 41; mr 8 42
echo "1 #41's text does not say it is at Jody's request" > "$FIX/roadmap"
[[ "$(merger "${RM[@]}")" == 0 ]] || fail "exit"
hasnt "$FIX/calls" "merge pulls_7_merge"; has "$FIX/calls" "merge pulls_8_merge"
hasnt "$FIX/calls" "--branch looper/alpha-41"
has "$FIX/calls" "comment 7 The merger holds this: it changes ROADMAP.md, which only Jody changes, through an agent at his request, and #41's text does not say it is at Jody's request"
has "$FIX/calls" "mark 7 <!-- looper-merger: ROADMAP.md held h7 -->"
has "$FIX/calls" "comment 41 The merger holds #7: it changes ROADMAP.md, and #41's text does not say it is at Jody's request (looper#273)."
has "$FIX/calls" "edit 41 --add-label needs-decision"
has "$FIX/out" "#7: held: it changes ROADMAP.md, refused (#41's text does not say it is at Jody's request)"
# The next pass: held already, said once.
echo '[{"body": "The merger holds this.\n<!-- looper-merger: ROADMAP.md held h7 -->"}]' > "$FIX/api/issues_7_comments"
: > "$FIX/calls"
[[ "$(merger "${RM[@]}")" == 0 ]] || fail "exit"
hasnt "$FIX/calls" "comment 7"; hasnt "$FIX/calls" "edit 41"; hasnt "$FIX/calls" "merge pulls_7_merge"
has "$FIX/out" "#7: changes ROADMAP.md, refused (#41's text does not say it is at Jody's request): held already at h7"
pass

# Not told (GitHub unreadable): it waits, nothing said; one naming no issue is held.
fixture roadmap-untold
roadmap_mr 7 41
echo "2" > "$FIX/roadmap"
[[ "$(merger "${RM[@]}")" == 0 ]] || fail "exit"
hasnt "$FIX/calls" "merge pulls_7_merge"; hasnt "$FIX/calls" "comment "; hasnt "$FIX/calls" "edit "
has "$FIX/out" "#7: changes ROADMAP.md, and whether #41 may could not be told (exit 2): the next pass"
pass
fixture roadmap-no-issue
roadmap_mr 7 41
jq '.[0].head.ref = "feature"' "$FIX/api/pulls" > "$FIX/x" && mv "$FIX/x" "$FIX/api/pulls"
[[ "$(merger "${RM[@]}")" == 0 ]] || fail "exit"
hasnt "$FIX/calls" "roadmap "; hasnt "$FIX/calls" "merge pulls_7_merge"; hasnt "$FIX/calls" "edit "
has "$FIX/calls" "comment 7 The merger holds this: it changes ROADMAP.md, which only Jody changes, through an agent at his request, and it names no issue whose text could ask for it"
pass

# A dry run says it would hold, and writes nothing.
fixture roadmap-dry-run
roadmap_mr 7 41
echo "1 no" > "$FIX/roadmap"
[[ "$(merger "${RM[@]}" -- --dry-run)" == 0 ]] || fail "exit"
! grep -qvE '^(gate|roadmap) ' "$FIX/calls" || fail "a dry run wrote"
has "$FIX/out" "#7: would hold: it changes ROADMAP.md, refused (no)"
pass

echo "looper-merger: all passed"
