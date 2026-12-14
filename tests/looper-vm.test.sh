#!/usr/bin/env bash
# Copyright (c) 2026 Jody Scott
# SPDX-License-Identifier: Apache-2.0
#
# looper-vm (looper#238): the parent never blocks (a report or a list that
# hangs holds up nothing), SIGTERM stops the whole tree within 25 seconds,
# each report given its checkpoint, the idle exit, the cache discarded when it
# is bad and never waited on, and two local builds at once sharing the cache;
# the merger's machine (looper#251): a pass of each repository's merge
# requests, one at a time, as the merger's identity, until SIGTERM.
# A stub repo-looper plays the reports and the list ($FIX/ready, a number a
# line); a stub docker plays the container socket, running looper-build in
# the "container" with the environment it was given. repo-looper's own side
# (its list's orphans, a report's checkpoint on SIGTERM, its resume with no
# disk, the shared git store) is tests/repo-looper.test.sh's. A rolling check
# machine (looper#249) runs a stub looper-check per repository. The hub
# (looper#376) runs a stub claude, its sign-in's code from a stub gcloud.
# Run: tests/looper-vm.test.sh [checkpoint]
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/hermetic.sh"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
cleanup() { [[ -z "${VM:-}" ]] || kill_tree "$VM"; rm -rf "$TMP"; }
trap cleanup EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
mkdir -p "$TMP/bin"

# The stub looper-token: `start report DIR PID` writes gh's configuration in DIR
# and records the call; $FIX/no-token refuses it.
cat > "$TMP/bin/looper-token" <<'EOF'
#!/usr/bin/env bash
[[ "$1" == start && "$2" =~ ^(report|check|merger)$ && ! -e "$FIX/no-token" ]] || { echo "stub looper-token: refused $*" >&2; exit 1; }
# As the real one: with no id_token it signs only on a VM (LOOPER_VM).
[[ -n "${LOOPER_VM:-}" ]] || { echo "stub looper-token: no id_token and no LOOPER_VM" >&2; exit 1; }
mkdir -p "$3"; echo "github.com: {oauth_token: stub}" > "$3/hosts.yml"; echo "token $2 $3" >> "$FIX/calls"; echo 0
EOF
chmod +x "$TMP/bin/looper-token"

# The stub repo-looper: --list prints $FIX/ready-REPO, else $FIX/ready (or hangs, with $FIX/list-hang;
# or fails on the API's rate limit, with $FIX/limited);
# --issue N records its start and runs $FIX/issue-N.sh (default: until $FIX/end-N).
cat > "$TMP/bin/repo-looper" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
case "$3" in
  --list) echo "list gh=${GH_CONFIG_DIR:-none} issues=${LOOPER_LIST_ISSUES:-none}" >> "$FIX/calls"; [[ ! -e "$FIX/list-hang" ]] || { sleep 1000 & wait; }
          [[ ! -e "$FIX/limited" ]] || { echo "GraphQL: API rate limit already exceeded for installation ID 179024135." >&2; exit 1; }
          if [[ -f "$FIX/ready-$2" ]]; then cat "$FIX/ready-$2"; else cat "$FIX/ready" 2>/dev/null || true; fi ;;
  --issue)
    n="$4"; echo "start $n $$ repo=$2 vm=${LOOPER_VM:+set} work=$LOOPER_WORK store=$LOOPER_GIT_STORE" >> "$FIX/calls"
    if [[ -f "$FIX/issue-$n.sh" ]]; then source "$FIX/issue-$n.sh"
    else until [[ -e "$FIX/end-$n" ]]; do sleep 0.2; done; fi ;;
esac
EOF
chmod +x "$TMP/bin/repo-looper"

fail() { echo "FAIL $NAME: $*" >&2; for f in "$FIX/vm.out" "$FIX/calls"; do [[ -f "$f" ]] && { echo "--- $f" >&2; cat "$f" >&2; }; done; exit 1; }
pass() { echo "ok $NAME"; }
has() { grep -qF -- "$2" <<<"$1" || fail "expected \"$2\" in: $1"; }
kill_tree() { local c; for c in $(pgrep -P "$1" 2>/dev/null); do kill_tree "$c"; done; kill -KILL "$1" 2>/dev/null || true; }
fixture() { # name
  NAME="$1"; FIX="$TMP/$1"; mkdir -p "$FIX"; : > "$FIX/calls"; : > "$FIX/ready"
}
# The parent in the background: VM its pid, its output in $FIX/vm.out; its
# arguments ARGS (default --repo alpha).
ARGS=(--repo alpha)
vm() { # [VAR=value...]
  env FIX="$FIX" CLAUDE_CODE_OAUTH_TOKEN=test-token LOOPER_TOKEN="$TMP/bin/looper-token" LOOPER_VM_REPO_LOOPER="$TMP/bin/repo-looper" LOOPER_CACHE="$FIX/cache" LOOPER_VM_POLL=1 LOOPER_VM_LIST_EVERY=0 \
    LOOPER_VM_COOLDOWN=1000 "$@" "$ROOT/looper-vm" "${ARGS[@]}" > "$FIX/vm.out" 2>&1 & VM=$!
}
# Waits, at most 20 seconds, for a command to succeed.
until_true() { # what command...
  local what="$1" i; shift
  for (( i = 0; i < 200; i++ )); do "$@" && return 0; sleep 0.1; done
  fail "not within 20s: $what"
}
started() { grep -q "^start $1 " "$FIX/calls"; } # issue
running() { grep -q "^alpha#$1 " "$FIX/cache/vm/running" 2>/dev/null; } # issue
not_running() { [[ -f "$FIX/cache/vm/running" ]] && ! grep -q "^alpha#$1 " "$FIX/cache/vm/running"; } # issue

# The first push to an empty checkpoint branch fails. With no disk changes
# or remote ref to fetch, the next supervisor must still publish that commit.
fixture checkpoint
FIX="$(cd "$FIX" && pwd -P)"
ARGS=(project --org example)
p="$FIX/cache/project"; branch=recovery/checkpoint
mkdir -p "$FIX/bin" "$p/monitor"
printf '#!/bin/sh\nexit 1\n' > "$FIX/bin/gcloud"
printf '#!/bin/sh\necho "${LOOPER_PROJECT_CHECKPOINT_CMD-unset}" >> "$FIX/models"\n' > "$FIX/bin/claude"
cat > "$FIX/bin/checkpoint adapter" <<'STUB'
#!/usr/bin/env bash
set -eu
fix="$(cd "$(dirname "$0")/.." && pwd)"
[[ $# == 3 && $2 == "$fix/cache/project/state-repo" && $3 == recovery/checkpoint ]]
[[ -z ${GH_TOKEN-}${SSH_AUTH_SOCK-}${CLAUDE_CODE_OAUTH_TOKEN-} ]]
echo "$1" >> "$fix/transport"
url="file://$fix/private.git"
export GIT_ALLOW_PROTOCOL=file
case "$1" in
  fetch) [[ ! -e "$fix/offline" ]] && git -C "$2" fetch -q "$url" "+refs/heads/$3:refs/remotes/state" ;;
  push)  git -C "$2" push -q "$url" "HEAD:refs/heads/$3" ;;
  *) exit 2 ;;
esac
STUB
chmod +x "$FIX/bin/"*
git init -q --bare "$FIX/looper.git"
git init -q --bare "$FIX/private.git"
echo "looper-vm cache 1" > "$FIX/cache/.looper-vm"
echo current > "$p/state.md"; echo 0 > "$p/monitor/quick"; date +%s > "$p/monitor/since"
echo '1 example abc progress' > "$p/lands.log"
echo '{"state":"HOLD","id":"paused","review_at":2000000000}' > "$p/control.json"
checkpoint_vm() {
  vm PATH="$FIX/bin:$TMP/bin:$PATH" LOOPER_MODEL_USERS=0 LOOPER_PROJECT_REQUIRE_STATE=1 \
    GH_TOKEN=fixture-only SSH_AUTH_SOCK="$FIX/absent-socket" \
    LOOPER_PROJECT_CHECKPOINT_CMD="$FIX/bin/checkpoint adapter" LOOPER_PROJECT_STATE_BRANCH="$branch" \
    LOOPER_PROJECT_REMOTE="file://$FIX/%s.git" GIT_ALLOW_PROTOCOL=file GIT_TRACE="$FIX/git.trace" \
    LOOPER_PROJECT_BUILD=/usr/bin/true LOOPER_PROJECT_RESTART=600
}
checkpoint_stop() { kill -TERM "$VM"; wait "$VM"; VM=""; }
printf '#!/bin/sh\nexit 1\n' > "$FIX/private.git/hooks/pre-receive"
chmod +x "$FIX/private.git/hooks/pre-receive"
checkpoint_vm
until_true "local HOLD checked" test -f "$p/monitor/no-heartbeat"
checkpoint_stop
pending="$(git -C "$p/state-repo" rev-parse HEAD)"
grep -qx push "$FIX/transport" || fail "checkpoint push missed the adapter"
has "$(cat "$FIX/vm.out")" "the next checkpoint tries again"
git -C "$FIX/private.git" show-ref --verify --quiet "refs/heads/$branch" && fail "rejected checkpoint published"
rm "$FIX/private.git/hooks/pre-receive" "$p/status"
checkpoint_vm
until_true "same disk HOLD checked again" test -s "$p/status"
checkpoint_stop
[[ "$(git -C "$FIX/private.git" rev-parse "$branch")" == "$pending" ]] || fail "unchanged checkpoint was not retried"

# A replacement checkpoint destination may already have a different tip.
# On SIGTERM the local HOLD must be committed on top of that tip.
seed="$FIX/seed"
git clone -q -b "$branch" "$FIX/private.git" "$seed"
echo '{"state":"RUN"}' > "$seed/control.json"
git -C "$seed" commit -qam previous
git -C "$seed" push -q origin "$branch"
rm "$p/status"
checkpoint_vm
until_true "local HOLD before shutdown" test -s "$p/status"
checkpoint_stop
git -C "$FIX/private.git" show "$branch:control.json" | cmp - "$p/control.json" || fail "shutdown did not publish local HOLD"
git -C "$FIX/private.git" merge-base --is-ancestor "$(git -C "$seed" rev-parse HEAD)" "$branch" || fail "checkpoint history lost"

# A fresh disk recovers the complete HOLD through the adapter. A newer disk
# then wins over it. Both the fetch and push must stay off the product remote.
mv "$p" "$FIX/old-disk"
checkpoint_vm
until_true "restored HOLD checked" test -s "$p/status"
for f in state.md control.json lands.log monitor/quick monitor/since; do cmp "$p/$f" "$FIX/old-disk/$f"; done
grep -q '^HOLD HOLD' "$p/status" || fail "restored HOLD missing"
checkpoint_stop
[[ ! -e "$FIX/models" ]] || fail "restored HOLD ran a model"
echo newer > "$p/state.md"; echo '{"state":"RUN"}' > "$p/control.json"
checkpoint_vm
until_true "newer disk RUN" test -s "$FIX/models"
grep -qx unset "$FIX/models" || fail "model received checkpoint adapter"
grep -qx newer "$p/state.md" || fail "newer state overwritten"
# A gated product land while the adapter is configured still uses the forge.
git init -q --bare -b main "$FIX/example.git"
w="$p/work/example"; git init -q -b main "$w"
git -C "$w" commit -q --allow-empty -m seed
git -C "$FIX/example.git" fetch -q "file://$w" main:main
git -C "$w" commit -q --allow-empty -m change
jq -nc --arg objects "$w/.git/objects" --arg sha "$(git -C "$w" rev-parse HEAD)" \
  '{kind:"land",repos:[{repo:"example",$objects,$sha}]}' > "$p/spool/example.new"
mv "$p/spool/example.new" "$p/spool/example.req"
until_true "product land answered" test -s "$p/spool/example.answer"
grep -qx 'exit 0' "$p/spool/example.answer" || fail "$(cat "$p/spool/example.answer")"
[[ "$(git -C "$FIX/example.git" rev-parse main)" == "$(git -C "$w" rev-parse HEAD)" ]] || fail "product land missed main"
checkpoint_stop
grep -Fq "$FIX/looper.git" "$FIX/git.trace" && fail "checkpoint accessed product remote"
[[ "$(git -C "$FIX/private.git" for-each-ref --format='%(refname)' refs/heads)" == "refs/heads/$branch" ]] || fail "unexpected checkpoint branches"

# Even a product repository with a valid checkpoint and a cached tracking
# ref cannot satisfy required recovery when the adapter is offline.
git -C "$FIX/looper.git" fetch -q "file://$FIX/private.git" "refs/heads/$branch:refs/heads/$branch"
rm "$p/state.md" "$p/control.json" "$p/lands.log" "$FIX/models"
touch "$FIX/offline"
checkpoint_vm
until_true "required adapter fetch refused" grep -q "required project checkpoint unavailable" "$FIX/vm.out"
wait "$VM" && fail "accepted offline checkpoint"; VM=""
[[ ! -e "$FIX/models" ]] || fail "model started after refused restore"
grep -Fq "$FIX/looper.git" "$FIX/git.trace" && fail "failed adapter fell back to product remote"
pass
[[ ${1:-} != checkpoint ]] || exit 0

# A private adapter supplies references only. Reading the list isn't parent receipt.
fixture inbox
mkdir -p "$FIX/bin"
cat > "$FIX/bin/queue" <<'STUB'
#!/bin/bash
if [[ $1 == list ]]; then
  if [[ -f "$FIX/bad" ]]; then echo '[{"id":-1}]'; exit; fi
  echo '[{"id":12,"repo":"alpha","issue":7,"state":"ready","created":1000000}]'
else
  echo "$*" >> "$FIX/updates"
fi
STUB
cat > "$FIX/bin/claude" <<'STUB'
#!/bin/bash
cat > "$FIX/prompt"
sleep 1000
STUB
cat > "$FIX/bin/date" <<'STUB'
#!/bin/bash
if [[ "$*" == +%s ]]; then cat "$FIX/now"; else exec /bin/date "$@"; fi
STUB
chmod +x "$FIX/bin/"*
git init -q --bare "$FIX/looper.git"
echo 1000000 > "$FIX/now"
ARGS=(project --org tacplus-dev)
cat > "$FIX/planner" <<'PLAN'
#!/bin/sh
test "$1" = tacplus-dev && test "$HOME" = "$FIX/cache/project/homes/parent" || exit 1
echo "Start with independent ready issues"
PLAN
chmod +x "$FIX/planner"
vm LOOPER_PROJECT_PLANNER="$FIX/planner" PATH="$FIX/bin:$TMP/bin:$PATH" LOOPER_MODEL_USERS=0 LOOPER_VM_POLL=1 LOOPER_PROJECT_REMOTE="file://$FIX/%s.git" LOOPER_PROJECT_QUEUE_CMD="$FIX/bin/queue"
p="$FIX/cache/project"
until_true "project inbox" test -s "$p/inbox.json"
jq -e '.[0].id == 12' "$p/inbox.json" >/dev/null || fail "missing queued work"
[[ ! -f "$FIX/updates" ]] || fail "automatic acknowledgment"
echo 1000300 > "$FIX/now"
until_true "five minute deadline" grep -qs 'assignment 12' "$FIX/cache/hub/work/supervisor-alerts.jsonl"
inbox_cmd() { env PATH="$FIX/bin:$PATH" FIX="$FIX" LOOPER_CACHE="$FIX/cache" LOOPER_PROJECT_SPOOL="$p/spool" "$ROOT/looper-vm" project "$@"; }
inbox_cmd ack 99 >/dev/null 2>&1 && fail "unknown assignment"
inbox_cmd ack 12
has "$(cat "$FIX/prompt")" "Start with independent ready issues"
grep -qx 'ack 12' "$FIX/updates" || fail "explicit parent acknowledgment missing"
[[ $(grep -c 'assignment 12' "$FIX/cache/hub/work/supervisor-alerts.jsonl") == 1 ]] || fail "duplicate overdue notice"
touch "$FIX/bad"
until_true "discard stale assignments" test ! -f "$p/inbox.json"
inbox_cmd running 12 >/dev/null 2>&1 && fail "stale assignment accepted"
kill -TERM "$VM"; wait "$VM"; VM=""
pass

# An established project with no remote must respect local HOLD and refuse partial or stale state.
fixture required_state
ARGS=(project --org tacplus-dev)
mkdir -p "$FIX/bin"
printf '%s\n' '#!/bin/bash' 'cat > "$FIX/prompt"' 'sleep 1000' > "$FIX/bin/claude"
chmod +x "$FIX/bin/claude"
required_end() { kill -TERM "$VM"; wait "$VM"; VM=""; rm -f "$FIX/prompt"; }
p="$FIX/cache/project"
mkdir -p "$p/monitor"
echo "looper-vm cache 1" >"$FIX/cache/.looper-vm"
echo current >"$p/state.md"
echo 0 >"$p/monitor/quick"
date +%s >"$p/monitor/since"
touch "$p/lands.log"
echo '{"state":"HOLD","id":"paused","review_at":2000000000}' >"$p/control.json"
required_launch() {
  vm LOOPER_PROJECT_REQUIRE_STATE=1 PATH="$FIX/bin:$TMP/bin:$PATH" LOOPER_MODEL_USERS=0 LOOPER_PROJECT_REMOTE="file://$FIX/offline/%s.git"
}
required_refuse() {
  required_launch
  until_true "refusal: $1" grep -qF "$1" "$FIX/vm.out"
  wait "$VM" && fail "expected refusal"
  VM=""
  [[ ! -s "$FIX/prompt" ]] || fail "parent started"
}
required_launch
until_true "HOLD preserved" grep -s -q '^HOLD ' "$p/status"
sleep 1
[[ ! -s "$FIX/prompt" ]] || fail "parent started under HOLD"
required_end
echo "ok HOLD"
echo '{"state":"RUN"}' >"$p/control.json"
required_launch
until_true "parent reads current state" grep -s -q current "$FIX/prompt"
required_end
grep -qx current "$p/state.md"
echo "ok same disk remote unavailable"
rm "$p/control.json"
required_refuse "partial local project state"
echo "ok partial"
echo '{"state":"HOLD","id":"bad","review_at":null}' >"$p/control.json"
required_refuse "required project state missing or invalid"
echo "ok malformed HOLD"
rm "$p/control.json"
rm -f "$p/state.md" "$p/lands.log"
git -C "$p/state-repo" update-ref refs/remotes/state HEAD
required_refuse "required project checkpoint unavailable"
echo "ok stale ref"
pass

# Replay the December 9 stop order against the real supervisor, using a local
# state remote. Only epoch time is virtual. A ping acknowledges each check.
fixture supervision
mkdir -p "$FIX/bin"
cat > "$FIX/bin/date" <<'STUB'
#!/bin/bash
if [[ "$*" == +%s ]]; then cat "$FIX/now"; else exec /bin/date "$@"; fi
STUB
cat > "$FIX/bin/claude" <<'STUB'
#!/bin/bash
cat >/dev/null
read -r started < "$FIX/now"
echo session >> "$FIX/sessions"
while [[ ! -f "$FIX/end" ]]; do
  read -r current < "$FIX/now"
  if (( current-started >= 3600 )) && [[ -f "$FIX/stop-order" ]]; then
    cat "$FIX/stop-order" >> "$FIX/read-orders"
    exit 0
  fi
  sleep .05
done
read -r rc < "$FIX/end"; rm "$FIX/end"; exit "$rc"
STUB
cat > "$FIX/bin/gh" <<'STUB'
#!/bin/bash
touch "$FIX/public-send"
exit 1
STUB
cat > "$FIX/bin/private-alert" <<'STUB'
#!/bin/bash
if [[ ! -e "$FIX/first-attempt" ]]; then cat > "$FIX/first-attempt"; exit 1; fi
cat >> "$FIX/comments"
STUB
cat > "$FIX/bin/curl" <<'STUB'
#!/bin/bash
[[ "$*" == *"--config -"* ]] && grep -qx 'url = "https://heartbeat.invalid/ping"' || exit 1
cat "$FIX/now" >> "$FIX/pings"
[[ ! -f "$FIX/offline" ]]
STUB
chmod +x "$FIX/bin/"*
git init -q --bare "$FIX/looper.git"
tick() { echo "$((1000000+$1*60))" > "$FIX/time.new"; mv "$FIX/time.new" "$FIX/now"; }
tick 0
echo "Stop release work until Jody resumes it" > "$FIX/stop-order"
ARGS=(project --org tacplus-dev)
vm PATH="$FIX/bin:$TMP/bin:$PATH" LOOPER_MODEL_USERS=0 LOOPER_PROJECT_RESTART=0 LOOPER_VM_POLL=1 LOOPER_PROJECT_REMOTE="file://$FIX/%s.git" LOOPER_PROJECT_ALERT_CMD="$FIX/bin/private-alert" LOOPER_HEARTBEAT_URL=https://heartbeat.invalid/ping
p="$FIX/cache/project"
until_true "first supervision check" test -s "$FIX/pings"
parent_cmd() { env PATH="$FIX/bin:$PATH" FIX="$FIX" LOOPER_CACHE="$FIX/cache" LOOPER_PROJECT_SPOOL="$p/spool" "$ROOT/looper-vm" project "$@"; }
parent_cmd critical 1
has "$(cat "$p/status")" "RUN UNKNOWN"
for minute in 15 30 45 60 75 90 105 120 135 150 165; do
  echo "Report: stop order unchanged at minute $minute" > "$p/state.md"
  echo "hourly hub update" >> "$FIX/comments"
  # An automated bump can update main without advancing release work.
  printf '%s beta %040d bot\n' "$((1000000+minute*60))" "$minute" >> "$p/lands.log"
  tick "$minute"
  until_true "check at $minute" grep -qx "$((1000000+minute*60))" "$FIX/pings"
  if (( minute < 90 )); then expected=GOOD; elif (( minute < 150 )); then expected=SLOW; else expected=STALLED; fi
  has "$(cat "$p/status")" "RUN $expected last-land=never"
  if (( minute == 60 || minute == 120 )); then
    until_true "next hourly session" test -s "$FIX/read-orders"
    until_true "hourly restart at $minute" awk -v n="$((minute/60+1))" 'END{exit NR<n}' "$FIX/sessions"
  fi
done
grep -q SLOW "$FIX/first-attempt" || fail "missing failed SLOW attempt"
[[ "$(grep -c SLOW "$FIX/cache/hub/work/supervisor-alerts.jsonl")" == 1 ]] || fail "retry duplicated local alert"
[[ "$(grep -c 'SLOW' "$FIX/comments")" == 1 && "$(grep -c 'STALLED' "$FIX/comments")" == 1 ]] || fail "stall replay"
[[ "$(wc -l < "$FIX/read-orders")" == 2 ]] || fail "stop order was not read by both hourly sessions"
rm "$FIX/stop-order"
touch "$FIX/offline"; tick 510
until_true "heartbeat failure" grep -q 'heartbeat failed' "$FIX/vm.out"
[[ "$(grep -c STALLED "$FIX/comments")" == 2 ]] || fail "reminder"
rc=0; parent_cmd hold --by Jody --reason 'stop order' --scope release --review-at 1030660 || rc=$?; [[ "$rc" == 3 ]] || fail "hold command exit"
echo 3 > "$FIX/end"
until_true "hold exit" grep -q 'exit 3' "$FIX/vm.out"
n="$(wc -l < "$FIX/sessions")"
tick 525
until_true "overdue HOLD" grep -q 'review overdue' "$FIX/comments"
[[ "$(wc -l < "$FIX/sessions")" == "$n" ]] || fail "restarted into HOLD"
hold="$(jq -r .id "$p/control.json")"
jq -e '.issuer=="Jody" and .reason=="stop order" and .scope=="release" and .review_at==1030660' "$p/control.json" >/dev/null || fail "HOLD record"
kill -TERM "$VM"; wait "$VM"; VM=""
mv "$FIX/cache" "$FIX/old-cache"
vm PATH="$FIX/bin:$TMP/bin:$PATH" LOOPER_MODEL_USERS=0 LOOPER_PROJECT_RESTART=0 LOOPER_PROJECT_REMOTE="file://$FIX/%s.git"
until_true "restored status available" test -s "$p/status"
has "$(cat "$p/status")" "HOLD HOLD"
[[ "$(wc -l < "$FIX/sessions")" == "$n" && "$(grep -c 'review overdue' "$FIX/comments")" == 1 ]] || fail "HOLD lost on restore"
tick 540; until_true "next check" grep -q 'heartbeat URL unset' "$FIX/vm.out"
[[ "$(grep -c 'heartbeat URL unset' "$FIX/vm.out")" == 1 ]] || fail "unset heartbeat logged repeatedly"
LOOPER_CACHE="$FIX/cache" "$ROOT/looper-vm" project run --hold obsolete --by Jody --reason resume && fail "stale resume"
LOOPER_CACHE="$FIX/cache" "$ROOT/looper-vm" project run --hold "$hold" --by Jody --reason resume
until_true "explicit RUN" grep -q '"state":"RUN"' "$p/control.json"
for code in 7 0 0; do
  until_true "parent available" test ! -e "$FIX/end"
  echo "$code" > "$FIX/end"
  until_true "session exited" test ! -e "$FIX/end"
done
alerts="$FIX/cache/hub/work/supervisor-alerts.jsonl"
until_true "quick exits" grep -q 'three short sessions' "$alerts"
grep -q 'failure, exit 7' "$alerts" || fail "failure exit missing"
kill -TERM "$VM"; wait "$VM"; VM=""
[[ ! -e "$FIX/public-send" ]] || fail "unexpected public delivery"
ARGS=(--repo alpha)
pass

# --- the parent never blocks ----------------------------------------------------
# Issues 1 and 2 start at once and never end; 3, ready later, starts beside
# them. A list that hangs then holds up nothing: 2 ends and is reaped, and the
# parent's passes go on (it records each). Each report gets the VM's mode,
# the cache's work directory and the shared git store.
fixture never-blocks
printf '1\n2\n' > "$FIX/ready"
vm
until_true "1 and 2 started" eval 'started 1 && started 2'
echo 3 >> "$FIX/ready"
until_true "3 started beside 1 and 2" started 3
running 1 && running 2 || fail "1 and 2 no longer run: $(cat "$FIX/cache/vm/running")"
touch "$FIX/list-hang"; sleep 1.5   # the next list hangs
touch "$FIX/end-2"
until_true "2 reaped while the list hangs" not_running 2
running 1 && running 3 || fail "1 and 3: $(cat "$FIX/cache/vm/running")"
has "$(cat "$FIX/vm.out")" "#2: its report ended (exit 0)"
has "$(cat "$FIX/calls")" "start 1 "; has "$(cat "$FIX/calls")" "vm=set work=$FIX/cache/work store=$FIX/cache/git/alpha.git"
(( $(grep -c '^start 1 ' "$FIX/calls") == 1 )) || fail "1 started more than once: $(cat "$FIX/calls")"
kill_tree "$VM"; wait "$VM" 2>/dev/null || true; VM=""
pass

# --- an org's shared VM (decision point 12) ------------------------------------
# One parent works several repositories: --org lists the org's repositories
# with an approved issue (one search, the stub gh's $FIX/org), less --except's,
# and each one's ready issues from that search's issues (their labels and
# bodies, LOOPER_LIST_ISSUES: looper#304); a report runs per REPO#N, with that
# repository's store. A repository whose list fails costs only its own issues.
cat > "$TMP/bin/gh" <<'EOF'
#!/usr/bin/env bash
[[ "$1 $2" == "search issues" ]] || exit 1
echo "gh $*" >> "$FIX/calls"
[[ ! -e "$FIX/gh-fails" ]] || exit 1
cat "$FIX/org"
EOF
chmod +x "$TMP/bin/gh"
org_issues() { jq -Rn '[inputs | {repository: {name: .}, number: 1, labels: [{name: "approved"}], body: "", createdAt: "2026-11-30T00:00:00Z"}]'; } # names on stdin
fixture org
printf 'alpha\nbeta\ngamma\nbeta\n' | org_issues > "$FIX/org"
echo 3 > "$FIX/ready-beta"; echo 5 > "$FIX/ready-gamma"; echo 9 > "$FIX/ready-alpha"
ARGS=(--org tacplus-dev --except alpha)
vm PATH="$TMP/bin:$PATH"
until_true "beta#3 and gamma#5 started" eval 'grep -q "^start 3 .* repo=beta " "$FIX/calls" && grep -q "^start 5 .* repo=gamma " "$FIX/calls"'
grep -q '^start 9 ' "$FIX/calls" && fail "alpha, on its own VM, was worked"
has "$(cat "$FIX/calls")" "repo=beta vm=set work=$FIX/cache/work store=$FIX/cache/git/beta.git"
has "$(cat "$FIX/calls")" "gh search issues --owner tacplus-dev --state open --label approved --limit 1000 --json repository,number,labels,body,createdAt"
has "$(cat "$FIX/calls")" "list gh=$FIX/cache/vm/gh issues=$FIX/cache/vm/issues.json"
cmp -s "$FIX/org" "$FIX/cache/vm/issues.json" || fail "the lists were given: $(cat "$FIX/cache/vm/issues.json")"
has "$(cat "$FIX/vm.out")" "looper-vm of tacplus-dev (but alpha)"
grep -q '^beta#3 ' "$FIX/cache/vm/running" && grep -q '^gamma#5 ' "$FIX/cache/vm/running" || fail "running: $(cat "$FIX/cache/vm/running")"
kill_tree "$VM"; wait "$VM" 2>/dev/null || true; VM=""
pass
fixture org-search-fails
touch "$FIX/gh-fails"; echo beta | org_issues > "$FIX/org"; echo 3 > "$FIX/ready-beta"
ARGS=(--org tacplus-dev)
vm PATH="$TMP/bin:$PATH" LOOPER_VM_IDLE_MINUTES=0
rc=0; wait "$VM" || rc=$?; VM=""
(( rc == 0 )) || fail "exited $rc"
grep -q '^start ' "$FIX/calls" && fail "started a report with no list"
has "$(cat "$FIX/vm.out")" "the list of tacplus-dev failed"
pass
fixture org-args
for a in "--org tacplus-dev --repo alpha" "--repo alpha --except beta" "--org bad/org"; do
  # shellcheck disable=SC2206
  ARGS=($a); vm
  rc=0; wait "$VM" || rc=$?; VM=""
  (( rc == 2 )) || fail "$a: exited $rc"
done
ARGS=(--repo alpha)
pass

# --- a list every LOOPER_VM_LIST_EVERY, not every pass (looper#256) -------------
# The passes go on each second; the forge is listed once in the interval, so
# an issue ready later waits for the next list, and the installation's API
# limit is not spent on lists.
fixture list-every
echo 1 > "$FIX/ready"
vm LOOPER_VM_LIST_EVERY=1000
until_true "1 started" started 1
echo 2 >> "$FIX/ready"; sleep 4
started 2 && fail "2 started before the next list was due"
(( $(grep -c '^list ' "$FIX/calls") == 1 )) || fail "listed more than once in the interval: $(grep -c '^list ' "$FIX/calls")"
kill -0 "$VM" 2>/dev/null || fail "the parent stopped"
kill_tree "$VM"; wait "$VM" 2>/dev/null || true; VM=""
pass

# --- the API's rate limit spent: no list before its reset (looper#304) ----------
# A list the forge refuses on the installation's rate limit says so on a line
# of its own, with the limit's reset (GitHub's rate_limit, which no limit
# counts), and the next list waits for that reset, not LOOPER_VM_LIST_EVERY:
# listing again each interval and failing (16 lists refused on 2026-11-30)
# took nothing up and spent what the reports had left.
cat > "$TMP/bin/gh" <<'EOF'
#!/usr/bin/env bash
[[ "$1 $2" == "api rate_limit" ]] || exit 1
echo "gh $*" >> "$FIX/calls"
[[ -f "$FIX/rate_limit" ]] || exit 1
jq -r "$4" "$FIX/rate_limit"
EOF
chmod +x "$TMP/bin/gh"
fixture list-limited
echo 1 > "$FIX/ready"; touch "$FIX/limited"
reset=$(( $(date +%s) + 10 ))
jq -n --argjson r "$reset" '{resources: {core: {limit: 5750, remaining: 4000, reset: ($r + 100)}, graphql: {limit: 5750, remaining: 0, reset: $r},
  search: {limit: 30, remaining: 30, reset: $r}, integration_manifest: {limit: 5000, remaining: 0, reset: ($r + 500)}}}' > "$FIX/rate_limit"
vm PATH="$TMP/bin:$PATH"
until_true "the limit said" grep -q "rate limit" "$FIX/vm.out"
rm "$FIX/limited"
has "$(cat "$FIX/vm.out")" "the list of alpha failed (exit 1)"
grep -qx "\[[0-9TZ:-]*\] the list of alpha stopped on the forge's rate limit (graphql 0/5750): no list before $(date -u -d "@$reset" +%FT%TZ), its reset" "$FIX/vm.out" ||
  fail "the limit's line: $(cat "$FIX/vm.out")"
sleep 3
(( $(grep -c '^list ' "$FIX/calls") == 1 )) || fail "listed again before the reset: $(grep -c '^list ' "$FIX/calls")"
started 1 && fail "1 started with no list"
until_true "1 started after the reset" started 1
(( $(date +%s) >= reset )) || fail "listed before the reset"
kill_tree "$VM"; wait "$VM" 2>/dev/null || true; VM=""
pass
# Its reset unread (rate_limit refused): the next list LOOPER_VM_LIST_EVERY after, as any.
fixture list-limited-unread
echo 1 > "$FIX/ready"; touch "$FIX/limited"
vm PATH="$TMP/bin:$PATH"
until_true "the limit said" grep -q "rate limit" "$FIX/vm.out"
rm "$FIX/limited"
has "$(cat "$FIX/vm.out")" "the list of alpha stopped on the forge's rate limit: its reset could not be read; the next list in 0s"
until_true "1 started" started 1
kill_tree "$VM"; wait "$VM" 2>/dev/null || true; VM=""
pass

# --- the merger's machine (looper#251, tacplus-dev/cloud#111) -------------------
# No model, no container socket: every LOOPER_MERGER_POLL seconds one
# `looper-merger pass` per repository with an open pull request (into main or, looper#317, a release line)
# (one GraphQL query of the org's repositories and their open pull requests,
# --except's left out: an installation token's `gh search prs` found
# none on the machine, looper#295), one at a time, as the merger's token, with
# the machine's settings (it is given none). A pass that fails or hangs costs
# its own repository's turn; SIGTERM stops it at once (it holds no state).
cat > "$TMP/bin/looper-merger" <<'EOF'
#!/usr/bin/env bash
echo "merger $* gh=${GH_CONFIG_DIR:-none} org=$LOOPER_ORG key=$LOOPER_MERGER_KEY app=$LOOPER_MERGER_APP_ID trusted=$LOOPER_MERGER_TRUSTED check=$LOOPER_CHECK_LOGIN dir=$LOOPER_MERGER_DIR model=${CLAUDE_CODE_OAUTH_TOKEN:-none}" >> "$FIX/calls"
echo "[2026-11-30T04:30:00Z] tacplus-dev/$3: a merger's pass"
[[ ! -e "$FIX/merger-hang-$3" ]] || { echo $$ > "$FIX/merger-pid"; sleep 1000 & wait; }
[[ ! -e "$FIX/merger-fails-$3" ]] || { echo "could not read $3" >&2; exit 2; }
EOF
chmod +x "$TMP/bin/looper-merger"
cat > "$TMP/bin/gh" <<'EOF'
#!/usr/bin/env bash
case "$1 $2" in "search issues"|"api graphql") ;; *) exit 1 ;; esac
echo "gh $*" >> "$FIX/calls"
[[ ! -e "$FIX/gh-fails" ]] || { echo "GraphQL: API rate limit exceeded" >&2; exit 1; }
if [[ "$2" == graphql ]]; then cat "$FIX/repos"; else cat "$FIX/org"; fi
EOF
merger_vm() { # [VAR=value...]
  env -u CLAUDE_CODE_OAUTH_TOKEN FIX="$FIX" PATH="$TMP/bin:$PATH" LOOPER_TOKEN="$TMP/bin/looper-token" LOOPER_VM_MERGER="$TMP/bin/looper-merger" \
    LOOPER_CACHE="$FIX/cache" LOOPER_MERGER_POLL=1 "$@" "$ROOT/looper-vm" merger "${ARGS[@]}" > "$FIX/vm.out" 2>&1 & VM=$!
}
passes() { grep -c "^merger pass --repo $1 " "$FIX/calls" || true; } # repo
fixture merger-org
printf 'beta 2\ndelta 0\ngamma 1\nalpha 1\n' > "$FIX/repos"; touch "$FIX/merger-fails-beta"
ARGS=(--org tacplus-dev --except alpha)
merger_vm
until_true "two passes each of beta and gamma" eval '(( $(passes beta) >= 2 && $(passes gamma) >= 2 ))'
(( $(passes alpha) == 0 )) || fail "alpha, --except'd, was passed"
c="$(cat "$FIX/calls")"
has "$c" "gh api graphql --paginate -f org=tacplus-dev"
has "$c" 'pullRequests(states: OPEN)'
! grep -qF baseRefName <<<"$c" || fail "the merger's list was of main's merge requests alone, not its release lines' (looper#317)"
(( $(passes delta) == 0 )) || fail "delta, with no merge request, was passed"
has "$c" "token merger $FIX/cache/vm/gh"
has "$c" "merger pass --repo gamma gh=$FIX/cache/vm/gh org=tacplus-dev key=tacplus-manager app=5632100 trusted=tacplus-reader[bot] check=tacplus-check[bot] dir=$FIX/cache/merger model=none"
grep -q "\] merger: beta: the merger's pass failed (exit 2): .*could not read beta" "$FIX/vm.out" || fail "beta's failure not said"
grep -q "token report" <<<"$c" && fail "the merger minted a report's token"
kill -TERM "$VM"; rc=0; wait "$VM" || rc=$?; VM=""
(( rc == 0 )) || fail "SIGTERM: exited $rc"
# Every line it writes, its passes' too, is the merger's (looper#295: the
# machine's log is grepped for it beside the VM's other containers'), and each
# pass says what it takes.
o="$(cat "$FIX/vm.out")"
has "$o" "] merger: a pass of beta, gamma (of the 3 repositories it read)"
has "$o" "[2026-11-30T04:30:00Z] merger: tacplus-dev/gamma: a merger's pass"
bad="$(grep -v '^\[[0-9TZ:-]*\] merger: ' <<<"$o" || true)"
[[ -z "$bad" ]] || fail "lines not the merger's: $bad"
pass

# A list that finds no merge request says so, each pass, with how many
# repositories it read.
fixture merger-none
printf 'alpha 0\nbeta 0\n' > "$FIX/repos"; ARGS=(--org tacplus-dev)
merger_vm
until_true "two lists" eval '(( $(grep -c "^gh api graphql" "$FIX/calls") >= 2 ))'
kill -TERM "$VM"; wait "$VM" || true; VM=""
has "$(cat "$FIX/vm.out")" "merger: no repository of tacplus-dev has an open pull request (of the 2 repositories it read)"
pass

# A list that fails, or that sees no repository at all (a token that reads
# none), is never "no merge request": it says so, with GitHub's own words.
fixture merger-list-fails
touch "$FIX/gh-fails"; ARGS=(--org tacplus-dev)
merger_vm
until_true "two lists" eval '(( $(grep -c "^gh api graphql" "$FIX/calls") >= 2 ))'
kill -TERM "$VM"; wait "$VM" || true; VM=""
o="$(cat "$FIX/vm.out")"
has "$o" "merger: the repositories of tacplus-dev with a merge request could not be read: GraphQL: API rate limit exceeded"
grep -q "no repository of" <<<"$o" && fail "a failed list read as no merge request"
pass
fixture merger-sees-none
: > "$FIX/repos"; ARGS=(--org tacplus-dev)
merger_vm
until_true "two lists" eval '(( $(grep -c "^gh api graphql" "$FIX/calls") >= 2 ))'
kill -TERM "$VM"; wait "$VM" || true; VM=""
o="$(cat "$FIX/vm.out")"
has "$o" "merger: the repositories of tacplus-dev with a merge request could not be read: its token sees no repository of tacplus-dev"
grep -q "no repository of tacplus-dev has" <<<"$o" && fail "an empty list read as no merge request"
pass

# An exit it did not choose (here its gate's clones' directory cannot be made)
# says so, with its exit and the command, as the merger's.
fixture merger-dies
ARGS=(--repo alpha)
merger_vm LOOPER_MERGER_DIR=/dev/null/merger
rc=0; wait "$VM" || rc=$?; VM=""
(( rc != 0 )) || fail "exited 0"
has "$(cat "$FIX/vm.out")" "merger: FATAL the merger exits $rc: mkdir -p"
pass

# Its settings are the deployment's to change; --repo passes only those named, with no search.
fixture merger-repo
ARGS=(--repo alpha)
merger_vm LOOPER_MERGER_KEY=tacplus-merger LOOPER_MERGER_APP_ID=7 LOOPER_MERGER_TRUSTED=x LOOPER_CHECK_LOGIN=y
until_true "two passes of alpha" eval '(( $(passes alpha) >= 2 ))'
grep -q "^gh " "$FIX/calls" && fail "searched with --repo"
has "$(cat "$FIX/calls")" "key=tacplus-merger app=7 trusted=x check=y"
kill -TERM "$VM"; wait "$VM" || true; VM=""
pass

# SIGTERM while a pass hangs: out at once, the pass with it.
fixture merger-sigterm
touch "$FIX/merger-hang-alpha"
ARGS=(--repo alpha)
merger_vm
until_true "the pass started" test -s "$FIX/merger-pid"
t0=$SECONDS; kill -TERM "$VM"; rc=0; wait "$VM" || rc=$?; VM=""
(( rc == 0 && SECONDS - t0 <= 5 )) || fail "exited $rc after $((SECONDS - t0))s"
until_true "the pass stopped" eval '! kill -0 "$(cat "$FIX/merger-pid")" 2>/dev/null'
pass

fixture merger-no-identity
touch "$FIX/no-token"; ARGS=(--repo alpha)
merger_vm
rc=0; wait "$VM" || rc=$?; VM=""
(( rc == 2 )) || fail "exited $rc with no token"
grep -q "^merger " "$FIX/calls" && fail "passed with no identity"
has "$(cat "$FIX/vm.out")" "merger: FATAL no merger token"
ARGS=(--repo alpha)
pass

# --- SIGTERM: the tree stopped within 25 seconds --------------------------------
# Report 1 checkpoints on SIGTERM (2 seconds) and exits; report 2 has
# children of its own, one in a session of its own and one under timeout (a
# process group of its own); report 3 ignores SIGTERM. The parent exits 0
# within 25 seconds of the signal, report 1's checkpoint made, and nothing of
# the tree is left.
# The lister runs as the parent's GitHub identity (the report app's token,
# kept by looper-token start; repo-looper mints none for --list), and a VM
# with no token stops at once, saying so.
fixture list-identity
printf '1\n' > "$FIX/ready"
vm
until_true "1 started" started 1
grep -q "^token report $FIX/cache/vm/gh\$" "$FIX/calls" || fail "no report token for the lister: $(cat "$FIX/calls")"
grep -q "^list gh=$FIX/cache/vm/gh issues=none$" "$FIX/calls" || fail "the lister has no GH_CONFIG_DIR: $(cat "$FIX/calls")"
kill_tree "$VM"; wait "$VM" 2>/dev/null || true; VM=""
pass
fixture list-identity-refused
touch "$FIX/no-token"
vm
until_true "the VM stops without a token" eval '! kill -0 "$VM" 2>/dev/null'
has "$(cat "$FIX/vm.out")" "no report token for the lister"
grep -q '^list' "$FIX/calls" 2>/dev/null && fail "it listed without a token: $(cat "$FIX/calls")"
VM=""
pass

fixture sigterm
printf '1\n2\n3\n' > "$FIX/ready"
cat > "$FIX/issue-1.sh" <<'EOF'
trap 'sleep 2; echo "checkpointed 1" >> "$FIX/checkpoints"; exit 0' TERM
sleep 1000 & wait
EOF
cat > "$FIX/issue-2.sh" <<'EOF'
setsid sleep 1001 & echo $! >> "$FIX/tree"
timeout 1000 sleep 1002 & echo $! >> "$FIX/tree"
bash -c 'sleep 1003 & echo $! >> "$FIX/tree"; wait' &
wait
EOF
cat > "$FIX/issue-3.sh" <<'EOF'
trap '' TERM
while :; do sleep 0.2; done
EOF
vm
until_true "1, 2 and 3 started" eval 'started 1 && started 2 && started 3 && [[ $(wc -l < "$FIX/tree" 2>/dev/null || echo 0) == 3 ]]'
sleep 0.5
t0=$(date +%s%N)
kill -TERM "$VM"; rc=0; wait "$VM" || rc=$?; VM=""
ms=$(( ($(date +%s%N) - t0) / 1000000 ))
(( rc == 0 )) || fail "exited $rc"
(( ms < 25000 )) || fail "exited ${ms}ms after SIGTERM, not within 25s"
(( ms >= 2000 )) || fail "exited ${ms}ms after SIGTERM: before report 1's checkpoint"
[[ "$(cat "$FIX/checkpoints" 2>/dev/null)" == "checkpointed 1" ]] || fail "report 1 did not checkpoint"
for p in $(cat "$FIX/tree") $(sed -n 's/^start [0-9]* \([0-9]*\) .*/\1/p' "$FIX/calls"); do
  ! kill -0 "$p" 2>/dev/null || fail "pid $p of the tree still runs ($(ps -o args= -p "$p"))"
done
out="$(cat "$FIX/vm.out")"
has "$out" "SIGTERM: stopping 3 report(s)"; has "$out" "killing what still runs 22s after SIGTERM: report(s) alpha#3"
pass

# --- idle exit ---------------------------------------------------------------------
# No ready issue and no report: exit 0 once the idle time is up. A report
# running is never idle: the parent waits for it to end, the list empty.
fixture idle
vm LOOPER_VM_IDLE_MINUTES=0
rc=0; wait "$VM" || rc=$?; VM=""
(( rc == 0 )) || fail "exited $rc"
has "$(cat "$FIX/vm.out")" "idle: no report running and no ready issue in alpha"
pass

fixture idle-not-while-working
echo 1 > "$FIX/ready"
vm LOOPER_VM_IDLE_MINUTES=0
until_true "1 started" started 1
: > "$FIX/ready"; sleep 2
kill -0 "$VM" 2>/dev/null || fail "exited with report 1 running"
touch "$FIX/end-1"
rc=0; wait "$VM" || rc=$?; VM=""
(( rc == 0 )) || fail "exited $rc"
has "$(cat "$FIX/vm.out")" "idle: no report running"
pass

# --- the cache: discarded when bad, never waited on ---------------------------------
# A cache with no stamp (another layout, half-written) is moved aside and
# emptied; a git store git cannot read is discarded on its own; a cache
# that cannot be written is left for a local one. The parent goes on at once.
fixture cache-bad
mkdir -p "$FIX/cache/junk" "$FIX/cache/git/alpha.git"; echo stale > "$FIX/cache/junk/x"
# The hub's home (looper#376) is never discarded: it holds Jody's sign-in.
mkdir -p "$FIX/cache/hub/home"; echo signed > "$FIX/cache/hub/home/sign-in"
vm LOOPER_VM_IDLE_MINUTES=0
rc=0; wait "$VM" || rc=$?; VM=""
(( rc == 0 )) || fail "exited $rc"
out="$(cat "$FIX/vm.out")"
has "$out" "the cache $FIX/cache/junk is discarded: no stamp"
[[ "$(cat "$FIX/cache/.looper-vm")" == "looper-vm cache 1" ]] || fail "no stamp"
[[ ! -e "$FIX/cache/junk" ]] || fail "junk kept"
[[ "$(cat "$FIX/cache/hub/home/sign-in")" == signed ]] || fail "the hub's sign-in was discarded"
for d in git work builds vm deps/go/mod deps/cargo/registry deps/npm; do [[ -d "$FIX/cache/$d" ]] || fail "no $d"; done
# Stamped now: a store git cannot read is discarded, the rest kept.
mkdir -p "$FIX/cache/git/alpha.git/objects"; echo kept > "$FIX/cache/work/kept"
vm LOOPER_VM_IDLE_MINUTES=0
wait "$VM" || fail "exited $?"; VM=""
has "$(cat "$FIX/vm.out")" "the cache $FIX/cache/git/alpha.git is discarded: git cannot read it"
[[ "$(cat "$FIX/cache/work/kept")" == kept ]] || fail "a good cache's work was not kept"
pass

fixture cache-unwritable
vm LOOPER_VM_IDLE_MINUTES=0 LOOPER_CACHE=/dev/null/cache LOOPER_VM_LOCAL_CACHE="$FIX/local"
wait "$VM" || fail "exited $?"; VM=""
has "$(cat "$FIX/vm.out")" "the cache /dev/null/cache cannot be written: a local one instead"
[[ -f "$FIX/local/.looper-vm" ]] || fail "no local cache"
pass

# --- local builds, two at once, sharing the cache -----------------------------------
# The stub docker runs the "container" here: its -e variables set, in its -w
# directory; every argument recorded, one run a line.
cat > "$TMP/bin/docker" <<'EOF'
#!/usr/bin/env bash
case "$1" in
  pull) echo "$* DOCKER_CONFIG=${DOCKER_CONFIG:-}" >> "$FIX/docker-pulls"; [[ ! -e "$FIX/mirror-down" || "$*" != *docker.pkg.dev* ]] ;;
  login) echo "$* DOCKER_CONFIG=${DOCKER_CONFIG:-} password=$(cat)" >> "$FIX/docker-logins"
    [[ -n "${DOCKER_CONFIG:-}" ]] && echo '{"auths":{"stub":{}}}' > "$DOCKER_CONFIG/config.json" ;;
  image) echo "PATH=/usr/bin"; echo "CARGO_HOME=/usr/local/cargo"; exit 0 ;;
  run)
    echo "$*" >> "$FIX/docker-runs"; shift
    vars=() wd="" detached=""
    while [[ "$1" == -* ]]; do
      case "$1" in -e) vars+=("$2") ;; -w) wd="$2" ;; -d) detached=1 ;; esac
      [[ "$1" == --rm || "$1" == -d || "$1" == --privileged ]] && { shift; continue; }
      shift 2
    done
    [[ -z "$detached" ]] || { echo "c0ffee"; exit 0; }   # the build's dockerd: up, unless dind-down
    shift   # the image
    cd "$wd" && exec env -i PATH="$PATH" HOME="$HOME" FIX="$FIX" "${vars[@]}" "$@" ;;
  exec) echo "$*" >> "$FIX/docker-execs"; [[ ! -e "$FIX/dind-down" ]] ;;
  logs) echo "dockerd: the stub's last words" ;;
  rm) echo "$*" >> "$FIX/docker-rms" ;;
esac
EOF
chmod +x "$TMP/bin/docker"
fixture build-shared
git init -q -b main "$FIX/clone"
printf 'build_image: ghcr.io/tacplus-dev/build:1.0.0@sha256:%s\n' "$(printf 'b%.0s' {1..64})" > "$FIX/clone/build.lock"
cat > "$FIX/clone/gates.yaml" <<'EOF'
full:
  run: 'echo "gates of $(git rev-parse --short HEAD) in $PWD; GOMODCACHE=$GOMODCACHE"; sleep 1; echo "$(cat state)" >> "$GOMODCACHE/seen"; [ "$(cat state)" = green ]'
EOF
echo green > "$FIX/clone/state"; git -C "$FIX/clone" add -A; git -C "$FIX/clone" commit -qm green; green="$(git -C "$FIX/clone" rev-parse HEAD)"
echo red > "$FIX/clone/state"; git -C "$FIX/clone" commit -qam red; red="$(git -C "$FIX/clone" rev-parse HEAD)"
lb() { # sha log
  env FIX="$FIX" PATH="$TMP/bin:$PATH" LOOPER_CACHE="$FIX/cache" "$ROOT/looper-vm" build --repo alpha --dir "$FIX/clone" --sha "$1" --log "$2"
}
mkdir -p "$FIX/cache"
lb "$green" "$FIX/green.log" & g=$!
lb "$red" "$FIX/red.log" & r=$!
grc=0; wait "$g" || grc=$?; rrc=0; wait "$r" || rrc=$?
(( grc == 0 )) || { cat "$FIX/green.log"; fail "the green build exited $grc"; }
(( rrc == 1 )) || { cat "$FIX/red.log"; fail "the red build exited $rrc"; }
gl="$(cat "$FIX/green.log")"; rl="$(cat "$FIX/red.log")"
has "$gl" "local build of alpha ${green:0:7}, the gates full, in ghcr.io/tacplus-dev/build:1.0.0@sha256:"
has "$gl" "gates of ${green:0:7} in $FIX/cache/builds/alpha-"; has "$gl" "verdict: success: the gates full passed"
has "$rl" "gates of ${red:0:7}"; has "$rl" "verdict: failure: fail: the gates full (gates.yaml) exited 1"
# One cache: both mounted it at its own path, with the same dependency caches.
[[ "$(sort -u "$FIX/cache/deps/go/mod/seen" | tr '\n' ' ')" == "green red " ]] || fail "the shared module cache saw: $(cat "$FIX/cache/deps/go/mod/seen" 2>/dev/null)"
(( $(grep -c -- "-v $FIX/cache:$FIX/cache .*-e GOMODCACHE=$FIX/cache/deps/go/mod" "$FIX/docker-runs") == 2 )) || fail "runs: $(cat "$FIX/docker-runs")"
(( $(grep -c -- "-v $FIX/cache/deps/cargo/registry:/usr/local/cargo/registry" "$FIX/docker-runs") == 2 )) || fail "cargo: $(cat "$FIX/docker-runs")"
# Each its own checkout, removed after.
[[ -z "$(ls -A "$FIX/cache/builds")" ]] || fail "builds left: $(ls "$FIX/cache/builds")"
# A commit that pins no image builds nothing.
git -C "$FIX/clone" rm -q build.lock; git -C "$FIX/clone" commit -qm unpinned
rc=0; lb "$(git -C "$FIX/clone" rev-parse HEAD)" "$FIX/none.log" || rc=$?
(( rc == 1 )) || fail "unpinned exited $rc"
has "$(cat "$FIX/none.log")" "verdict: failure: alpha pins no build image"
pass

# A cache at another path on the host (LOOPER_CACHE_HOST) is mounted from there.
fixture build-host-path
git init -q -b main "$FIX/clone"
printf 'build_image: ghcr.io/tacplus-dev/build:1.0.0@sha256:%s\n' "$(printf 'b%.0s' {1..64})" > "$FIX/clone/build.lock"
printf 'full:\n  run: "true"\n' > "$FIX/clone/gates.yaml"
git -C "$FIX/clone" add -A; git -C "$FIX/clone" commit -qm c
env FIX="$FIX" PATH="$TMP/bin:$PATH" LOOPER_CACHE="$FIX/cache" LOOPER_CACHE_HOST=/mnt/disks/cache "$ROOT/looper-vm" build --repo alpha \
  --dir "$FIX/clone" --sha "$(git -C "$FIX/clone" rev-parse HEAD)" --log "$FIX/b.log" || fail "exited $?: $(cat "$FIX/b.log")"
has "$(cat "$FIX/docker-runs")" "-v /mnt/disks/cache:$FIX/cache -v /mnt/disks/cache/deps/cargo/registry:/usr/local/cargo/registry"
# Its dockerd mounts the cache from there too.
grep -q -- "^run -d --privileged .* -v /mnt/disks/cache:$FIX/cache docker:" "$FIX/docker-runs" || fail "dockerd's mount: $(cat "$FIX/docker-runs")"
pass

# Go modules and Maven artifacts through the ci project's caches (looper#340,
# tacplus-dev/cloud#134): LOOPER_GOPROXY, LOOPER_MAVEN_MIRROR and
# LOOPER_PACKAGE_READER set, the reader's token minted with the VM's (the stub
# curl plays the metadata server, iamcredentials and the Maven cache: its calls
# in $FIX/curls, what it read on stdin in $FIX/curl-in) reaches the gates in a
# netrc for the Go cache's host and a settings.xml mirroring central, outside
# the checkout and removed with the build; GOPROXY falls back to
# proxy.golang.org and direct. The VM's token reaches no build, and no token is
# on a command line. A Maven cache that does not answer gets no mirror (Maven
# has no fallback); no token (no metadata, the mint refused, no reader): as
# today, said; a URL that is not Artifact Registry's is refused unasked; unset,
# nothing.
fixture build-packages
mkdir -p "$TMP/pbin"
cat > "$TMP/pbin/curl" <<'EOF'
#!/usr/bin/env bash
echo "$*" >> "$FIX/curls"
case "$*" in *" -K - "*) { cat; echo; } >> "$FIX/curl-in" ;; esac
case "$*" in
  *metadata.google.internal*)
    [[ ! -e "$FIX/no-metadata" ]] || exit 22
    echo '{"access_token":"ya29.vm","expires_in":3599,"token_type":"Bearer"}' ;;
  *iamcredentials.googleapis.com*)
    [[ ! -e "$FIX/mint-refused" ]] || { echo "curl: (22) The requested URL returned error: 403" >&2; exit 22; }
    echo '{"accessToken":"ya29.reader","expireTime":"2026-12-01T23:00:00Z"}' ;;
  *maven.pkg.dev*)
    [[ ! -e "$FIX/maven-down" ]] || { echo "curl: (28) Connection timed out after 10001 milliseconds" >&2; exit 28; } ;;
  *) exit 6 ;;
esac
EOF
chmod +x "$TMP/pbin/curl"
git init -q -b main "$FIX/clone"
printf 'build_image: ghcr.io/tacplus-dev/build:1.0.0@sha256:%s\n' "$(printf 'b%.0s' {1..64})" > "$FIX/clone/build.lock"
cat > "$FIX/clone/gates.yaml" <<'EOF'
full:
  run: 'echo "GOPROXY=${GOPROXY:-none} NETRC=${NETRC:-none} MAVEN_ARGS=${MAVEN_ARGS:-none}"; [ -z "$NETRC" ] || cat "$NETRC"; [ -z "$MAVEN_ARGS" ] || cat "${MAVEN_ARGS#--settings }"; git status --porcelain | sed "s/^/dirty: /"'
EOF
git -C "$FIX/clone" add -A; git -C "$FIX/clone" commit -qm c; c="$(git -C "$FIX/clone" rev-parse HEAD)"
GOP=https://us-central1-go.pkg.dev/tacplus-ci/go
MVN=https://us-central1-maven.pkg.dev/tacplus-ci/maven
READER=package-reader@tacplus-ci.iam.gserviceaccount.com
pb() { # log env...
  local l="$1"; shift
  rm -f "$FIX/curls" "$FIX/curl-in" "$FIX/docker-runs"
  env FIX="$FIX" PATH="$TMP/pbin:$TMP/bin:$PATH" LOOPER_CACHE="$FIX/cache" LOOPER_VM_DIND_IMAGE= "$@" \
    "$ROOT/looper-vm" build --repo alpha --dir "$FIX/clone" --sha "$c" --log "$l"
}
pb "$FIX/p.log" LOOPER_GOPROXY="$GOP" LOOPER_MAVEN_MIRROR="$MVN/" LOOPER_PACKAGE_READER="$READER" || fail "exited $?: $(cat "$FIX/p.log")"
l="$(cat "$FIX/p.log")"
has "$l" "Go modules through the cache $GOP, falling back to proxy.golang.org"
has "$l" "Maven artifacts through the cache $MVN"
b="$(sed -n 's|^GOPROXY=.* NETRC=\(.*\)/packages/netrc MAVEN_ARGS=.*$|\1|p' <<<"$l")"
[[ "$b" == "$FIX/cache/builds/alpha-"* ]] || fail "the gates' NETRC: $l"
has "$l" "GOPROXY=$GOP|https://proxy.golang.org,direct NETRC=$b/packages/netrc MAVEN_ARGS=--settings $b/packages/settings.xml"
has "$l" "machine us-central1-go.pkg.dev login oauth2accesstoken password ya29.reader"
has "$l" "<mirror><id>tacplus-maven</id><mirrorOf>central</mirrorOf><url>$MVN</url></mirror>"
has "$l" "<server><id>tacplus-maven</id><username>oauth2accesstoken</username><password>ya29.reader</password></server>"
! grep -q '^dirty: ' <<<"$l" || fail "the tree changed: $l"
has "$l" "verdict: success: the gates full passed"
curls="$(cat "$FIX/curls")"
has "$curls" "-H Metadata-Flavor: Google http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/token"
has "$curls" "https://iamcredentials.googleapis.com/v1/projects/-/serviceAccounts/$READER:generateAccessToken"
has "$curls" '{"scope":["https://www.googleapis.com/auth/cloud-platform"]}'
has "$curls" "--max-time 10 -K - $MVN/junit/junit/maven-metadata.xml"
has "$(cat "$FIX/curl-in")" 'header = "Authorization: Bearer ya29.vm"'
has "$(cat "$FIX/curl-in")" 'user = "oauth2accesstoken:ya29.reader"'
! grep -q ya29 <<<"$curls$(cat "$FIX/docker-runs")" || fail "a token on a command line: $curls $(cat "$FIX/docker-runs")"
! grep -q ya29.vm "$FIX/p.log" || fail "the VM's token reached the build: $l"
[[ -z "$(ls -A "$FIX/cache/builds")" ]] || fail "builds left: $(ls "$FIX/cache/builds")"
# The probe's timeout is LOOPER_PACKAGES_PROBE's.
pb "$FIX/p2.log" LOOPER_MAVEN_MIRROR="$MVN" LOOPER_PACKAGE_READER="$READER" LOOPER_PACKAGES_PROBE=3 || fail "exited $?"
has "$(cat "$FIX/curls")" "--max-time 3 -K - $MVN/"
has "$(cat "$FIX/p2.log")" "GOPROXY=none NETRC=none MAVEN_ARGS=--settings"
# The Maven cache not answering: no mirror, said; Go's still through its cache.
touch "$FIX/maven-down"
pb "$FIX/md.log" LOOPER_GOPROXY="$GOP" LOOPER_MAVEN_MIRROR="$MVN" LOOPER_PACKAGE_READER="$READER" || fail "exited $?: $(cat "$FIX/md.log")"
l="$(cat "$FIX/md.log")"
has "$l" "the Maven cache $MVN unreachable (curl: (28) Connection timed out after 10001 milliseconds): Maven artifacts from Maven Central"
has "$l" "GOPROXY=$GOP|https://proxy.golang.org,direct NETRC=$FIX/cache/builds/alpha-"; has "$l" "MAVEN_ARGS=none"
rm -f "$FIX/maven-down"
# No token: as today, said, for each reason.
for why in no-metadata mint-refused; do
  touch "$FIX/$why"
  pb "$FIX/$why.log" LOOPER_GOPROXY="$GOP" LOOPER_MAVEN_MIRROR="$MVN" LOOPER_PACKAGE_READER="$READER" || fail "$why: exited $?"
  has "$(cat "$FIX/$why.log")" "GOPROXY=none NETRC=none MAVEN_ARGS=none"
  has "$(cat "$FIX/$why.log")" "verdict: success"
  rm -f "$FIX/$why"
done
has "$(cat "$FIX/no-metadata.log")" "the package caches: no token from the metadata server: Go modules and Maven artifacts from the internet"
has "$(cat "$FIX/mint-refused.log")" "the package caches: $READER's token not minted (curl: (22) The requested URL returned error: 403): Go modules and Maven artifacts from the internet"
for r in "" "someone@example.com"; do
  pb "$FIX/r.log" LOOPER_GOPROXY="$GOP" LOOPER_PACKAGE_READER="$r" || fail "reader '$r': exited $?"
  has "$(cat "$FIX/r.log")" "the package caches: LOOPER_PACKAGE_READER '$r' is no service account: Go modules and Maven artifacts from the internet"
  has "$(cat "$FIX/r.log")" "GOPROXY=none NETRC=none MAVEN_ARGS=none"
  [[ ! -e "$FIX/curls" ]] || fail "a token asked for with reader '$r': $(cat "$FIX/curls")"
done
# A URL that is not Artifact Registry's: refused, its token never sent there.
pb "$FIX/bad.log" LOOPER_GOPROXY="https://proxy.example.com/go" LOOPER_MAVEN_MIRROR="http://us-central1-maven.pkg.dev/tacplus-ci/maven" \
  LOOPER_PACKAGE_READER="$READER" || fail "bad URLs: exited $?"
has "$(cat "$FIX/bad.log")" "LOOPER_GOPROXY https://proxy.example.com/go is not an Artifact Registry Go repository (https://…-go.pkg.dev/…): Go modules from the internet"
has "$(cat "$FIX/bad.log")" "LOOPER_MAVEN_MIRROR http://us-central1-maven.pkg.dev/tacplus-ci/maven is not an Artifact Registry Maven repository (https://…-maven.pkg.dev/…): Maven artifacts from Maven Central"
has "$(cat "$FIX/bad.log")" "GOPROXY=none NETRC=none MAVEN_ARGS=none"
[[ ! -e "$FIX/curls" ]] || fail "a token asked for with no cache to use: $(cat "$FIX/curls")"
# Unset: nothing asked, nothing said, as before.
pb "$FIX/unset.log" LOOPER_PACKAGE_READER="$READER" || fail "unset: exited $?"
[[ ! -e "$FIX/curls" ]] || fail "a token asked for with no cache: $(cat "$FIX/curls")"
! grep -q 'cache\b.*\(Go\|Maven\)\|package caches' "$FIX/unset.log" || fail "unset: $(cat "$FIX/unset.log")"
has "$(cat "$FIX/unset.log")" "GOPROXY=none NETRC=none MAVEN_ARGS=none"
[[ -z "$(ls -A "$FIX/cache/builds")" ]] || fail "builds left: $(ls "$FIX/cache/builds")"
pass

# A build's own container runtime (looper#267): a gate that builds and runs
# images (tacplus's images set) gets DOCKER_HOST, a dockerd of the build's own
# in a privileged sidecar (so --security-opt seccomp=unconfined and
# apparmor=unconfined are allowed), its socket and data root under the build's
# directory and the cache at its own path, as the gates see it; the sidecar is
# removed with the build. One that does not answer builds nothing, said;
# LOOPER_VM_DIND_IMAGE empty gives none.
fixture build-runtime
git init -q -b main "$FIX/clone"
printf 'build_image: ghcr.io/tacplus-dev/build:1.0.0@sha256:%s\n' "$(printf 'b%.0s' {1..64})" > "$FIX/clone/build.lock"
printf 'full:\n  run: '"'"'echo "DOCKER_HOST=${DOCKER_HOST:-none}"; touch "$FIX/gated"'"'"'\n' > "$FIX/clone/gates.yaml"
git -C "$FIX/clone" add -A; git -C "$FIX/clone" commit -qm c; c="$(git -C "$FIX/clone" rev-parse HEAD)"
rb() { # log env...
  local l="$1"; shift
  env FIX="$FIX" PATH="$TMP/bin:$PATH" LOOPER_CACHE="$FIX/cache" "$@" "$ROOT/looper-vm" build --repo alpha --dir "$FIX/clone" --sha "$c" --log "$l"
}
rb "$FIX/rt.log" || fail "exited $?: $(cat "$FIX/rt.log")"
l="$(cat "$FIX/rt.log")"; runs="$(cat "$FIX/docker-runs")"
b="$(sed -n 's|^DOCKER_HOST=unix://\(.*\)/docker/docker.sock$|\1|p' <<<"$l")"
[[ "$b" == "$FIX/cache/builds/alpha-"* ]] || fail "the gates' DOCKER_HOST: $l"
has "$l" "its own container runtime: dockerd in docker:29.10.1-dind@sha256:"
has "$l" "verdict: success: the gates full passed"
side="$(grep -- '^run -d ' "$FIX/docker-runs")" || fail "no dockerd started: $runs"
has "$side" "run -d --privileged --name looper-vm-alpha-${c:0:12}-"
has "$side" "-v $FIX/cache:$FIX/cache docker:29.10.1-dind@sha256:"
has "$side" "dockerd --host=unix://$b/docker/docker.sock --data-root $b/docker/root"
grep -q "^exec looper-vm-alpha-${c:0:12}-[0-9]*-docker docker --host unix://$b/docker/docker.sock version" "$FIX/docker-execs" || fail "not waited for: $(cat "$FIX/docker-execs")"
grep -q "^rm -f -v looper-vm-alpha-${c:0:12}-[0-9]*-docker$" "$FIX/docker-rms" || fail "the sidecar left: $(cat "$FIX/docker-rms" 2>/dev/null)"
[[ -z "$(ls -A "$FIX/cache/builds")" ]] || fail "builds left: $(ls "$FIX/cache/builds")"
# A dockerd that never answers: nothing built, said, the sidecar removed.
rm -f "$FIX/docker-rms" "$FIX/gated"; touch "$FIX/dind-down"
rc=0; rb "$FIX/down.log" LOOPER_VM_DIND_WAIT=2 || rc=$?
(( rc == 1 )) || fail "a runtime that never answers: exited $rc: $(cat "$FIX/down.log")"
has "$(cat "$FIX/down.log")" "verdict: failure: its container runtime (dockerd in docker:29.10.1-dind@sha256:"
has "$(cat "$FIX/down.log")" "did not answer within 2s: nothing built"
has "$(cat "$FIX/down.log")" "dockerd: the stub's last words"
[[ ! -e "$FIX/gated" ]] || fail "the gates ran with no runtime"
grep -q -- "-docker$" "$FIX/docker-rms" || fail "the dead sidecar left"
# LOOPER_VM_DIND_IMAGE empty: no runtime, as before.
rm -f "$FIX/dind-down" "$FIX/docker-runs"
rb "$FIX/none.log" LOOPER_VM_DIND_IMAGE= || fail "exited $?: $(cat "$FIX/none.log")"
has "$(cat "$FIX/none.log")" "DOCKER_HOST=none"
! grep -q -- '^run -d ' "$FIX/docker-runs" || fail "a dockerd with LOOPER_VM_DIND_IMAGE empty"
pass

# Through the ghcr.io cache (looper#307, cloud#134): LOOPER_GHCR_MIRROR set,
# the build image and the build's dockerd, when on ghcr.io, are pulled and run
# as $LOOPER_GHCR_MIRROR/<the rest>, the same digest, its log saying so; the
# cache's credential is the VM's token from the metadata server, logged in to
# the cache's host alone in a Docker configuration of the build's own, outside
# the cache (never in the build container), removed after. The gates still see
# the pin as BUILD_IMAGE. A cache that refuses the pull, or no token: ghcr.io's
# own, said. Unset: nothing changes, no token asked for. An image not on
# ghcr.io (docker:dind) is not rewritten.
fixture build-mirror
mkdir -p "$TMP/mbin"
cat > "$TMP/mbin/curl" <<'EOF'
#!/usr/bin/env bash
echo "$*" >> "$FIX/curls"
[[ ! -e "$FIX/no-metadata" ]] || exit 22
echo '{"access_token":"ya29.stub","expires_in":3599,"token_type":"Bearer"}'
EOF
chmod +x "$TMP/mbin/curl"
git init -q -b main "$FIX/clone"
pin="ghcr.io/tacplus-dev/build:1.0.0@sha256:$(printf 'b%.0s' {1..64})"
mirror=us-central1-docker.pkg.dev/tacplus-ci/ghcr
echo "build_image: $pin" > "$FIX/clone/build.lock"
printf 'full:\n  run: '"'"'echo "BUILD_IMAGE=$BUILD_IMAGE DOCKER_CONFIG=${DOCKER_CONFIG:-none}"'"'"'\n' > "$FIX/clone/gates.yaml"
git -C "$FIX/clone" add -A; git -C "$FIX/clone" commit -qm c; c="$(git -C "$FIX/clone" rev-parse HEAD)"
mb() { # log env...
  local l="$1"; shift
  rm -f "$FIX/docker-runs" "$FIX/docker-pulls" "$FIX/docker-logins" "$FIX/curls"
  env FIX="$FIX" PATH="$TMP/mbin:$TMP/bin:$PATH" LOOPER_CACHE="$FIX/cache" TMPDIR="$FIX/tmp" "$@" \
    "$ROOT/looper-vm" build --repo alpha --dir "$FIX/clone" --sha "$c" --log "$l"
}
mkdir -p "$FIX/tmp"
mb "$FIX/m.log" LOOPER_GHCR_MIRROR="$mirror/" LOOPER_VM_DIND_IMAGE="ghcr.io/tacplus-dev/dind:1@sha256:$(printf 'd%.0s' {1..64})" ||
  fail "exited $?: $(cat "$FIX/m.log")"
l="$(cat "$FIX/m.log")"
has "$l" "its build image through the ghcr.io cache: $mirror/tacplus-dev/build:1.0.0@sha256:"
has "$l" "BUILD_IMAGE=$pin DOCKER_CONFIG=none"
has "$l" "verdict: success: the gates full passed"
has "$(cat "$FIX/curls")" "-H Metadata-Flavor: Google http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/token"
login="$(cat "$FIX/docker-logins")"
has "$login" "login -u oauth2accesstoken --password-stdin https://us-central1-docker.pkg.dev DOCKER_CONFIG=$FIX/tmp/"
has "$login" "password=ya29.stub"
pulls="$(cat "$FIX/docker-pulls")"
has "$pulls" "pull -q $mirror/tacplus-dev/build:1.0.0@sha256:"
has "$pulls" "pull -q $mirror/tacplus-dev/dind:1@sha256:"
! grep -q 'pull -q ghcr.io/' <<<"$pulls" || fail "pulled from ghcr.io: $pulls"
grep -q -- "^run --rm .* $mirror/tacplus-dev/build:1.0.0@sha256:b* bash " "$FIX/docker-runs" || fail "the gates ran in: $(cat "$FIX/docker-runs")"
grep -q -- "^run -d --privileged .* $mirror/tacplus-dev/dind:1@sha256:d* dockerd " "$FIX/docker-runs" || fail "dockerd ran in: $(cat "$FIX/docker-runs")"
! grep -q 'ya29\|DOCKER_CONFIG' "$FIX/docker-runs" || fail "the credential reached a container: $(cat "$FIX/docker-runs")"
! grep -rq ya29 "$FIX/cache" || fail "the credential is in the cache"
[[ -z "$(ls -A "$FIX/tmp")" ]] || fail "the build's Docker configuration left: $(ls "$FIX/tmp")"
# Docker Hub's docker:dind (the default) is not rewritten: it crosses the NAT still.
mb "$FIX/hub.log" LOOPER_GHCR_MIRROR="$mirror" || fail "exited $?: $(cat "$FIX/hub.log")"
has "$(cat "$FIX/docker-pulls")" "pull -q docker:29.10.1-dind@sha256:"
has "$(cat "$FIX/docker-pulls")" "pull -q $mirror/tacplus-dev/build:1.0.0@sha256:"
# The cache refuses the pull: ghcr.io's own, said.
touch "$FIX/mirror-down"
mb "$FIX/down.log" LOOPER_GHCR_MIRROR="$mirror" LOOPER_VM_DIND_IMAGE= || fail "exited $?: $(cat "$FIX/down.log")"
has "$(cat "$FIX/down.log")" "the ghcr.io cache did not give $mirror/tacplus-dev/build:1.0.0@sha256:"
has "$(cat "$FIX/docker-pulls")" "pull -q $pin DOCKER_CONFIG="
grep -q -- "^run --rm .* $pin bash " "$FIX/docker-runs" || fail "the gates ran in: $(cat "$FIX/docker-runs")"
rm -f "$FIX/mirror-down"
# No token from the metadata server: ghcr.io's own, said, no login.
touch "$FIX/no-metadata"
mb "$FIX/nometa.log" LOOPER_GHCR_MIRROR="$mirror" LOOPER_VM_DIND_IMAGE= || fail "exited $?: $(cat "$FIX/nometa.log")"
has "$(cat "$FIX/nometa.log")" "the ghcr.io cache: no token from the metadata server for us-central1-docker.pkg.dev"
[[ ! -e "$FIX/docker-logins" ]] || fail "logged in with no token: $(cat "$FIX/docker-logins")"
grep -q -- "^run --rm .* $pin bash " "$FIX/docker-runs" || fail "the gates ran in: $(cat "$FIX/docker-runs")"
rm -f "$FIX/no-metadata"
# Unset: as before, no token asked for.
mb "$FIX/unset.log" || fail "exited $?: $(cat "$FIX/unset.log")"
[[ ! -e "$FIX/curls" && ! -e "$FIX/docker-logins" ]] || fail "a token asked for with no mirror"
! grep -q 'ghcr.io cache' "$FIX/unset.log" || fail "unset: $(cat "$FIX/unset.log")"
has "$(cat "$FIX/docker-pulls")" "pull -q $pin DOCKER_CONFIG="
grep -q -- "^run --rm .* $pin bash " "$FIX/docker-runs" || fail "the gates ran in: $(cat "$FIX/docker-runs")"
pass

# A ghcr.io image named through another project's Artifact Registry cache of
# ghcr.io (cloud's build.lock: us-central1-docker.pkg.dev/tacplus-dev/ghcr/…,
# cloud 5874b6b) is that ghcr.io image, the same digest: pulled through this
# VM's own cache, said, never from the other project's (its credential is not
# this VM's); ghcr.io's own when the cache does not give it; from ghcr.io with
# no cache set. The gates still see the pin as written. An image on another
# host, or in a pkg.dev repository not named ghcr, is not rewritten.
fixture build-other-cache
mkdir -p "$FIX/tmp"
other="us-central1-docker.pkg.dev/tacplus-dev/ghcr/tacplus-dev/build@sha256:$(printf 'b%.0s' {1..64})"
git init -q -b main "$FIX/clone"
echo "build_image: $other" > "$FIX/clone/build.lock"
printf 'full:\n  run: '"'"'echo "BUILD_IMAGE=$BUILD_IMAGE DOCKER_CONFIG=${DOCKER_CONFIG:-none}"'"'"'\n' > "$FIX/clone/gates.yaml"
git -C "$FIX/clone" add -A; git -C "$FIX/clone" commit -qm other; c="$(git -C "$FIX/clone" rev-parse HEAD)"
mb "$FIX/other.log" LOOPER_GHCR_MIRROR="$mirror" LOOPER_VM_DIND_IMAGE= || fail "exited $?: $(cat "$FIX/other.log")"
l="$(cat "$FIX/other.log")"
has "$l" "its build image $other is ghcr.io/tacplus-dev/build@sha256:"
has "$l" "its build image through the ghcr.io cache: $mirror/tacplus-dev/build@sha256:"
has "$l" "BUILD_IMAGE=$other DOCKER_CONFIG=none"
has "$l" "verdict: success: the gates full passed"
pulls="$(cat "$FIX/docker-pulls")"
has "$pulls" "pull -q $mirror/tacplus-dev/build@sha256:"
! grep -q 'pull -q us-central1-docker.pkg.dev/tacplus-dev/' <<<"$pulls" || fail "pulled from the other project's cache: $pulls"
grep -q -- "^run --rm .* $mirror/tacplus-dev/build@sha256:b* bash " "$FIX/docker-runs" || fail "the gates ran in: $(cat "$FIX/docker-runs")"
touch "$FIX/mirror-down"
mb "$FIX/other-down.log" LOOPER_GHCR_MIRROR="$mirror" LOOPER_VM_DIND_IMAGE= || fail "exited $?: $(cat "$FIX/other-down.log")"
has "$(cat "$FIX/other-down.log")" "the ghcr.io cache did not give $mirror/tacplus-dev/build@sha256:"
has "$(cat "$FIX/docker-pulls")" "pull -q ghcr.io/tacplus-dev/build@sha256:"
grep -q -- "^run --rm .* ghcr.io/tacplus-dev/build@sha256:b* bash " "$FIX/docker-runs" || fail "the gates ran in: $(cat "$FIX/docker-runs")"
rm -f "$FIX/mirror-down"
mb "$FIX/other-unset.log" LOOPER_VM_DIND_IMAGE= || fail "exited $?: $(cat "$FIX/other-unset.log")"
has "$(cat "$FIX/docker-pulls")" "pull -q ghcr.io/tacplus-dev/build@sha256:"
grep -q -- "^run --rm .* ghcr.io/tacplus-dev/build@sha256:b* bash " "$FIX/docker-runs" || fail "the gates ran in: $(cat "$FIX/docker-runs")"
# Not a ghcr.io cache's path: as written.
notghcr="us-central1-docker.pkg.dev/tacplus-dev/images/tacplus-dev/build@sha256:$(printf 'b%.0s' {1..64})"
sed -i "s|^build_image: .*|build_image: $notghcr|" "$FIX/clone/build.lock"
git -C "$FIX/clone" commit -qam notghcr; c="$(git -C "$FIX/clone" rev-parse HEAD)"
mb "$FIX/notghcr.log" LOOPER_GHCR_MIRROR="$mirror" LOOPER_VM_DIND_IMAGE= || fail "exited $?: $(cat "$FIX/notghcr.log")"
has "$(cat "$FIX/docker-pulls")" "pull -q $notghcr DOCKER_CONFIG="
! grep -q 'is ghcr.io' "$FIX/notghcr.log" || fail "rewritten: $(cat "$FIX/notghcr.log")"
pass

# --- build slots (looper#248) --------------------------------------------------------
# LOOPER_VM_BUILDS=2 and three builds at once: two run, the third waits and
# says so in its log, first come first served; the parent's pass logs the
# builds running and waiting and the longest wait, and names the one that
# waits. Once one ends the third takes its slot, saying how long it waited.
# The parent's log has, for each build (looper#280), when it took its slot
# (how long it waited) and when it ended (how long it ran, its verdict), and
# the day's line: how many, the longest wait, the busiest hour.
fixture build-slots
git init -q -b main "$FIX/clone"
printf 'build_image: ghcr.io/tacplus-dev/build:1.0.0@sha256:%s\n' "$(printf 'b%.0s' {1..64})" > "$FIX/clone/build.lock"
cat > "$FIX/clone/gates.yaml" <<'EOF'
full:
  run: 'n=$(cat n); echo "gates of $n"; touch "$FIX/ran-$n"; until [ -e "$FIX/release-$n" ]; do sleep 0.1; done; [ ! -e "$FIX/red-$n" ]'
EOF
for n in 1 2 3; do echo "$n" > "$FIX/clone/n"; git -C "$FIX/clone" add -A; git -C "$FIX/clone" commit -qm "$n"; sha[n]="$(git -C "$FIX/clone" rev-parse HEAD)"; done
SLOTS=(LOOPER_VM_BUILDS=2)
vm PATH="$TMP/bin:$PATH" "${SLOTS[@]}"
until_true "the parent's cache" test -f "$FIX/cache/.looper-vm"
slot_build() { # n
  env FIX="$FIX" PATH="$TMP/bin:$PATH" LOOPER_CACHE="$FIX/cache" "${SLOTS[@]}" "$ROOT/looper-vm" build --repo alpha --issue "$1" \
    --dir "$FIX/clone" --sha "${sha[$1]}" --log "$FIX/b$1.log"
}
slot_build 1 & b1=$!
until_true "build 1 runs" test -e "$FIX/ran-1"
slot_build 2 & b2=$!
until_true "build 2 runs" test -e "$FIX/ran-2"
slot_build 3 & b3=$!
until_true "build 3 waits" grep -qs "waiting for a build slot" "$FIX/b3.log"
sleep 1.5
[[ ! -e "$FIX/ran-3" ]] || fail "build 3 ran beside 1 and 2"
has "$(cat "$FIX/b3.log")" "waiting for a build slot: all 2 of this looper VM's (LOOPER_VM_BUILDS) are taken: alpha#1 ${sha[1]:0:7}, alpha#2 ${sha[2]:0:7}"
until_true "the parent counts it" grep -q "builds: 2 running, 1 waiting (the longest for [1-9][0-9]*s), of 2 slots" "$FIX/vm.out"
has "$(cat "$FIX/vm.out")" "alpha#3: its local build of ${sha[3]:0:7} waits for a build slot (2 of 2 run)"
until_true "the parent logs 1's slot" grep -q "alpha#1: its local build of ${sha[1]:0:7} has a build slot after 0s waiting$" "$FIX/vm.out"
touch "$FIX/red-2" "$FIX/release-2"; rc=0; wait "$b2" || rc=$?
(( rc == 1 )) || fail "build 2 exited $rc"
until_true "build 3 takes 2's slot" test -e "$FIX/ran-3"
grep -q "^took build slot [12] of 2 after [1-9][0-9]*s waiting" "$FIX/b3.log" || fail "build 3: $(cat "$FIX/b3.log")"
until_true "the parent logs 2's end" grep -q "alpha#2: its local build of ${sha[2]:0:7} ended: failure, after [1-9][0-9]*s running (0s waiting)$" "$FIX/vm.out"
until_true "the parent logs 3's slot" grep -q "alpha#3: its local build of ${sha[3]:0:7} has a build slot after [1-9][0-9]*s waiting$" "$FIX/vm.out"
grep -q "^build slot 1 of 2 (LOOPER_VM_BUILDS)" "$FIX/b1.log" || fail "build 1: $(cat "$FIX/b1.log")"
until_true "the parent sees it" grep -q "builds: 2 running, 0 waiting, of 2 slots" "$FIX/vm.out"
touch "$FIX/release-1" "$FIX/release-3"; wait "$b1" || fail "build 1 exited $?"; wait "$b3" || fail "build 3 exited $?"
has "$(cat "$FIX/b3.log")" "verdict: success: the gates full passed"
until_true "the parent logs 3's end" grep -q "alpha#3: its local build of ${sha[3]:0:7} ended: success, after [0-9]*s running ([1-9][0-9]*s waiting)$" "$FIX/vm.out"
until_true "the parent logs 1's end" grep -q "alpha#1: its local build of ${sha[1]:0:7} ended: success, after [1-9][0-9]*s running (0s waiting)$" "$FIX/vm.out"
until_true "the parent sees none" grep -q "builds: 0 running, 0 waiting, of 2 slots" "$FIX/vm.out"
until_true "no markers left" eval '[[ -z "$(ls "$FIX/cache/vm/slots" | grep -v "^slot-")" ]]'
# A build killed outright leaves its marker: no slot is held by it (its lock
# went with it), and the parent drops the marker, saying it ended with no verdict.
slot_build 1 & b1=$!
until_true "build 1 runs again" eval '[[ -n "$(ls "$FIX/cache/vm/slots" | grep "^run-")" ]]'
until_true "the parent sees it run" eval '(( $(grep -c "alpha#1: its local build of ${sha[1]:0:7} has a build slot" "$FIX/vm.out") == 2 ))'
kill_tree "$b1"; wait "$b1" 2>/dev/null || true
until_true "the dead build's marker dropped" eval '[[ -z "$(ls "$FIX/cache/vm/slots" | grep -v "^slot-")" ]]'
until_true "the parent logs its end" grep -q "alpha#1: its local build of ${sha[1]:0:7} ended: no verdict (gone, killed outright), after [0-9]*s running (0s waiting)$" "$FIX/vm.out"
# On SIGTERM the parent logs the day's line so far: 4 builds, 3's the longest wait.
kill -TERM "$VM"; wait "$VM" 2>/dev/null || true; VM=""
grep -q "local builds of [0-9-]* (so far): [1-4] ended, the longest wait [1-9][0-9]*s (alpha#3 ${sha[3]:0:7}), the busiest hour [0-2][0-9]:00Z ([1-4] took their slot in it)$" "$FIX/vm.out" || fail "no day's line"
# One waiting build an issue: issue 2's newer request takes the place of its
# build that still waits (which ends, saying why) and keeps its place in the
# queue, ahead of issue 3's that came later.
rm -f "$FIX"/release-* "$FIX"/ran-*
SLOTS=(LOOPER_VM_BUILDS=1)
slot_build 1 & b1=$!
until_true "build 1 runs alone" test -e "$FIX/ran-1"
slot_build 2 & b2=$!
until_true "issue 2's build waits" grep -qs "waiting for a build slot" "$FIX/b2.log"
sleep 1.1
slot_build 3 & b3=$!
until_true "issue 3's build waits" grep -qs "waiting for a build slot" "$FIX/b3.log"
sleep 1.1
env FIX="$FIX" PATH="$TMP/bin:$PATH" LOOPER_CACHE="$FIX/cache" "${SLOTS[@]}" "$ROOT/looper-vm" build --repo alpha --issue 2 \
  --dir "$FIX/clone" --sha "${sha[3]}" --log "$FIX/b4.log" & b4=$!
rc=0; wait "$b2" || rc=$?
(( rc == 143 )) || fail "issue 2's older build exited $rc: $(cat "$FIX/b2.log")"
has "$(cat "$FIX/b2.log")" "verdict: failure: ended before its gates ran"
until_true "the newer one says whose place it took" grep -qs "took the place of alpha#2's waiting build of ${sha[2]:0:7}" "$FIX/b4.log"
[[ "$(ls "$FIX/cache/vm/slots" | grep -c '^wait-')" == 2 ]] || fail "waiting: $(ls "$FIX/cache/vm/slots")"
touch "$FIX/release-1"; wait "$b1" || fail "build 1 exited $?"
until_true "issue 2's newer build has the slot" grep -qs "^took build slot 1 of 1 after" "$FIX/b4.log"
sleep 1.5
! grep -qs "^took build slot" "$FIX/b3.log" || fail "issue 3's build ran ahead of issue 2's place: $(cat "$FIX/b3.log")"
touch "$FIX/release-3"; wait "$b4" || fail "issue 2's newer build exited $?"; wait "$b3" || fail "build 3 exited $?"
# With no parent to read them, each ended build's line stays (ended-PID).
[[ -z "$(ls "$FIX/cache/vm/slots" | grep -v '^slot-\|^ended-')" ]] || fail "markers left: $(ls "$FIX/cache/vm/slots")"
# A check's builds queue by when they were queued (--queued, the time of its
# main's oldest unchecked merge: looper#348), the oldest first, whatever asked
# first, and each says in its log how many repositories are ahead of it, again
# whenever that changes: what the check posts, and the merger's held line names.
rm -f "$FIX"/release-* "$FIX"/ran-* "$FIX"/red-*
qb() { # n repo queued
  env FIX="$FIX" PATH="$TMP/bin:$PATH" LOOPER_CACHE="$FIX/cache" "${SLOTS[@]}" "$ROOT/looper-vm" build --repo "$2" --queued "$3" \
    --dir "$FIX/clone" --sha "${sha[$1]}" --log "$FIX/q$1.log"
}
now=$(date +%s)
qb 1 alpha "$now" & b1=$!
until_true "alpha's build runs alone" test -e "$FIX/ran-1"
qb 2 beta $(( now - 100 )) & b2=$!
until_true "beta's build waits" grep -qs "^in the queue: 1 repository ahead of it (alpha)" "$FIX/q2.log"
qb 3 gamma $(( now - 500 )) & b3=$!
until_true "gamma's build waits" grep -qs "^in the queue: 1 repository ahead of it (alpha)" "$FIX/q3.log"
until_true "beta's says gamma went ahead of it" grep -qs "^in the queue: 2 repositories ahead of it (alpha, gamma)" "$FIX/q2.log"
touch "$FIX/release-1"; wait "$b1" || fail "alpha's build exited $?"
until_true "gamma's, queued first, has the slot" grep -qs "^took build slot 1 of 1 after" "$FIX/q3.log"
! grep -qs "^took build slot" "$FIX/q2.log" || fail "beta's build ran ahead of gamma's: $(cat "$FIX/q2.log")"
until_true "beta's says one is ahead of it" grep -qs "^in the queue: 1 repository ahead of it (gamma)" "$FIX/q2.log"
touch "$FIX/release-3" "$FIX/release-2"; wait "$b3" || fail "gamma's build exited $?"; wait "$b2" || fail "beta's build exited $?"
rc=0; env FIX="$FIX" LOOPER_CACHE="$FIX/cache" "$ROOT/looper-vm" build --repo alpha --queued soon --dir "$FIX/clone" --sha "${sha[1]}" --log "$FIX/qx.log" 2>/dev/null || rc=$?
(( rc == 2 )) || fail "--queued soon: exited $rc"
# A limit that is not a number stops the parent at once.
vm LOOPER_VM_BUILDS=x
rc=0; wait "$VM" || rc=$?; VM=""
(( rc == 2 )) || fail "LOOPER_VM_BUILDS=x: exited $rc"
has "$(cat "$FIX/vm.out")" "LOOPER_VM_BUILDS 'x' is not a number of builds"
pass

# --- crates through the crates.io proxy (looper#310, tacplus-dev/cloud#136) ---------
# LOOPER_CRATES_MIRROR set and its config.json answering (the stub curl, its
# calls in $FIX/curls): the build's Cargo configuration, .cargo/config.toml above
# the checkout, replaces crates-io with it, the log says so, the tree untouched.
# Not answering: none written, the line logged, the build as today. A URL not a
# Cloud Run sparse index: never probed, the same. Unset: no probe, nothing.
cat > "$TMP/bin/curl" <<'EOF'
#!/usr/bin/env bash
echo "$*" >> "$FIX/curls"
[[ ! -e "$FIX/proxy-down" ]] || { echo "curl: (28) Connection timed out after 10001 milliseconds" >&2; exit 28; }
[[ ! -e "$FIX/proxy-html" ]] || { echo "<html>sign in</html>"; exit 0; }
echo '{"dl":"https://crates-1.us-central1.run.app/api/v1/crates","api":"https://crates.io"}'
EOF
chmod +x "$TMP/bin/curl"
fixture build-crates
git init -q -b main "$FIX/clone"
printf 'build_image: ghcr.io/tacplus-dev/build:1.0.0@sha256:%s\n' "$(printf 'b%.0s' {1..64})" > "$FIX/clone/build.lock"
printf 'full:\n  run: '"'"'cat ../.cargo/config.toml 2>/dev/null || echo "no cargo config"; git status --porcelain | sed "s/^/dirty: /"'"'"'\n' > "$FIX/clone/gates.yaml"
git -C "$FIX/clone" add -A; git -C "$FIX/clone" commit -qm c; c="$(git -C "$FIX/clone" rev-parse HEAD)"
MIRROR="sparse+https://crates-123456.us-central1.run.app/index/"
cb() { # log env...
  local l="$1"; shift
  env FIX="$FIX" PATH="$TMP/bin:$PATH" LOOPER_CACHE="$FIX/cache" LOOPER_VM_DIND_IMAGE= "$@" "$ROOT/looper-vm" build --repo alpha --dir "$FIX/clone" --sha "$c" --log "$l"
}
cb "$FIX/up.log" LOOPER_CRATES_MIRROR="$MIRROR" || fail "exited $?: $(cat "$FIX/up.log")"
l="$(cat "$FIX/up.log")"
has "$l" "crates through the proxy $MIRROR"
has "$l" '[source.crates-io]'; has "$l" 'replace-with = "tacplus-crates"'
has "$l" '[source.tacplus-crates]'; has "$l" "registry = \"$MIRROR\""
grep -q '^dirty: ' <<<"$l" && fail "the tree changed: $l"
has "$l" "verdict: success"
[[ "$(cat "$FIX/curls")" == "-fsS --max-time 10 https://crates-123456.us-central1.run.app/index/config.json" ]] || fail "the probe: $(cat "$FIX/curls")"
# Its timeout is LOOPER_CRATES_PROBE's.
: > "$FIX/curls"; cb "$FIX/up2.log" LOOPER_CRATES_MIRROR="$MIRROR" LOOPER_CRATES_PROBE=3 || fail "exited $?"
has "$(cat "$FIX/curls")" "--max-time 3 "
# Not answering: no replacement, one line, crates from crates.io.
: > "$FIX/curls"; touch "$FIX/proxy-down"
cb "$FIX/down.log" LOOPER_CRATES_MIRROR="$MIRROR" || fail "proxy down: exited $?: $(cat "$FIX/down.log")"
l="$(cat "$FIX/down.log")"
has "$l" "crates.io proxy $MIRROR unreachable (curl: (28) Connection timed out after 10001 milliseconds): crates from crates.io"
has "$l" "no cargo config"; has "$l" "verdict: success"
grep -q "crates through the proxy" <<<"$l" && fail "the proxy named while down: $l"
# A 200 that is not a registry's config.json (a sign-in page): the same.
rm -f "$FIX/proxy-down"; touch "$FIX/proxy-html"
cb "$FIX/html.log" LOOPER_CRATES_MIRROR="$MIRROR" || fail "proxy html: exited $?"
has "$(cat "$FIX/html.log")" "crates.io proxy $MIRROR unreachable (its config.json is no registry's): crates from crates.io"
has "$(cat "$FIX/html.log")" "no cargo config"
rm -f "$FIX/proxy-html"
# Not a Cloud Run sparse index: never probed.
: > "$FIX/curls"
for u in "https://crates-1.us-central1.run.app/index/" "sparse+https://evil.example.com/index/" "sparse+http://crates-1.us-central1.run.app/index/"; do
  cb "$FIX/bad.log" LOOPER_CRATES_MIRROR="$u" || fail "$u: exited $?"
  has "$(cat "$FIX/bad.log")" "crates.io proxy $u unreachable (not a Cloud Run sparse index, sparse+https://….run.app/index/): crates from crates.io"
  has "$(cat "$FIX/bad.log")" "no cargo config"
done
[[ ! -s "$FIX/curls" ]] || fail "probed a URL it refuses: $(cat "$FIX/curls")"
# Unset: no probe, no line, no config.
cb "$FIX/unset.log" || fail "unset: exited $?"
[[ ! -s "$FIX/curls" ]] || fail "probed with LOOPER_CRATES_MIRROR unset: $(cat "$FIX/curls")"
grep -q "crates.io proxy\|crates through" "$FIX/unset.log" && fail "unset: $(cat "$FIX/unset.log")"
has "$(cat "$FIX/unset.log")" "no cargo config"
[[ -z "$(ls -A "$FIX/cache/builds")" ]] || fail "builds left: $(ls "$FIX/cache/builds")"
pass

# --- a rolling check machine (looper#249) ------------------------------------------
# `looper-vm check --org`: a looper-check per repository of the org (gh repo
# list), less --except's, each with this machine's cache and builds, as the
# check's app, until it is idle (--until-idle); one that ends started again
# while another still checks; SIGTERM stops them all at once. Once every check
# ended idle the machine's ends, exit 0: it sizes itself to 0 (cloud#111).
cat > "$TMP/bin/looper-check" <<'EOF'
#!/usr/bin/env bash
echo "check $* vm=${LOOPER_VM:+set} dir=$LOOPER_CHECK_DIR build=$LOOPER_CHECK_BUILD gh=${GH_CONFIG_DIR:-none} builds=${LOOPER_VM_BUILDS:-}" >> "$FIX/calls"
[[ "$3" == --until-idle ]] || { echo "stub looper-check: not --until-idle: $*" >&2; exit 3; }
[[ ! -e "$FIX/check-idle" ]] || exit 0
[[ ! -e "$FIX/check-exit-$2" ]] || { rm -f "$FIX/check-exit-$2"; exit 0; }
sleep 1000 & wait
EOF
cat > "$TMP/bin/gh" <<'EOF'
#!/usr/bin/env bash
[[ "$1 $2" == "repo list" ]] || exit 1
echo "gh $*" >> "$FIX/calls"
cat "$FIX/org"
EOF
chmod +x "$TMP/bin/looper-check" "$TMP/bin/gh"
fixture check-machine
printf 'tacplus\nlooper\ncloud\n' > "$FIX/org"; touch "$FIX/check-exit-cloud"
ARGS=(check --org tacplus-dev --except tacplus)
vm PATH="$TMP/bin:$PATH" LOOPER_VM_LOOPER_CHECK="$TMP/bin/looper-check" LOOPER_VM_CHECK_RESTART=1
until_true "looper and cloud checked, cloud again after it ended" eval '(( $(grep -c "^check --repo cloud " "$FIX/calls") >= 2 )) && grep -q "^check --repo looper " "$FIX/calls"'
grep -q '^check --repo tacplus ' "$FIX/calls" && fail "tacplus, on its own machine, was checked"
has "$(cat "$FIX/calls")" "gh repo list tacplus-dev --no-archived"
has "$(cat "$FIX/calls")" "token check $FIX/cache/vm/gh"
has "$(cat "$FIX/calls")" "check --repo looper --until-idle vm=set dir=$FIX/cache/check build=$ROOT/looper-vm build gh=$FIX/cache/vm/gh"
# Its builds are the machine's whole load (looper#348: one slot of a quarter of
# its CPUs held the org's checks one behind the other at a third of its CPU):
# three quarters of its CPUs at once, at least 2, unless LOOPER_VM_BUILDS says.
want=$(( $(nproc) * 3 / 4 )); (( want >= 2 )) || want=2
has "$(cat "$FIX/calls")" "check --repo looper --until-idle vm=set dir=$FIX/cache/check build=$ROOT/looper-vm build gh=$FIX/cache/vm/gh builds=$want"
has "$(cat "$FIX/vm.out")" "cache $FIX/cache, $want local build(s) at once"
has "$(cat "$FIX/vm.out")" "cloud: its check ended (exit 0): started again in 1s"
grep -q "nothing to check" "$FIX/vm.out" && fail "the machine ended while looper's check ran"
(( $(grep -c '^check --repo looper ' "$FIX/calls") == 1 )) || fail "looper's check started twice"
t0=$(date +%s); kill -TERM "$VM"; rc=0; wait "$VM" || rc=$?; VM=""
(( rc == 0 && $(date +%s) - t0 < 25 )) || fail "SIGTERM: exit $rc after $(( $(date +%s) - t0 ))s"
sleep 0.5; ! pgrep -f "$TMP/bin/looper-check" >/dev/null || fail "a check outlived the machine's SIGTERM"
pass

# Every repository's check idle: the machine's check ends, exit 0.
fixture check-idle
printf 'looper\ncloud\n' > "$FIX/org"; touch "$FIX/check-idle"
ARGS=(check --org tacplus-dev)
vm PATH="$TMP/bin:$PATH" LOOPER_VM_LOOPER_CHECK="$TMP/bin/looper-check" LOOPER_VM_CHECK_RESTART=1
rc=0; timeout 60 tail --pid="$VM" -f /dev/null || fail "the idle machine did not end"
wait "$VM" || rc=$?; VM=""
(( rc == 0 )) || fail "the idle machine exited $rc: $(cat "$FIX/vm.out")"
has "$(cat "$FIX/vm.out")" "nothing to check in tacplus-dev"
(( $(grep -c '^check --repo looper ' "$FIX/calls") == 1 )) || fail "an idle check started again"
pass

# --- the project looper (looper#373) ---------------------------------------------
# `looper-vm project --org`: one parent model (a stub claude) started from the
# goal file and its state file, as the report app's gh, the merger's token
# held by the supervisor alone; its `project land` of two repositories built
# (a stub build) and pushed to both mains (local bare repositories for the
# forge), a red build of one pushing neither and a commit off main's head
# refused; its child, in its own workspace, cannot push (git's pre-push) nor
# land; SIGTERM commits the state to its branch and exits 0; a fresh disk
# resumes from that branch; a session that ends is followed by a fresh one;
# `project report` prints the state's one line.
cat > "$TMP/bin/claude" <<'EOF'
#!/usr/bin/env bash
role="${LOOPER_PROJECT_ROLE:-none}"; n=$(( $(ls "$FIX"/prompt-"$role"-* 2>/dev/null | wc -l) + 1 ))
cat > "$FIX/prompt-$role-$n"
echo "claude $role $n cwd=$PWD gh=${GH_CONFIG_DIR:-none} spool=${LOOPER_PROJECT_SPOOL:-none} hooks=${GIT_CONFIG_VALUE_0:-none} codex=${CODEX_HOME:-none}" >> "$FIX/calls"
trap 'echo "TERM $role $n" >> "$FIX/calls"; exit 143' TERM
[[ ! -f "$FIX/claude-$role.sh" ]] || source "$FIX/claude-$role.sh"
[[ ! -e "$FIX/session-ends" ]] || exit 0
sleep 1000 & wait
EOF
cat > "$TMP/bin/build" <<'EOF'
#!/usr/bin/env bash
echo "build $*" >> "$FIX/calls"
while (( $# )); do case "$1" in --repo) r="$2" ;; --log) l="$2" ;; esac; shift 2; done
if [[ -e "$FIX/red-$r" ]]; then echo "verdict: failure: stub red" > "$l"; exit 1; fi
echo "verdict: success: stub" > "$l"
EOF
cat > "$TMP/bin/gcloud" <<'EOF'
#!/usr/bin/env bash
[[ -f "$FIX/codex-secret" ]] || exit 1
case "$1 $2 $3 $4" in
  'secrets versions describe latest') printf '{"name":"projects/p/secrets/codex-auth/versions/1","createTime":"2020-01-01T00:00:00Z"}\n' ;;
  'secrets versions access 1') base64 < "$FIX/codex-secret" ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$TMP/bin/claude" "$TMP/bin/build" "$TMP/bin/gcloud"
forge() { # repo...
  local r; for r in "$@"; do
    git init -q --bare -b main "$FIX/forge/$r.git"; git clone -q "$FIX/forge/$r.git" "$FIX/seed-$r" 2>/dev/null
    git -C "$FIX/seed-$r" commit -q --allow-empty -m seed; git -C "$FIX/seed-$r" push -q origin HEAD:main
  done
}
main_of() { git --git-dir "$FIX/forge/$1.git" rev-parse main; } # repo
project_vm() { vm PATH="$TMP/bin:$PATH" LOOPER_MODEL_USERS=0 LOOPER_PROJECT_REMOTE="file://$FIX/forge/%s.git" LOOPER_PROJECT_BUILD="$TMP/bin/build" "$@"; }
ARGS=(project --org tacplus-dev)

fixture project-mail
forge looper
project_vm LOOPER_PROJECT_ACK_SECONDS=5 LOOPER_VM_STOP_GRACE=5
p="$FIX/cache/project"
until_true "parent ready" test -s "$FIX/prompt-parent-1"
mail_cli() { LOOPER_CACHE="$FIX/cache" LOOPER_PROJECT_SPOOL="$p/spool" LOOPER_PROJECT_WAIT=10 "$ROOT/looper-vm" project "$@"; }
cat > "$FIX/claude-child.sh" <<'CHILD'
if [[ ! -e first ]]; then
  echo $$ > first
  setsid bash -c 'trap "" TERM; echo $$ > stubborn; exec sleep 900' &
  wait
fi
if kill -0 "$(cat first)" 2>/dev/null || kill -0 "$(cat stubborn)" 2>/dev/null; then touch "$FIX/overlap"; fi
m=$(looper-vm project inbox | jq -er '.[0].id') || exit 1
looper-vm project ack "$m" || exit 1
looper-vm project ack "$m" || exit 1
looper-vm project send --to parent "resumed" > "$FIX/reply" || exit 1
sleep 900 & wait
CHILD
sed -i "1i PATH='$ROOT':\$PATH" "$FIX/claude-child.sh"
echo 'work on fixture' > "$p/work/task"
mail_cli child --name worker --prompt "$p/work/task" > "$FIX/started"
until_true "first child running" test -s "$p/children/worker/stubborn"
has "$(cat "$FIX/prompt-child-1")" "Keep your main thread free"
sleep 6
[[ $(grep -c '^claude child ' "$FIX/calls") == 1 ]] || fail "idle child restarted without a message"
id=$(mail_cli send --to worker "local-only-check")
if mail_cli ack "$id" >/dev/null; then fail "parent acknowledged its own message"; fi
until_true "replacement replied" test -s "$FIX/reply"
[[ ! -e "$FIX/overlap" ]] || fail "old writer alive"
[[ "$(mail_cli inbox | jq -r '.[0].body')" == resumed ]] || fail "missing child reply"
mail_cli ack "$(cat "$FIX/reply")" >/dev/null
mail_cli history > "$FIX/history"
jq -e --arg id "$id" 'any(.[]; .id==$id and .body=="local-only-check") and ([.[]|select(.kind=="ack" and .ref==$id)]|length)==1 and ([.[]|select(.kind=="timeout")]|length)==1' "$FIX/history" >/dev/null || fail "journal"
[[ $(grep -c '^claude child ' "$FIX/calls") == 2 ]] || fail "acknowledged child restarted"
[[ $(mail_cli inbox) == '[]' ]] || fail "ack did not clear inbox"
mail_cli send --to worker "pending during HOLD" >/dev/null
hold_rc=0
mail_cli hold --by test --reason pause --scope project --review-at 1 >/dev/null || hold_rc=$?
[[ $hold_rc == 3 ]] || fail "HOLD refused"
sleep 6
[[ $(grep -c '^claude child ' "$FIX/calls") == 2 ]] || fail "restart during HOLD"
kill -TERM "$VM"; wait "$VM"; VM=""
git --git-dir "$FIX/forge/looper.git" rev-parse --verify refs/heads/looper/project-state >/dev/null || fail "no checkpoint"
if git --git-dir "$FIX/forge/looper.git" grep -q local-only-check refs/heads/looper/project-state; then fail "message in checkpoint"; fi
pass

fixture codex-present
forge looper
printf '{"credential":"made-up-value"}\n' > "$FIX/codex-secret"
project_vm LOOPER_VM_STOP_GRACE=5
until_true "Codex parent started" grep -q '^claude parent 1 ' "$FIX/calls"
for role in parent child; do
  home="$FIX/cache/codex/$role"
  cmp "$FIX/codex-secret" "$home/auth.json" || fail "Codex credential differs"
  [[ "$(stat -c %a "$home")" == 700 && "$(stat -c %a "$home/auth.json")" == 600 ]] || fail "Codex modes"
done
has "$(cat "$FIX/calls")" "codex=$FIX/cache/codex/parent"
! grep -Rq 'made-up-value' "$FIX/vm.out" "$FIX/calls" "$FIX/cache/project/sessions" "$FIX/cache/project/children" || fail "credential logged"
kill -TERM "$VM"; wait "$VM"; VM=""
printf '{"credential":"refreshed"}\n' > "$FIX/cache/codex/parent/auth.json"
touch "$FIX/cache/codex/parent/auth.json"
: > "$FIX/calls"; rm -f "$FIX/claude-parent.sh"
project_vm LOOPER_VM_STOP_GRACE=5
until_true "Codex parent restarted" grep -q '^claude parent 2 ' "$FIX/calls"
grep -q refreshed "$FIX/cache/codex/parent/auth.json" || fail "newer credential overwritten"
kill -TERM "$VM"; wait "$VM"; VM=""
pass

fixture codex-absent
forge looper
project_vm LOOPER_VM_STOP_GRACE=5
until_true "parent without Codex started" grep -q '^claude parent 1 ' "$FIX/calls"
[[ "$(grep -c 'Codex has no credential' "$FIX/vm.out")" == 1 ]] || fail "missing credential log"
has "$(cat "$FIX/calls")" 'codex=none'
kill -TERM "$VM"; wait "$VM"; VM=""
pass

fixture project
forge alpha beta looper
printf '{"credential":"made-up-value"}\n' > "$FIX/codex-secret"
# The parent: two repositories changed and landed together; again with beta
# red; a commit off main's head; then a child, which tries to push and to land.
cat > "$FIX/claude-parent.sh" <<'EOF'
printf 'Report: two mains landed; nothing failing; seatrials next; nothing\nmore state\n' > "$P_STATE"
for r in alpha beta; do git clone -q "file://$FIX/forge/$r.git" "$r"; git -C "$r" commit -q --allow-empty -m "change $r"; git -C "$r" rev-parse HEAD > "$FIX/first-$r"; done
rc=0; "$ROOT/looper-vm" project land --repo alpha --dir alpha --repo beta --dir beta > "$FIX/land1" 2>&1 || rc=$?; echo "rc $rc" >> "$FIX/land1"
for r in alpha beta; do git -C "$r" commit -q --allow-empty -m "again $r"; git -C "$r" rev-parse HEAD > "$FIX/again-$r"; done
touch "$FIX/red-beta"
rc=0; "$ROOT/looper-vm" project land --repo alpha --dir alpha --repo beta --dir beta --gates vm > "$FIX/land2" 2>&1 || rc=$?; echo "rc $rc" >> "$FIX/land2"
git -C alpha reset -q --hard HEAD~2; git -C alpha commit -q --allow-empty -m "off main"
rc=0; "$ROOT/looper-vm" project land --repo alpha --dir alpha > "$FIX/land3" 2>&1 || rc=$?; echo "rc $rc" >> "$FIX/land3"
echo "clone alpha, commit, push to main, land" > child.prompt
"$ROOT/looper-vm" project child --name c1 --prompt child.prompt > "$FIX/child-started" 2>&1
EOF
cat > "$FIX/claude-child.sh" <<'EOF'
git clone -q "file://$FIX/forge/alpha.git" alpha; git -C alpha commit -q --allow-empty -m "child's"
rc=0; git -C alpha push -q origin HEAD:main > "$FIX/child-push" 2>&1 || rc=$?; echo "rc $rc" >> "$FIX/child-push"
rc=0; "$ROOT/looper-vm" project land --repo alpha --dir alpha > "$FIX/child-land" 2>&1 || rc=$?; echo "rc $rc" >> "$FIX/child-land"
exit 0
EOF
for f in claude-parent.sh claude-child.sh; do sed -i "1i ROOT='$ROOT'; P_STATE='$FIX/cache/project/state.md'" "$FIX/$f"; done
a0="$(main_of alpha)"
git --git-dir "$FIX/forge/alpha.git" update-ref refs/heads/main-green "$a0" # alpha's main-green behind main; beta has none
project_vm
until_true "the parent's session started" grep -q '^claude parent 1 ' "$FIX/calls"
has "$(cat "$FIX/prompt-parent-1")" "**fleet-seatrials passes end to end**"
has "$(cat "$FIX/prompt-parent-1")" "(none: this is the first session)"
has "$(cat "$FIX/prompt-parent-1")" "$ROOT/looper-vm project land --repo NAME"
has "$(cat "$FIX/calls")" "claude parent 1 cwd=$FIX/cache/project/work gh=$FIX/cache/project/gh spool=$FIX/cache/project/spool hooks=$FIX/cache/project/hooks"
has "$(cat "$FIX/calls")" "token merger $FIX/cache/project/gh-main"
has "$(cat "$FIX/calls")" "token report $FIX/cache/project/gh"
has "$(cat "$FIX/vm.out")" "pushes as tacplus-merger's app 5971187"
until_true "the child ended, its start answered" eval 'test -s "$FIX/cache/project/children/c1.end" && test -s "$FIX/child-started"'
# Two repositories at once: both built on their main, both pushed.
has "$(cat "$FIX/land1")" "rc 0"
has "$(cat "$FIX/land1")" "alpha: $(cut -c1-7 "$FIX/first-alpha") pushed to main, main-green with it"
has "$(cat "$FIX/land1")" "beta: $(cut -c1-7 "$FIX/first-beta") pushed to main, main-green with it"
[[ "$(main_of alpha)" == "$(cat "$FIX/first-alpha")" && "$(main_of alpha)" != "$a0" && "$(main_of beta)" == "$(cat "$FIX/first-beta")" ]] ||
  fail "the mains: $(main_of alpha) $(main_of beta)"
for r in alpha beta; do grep -q " $r $(cat "$FIX/first-$r") progress$" "$FIX/cache/project/lands.log" || fail "missing gated land for $r"; done
# main-green follows each pushed main (looper#397): alpha's, behind on main's history, fast-forwarded; beta's, none
# before, made.
[[ "$(git --git-dir "$FIX/forge/alpha.git" rev-parse main-green)" == "$(cat "$FIX/first-alpha")" &&
   "$(git --git-dir "$FIX/forge/beta.git" rev-parse main-green)" == "$(cat "$FIX/first-beta")" ]] ||
  fail "main-green: $(git --git-dir "$FIX/forge/alpha.git" rev-parse main-green) $(git --git-dir "$FIX/forge/beta.git" rev-parse main-green)"
grep -q "build --repo beta .* --base " "$FIX/calls" || fail "beta not built on its base"
# beta red: neither pushed, though alpha was green.
has "$(cat "$FIX/land2")" "rc 1"; has "$(cat "$FIX/land2")" "beta: "; has "$(cat "$FIX/land2")" "red: verdict: failure: stub red"
has "$(cat "$FIX/land2")" "nothing pushed"; has "$(cat "$FIX/calls")" "--gates vm"
[[ "$(main_of alpha)" != "$(cat "$FIX/again-alpha")" && "$(main_of beta)" != "$(cat "$FIX/again-beta")" ]] || fail "a red land pushed"
# Off main's head: refused, never forced.
has "$(cat "$FIX/land3")" "rc 1"; has "$(cat "$FIX/land3")" "is not on main's head"
# The child: in its own workspace, the report app's gh, no spool; its push and its land refused, main unmoved.
has "$(cat "$FIX/child-started")" "child c1 started: its workspace $FIX/cache/project/children/c1"
has "$(cat "$FIX/calls")" "claude child 1 cwd=$FIX/cache/project/children/c1 gh=$FIX/cache/project/gh spool=none hooks=$FIX/cache/project/hooks codex=$FIX/cache/codex/child"
has "$(cat "$FIX/child-push")" "only the project looper's parent commits"; grep -qx 'rc 0' "$FIX/child-push" && fail "the child pushed"
has "$(cat "$FIX/child-land")" "a child does not land"; grep -qx 'rc 0' "$FIX/child-land" && fail "the child landed"
git --git-dir "$FIX/forge/alpha.git" log --format=%s main | grep -q "child's" && fail "the child's commit reached main"
# A gated bot-only bump is recorded separately. Retrying its identical SHA
# records no second land. Earlier failed and off-main requests left no entries.
records="$FIX/cache/project/lands.log"
[[ "$(wc -l < "$records")" == 2 ]] || fail "unexpected land records"
bot="$FIX/cache/project/work/bump"
git clone -q "file://$FIX/forge/alpha.git" "$bot"
git -C "$bot" -c user.name=automation -c user.email='automation[bot]@users.noreply.github.com' \
  commit -q --allow-empty --author='automation <automation[bot]@users.noreply.github.com>' -m bump
for attempt in 1 2; do
  rc=0; LOOPER_PROJECT_SPOOL="$FIX/cache/project/spool" "$ROOT/looper-vm" project land --repo alpha --dir "$bot" || rc=$?
  (( rc == attempt-1 )) || fail "bot land attempt $attempt returned $rc"
done
grep -q " alpha $(git -C "$bot" rev-parse HEAD) bot$" "$records" || fail "bot classification"
[[ "$(wc -l < "$records")" == 3 ]] || fail "repeat counted"
# The merger bot also authors real fixes. Its identity alone cannot decide.
git -C "$bot" commit -q --allow-empty --author='automation <automation[bot]@users.noreply.github.com>' -m 'Fix supervisor restart'
LOOPER_PROJECT_SPOOL="$FIX/cache/project/spool" "$ROOT/looper-vm" project land --repo alpha --dir "$bot"
grep -q " alpha $(git -C "$bot" rev-parse HEAD) progress$" "$records" || fail "bot-authored fix omitted"
# The one line, on demand.
out="$(LOOPER_CACHE="$FIX/cache" "$ROOT/looper-vm" project report)"
has "$out" "Report: two mains landed; nothing failing; seatrials next; nothing (the state of "
# SIGTERM: the session stopped, the state committed to its branch, exit 0.
t0=$(date +%s); kill -TERM "$VM"; rc=0; wait "$VM" || rc=$?; VM=""
(( rc == 0 && $(date +%s) - t0 < 60 )) || fail "SIGTERM: exit $rc after $(( $(date +%s) - t0 ))s"
has "$(cat "$FIX/calls")" "TERM parent 1"
has "$(git --git-dir "$FIX/forge/looper.git" show looper/project-state:state.md)" "Report: two mains landed"
has "$(git --git-dir "$FIX/forge/looper.git" log -1 --format=%B looper/project-state)" "project state: SIGTERM"
pass

# A restart on a fresh disk resumes from the committed state; a session that
# ends is followed by a fresh one, which a SIGTERM checkpoint then commits on top.
NAME=project-restart; rm -rf "$FIX/cache"; : > "$FIX/calls"; rm -f "$FIX"/prompt-* "$FIX/claude-parent.sh"
touch "$FIX/session-ends"
project_vm LOOPER_PROJECT_RESTART=1
until_true "a fresh session after the first ended" test -f "$FIX/prompt-parent-2"
has "$(cat "$FIX/prompt-parent-1")" "Report: two mains landed; nothing failing"
has "$(cat "$FIX/prompt-parent-1")" "more state"
has "$(cat "$FIX/vm.out")" "the state restored from looper/project-state"
has "$(cat "$FIX/vm.out")" "the parent's session ended (exit 0"
echo "Report: restarted" > "$FIX/cache/project/state.md"
kill -TERM "$VM"; rc=0; wait "$VM" || rc=$?; VM=""
(( rc == 0 )) || fail "SIGTERM: exit $rc"
has "$(git --git-dir "$FIX/forge/looper.git" show looper/project-state:state.md)" "Report: restarted"
(( $(git --git-dir "$FIX/forge/looper.git" rev-list --count looper/project-state) >= 2 )) || fail "the state's branch was not built on"
rc=0; LOOPER_CACHE="$TMP/none" "$ROOT/looper-vm" project report > /dev/null || rc=$?
(( rc == 1 )) || fail "a report with no state exited $rc"
pass

# --- the hub (looper#376, tacplus-dev/cloud#157) -----------------------------------
# `looper-vm hub --org ORG`: Claude Code's Remote Control, its home and its
# sign-in on the cache (LOOPER_CACHE/hub), never the model's token. Signed out,
# it starts `claude auth login`, says its URL in its log, and gives the login
# the code Jody puts in the secret hub-sign-in (`code#state`) once its state is
# this login's: a stale one is not given. Remote Control that exits is started
# again after LOOPER_HUB_RESTART seconds; SIGTERM stops it, exit 0; a new hub
# on the same cache is still signed in.
# The stub claude: `auth status` succeeds once $CLAUDE_CONFIG_DIR/.credentials.json
# exists; `auth login` prints a URL whose state is $FIX/state's, reads a code
# and signs in on `c0de#<state>`; `remote-control` records its start and runs
# until $FIX/rc-end, which it removes. The stub gcloud reads $FIX/sign-in.
cat > "$TMP/bin/claude" <<'EOF'
#!/usr/bin/env bash
case "$1 ${2:-}" in
  "auth status") [[ -f "$CLAUDE_CONFIG_DIR/.credentials.json" ]] ;;
  "auth login")
    s="$(cat "$FIX/state")"; echo "login $$" >> "$FIX/calls"
    echo "If the browser didn't open, visit: https://claude.com/cai/oauth/authorize?code=true&response_type=code&state=$s"
    printf 'Paste code here if prompted > '
    read -r c || { echo "no code"; exit 1; }
    [[ "$c" == "c0de#$s" ]] || { echo "Login failed: Request failed with status code 400"; exit 1; }
    mkdir -p "$CLAUDE_CONFIG_DIR"; echo '{}' > "$CLAUDE_CONFIG_DIR/.credentials.json"; echo "Login successful." ;;
  remote-control*)
    cat > "$FIX/rc-stdin"
    cmp -s "$FIX/rc-stdin" <(printf 'y\n') || exit 0
    echo "rc $* cwd=$PWD home=$HOME config=$CLAUDE_CONFIG_DIR model=${CLAUDE_CODE_OAUTH_TOKEN:-none}${ANTHROPIC_API_KEY:-}" >> "$FIX/calls"
    while [[ ! -e "$FIX/rc-end" ]]; do
      printf '\033[2KCapacity: 1/32 · New sessions will be created in the current directory\r\n'
      printf '\033[36mhttps://claude.ai/code/session-test\033[0m\r\n'
      sleep 0.1
    done; rm -f "$FIX/rc-end" ;;
  *) exit 1 ;;
esac
EOF
cat > "$TMP/bin/gcloud" <<'EOF'
#!/usr/bin/env bash
echo "gcloud $*" >> "$FIX/calls"
[[ "$*" == "secrets versions access latest --secret=hub-sign-in --project=tacplus-ci" && -f "$FIX/sign-in" ]] || { echo "NOT_FOUND" >&2; exit 1; }
cat "$FIX/sign-in"
EOF
chmod +x "$TMP/bin/claude" "$TMP/bin/gcloud"
hub() { # [VAR=value...]
  env FIX="$FIX" PATH="$TMP/bin:$PATH" CLAUDE_CODE_OAUTH_TOKEN=test-token LOOPER_CACHE="$FIX/cache" LOOPER_HUB_POLL=0.2 LOOPER_HUB_RESTART=1 \
    "$@" "$ROOT/looper-vm" hub --org tacplus-dev > "$FIX/vm.out" 2>&1 & VM=$!
}
rcs() { grep -c '^rc ' "$FIX/calls" || true; }
fixture hub
echo st-1 > "$FIX/state"; echo "c0de#st-0" > "$FIX/sign-in"   # a stale code, another login's
hub
until_true "the sign-in's URL said" grep -q 'https://claude.com/cai/oauth/authorize?.*state=st-1' "$FIX/vm.out"
has "$(cat "$FIX/vm.out")" "gcloud secrets versions add hub-sign-in --project=tacplus-ci --data-file=-"
until_true "the secret read" grep -q '^gcloud secrets versions access' "$FIX/calls"
sleep 1; (( $(rcs) == 0 )) || fail "Remote Control started signed out"
[[ ! -f "$FIX/cache/hub/home/.claude/.credentials.json" ]] || fail "a stale code was given to the login"
echo "c0de#st-1" > "$FIX/sign-in"
until_true "Remote Control started once signed in" eval '(( $(rcs) == 1 ))'
[[ -f "$FIX/cache/hub/home/.claude/.credentials.json" ]] || fail "the sign-in is not on the cache"
cmp -s "$FIX/rc-stdin" <(printf 'y\n') || fail "Remote Control did not receive exactly y"
until_true "the Remote Control link logged" grep -q 'https://claude.ai/code/session-test' "$FIX/vm.out"
sleep 0.5
(( $(grep -c 'https://claude.ai/code/session-test' "$FIX/vm.out") == 1 )) || fail "the session link was not logged once"
! grep -q 'Capacity: 1/32' "$FIX/vm.out" || fail "Remote Control redraws were logged"
! LC_ALL=C grep -q $'\033' "$FIX/vm.out" || fail "terminal escape codes were logged"
has "$(cat "$FIX/calls")" "rc remote-control --name tacplus-dev hub cwd=$FIX/cache/hub/work home=$FIX/cache/hub/home config=$FIX/cache/hub/home/.claude model=none"
settings="$FIX/cache/hub/work/.claude/settings.local.json"
jq -e '.hooks.FileChanged[] | select(.matcher=="supervisor-alerts.jsonl") | .hooks[] | select(.asyncRewake==true)' "$settings" >/dev/null || fail "missing hub alert hook"
echo '{"message":"HOLD reviewed-id"}' >> "$FIX/cache/hub/work/supervisor-alerts.jsonl"
rc=0; out="$(LOOPER_CACHE="$FIX/cache" "$ROOT/looper-vm" project hub-alerts 2>&1)" || rc=$?
[[ "$rc" == 2 && "$out" == *reviewed-id* ]] || fail "hub hook did not wake the session"
LOOPER_CACHE="$FIX/cache" "$ROOT/looper-vm" project hub-alerts || fail "hub repeated a delivered alert"
grep -q 'c0de' "$FIX/vm.out" && fail "the code was logged"
jq -e --arg w "$FIX/cache/hub/work" '.projects[$w].hasTrustDialogAccepted == true' "$FIX/cache/hub/home/.claude/.claude.json" >/dev/null ||
  fail "the hub's work directory is not trusted: $(cat "$FIX/cache/hub/home/.claude/.claude.json")"
[[ "$(stat -c %a "$FIX/cache/hub")" == 700 ]] || fail "the hub's directory is $(stat -c %a "$FIX/cache/hub"), not 700"
# Remote Control exits: started again, still signed in.
touch "$FIX/rc-end"
until_true "Remote Control started again" eval '(( $(rcs) == 2 ))'
has "$(cat "$FIX/vm.out")" "Remote Control exited 0: started again in 1s"
(( $(grep -c '^login ' "$FIX/calls") == 1 )) || fail "signed in again: $(cat "$FIX/calls")"
t0=$(date +%s); kill -TERM "$VM"; rc=0; wait "$VM" || rc=$?; VM=""
(( rc == 0 && $(date +%s) - t0 < 10 )) || fail "SIGTERM: exit $rc after $(( $(date +%s) - t0 ))s"
sleep 0.5; ! pgrep -f "$TMP/bin/claude" >/dev/null || fail "Remote Control outlived the hub's SIGTERM"
# A new hub (a restart, the VM replaced) on the same cache: signed in still.
: > "$FIX/calls"; rm -f "$FIX/rc-end"
hub
until_true "Remote Control started by a new hub" eval '(( $(rcs) == 1 ))'
grep -q '^login ' "$FIX/calls" && fail "a new hub signed in again"
kill -TERM "$VM"; wait "$VM" || true; VM=""
pass

# A login that fails (a wrong code) is tried again, with a new URL.
fixture hub-login-fails
echo st-1 > "$FIX/state"; echo "nope#st-1" > "$FIX/sign-in"
hub
until_true "the login failed and was tried again" eval '(( $(grep -c "^login " "$FIX/calls") >= 2 ))'
has "$(cat "$FIX/vm.out")" "the sign-in failed: Login failed"
(( $(rcs) == 0 )) || fail "Remote Control started signed out"
kill -TERM "$VM"; rc=0; wait "$VM" || rc=$?; VM=""
(( rc == 0 )) || fail "SIGTERM while signing in: exit $rc"
sleep 0.5; ! pgrep -f "$TMP/bin/claude" >/dev/null || fail "the login outlived the hub's SIGTERM"
pass

# Its home is the cache's or none: a cache it cannot write is no local one (a
# sign-in there would not survive), exit 2, and systemd starts it again.
fixture hub-cache-unwritable
hub LOOPER_CACHE=/dev/null/cache LOOPER_VM_LOCAL_CACHE="$FIX/local"
rc=0; wait "$VM" || rc=$?; VM=""
(( rc == 2 )) || fail "exited $rc"
has "$(cat "$FIX/vm.out")" "the hub's home must be on the cache: /dev/null/cache cannot be written"
[[ ! -e "$FIX/local" ]] || fail "a local cache was made"
pass

fixture hub-no-org
ARGS=(hub); vm; rc=0; wait "$VM" || rc=$?; VM=""
(( rc == 2 )) || fail "exited $rc"
has "$(cat "$FIX/vm.out")" "hub --org ORG"
pass
