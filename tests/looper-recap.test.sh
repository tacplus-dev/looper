#!/usr/bin/env bash
# Copyright (c) 2026 Jody Scott
# SPDX-License-Identifier: Apache-2.0
#
# looper-recap (looper#57) against recorded API fixtures (tests/recap/: GitLab's
# jobs and job logs, gh's repositories and workflow runs, and the recaps of
# earlier nights) through stub curl, gh and gcloud: collect gives
# a byte-identical recap.json (tests/recap/expected.json) whatever the clock,
# zone and locale, and finds the seed cases of 2026-11-02 by itself (fresh-VM
# image-pull failures, an issue held hours by "would outlast this job" with one
# tacplus child at a time, a 2-hour scan of tacplus, a 150-minute full-gate
# land); classify puts a once-only, recovered failure in the transient list, a
# 3-night recurrence and a threshold crossed under advice, and ignores a night
# older than 7; report writes the recap file with links to the night's advice.
# tacplus-dev/build's jobs are read with GITLAB_TOKEN, or with its own token
# read from Secret Manager by version when LOOPER_RECAP_BUILD_TOKEN_SECRET is
# set (looper#85; tacplus-dev/cloud#12); Cloud Build is not read. The image at
# main's head is current only with main-<sha7>'s digest (looper#115). Every repository whose nightly
# published no report is named, and why (looper#220).
# The advice's check is looper-suggest's (tests/looper-suggest.test.sh).
# Run: tests/looper-recap.test.sh   (REGEN=1: rewrite tests/recap/expected.json)
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FX="$ROOT/tests/recap"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
NAME=""
fail() { echo "FAIL $NAME: $*" >&2; exit 1; }
pass() { echo "ok $NAME"; }
has() { grep -qF -- "$2" <<<"$1" || fail "expected \"$2\" in: $1"; }
lacks() { ! grep -qF -- "$2" <<<"$1" || fail "unexpected \"$2\" in: $1"; }

# curl: the GitLab API from $FX/gitlab/<project>/, the token read from stdin
# (never on the command line): tacplus-dev/build's own (glpat-build, the one
# the looper project's bot has 404s there), every other project's glpat-recap;
# every call logged.
mkdir -p "$TMP/bin"
cat > "$TMP/bin/curl" <<'EOF'
#!/usr/bin/env bash
url="${*: -1}"; echo "curl $*" >> "$TMP/calls"
[[ "$*" != *glpat-* ]] || { echo "the token is on the command line" >&2; exit 9; }
p="${url#https://gitlab.test/api/v4/projects/}"; proj="${p%%/*}"; proj="${proj//%2F/_}"; rest="${p#*/}"
tok=glpat-recap; [[ "$proj" != tacplus-dev_build ]] || tok=glpat-build
[[ "$*" == *"-H @-"* && "$(cat)" == "PRIVATE-TOKEN: $tok" ]] || exit 22
case "$rest" in
  jobs\?*) page="$(grep -oE 'page=[0-9]+' <<<"$rest" | tail -1 | cut -d= -f2)"
           f="$FX/gitlab/$proj/jobs-$page.json"; [[ -f "$f" ]] || { [[ -d "$FX/gitlab/$proj" ]] && { echo '[]'; exit 0; }; exit 22; }; cat "$f" ;;
  jobs/*/trace) id="${rest#jobs/}"; id="${id%/trace}"; f="$FX/gitlab/$proj/trace-$id.txt"; [[ -f "$f" ]] || exit 22; cat "$f" ;;
  pipelines/*/bridges\?*|pipelines/*/jobs\?*) id="${rest#pipelines/}"; what="${id#*/}"; f="$FX/gitlab/$proj/pipeline-${id%%/*}-${what%%\?*}.json"
                                              [[ -f "$f" ]] || exit 22; cat "$f" ;;
  pipelines/*) f="$FX/gitlab/$proj/pipeline-${rest#pipelines/}.json"; [[ -f "$f" ]] || exit 22; cat "$f" ;;
  *) exit 22 ;;
esac
EOF
cat > "$TMP/bin/gh" <<'EOF'
#!/usr/bin/env bash
echo "gh $*" >> "$TMP/calls"
case "$1 $2" in
  "repo list") [[ "$3" == tacplus-dev ]] && cat "$FX/gh/repos.json" ;;
  "api -X") case "$4" in
              repos/tacplus-dev/looper/actions/workflows/image.yml/runs) [[ "$*" == *"-f branch=main"* ]] && cat "$FX/gh/image-runs.json" ;;
              repos/tacplus-dev/*/actions/workflows/ci.yml/runs) r="${4#repos/tacplus-dev/}"; r="${r%%/*}"; b="${6#branch=}"
                 [[ "$5 $7 $8" == "-f -f per_page=30" ]] || exit 1
                 f="$FX/gh/lineruns-$r-${b//\//_}.json"; [[ -f "$f" ]] || { echo "gh: Not Found (HTTP 404)" >&2; exit 1; }; cat "$f" ;;
              repos/tacplus-dev/*/commits) r="${4#repos/tacplus-dev/}"; r="${r%/commits}"
                 [[ "$*" == *"-f sha=main -f since=2026-11-01T03:00:00Z -f until=2026-11-02T03:00:00Z"* ]] || exit 1
                 cat "$FX/gh/main-$r.json" ;;
              *) r="${4#repos/tacplus-dev/}"; r="${r%/actions/runs}"
                 [[ "$*" == *"-f created=2026-11-01T03:00:00Z..2026-11-02T03:00:00Z"* ]] || exit 1
                 cat "$FX/gh/runs-$r.json" ;;
            esac ;;
  "api repos/tacplus-dev/looper/commits/main") cat "$FX/gh/commit-main.json" ;;
  # The rolling check (looper#295): a repository's main-green ($FX/gh/main-green-<repo>.json; none, 404) and a
  # commit's statuses ($FX/gh/statuses-<repo>-<sha7>.json; none, []).
  "api repos/tacplus-dev/"*/commits/main-green) r="${2#repos/tacplus-dev/}"; r="${r%%/*}"
    f="$FX/gh/main-green-$r.json"; [[ -f "$f" ]] || { echo "gh: Not Found (HTTP 404)" >&2; exit 1; }; cat "$f" ;;
  "api repos/tacplus-dev/"*/commits/*/statuses\?per_page=100) r="${2#repos/tacplus-dev/}"; sha="${r#*/commits/}"; sha="${sha:0:7}"; r="${r%%/*}"
    f="$FX/gh/statuses-$r-$sha.json"; if [[ -f "$f" ]]; then cat "$f"; else echo '[]'; fi ;;
  "api repos/tacplus-dev/"*/commits/*/status) r="${2#repos/tacplus-dev/}"; sha="${r#*/commits/}"; sha="${sha%/status}"; r="${r%%/*}"
                                             [[ -f "$FX/gh/status-$r-$sha.json" ]] || exit 1; cat "$FX/gh/status-$r-$sha.json" ;;
  "api repos/tacplus-dev/looper/compare/aaaaaaaaaaaa1111111111111111111111111111...cccccccccccc3333333333333333333333333333") cat "$FX/gh/compare.json" ;;
  # The release lines and backports (looper#275): a repository's refs ([] without a fixture), a tag's commit,
  # a line against its newest tag, an issue, a pull request, the open pull requests.
  "api repos/tacplus-dev/"*/git/matching-refs/*) r="${2#repos/tacplus-dev/}"; what="${r#*/git/matching-refs/}"; r="${r%%/*}"
                                               f="$FX/gh/refs-$r-${what//\//_}.json"; if [[ -f "$f" ]]; then cat "$f"; else echo '[]'; fi ;;
  "api repos/tacplus-dev/"*/commits/v*|"api repos/tacplus-dev/"*/compare/v*|"api repos/tacplus-dev/"*/issues/*|"api repos/tacplus-dev/"*/pulls/*)
    r="${2#repos/tacplus-dev/}"; rest="${r#*/}"; r="${r%%/*}"; kind="${rest%%/*}"; kind="${kind%s}"; rest="${rest#*/}"
    f="$FX/gh/$kind-$r-${rest//\//_}.json"; [[ -f "$f" ]] || { echo "gh: Not Found (HTTP 404)" >&2; exit 1; }; cat "$f" ;;
  # A line's pin (looper#282): $FX/gh/contents-<repo>-<file>@<ref, / as _>.json; none, 404.
  "api repos/tacplus-dev/"*/contents/*) r="${2#repos/tacplus-dev/}"; f="${r#*/contents/}"; r="${r%%/*}"; ref="${f#*\?ref=}"; f="${f%%\?*}"
    f="$FX/gh/contents-$r-$f@${ref//%2F/_}.json"; [[ -e "$f" ]] || { echo "gh: Not Found (HTTP 404)" >&2; exit 1; }; cat "$f" ;;
  "pr list") [[ "$3 $5 $6 $7 $8 $9" == "--repo --state open --limit 300 --json" ]] || exit 1
             f="$FX/gh/prs-${4#tacplus-dev/}.json"; if [[ -f "$f" ]]; then cat "$f"; else echo '[]'; fi ;;
  # act's writes: each logged; one whose arguments match $GH_FAIL fails.
  "label create"|"pr edit"|"issue create"|"issue close"|"workflow run")
    [[ -z "${GH_FAIL:-}" || "$*" != *"$GH_FAIL"* ]] || { echo "HTTP 403: Resource not accessible by integration" >&2; exit 1; } ;;
  "issue list") f="$FX/gh/red-issues-${4#tacplus-dev/}.json"; [[ "$*" != *"has no build.lock"* ]] || f="$FX/gh/relock-issues-${4#tacplus-dev/}.json"
                if [[ -f "$f" ]]; then cat "$f"; else echo '[]'; fi ;;
  # The open issues with a Blocked-by line (looper#276): $FX/gh/search-blockers.json.
  "search issues") [[ "$*" == "search issues Blocked-by in:body --owner tacplus-dev --state open --limit 1000 --json repository,number,title,url,body,createdAt,labels" ]] || exit 1
                   cat "$FX/gh/search-blockers.json" ;;
  *) echo "stub gh: unexpected $*" >&2; exit 3 ;;
esac
EOF
# gcloud: Secret Manager only, the build token's version 3.
cat > "$TMP/bin/gcloud" <<'EOF'
#!/usr/bin/env bash
echo "gcloud $*" >> "$TMP/calls"
[[ "$*" == "secrets versions access 3 --secret=recap-build-token --project=p1" ]] || exit 1
echo glpat-build
EOF
# docker: the image's labels (:main only) and a tag's manifest from $FX/docker/manifest-<tag>.json,
# a tag with none not found (main-<sha7> not built, looper#115).
cat > "$TMP/bin/docker" <<'EOF'
#!/usr/bin/env bash
echo "docker $*" >> "$TMP/calls"
[[ $# == 6 && "$1 $2 $3 $5" == "buildx imagetools inspect --format" && "$4" == ghcr.io/tacplus-dev/looper:* ]] || exit 1
tag="${4##*:}"
case "$6" in
  "{{json .Image}}") [[ "$tag" == main ]] || exit 1; cat "$FX/docker/inspect.json" ;;
  "{{json .Manifest}}") f="$FX/docker/manifest-$tag.json"; [[ -f "$f" ]] || { echo "ERROR: $4: not found" >&2; exit 1; }; cat "$f" ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$TMP/bin/"*
export PATH="$TMP/bin:$PATH" TMP FX
ENVS=(GITLAB_TOKEN=glpat-recap LOOPER_BUILD_API=https://gitlab.test/api/v4 LOOPER_ORG=tacplus-dev LOOPER_RECAP_MERGE_PAUSE=0
      LOOPER_RECAP_BUILD_TOKEN_SECRET=projects/p1/secrets/recap-build-token/versions/3)
recap() { env -u LOOPER_RECAP_PROJECTS -u LOOPER_RECAP_BUILD_PROJECT -u LOOPER_SUGGEST_PROJECTS -u LOOPER_RECAP_ACTIONS_REPOS -u LOOPER_MODEL_HIGH -u LOOPER_RECAP_HIGH_SHARE -u LOOPER_RECAP_LINE_WORKFLOW -u LOOPER_RECAP_BACKPORT_LABEL "${ENVS[@]}" "$ROOT/looper-recap" "$@"; }
UNTIL=2026-11-02T03:00:00Z

NAME=collect-byte-identical
recap collect --until "$UNTIL" --out "$TMP/recap.json" 2> "$TMP/err" || fail "collect: $(cat "$TMP/err")"
if [[ -n "${REGEN:-}" ]]; then cp "$TMP/recap.json" "$FX/expected.json"; fi
cmp -s "$TMP/recap.json" "$FX/expected.json" || { diff -u "$FX/expected.json" "$TMP/recap.json" | head -40 >&2; fail "recap.json is not tests/recap/expected.json"; }
# The same inputs give the same file: another zone, locale and hour of the run.
TZ=America/Chicago LC_ALL=C recap collect --until "2026-11-01T22:00:00-05:00" > "$TMP/again.json" 2>/dev/null || fail "collect again"
cmp -s "$TMP/again.json" "$FX/expected.json" || fail "a second collect differs: $(diff "$FX/expected.json" "$TMP/again.json" | head -5)"
lacks "$(cat "$TMP/calls")" glpat-
# No Cloud Build call: Secret Manager is gcloud's only use.
[[ "$(grep '^gcloud' "$TMP/calls" | sort -u)" == "gcloud secrets versions access 3 --secret=recap-build-token --project=p1" ]] ||
  fail "gcloud: $(grep '^gcloud' "$TMP/calls")"
pass

NAME=collect-finds-the-seed-cases
J="$TMP/recap.json"
q() { jq -r "$1" "$J"; }
[[ "$(q .window.from) $(q .window.until) $(q .night)" == "2026-11-01T03:00:00Z 2026-11-02T03:00:00Z 2026-11-02" ]] || fail "window: $(q .window)"
# LOOPER_SUGGEST_PROJECTS' default plus tacplus-dev/cluster, which cannot be read: named, not guessed.
[[ "$(q '.sources | to_entries | map("\(.key)=\(.value)") | join(" ")')" == "github-actions=ok github-backports=ok github-blockers=ok github-check=ok github-main=ok gitlab:tacplus-dev/build=ok gitlab:tacplus-dev/cluster=unavailable: GET projects/tacplus-dev%2Fcluster/jobs: curl exit 22 gitlab:tacplus-dev/looper=ok image=ok" ]] ||
  fail "sources: $(q .sources)"
[[ "$(q '.projects["tacplus-dev/looper"] | "\(.jobs) \(.status.failed) \(.failures.image_pull) \(.failures.runner_system_failure) \(.failures.timeout)"')" == "25 8 6 1 1" ]] ||
  fail "looper's jobs: $(q '.projects["tacplus-dev/looper"]')"
# tacplus-dev/build's jobs, read with its own token: counted, with their failures, queue and run times.
[[ "$(q '.projects["tacplus-dev/build"] | "\(.jobs) \(.status.failed) \(.failures.gate_failure) \(.queue_s.n) \(.run_s.n)"')" == "2 1 1 2 2" ]] ||
  fail "build: $(q '.projects["tacplus-dev/build"]')"
has "$(q '.items[].key')" "failures/tacplus-dev/build/gate_failure"
lacks "$(q 'keys | join(" ")')" cloud
# Queue (created to started: the fixtures have no queued_duration) and prepare (started to Running on): looper-tacplus-16 queued 97 minutes
# behind the scan, looper-kernel-4 50 minutes, looper-tacplus-12 20 minutes, prepared in 2.
[[ "$(q '[.longest.queues[0:3][] | "\(.job) \(.minutes)"] | join(", ")')" == "looper-tacplus-16 97, looper-kernel-4 50, looper-tacplus-12 20" ]] || fail "longest queue: $(q .longest.queues)"
[[ "$(q '.projects["tacplus-dev/looper"].queue_s | "\(.max) \(.p90)"')" == "5820 1200" ]] || fail "queue: $(q '.projects["tacplus-dev/looper"].queue_s')"
has "$(q '.items[] | select(.key == "queue/tacplus-dev/looper") | .summary')" "queue time p90 20 min over 24 jobs (p50 1, max 97; threshold 15 min)"
# The control jobs' queues, each its own (looper#104): the kicks' 30 s; the plan canceled before it started, after a minute.
[[ "$(q '.control["looper-kick"] | "\(.jobs) \(.unstarted) \(.queue_minutes.p90) \(.longest.url)"')" == "2 0 0.5 https://gitlab.com/tacplus-dev/looper/-/jobs/1500" ]] || fail "kick: $(q .control)"
[[ "$(q '.control["looper-plan"] | "\(.jobs) \(.unstarted) \(.queue_minutes.max)"')" == "1 1 1" ]] || fail "plan: $(q .control)"
lacks "$(q '.items[].key')" "control-queue/"
[[ "$(q '[.failed_jobs[] | select(.class == "image_pull") | select(.before_ready and .recovered)] | length')" == 6 ]] || fail "image pulls: $(q .failed_jobs)"
[[ "$(q '.items[] | select(.key == "failures/tacplus-dev/looper/image_pull") | "\(.count) \(.over) \(.recovered)"')" == "6 true true" ]] || fail "$(q .items)"
# tacplus: one child at a time; #14 held 7.2 h for want of a slot, then 2.42 h by its limit.
[[ "$(q '.loopers.tacplus.slots | "\(.plans) \(.capacity) \(.peak) \(.mean_use)"')" == "3 1 1 0.67" ]] || fail "slots: $(q .loopers.tacplus.slots)"
[[ "$(q '.loopers.tacplus.holds.no_free_slot | "\(.count) \(.issues) \(.max_hours)"')" == "1 [14] 7.2" ]] || fail "holds: $(q .loopers.tacplus.holds)"
[[ "$(q '.loopers.tacplus.holds.limit_outlasts_job.max_hours')" == 2.42 ]] || fail "holds: $(q .loopers.tacplus.holds)"
has "$(q '.items[].key')" "held/tacplus/limit_outlasts_job"
has "$(q '.items[] | select(.key == "held/tacplus/limit_outlasts_job") | .summary')" "tacplus: issues held back by limit_outlasts_job 1 time (#14), up to 2.42 h"
# The hours each ready issue waited, and why (Jody, on looper#57): #15 by a conflict (and what overlaps),
# #12's land behind the others; each reason says what would let it run in parallel. #16 queued 97 minutes
# while the scan of tacplus ran, but in its own resource group (looper-tacplus-16, the scan's looper-tacplus):
# the scan held nothing, its queue was a VM's (looper#92).
[[ "$(q '.loopers.tacplus.waits | "\(.hours) \(.by_issue["14"].hours) \(.by_issue["15"].why.conflict) \(.by_issue["16"]) \(.by_issue["12"].why.behind_a_land)"')" == "17.32 9.62 7.2 null 0.5" ]] ||
  fail "waits: $(q .loopers.tacplus.waits)"
[[ "$(q '.loopers.tacplus.holds.conflict.overlaps[0] | "\(.issues) \(.what)"')" == "[15] both edit src/codec.rs and its tests" ]] || fail "overlaps: $(q .loopers.tacplus.holds.conflict)"
has "$(q '.items[] | select(.key == "held/tacplus/conflict") | "\(.wait_hours) \(.summary) \(.parallel)"')" "7.2 tacplus: issues held back by conflict 1 time (#15), up to 7.2 h, 7.2 h in all; overlapping: both edit src/codec.rs and its tests file-level conflicts instead of areas"
lacks "$(q '.items[].key')" "scan_holds_repo"
lacks "$(q '.loopers.tacplus.holds | keys[]')" "scan_holds_repo"
# The image against main's head (looper#58): 2 commits behind, the latest image run cancelled.
[[ "$(q '.image | "\(.current) \(.revision[0:12]) \(.main[0:12]) \([.missing[].sha] | join(",")) \(.latest_run.conclusion)"')" == "false aaaaaaaaaaaa cccccccccccc bbbbbbbbbbbb,cccccccccccc cancelled" ]] || fail "image: $(q .image)"
# Its digest, and main-ccccccc not built (looper#115): no digest, the source still read.
[[ "$(q '.image | "\(.digest[0:19]) \(.head_digest)"')" == "sha256:d1d1d1d1d1d1 null" ]] || fail "image: $(q .image)"
has "$(q '.items[] | select(.key == "image/tacplus-dev/looper") | "\(.over) \(.wait_hours) \(.summary)"')" "true 9 ghcr.io/tacplus-dev/looper:main is at aaaaaaaaaaaa, main at cccccccccccc: 2 commits of main not in it, the oldest 9 h old; the latest image run: cancelled at cccccccccccc"
# A 150-minute full-gate land, and a 125-minute scan holding tacplus.
[[ "$(q '.loopers.tacplus.lands.full | "\(.count) \(.minutes.max)"')" == "1 150" ]] || fail "lands: $(q .loopers.tacplus.lands)"
has "$(q '.items[] | select(.key == "land/tacplus/full") | .summary')" "tacplus: 1 land on the gates full, up to 150 min"
[[ "$(q '.loopers.tacplus.scan_minutes | join(",")')" == 125 ]] || fail "scan: $(q .loopers.tacplus)"
has "$(q '.items[].key')" "scan/tacplus"
# Runner pools: the VMs, the jobs that failed before one was ready, the disk at a job's end.
[[ "$(q '.runner_pools["tacplus-dev arm64 autoscaler"] | "\(.vms) \(.failed_before_ready) \(.disk_pct.max)"')" == "15 6 45" ]] || fail "pool: $(q .runner_pools)"
[[ "$(q '.runner_pools["tacplus-dev arm64 autoscale-16"].disk_pct.max')" == 72 ]] || fail "pool: $(q .runner_pools)"
# GitHub Actions (nightly, release, images only).
[[ "$(q '.actions.by_workflow | keys | join(",")')" == tacplus/nightly ]] || fail "actions: $(q .actions)"
[[ "$(q '.items[] | select(.key == "actions/tacplus/nightly") | "\(.count) \(.recovered)"')" == "1 true" ]] || fail "$(q .items)"
# The builds against the commits they built (looper#134): pipeline 77, alpha's 1111111111 on docs.
[[ "$(q '.builds | "\(.builds) \(.commits) \(.duplicates) \(.per_commit) \(.unread)"')" == "1 1 0 1 0" ]] || fail "builds: $(q .builds)"
lacks "$(q '.items[].key')" "builds/"
# The gate builds by the UTC hour their pipeline was created (looper#185): 77's at 14:05Z.
[[ "$(q '.builds.by_hour | "\(length) \(.[14]) \(add)"')" == "24 1 1" ]] || fail "builds by hour: $(q .builds)"
# A job outside the window is left out.
lacks "$(q '.failed_jobs[].id')" 900
pass

# The runs and tokens per model (looper#136), from the looper jobs' `model:` and
# `tokens:` lines: alpha#5 on the default, with a sub-agent's haiku; the scan of
# tacplus on Fable; tacplus#16's Fable refused (its quota spent), so it ran on
# the default: counted, and an item, recovered.
NAME=collect-models
[[ "$(q '.models | to_entries | map("\(.key) \(.value.runs) \(.value.refused) \(.value.tokens.input) \(.value.tokens.output) \(.value.tokens.cache_read) \(.value.tokens.cache_write) \(.value.tokens.total)") | join(", ")')" == \
   "claude-fable-5-1 1 1 800 21000 1800000 90000 1911800, claude-haiku-5-5 0 0 300 900 0 0 1200, claude-opus-5-5 2 0 1700 46000 3400000 210000 3657700" ]] ||
  fail "models: $(q .models)"
has "$(q '.items[] | select(.key == "model_refused/claude-fable-5-1") | "\(.count) \(.over) \(.recovered) \(.summary)"')" "1 false true the account refused claude-fable-5-1 1 time: those runs fell back to the default model"
# The high model's share of the day's tokens (looper#162: Fable's week spent in
# less than a day, 2026-11-15): 34.3%, over LOOPER_RECAP_HIGH_SHARE (25): an item.
[[ "$(q '.high_model | "\(.model) \(.runs) \(.tokens) \(.tokens_pct) \(.threshold_pct) \(.over)"')" == "claude-fable-5-1 1 1911800 34.3 25 true" ]] || fail "high_model: $(q .high_model)"
has "$(q '.items[] | select(.key == "model_share/claude-fable-5-1") | "\(.count) \(.over) \(.recovered) \(.summary)"')" \
  "1 true false claude-fable-5-1, the high model, took 34.3% of the day's tokens (1,911,800 of 5,570,700; 1 of 3 runs): over the 25% of LOOPER_RECAP_HIGH_SHARE"
# Under a higher threshold, or with another model the high one, no item.
ENVS+=(LOOPER_RECAP_HIGH_SHARE=50); recap collect --until "$UNTIL" > "$TMP/v.json" 2>/dev/null || fail "collect"
[[ "$(jq -r '.high_model | "\(.tokens_pct) \(.threshold_pct) \(.over)"' "$TMP/v.json")" == "34.3 50 false" ]] || fail "high_model: $(jq .high_model "$TMP/v.json")"
lacks "$(jq -r '.items[].key' "$TMP/v.json")" "model_share/"
unset 'ENVS[-1]'; ENVS+=(LOOPER_MODEL_HIGH=claude-haiku-5-5); recap collect --until "$UNTIL" > "$TMP/v.json" 2>/dev/null || fail "collect"
[[ "$(jq -r '.high_model | "\(.model) \(.tokens_pct) \(.over)"' "$TMP/v.json")" == "claude-haiku-5-5 0 false" ]] || fail "high_model: $(jq .high_model "$TMP/v.json")"
unset 'ENVS[-1]'
pass

# The managers, the concurrency and the capacity (looper#72, looper#107), from the managers' logs (looper#70), the
# kicker's capacity lines and GitHub: tacplus's manager merged #20, #22 (its Cargo.lock conflict
# regenerated) and #21 (sent back once: redone), red gates on #23, #24 left for the next manager;
# main red after #22's merge, and reverted. Its builds' queue time apart from their run time
# (looper#128): queued 10, 120 and 5 minutes, ran 30, 50 and 25; alpha's one build left
# queued, not started, 20 minutes.
NAME=collect-managers-concurrency-capacity
[[ "$(q '.managers.tacplus | "\(.lands) \(.merged) \(.resolved) \(.sent_back) \(.red_gates) \(.deferred) \(.redone) \(.red_main)"')" == '5 3 1 1 1 1 [21] ["3333333"]' ]] ||
  fail "tacplus's manager: $(q .managers.tacplus)"
# Report to merge: queued to merged, 75, 240 and 80 minutes; the lands waited 155 minutes for it.
[[ "$(q '.managers.tacplus | "\(.report_to_merge_minutes.p50) \(.report_to_merge_minutes.p90) \(.waited_hours)"')" == "80 240 2.58" ]] || fail "merge time: $(q .managers.tacplus)"
[[ "$(q '.managers.tacplus | "\(.builds) \(.build_queue_minutes.p50) \(.build_queue_minutes.p90) \(.build_run_minutes.p50) \(.build_run_minutes.p90) \(.builds_not_started)"')" == "3 10 120 30 50 0" ]] ||
  fail "tacplus's builds: $(q .managers.tacplus)"
[[ "$(q '.managers.alpha | "\(.builds) \(.build_queue_minutes.p90) \(.build_run_minutes) \(.builds_not_started) \(.deferred)"')" == "1 20 null 1 1" ]] || fail "alpha's builds: $(q .managers.alpha)"
[[ "$(q '[.managers.tacplus.merges[] | "#\(.issue) \(.after) \(.set) \(.status)"] | join(", ")')" == "#20 2222222 docs success, #22 3333333 full failure, #21 4444444 full success" ]] ||
  fail "merges: $(q .managers.tacplus.merges)"
# A revert is a commit that says so; a message only mentioning one is not.
[[ "$(q '[.managers.tacplus.reverts[].sha] | join(",")')" == 555555555555 ]] || fail "reverts: $(q .managers.tacplus.reverts)"
# No build status on alpha's merge: none, not red.
[[ "$(q '.managers.alpha | "\(.merged) \(.merges[0].status) \(.red_main) \(.reverts)"')" == "1 none [] []" ]] || fail "alpha's manager: $(q .managers.alpha)"
for k in manager/tacplus/red-main manager/tacplus/reverts manager/tacplus/merge-time; do
  [[ "$(q ".items[] | select(.key == \"$k\") | .over")" == true ]] || fail "$k: $(q .items)"
done
has "$(q '.items[] | select(.key == "manager/tacplus/sent-back") | "\(.over) \(.recovered) \(.summary)"')" "false true tacplus: the manager sent 1 branch back on a conflict, resolved 1 by regenerating; redone: #21"
lacks "$(q '.items[].key')" "manager/alpha"
# The merge train's numbers (looper#86): gamma's manager landed 2 of 3 lands in 2 batches (of 3, then 1),
# red on the first, its round (looper#205) with no land built on its own, bisected (2 builds) to #31,
# sent back; 4 builds for 2 landed changes.
[[ "$(q '.managers.gamma | "\(.batches) \(.batch_size.p50) \(.batch_size.max) \(.bisections) \(.rounds) \(.builds) \(.merged) \(.builds_per_land) \(.red_gates) \(.report_to_merge_minutes.p50)"')" == "2 1 3 1 1 4 2 2 1 150" ]] ||
  fail "gamma's train: $(q .managers.gamma)"
[[ "$(q '.managers.tacplus | "\(.batches) \(.batch_size) \(.bisections) \(.rounds) \(.builds_per_land)"')" == "0 null 0 0 1" ]] || fail "tacplus's train numbers: $(q .managers.tacplus)"
# The concurrency (looper#107: no caps), from the kicker's 39 passes, 3 minutes each: trace-1500's
# 25 (the kicker's before looper#107, its cap= not read), tacplus's 6 reports with 6 running in 20 and
# 2 in 5, alpha's and kernel's 1; trace-1501's 14 (pre-looper#92: no running=, every report running),
# tacplus's 5. #25 waited 1 h with no report job, #26 1.25 h: wait/tacplus. Kernel's manager 3 lands
# behind: its backlog, advised after two nights running.
[[ "$(q '.concurrency | "\(.passes) \(.hours) \(.reports.max) \(.reports.mean) \(.running.max) \(.running.mean) \(.waiting_hours)"')" == "39 1.95 8 6.92 8 6.41 2.25" ]] ||
  fail "the concurrency: $(q .concurrency)"
[[ "$(q '.concurrency.repos.tacplus | "\(.reports.max) \(.reports.mean) \(.running.max) \(.running.mean) \(.waiting_hours) \(.waiting["25"]) \(.waiting["26"]) \(.pool) \(.backlog.p90)"')" == "6 5.64 6 5.13 2.25 1 1.25 tacplus-dev arm64 autoscale-16 2" ]] ||
  fail "tacplus's concurrency: $(q .concurrency.repos.tacplus)"
[[ "$(q '.concurrency.repos.alpha | "\(.reports.max) \(.reports.mean) \(.waiting_hours) \(.backlog.p90)"')" == "1 0.64 0 0" ]] || fail "alpha's: $(q .concurrency.repos.alpha)"
has "$(q '.items[] | select(.key == "wait/tacplus") | "\(.over) \(.wait_hours) \(.running) \(.summary)"')" "true 2.25 null tacplus: ready issues waited 2.25 h with no report job (#25 1 h, #26 1.25 h): no cap holds them back (looper#107), so the kicker, the plan or its runner did not start them; 6 reports at once at most (mean 5.64), 6 running (mean 5.13) over the kicker's 39 passes (threshold 1 h)"
has "$(q '.items[] | select(.key == "manager/kernel/backlog") | "\(.running) \(.summary)"')" "2 kernel: its manager behind: merge backlog p90 3, max 3 lands; 1 reports at once at most (mean 0.64), 1 running (mean 0.64) over the kicker's 39 passes (threshold 3)"
lacks "$(q '.items[].key')" "cap/"; lacks "$(q '.items[].key')" "wait/alpha"; lacks "$(q '.items[].key')" "manager/alpha/backlog"
lacks "$(q '.items[].evidence[]')" "caps.yaml"
# Capacity: the queue p90 of every job, the issues whose report waited for room (looper#84): for a VM
# (tacplus#16 97 minutes, the scan holding nothing; kernel#4 50) or, on the in-cluster control runner, for the
# runner to take its pod and for a node with room (kernel#5: a minute's queue and 20 minutes Pending, the pool
# full: no node had the memory), in all and per repository; how often the normal pool was full; which machines
# one more VM and one more node would be.
[[ "$(q '.capacity | "\(.queue_minutes.p90) \(.waiting_for_room.issues) \(.waiting_for_room.hours) \(.one_more_vm.machine) \(.one_more_node.machine)"')" == "20 4 3.13 t2a-standard-8 c4a-standard-2" ]] ||
  fail "capacity: $(q .capacity)"
[[ "$(q '.capacity.waiting_for_room.by_repo | to_entries | map("\(.key)=\(.value)") | join(" ")')" == "kernel=1.18 tacplus=1.95" ]] || fail "by repository: $(q .capacity.waiting_for_room.by_repo)"
[[ "$(q '[.capacity.waiting_for_room.jobs[] | "\(.repo)#\(.issue) \(.kind) \(.minutes) \(.pending_minutes) \(.pool_full) \(.pool)"] | join(", ")')" == "tacplus#16 vm 97 0 false tacplus-dev arm64 autoscale-16, kernel#4 vm 50 0 false tacplus-dev arm64 autoscaler, kernel#5 pod 21 20 true tacplus-dev control (cluster, ci, normal pool), tacplus#12 vm 20 0 false tacplus-dev arm64 autoscale-16" ]] ||
  fail "the waits for room: $(q .capacity.waiting_for_room)"
[[ "$(q '.capacity.pool_full | "\(.pods) \(.pending) \(.full)"')" == "1 1 1" ]] || fail "the pool full: $(q .capacity.pool_full)"
has "$(q '.items[] | select(.key == "capacity/vm") | "\(.over) \(.summary)"')" "true 3 issues waited 2.78 h for a VM (tacplus#16 97 min, kernel#4 50 min, tacplus#12 20 min); queue p90 20 min. Capacity review threshold: 1 h; the scale-up is Jody's call"
has "$(q '.items[] | select(.key == "capacity/pods") | "\(.over) \(.summary)"')" "false 1 issue waited 0.35 h for room on the normal pool (kernel#5 21 min; kernel 1.18 h); the pool was full for 1 of 1 pods; queue p90 20 min. Capacity review threshold: 1 h; the scale-up is Jody's call"
# The control runner's pool: its executor, the pods that waited Pending and those no node had room for.
[[ "$(q '.runner_pools["tacplus-dev control (cluster, ci, normal pool)"] | "\(.executor) \(.jobs) \(.vms) \(.pods_pending) \(.pool_full) \(.boot_to_ready_s.max)"')" == "kubernetes 1 1 1 1 1200" ]] || fail "the control pool: $(q .runner_pools)"
[[ "$(q '.runner_pools["tacplus-dev arm64 autoscaler"] | "\(.executor) \(.pods_pending) \(.pool_full)"')" == "docker-autoscaler 0 0" ]] || fail "the VM pool: $(q .runner_pools)"
lacks "$(q '.items[].key')" "capacity/tacplus-dev"
# The control pods' requests against their use, per kind (looper#165): each pod's CPU mean and memory peak
# as it logged them at its end; no drift at tonight's requests.
[[ "$(q '[.requests | to_entries[] | "\(.key) \(.value.pods) \(.value.cpu.requested)/\(.value.cpu.used.p90) \(.value.memory.requested)/\(.value.memory.used.p90)"] | join(", ")')" == "control 1 50/6 256/70, manager 1 50/20 256/90, report 1 100/12 512/340" ]] ||
  fail "the requests: $(q .requests)"
lacks "$(q '.items[].key')" "requests/"
LOOPER_RECAP_VM_USD_HOUR=1.5 LOOPER_RECAP_VM_MACHINE=t2a-standard-16 LOOPER_RECAP_NODE_USD_HOUR=0.2 LOOPER_RECAP_NODE_MACHINE=c4a-standard-4 recap collect --until "$UNTIL" 2>/dev/null |
  jq -e '.capacity | .one_more_vm == {"machine": "t2a-standard-16"} and .one_more_node == {"machine": "c4a-standard-4"} and (tostring | test("usd|[$]"; "i") | not)' >/dev/null ||
  fail "the configured machines without prices"
pass

# Public recap data carries the capacity measurements even with the old prices set (tacplus#1169).
NAME=no-pricing
LOOPER_RECAP_VM_USD_HOUR=1.5 LOOPER_RECAP_NODE_USD_HOUR=0.2 recap collect --until "$UNTIL" > "$TMP/collect.json" || fail "collect"
recap classify "$TMP/collect.json" --history "$FX/history" > "$TMP/classify.json" || fail "classify"
recap report "$TMP/collect.json" "$TMP/classify.json" > "$TMP/report.md" || fail "report"
for f in collect.json classify.json report.md; do
  if grep -qF '$' "$TMP/$f"; then fail "dollar sign in $f"; fi
  if grep -qiF usd "$TMP/$f"; then fail "usd in $f"; fi
done
for f in collect.json classify.json; do
  jq -e 'all(paths | last | strings; test("price|budget|billing|cost|usd|rate_"; "i") | not)' "$TMP/$f" >/dev/null || fail "pricing key in $f"
done
if grep -Eiqw 'price|budget|billing' "$TMP/report.md"; then fail "pricing in report.md"; fi
[[ "$(jq -r '.capacity | "\(.one_more_vm.machine) \(.one_more_node.machine) \(.waiting_for_room.issues)"' "$TMP/collect.json")" == "t2a-standard-8 c4a-standard-2 4" ]] ||
  fail "capacity: $(jq -c .capacity "$TMP/collect.json")"
has "$(cat "$TMP/report.md")" "Capacity: queue p90 20 min over 26 jobs"
pass

NAME=classify
recap classify "$J" --history "$FX/history" > "$TMP/classes.json" || fail "classify"
c() { jq -r "$1" "$TMP/classes.json"; }
[[ "$(c '.history | join(",")')" == "2026-10-31,2026-11-01" ]] || fail "history: $(c .history)"
# A 3-night recurrence, though recovered and under its threshold tonight: advice.
[[ "$(c '.recurring[] | select(.key == "failures/tacplus-dev/looper/runner_system_failure") | "\(.nights) \(.over)"')" == "3 false" ]] || fail "$(c .)"
# Over a threshold tonight: advice, the seed cases among them.
for k in failures/tacplus-dev/looper/image_pull held/tacplus/limit_outlasts_job held/tacplus/no_free_slot land/tacplus/full scan/tacplus; do
  has "$(c '.recurring[].key')" "$k"
done
# Seen once (the 10-25 night is older than 7), recovered on retry: transient, no advice.
# The send-back its report redid too.
# A model the account refused once (looper#136) is transient too: its runs fell back.
[[ "$(c '.transient | map(.key) | join(" ")')" == "actions/tacplus/nightly failures/tacplus-dev/looper/timeout manager/tacplus/sent-back model_refused/claude-fable-5-1" ]] || fail "transient: $(c .transient)"
# Seen once, not recovered: noted, no advice (the pod that waited for room under its threshold too, looper#84).
[[ "$(c '.once | map(.key) | join(" ")')" == "capacity/pods failures/tacplus-dev/build/gate_failure manager/kernel/backlog" ]] || fail "once: $(c .once)"
lacks "$(c '.recurring[].key')" "timeout"
# A merge backlog is advised after two nights running over its threshold (looper#72): not kernel's,
# over tonight and the night before last only; a wait with no report job tonight (looper#107).
[[ "$(c '.once[] | select(.key == "manager/kernel/backlog") | "\(.running) \(.needs) \(.nights)"')" == "1 2 2" ]] || fail "$(c .once)"
[[ "$(c '.recurring[] | select(.key == "wait/tacplus") | "\(.nights) \(.over)"')" == "2 true" ]] || fail "$(c .recurring)"
for k in manager/tacplus/red-main manager/tacplus/reverts manager/tacplus/merge-time capacity/vm; do has "$(c '.recurring[].key')" "$k"; done
# Over last night too (three nights running): kernel's backlog is advised.
mkdir -p "$TMP/h"; cp "$FX"/history/*.json "$TMP/h/"
jq '.items += [{key: "manager/kernel/backlog", count: 3, over: true, recovered: false, running: 2, summary: "x"}]' "$FX/history/2026-11-01.json" > "$TMP/h/2026-11-01.json"
[[ "$(recap classify "$J" --history "$TMP/h" | jq -r '.recurring[] | select(.key == "manager/kernel/backlog") | "\(.running) \(.needs)"')" == "3 2" ]] ||
  fail "kernel's backlog two nights running: $(recap classify "$J" --history "$TMP/h" | jq -c .once)"
pass

# The runs and tokens per model per day (looper#162), the nights before from
# their recap.json, a night before #136 without them; the high model's share
# of each day's tokens against tonight's threshold.
NAME=classify-models-by-day
[[ "$(c '[.models_by_day[] | "\(.night) \(.models | to_entries | map("\(.key):\(.value.runs):\(.value.tokens)") | join("+")) \(.high_pct) \(.over)"] | join(", ")')" == \
   "2026-11-01 claude-fable-5-1:4:6000000+claude-opus-5-5:2:2000000 75 true, 2026-11-02 claude-fable-5-1:1:1911800+claude-haiku-5-5:0:1200+claude-opus-5-5:2:3657700 34.3 true" ]] ||
  fail "models by day: $(c .models_by_day)"
pass

NAME=report
mkdir -p "$TMP/s"
cat > "$TMP/s/2026-11-02-fresh-vm-image.md" <<'S'
Suggestion: Fresh VM image
Type: Operability
Summary: Apply the baked runner image

## Advice
Recap: 2026-11-02 failures/tacplus-dev/looper/image_pull
Cause: c
Change: d
Gain: g

## Status
open
S
printf 'held/tacplus/limit_outlasts_job tacplus-dev/looper#33 the job sizing\nnot/a/key tacplus-dev/looper#1 x\nscan/tacplus nonsense x\n' > "$TMP/covered"
recap report "$J" "$TMP/classes.json" --suggestions "$TMP/s" --covered "$TMP/covered" > "$TMP/r.md" || fail "report"
R="$(cat "$TMP/r.md")"
has "$R" "# Recap of 2026-11-02"
has "$R" "| tacplus-dev/looper | 25 | 8 |"
has "$R" "Failures by class: image_pull 6, gate_failure 1,"
has "$R" "Slot use: tacplus peak 1 of 1 (mean use 0.67, 3 plans)."
has "$R" "Hours ready issues waited: tacplus 17.32 h (conflict 7.2, no_free_slot 7.2, limit_outlasts_job 2.42, behind_a_land 0.5)."
has "$R" "Image: ghcr.io/tacplus-dev/looper:main is 2 commits behind main (aaaaaaaaaaaa against cccccccccccc); the latest image run: [cancelled](https://github.com/tacplus-dev/looper/actions/runs/777)."
has "$R" "Plan queue: p50 1, p90 1, max 1 min over 1 job (1 canceled before starting); the longest [1 min](https://gitlab.com/tacplus-dev/looper/-/jobs/1600)."
has "$R" "Kick queue: p50 0.5, p90 0.5, max 0.5 min over 2 jobs; the longest [0.5 min](https://gitlab.com/tacplus-dev/looper/-/jobs/1500)."
has "$R" "Longest lands: [tacplus #12 full](https://gitlab.com/tacplus-dev/looper/-/jobs/1200) 150 min."
has "$R" "Not read: gitlab:tacplus-dev/cluster"
# Builds a commit, against the nights before (looper#134): falling.
[[ "$(c '[.builds_per_commit[] | "\(.night) \(.per_commit)"] | join(", ")')" == "2026-10-31 2.5, 2026-11-01 1.8, 2026-11-02 1" ]] || fail "trend: $(c .builds_per_commit)"
has "$R" "Builds (looper#134): 1 of 1 commits, 1 a commit (0 built a commit again); the nights before: 2026-11-01 1.8, 2026-10-31 2.5: falling."
# The managers' scores, the concurrency and the capacity numbers (looper#72, looper#107).
has "$R" "Managers: alpha 1 merged (queued to landed p50 7, p90 7 min), 1 builds a landed change, conflicts resolved 0 against 0 sent back, red gates 0, main red after 0, reverts 0, redone 0, 1 left for the next, 1 build queued p50 20, p90 20 min, 1 not started; gamma 2 merged (queued to landed p50 150, p90 160 min) in 2 batches (sizes p50 1, max 3), 2 builds a landed change, 1 bisection, 1 red round, conflicts resolved 0 against 0 sent back, red gates 1, main red after 0, reverts 0, redone 0, 4 builds queued p50 5, p90 10 min, ran p50 25, p90 30 min; tacplus 3 merged (queued to landed p50 80, p90 240 min), 1 builds a landed change, conflicts resolved 1 against 1 sent back, red gates 1, main red after 1 (3333333), reverts 1, redone 1 (#21), 1 left for the next, 3 builds queued p50 10, p90 120 min, ran p50 30, p90 50 min."
has "$R" "Concurrency (no caps, looper#107): over the kicker's 39 passes, at most 8 reports at once (mean 6.92), 8 running (mean 6.41); ready issues waited 2.25 h with no report job. alpha at most 1 (mean 0.64), 1 running, waited 0 h, merge backlog p90 0; kernel at most 1 (mean 0.64), 1 running, waited 0 h, merge backlog p90 3; tacplus at most 6 (mean 5.64), 6 running, waited 2.25 h (#25, #26), merge backlog p90 2."
lacks "$R" "Caps:"; lacks "$R" "caps.yaml"
# The runs and tokens per model (looper#136), the most runs first.
has "$R" "Models by day (looper#162; claude-fable-5-1's share of the tokens, over 25% named): 2026-11-02 claude-fable-5-1 34.3%, over (1 of 3 runs); 2026-11-01 claude-fable-5-1 75%, over (4 of 6 runs)."
has "$R" "Models: claude-opus-5-5 2 runs, 3,657,700 tokens (input 1,700, output 46,000, cache read 3,400,000, cache write 210,000); claude-fable-5-1 1 run, 1,911,800 tokens (input 800, output 21,000, cache read 1,800,000, cache write 90,000), refused 1; claude-haiku-5-5 0 runs, 1,200 tokens"
has "$R" "Capacity: queue p90 20 min over 26 jobs; 4 issues waited 3.13 h for room ([tacplus#16](https://gitlab.com/tacplus-dev/looper/-/jobs/1310) 97 min for a VM, [kernel#4](https://gitlab.com/tacplus-dev/looper/-/jobs/1702) 50 min for a VM, [kernel#5](https://gitlab.com/tacplus-dev/looper/-/jobs/1800) 21 min (20 pending); by repository: kernel 1.18 h, tacplus 1.95 h); the normal pool was full for 1 of 1 pods (1 waited pending). Requests against use (looper#165): control CPU 50m asked, used p50 6, p90 6, max 6m, memory 256Mi asked, used p50 70, p90 70, max 70Mi (1 pod); manager CPU 50m asked, used p50 20, p90 20, max 20m, memory 256Mi asked, used p50 90, p90 90, max 90Mi (1 pod); report CPU 100m asked, used p50 12, p90 12, max 12m, memory 512Mi asked, used p50 340, p90 340, max 340Mi (1 pod)."
has "$R" "- \`wait/tacplus\`: tacplus: ready issues waited 2.25 h with no report job "; has "$R" "(2 of 7 nights, over its threshold tonight, 2.25 h of waiting). No advice tonight."
has "$(sed -n '/^## Once/,$p' <<<"$R")" "- \`manager/kernel/backlog\`: kernel: its manager behind: "
has "$(sed -n '/^## Once/,$p' <<<"$R")" "(1 night running; advice after 2)."
has "$R" "- \`failures/tacplus-dev/looper/image_pull\`: gitlab.com/tacplus-dev/looper: 6 jobs failed with image_pull, 6 recovered on retry (2 of 7 nights, over its threshold tonight, 0.3 h of waiting). Advice: [Fresh VM image](../2026-11-02-fresh-vm-image.md)"
has "$R" "- \`held/tacplus/limit_outlasts_job\`: "; has "$R" "Advice: covered by tacplus-dev/looper#33: the job sizing"
has "$R" "- \`scan/tacplus\`: tacplus: its nightly scan held the repository 125 min (threshold 60 min) (1 of 7 nights, over its threshold tonight). No advice tonight."
# Ranked by the hours of waiting each would remove: the stale image's 9, the conflict's 7.2, ...
[[ "$(sed -n '/^## Recurring/,/^## Transient/p' <<<"$R" | grep -o '^- `[^`]*`' | head -3 | paste -sd' ' -)" == '- `image/tacplus-dev/looper` - `held/tacplus/conflict` - `held/tacplus/no_free_slot`' ]] ||
  fail "the advice's order: $(sed -n '/^## Recurring/,/^## Transient/p' <<<"$R")"
lacks "$R" "not/a/key"; lacks "$R" nonsense
has "$(sed -n '/^## Transient/,/^## Once/p' <<<"$R")" "- \`failures/tacplus-dev/looper/timeout\`: gitlab.com/tacplus-dev/looper: 1 job failed with timeout, 1 recovered on retry (once in 7 nights, recovered on retry)."
has "$(sed -n '/^## Once/,$p' <<<"$R")" "- \`failures/tacplus-dev/build/gate_failure\`:"
# One screen, with the release lines' three (looper#275), the issues waiting on nothing (looper#276), the check's lag, its line and its item (looper#295)
# and the top blockers and the pull requests blocking issues (looper#317).
(( $(wc -l < "$TMP/r.md") <= 68 )) || fail "not one screen: $(wc -l < "$TMP/r.md") lines"
pass

# A variant of the fixtures (looper#92): a copy of tests/recap/ that SED edits (sed -i's script on
# trace-<job>.txt) and JQ edits (on jobs-1.json), collected to $TMP/v.json.
variant() { # trace-id sed-script jq-filter
  rm -rf "$TMP/fx"; cp -r "$FX" "$TMP/fx"; local d="$TMP/fx/gitlab/tacplus-dev_looper"
  [[ -z "$2" ]] || sed -i -E "$2" "$d/trace-$1.txt"
  jq "${3:-.}" "$d/jobs-1.json" > "$TMP/jobs.json" && mv "$TMP/jobs.json" "$d/jobs-1.json"
  FX="$TMP/fx" recap collect --until "$UNTIL" > "$TMP/v.json" 2>/dev/null || fail "collect"
}
v() { jq -r "$1" "$TMP/v.json"; }

# A ready issue with no report job, its repository's reports pending for a VM, waited for the
# kicker, the plan or its runner: no cap holds it (looper#107); the report's own wait for a VM is the
# capacity's, and no pool item.
NAME=waiting-beside-pending-reports
variant 1500 's/tacplus reports=6 running=[0-9]+/tacplus reports=6 running=1/'
[[ "$(v '.concurrency.repos.tacplus | "\(.running.max) \(.running.mean) \(.waiting_hours)"')" == "5 2.44 2.25" ]] || fail "tacplus's concurrency: $(v .concurrency.repos.tacplus)"
has "$(v '.items[].key')" "wait/tacplus"
lacks "$(v '.items[].key')" "capacity/tacplus-dev"
pass

# A scan holds a queued report only when they share a resource group (looper#92): the plan's log names
# each job's; #16 in the scan's looper-tacplus waited 1.6 h for it, the rest of its queue for a VM.
NAME=scan-sharing-the-resource-group
variant 1600 "" '.'
printf '[2026-11-01T23:00:00Z] planned looper-tacplus-16 (5h, tags arm64, autoscale-16, resource_group looper-tacplus)\n' > "$TMP/fx/gitlab/tacplus-dev_looper/trace-1600.txt"
FX="$TMP/fx" recap collect --until "$UNTIL" > "$TMP/v.json" 2>/dev/null || fail "collect"
[[ "$(v '.loopers.tacplus.waits.by_issue["16"].why.scan_holds_repo')" == 1.6 ]] || fail "waits: $(v .loopers.tacplus.waits)"
has "$(v '.items[] | select(.key == "held/tacplus/scan_holds_repo") | .parallel')" "a scan in its own resource group"
lacks "$(v '.capacity.waiting_for_room.jobs[] | "\(.repo)#\(.issue)"')" "tacplus#16"
pass

# A scan on another pool, in its own resource group, holds nothing (looper#91, looper#92): #16's queue
# is its pool's VM wait.
NAME=scan-on-another-pool
variant 1300 "" 'map(if .name == "looper-scan-tacplus" then .runner.description = "tacplus-dev arm64 autoscaler" else . end)'
lacks "$(v '.items[].key')" "scan_holds_repo"
[[ "$(v '.capacity.waiting_for_room.jobs[] | select(.issue == 16) | "\(.minutes) \(.kind) \(.pool)"')" == "97 vm tacplus-dev arm64 autoscale-16" ]] || fail "VM waits: $(v .capacity.waiting_for_room)"
pass

# An Actions failure is recovered only by a later success of the same workflow on the same ref
# (looper#116): failed release tags followed by a success on another tag stay red, and the summary
# names them; a later run that succeeds on the same tag recovers it.
NAME=actions-recovered-on-the-same-ref
release() { # [id ref conclusion]...
  rm -rf "$TMP/fx"; cp -r "$FX" "$TMP/fx"
  local runs=() a
  while (($#)); do runs+=("{\"id\": $1, \"name\": \"release\", \"head_branch\": \"$2\", \"status\": \"completed\", \"conclusion\": \"$3\",
    \"run_started_at\": \"2026-11-01T0$(($1 % 10)):00:00Z\", \"updated_at\": \"2026-11-01T0$(($1 % 10)):05:00Z\",
    \"html_url\": \"https://github.com/tacplus-dev/tacplus/actions/runs/$1\"}"); shift 3; done
  a="$(IFS=,; echo "${runs[*]}")"
  echo "{\"workflow_runs\": [$a]}" > "$TMP/fx/gh/runs-tacplus.json"
  FX="$TMP/fx" recap collect --until "$UNTIL" > "$TMP/v.json" 2>/dev/null || fail "collect"
}
release 41 v2.1.13 failure 42 v2.5.15 failure 43 v2.6.3 failure 44 v2.6.3 failure 45 v2.6.4 success
[[ "$(v '.actions.runs | map(.head_branch) | join(",")')" == "v2.1.13,v2.5.15,v2.6.3,v2.6.3,v2.6.4" ]] || fail "runs: $(v .actions.runs)"
[[ "$(v '.items[] | select(.key == "actions/tacplus/release") | "\(.count) \(.recovered) \(.summary)"')" == \
   "4 false GitHub Actions tacplus/release: 4 of 5 runs failed; still red: v2.1.13, v2.5.15, v2.6.3" ]] || fail "$(v .items)"
release 43 v2.6.3 failure 44 v2.6.4 success 46 v2.6.3 success
[[ "$(v '.items[] | select(.key == "actions/tacplus/release") | "\(.count) \(.recovered) \(.summary)"')" == \
   "1 true GitHub Actions tacplus/release: 1 of 3 runs failed, a later run on the same ref succeeded" ]] || fail "$(v .items)"
# A success before the failure, on the same tag, recovers nothing.
release 43 v2.6.3 success 44 v2.6.3 failure
[[ "$(v '.items[] | select(.key == "actions/tacplus/release") | "\(.recovered) \(.summary)"')" == \
   "false GitHub Actions tacplus/release: 1 of 2 runs failed; still red: v2.6.3" ]] || fail "$(v .items)"
pass

# Duplicate builds (looper#134): builds against the distinct commits they built. Pipeline 78 builds
# alpha's 1111111111 again, 79 another commit, 80 is the nightly (no gate build), 81 cannot be read:
# 3 builds of 2 commits, 1.5 a commit, over the threshold.
NAME=collect-duplicate-builds
rm -rf "$TMP/fx"; cp -r "$FX" "$TMP/fx"; d="$TMP/fx/gitlab/tacplus-dev_build"
jq '. + [range(78; 82) as $p | .[1] | .id = 2000 + $p | .pipeline.id = $p]' "$d/jobs-1.json" > "$TMP/jobs.json" && mv "$TMP/jobs.json" "$d/jobs-1.json"
for p in 78:14:"build alpha $(printf '1%.0s' {1..40})  full" 79:04:"build beta $(printf '2%.0s' {1..40})  docs+build" 80:03:"nightly alpha "; do
  h="${p#*:}"; h="${h%%:*}"
  jq -n --arg n "${p#*:*:}" --argjson i "${p%%:*}" --arg c "2026-11-01T$h:30:00.000Z" \
    '{id: $i, name: $n, created_at: $c, web_url: "https://gitlab.com/tacplus-dev/build/-/pipelines/\($i)"}' > "$d/pipeline-${p%%:*}.json"
done
FX="$TMP/fx" recap collect --until "$UNTIL" > "$TMP/v.json" 2>/dev/null || fail "collect"
[[ "$(jq -r '.builds | "\(.builds) \(.commits) \(.duplicates) \(.per_commit) \(.unread) \(.again[0].repo) \(.again[0].builds) \(.again[0].sets)"' "$TMP/v.json")" == \
   '3 2 1 1.5 1 alpha 2 ["docs","full"]' ]] || fail "builds: $(jq -c .builds "$TMP/v.json")"
has "$(jq -r '.items[] | select(.key == "builds/duplicates") | "\(.over) \(.count) \(.summary)"' "$TMP/v.json")" \
  "true 1 gitlab.com/tacplus-dev/build: 3 builds of 2 commits (1.5 a commit): 1 built a commit again (threshold 1.1 a commit); most: alpha 1111111111 2"
FX="$TMP/fx" recap classify "$TMP/v.json" --history "$FX/history" > "$TMP/vc.json" || fail "classify"
has "$(FX="$TMP/fx" recap report "$TMP/v.json" "$TMP/vc.json")" "Builds (looper#134): 3 of 2 commits, 1.5 a commit (1 built a commit again), 1 pipeline not read; the nights before: 2026-11-01 1.8, 2026-10-31 2.5: falling."
# The hours of the gate builds, over the nights that have them (looper#185): the quietest
# hours for the nightly, which waits on nobody, against the lands' builds, which wait on a run.
# Tonight 77 and 78 at 14Z, 79 at 04Z (80 is the nightly: no gate build); 2026-11-01 four at 05Z.
[[ "$(jq -r '.builds.by_hour | "\(.[14]) \(.[4]) \(.[3]) \(add)"' "$TMP/v.json")" == "2 1 0 3" ]] || fail "builds by hour: $(jq -c .builds "$TMP/v.json")"
jq '.builds.by_hour = [range(24) | if . == 5 then 4 else 0 end]' "$TMP/fx/history/2026-11-01.json" > "$TMP/h.json" && mv "$TMP/h.json" "$TMP/fx/history/2026-11-01.json"
FX="$TMP/fx" recap classify "$TMP/v.json" --history "$TMP/fx/history" > "$TMP/vc.json" || fail "classify"
[[ "$(jq -r '.build_hours | "\(.nights | join(",")) \(.by_hour[14]) \(.by_hour[5]) \(.by_hour[4]) \(.quietest) \(.busiest)"' "$TMP/vc.json")" == \
   "2026-11-01,2026-11-02 2 4 1 18 5" ]] || fail "build hours: $(jq -c .build_hours "$TMP/vc.json")"
has "$(FX="$TMP/fx" recap report "$TMP/v.json" "$TMP/vc.json")" \
  "Build hours (looper#185; the nightly's start, its 3 h the quietest): 7 gate builds over 2 nights; quietest from 18:00Z (0 builds in 3 h), busiest 05:00Z (4)."
# Every repository whose nightly published no report that night is named (looper#220; 2026-11-21/22: ten of 31
# repositories' security jobs failed runner_system_failure three times each and published nothing). The fan-out's
# plan (pipeline 90) named alpha beta delta epsilon gamma; its child (100) runs each one's nightly-plan-<repo> and
# the bridge nightly-<repo> to that repository's pipeline, where security-<repo> runs. alpha's report published
# (91); epsilon's too, its job red on a finding (95); beta's security job failed runner_system_failure three times
# (92); gamma's left no findings and published only a summary saying so (93, looper#210); delta's plan failed, so
# its nightly never ran.
NAME=collect-nightly-no-report
rm -rf "$TMP/fx"; cp -r "$FX" "$TMP/fx"; d="$TMP/fx/gitlab/tacplus-dev_build"
job() { # id name pipeline status [reason]
  jq -n --argjson i "$1" --arg n "$2" --argjson p "$3" --arg s "$4" --arg r "${5:-}" \
    '{id: $i, name: $n, status: $s, created_at: "2026-11-01T04:00:00.000Z", started_at: "2026-11-01T04:15:00.000Z",
      finished_at: "2026-11-01T05:00:00.000Z", pipeline: {id: $p}, web_url: "https://gitlab.com/tacplus-dev/build/-/jobs/\($i)"}
     + (if $r != "" then {failure_reason: $r} else {} end)'
}
bridge() { # repo [downstream]
  jq -n --arg r "$1" --arg p "${2:-}" '{name: "nightly-\($r)", status: (if $p == "" then "skipped" else "success" end),
    downstream_pipeline: (if $p == "" then null else {id: ($p | tonumber)} end)}'
}
published() { # repo
  echo "[2026-11-01T04:59:00Z] published as security-$1/latest (what the nightly scan reads) and security-$1/abc (a land on it compares with it), and as security-$1/nightly (what the next run's new is measured against)"
}
{ cat "$d/jobs-1.json"; job 2090 plan 90 success
  job 2100 nightly-plan-alpha 100 success; job 2101 nightly-plan-beta 100 success; job 2102 nightly-plan-delta 100 failed script_failure
  job 2103 nightly-plan-epsilon 100 success; job 2104 nightly-plan-gamma 100 success; } | jq -s '.[0] + .[1:]' > "$TMP/jobs.json"
mv "$TMP/jobs.json" "$d/jobs-1.json"
for p in 90:nightly 100:""; do
  jq -n --arg n "${p#*:}" --argjson i "${p%%:*}" \
    '{id: $i, name: (if $n == "" then null else $n end), created_at: "2026-11-01T03:30:00.000Z", web_url: "https://gitlab.com/tacplus-dev/build/-/pipelines/\($i)"}' > "$d/pipeline-${p%%:*}.json"
done
{ bridge alpha 91; bridge beta 92; bridge delta; bridge epsilon 95; bridge gamma 93; } | jq -s . > "$d/pipeline-100-bridges.json"
job 2091 security-alpha 91 success | jq -s . > "$d/pipeline-91-jobs.json"
{ job 2092 security-beta 92 failed runner_system_failure; job 2093 security-beta 92 failed runner_system_failure
  job 2094 security-beta 92 failed runner_system_failure; job 2098 gates 92 success; } | jq -s . > "$d/pipeline-92-jobs.json"
job 2095 security-gamma 93 failed script_failure | jq -s . > "$d/pipeline-93-jobs.json"
job 2097 security-epsilon 95 failed script_failure | jq -s . > "$d/pipeline-95-jobs.json"
echo "[2026-11-01T03:31:00Z] plan: the nightly of 5 repositories of tacplus-dev, 1 at a time on arm64, build-nightly: alpha beta delta epsilon gamma; no pin on main: omega" > "$d/trace-2090.txt"
published alpha > "$d/trace-2091.txt"; published epsilon > "$d/trace-2097.txt"
echo "[2026-11-01T04:59:00Z] the security job left no findings: published security-gamma/latest/summary.md saying so (the findings are left as they were)" > "$d/trace-2095.txt"
FX="$TMP/fx" recap collect --until "$UNTIL" > "$TMP/v.json" 2>/dev/null || fail "collect"
[[ "$(v '.nightly | "\(.planned) \(.published | join(",")) \([.no_report[].repo] | join(","))"')" == "5 alpha,epsilon beta,delta,gamma" ]] ||
  fail "nightly: $(jq -c .nightly "$TMP/v.json")"
[[ "$(v '.nightly.no_report[] | select(.repo == "beta") | "\(.why) \(.url)"')" == \
   "security-beta failed runner_system_failure, 3 attempts https://gitlab.com/tacplus-dev/build/-/jobs/2094" ]] || fail "beta: $(jq -c .nightly "$TMP/v.json")"
[[ "$(v '.nightly.no_report[] | select(.repo == "gamma") | .why')" == "security-gamma left no findings: only a summary saying so (looper#210)" ]] ||
  fail "gamma: $(jq -c .nightly "$TMP/v.json")"
[[ "$(v '.nightly.no_report[] | select(.repo == "delta") | "\(.why) \(.url)"')" == \
   "its nightly never ran (nightly-delta skipped) https://gitlab.com/tacplus-dev/build/-/jobs/2102" ]] || fail "delta: $(jq -c .nightly "$TMP/v.json")"
[[ "$(v '.items[] | select(.key == "nightly/no_report") | "\(.count) \(.over) \(.recovered) \(.summary)"')" == \
   "3 true false 3 of 5 repositories' nightly published no report: beta (security-beta failed runner_system_failure, 3 attempts), delta (its nightly never ran (nightly-delta skipped)), gamma (security-gamma left no findings: only a summary saying so (looper#210))" ]] ||
  fail "item: $(jq -c .items "$TMP/v.json")"
# No gate build among them.
[[ "$(v .builds.builds)" == 1 ]] || fail "builds: $(jq -c .builds "$TMP/v.json")"
FX="$TMP/fx" recap classify "$TMP/v.json" --history "$FX/history" > "$TMP/vc.json" || fail "classify"
has "$(FX="$TMP/fx" recap report "$TMP/v.json" "$TMP/vc.json")" \
  "Nightly (looper#220): 2 of 5 repositories published a report; none: [beta](https://gitlab.com/tacplus-dev/build/-/jobs/2094) (security-beta failed runner_system_failure, 3 attempts), [delta](https://gitlab.com/tacplus-dev/build/-/jobs/2102) (its nightly never ran (nightly-delta skipped)), [gamma](https://gitlab.com/tacplus-dev/build/-/jobs/2095) (security-gamma left no findings: only a summary saying so (looper#210))."
has "$(jq -r '.recurring[].key' "$TMP/vc.json")" nightly/no_report
# A repository's pipeline that cannot be read is named, not guessed; one still running at the window's end too.
rm "$d/pipeline-93-jobs.json"
jq 'map(.status = "running" | del(.finished_at, .failure_reason))' "$d/pipeline-95-jobs.json" > "$TMP/j.json" && mv "$TMP/j.json" "$d/pipeline-95-jobs.json"
rm "$d/trace-2097.txt"
FX="$TMP/fx" recap collect --until "$UNTIL" > "$TMP/v.json" 2>/dev/null || fail "collect"
[[ "$(v '.nightly.no_report[] | select(.repo == "gamma") | .why')" == "its pipeline 93 not read: GET projects/tacplus-dev%2Fbuild/pipelines/93/jobs: curl exit 22" ]] ||
  fail "gamma: $(jq -c .nightly "$TMP/v.json")"
[[ "$(v '.nightly.no_report[] | select(.repo == "epsilon") | .why')" == "security-epsilon running when read" ]] || fail "epsilon: $(jq -c .nightly "$TMP/v.json")"
# Every one published: no item, and the report says so.
{ bridge alpha 91; bridge beta 96; bridge gamma 97; } | jq -s . > "$d/pipeline-100-bridges.json"
job 2096 security-beta 96 success | jq -s . > "$d/pipeline-96-jobs.json"; job 2099 security-gamma 97 success | jq -s . > "$d/pipeline-97-jobs.json"
sed -i 's/ alpha beta delta epsilon gamma;/ alpha beta gamma;/; s/of 5 repositories/of 3 repositories/' "$d/trace-2090.txt"
jq 'map(select(.id != 2102 and .id != 2103))' "$d/jobs-1.json" > "$TMP/jobs.json" && mv "$TMP/jobs.json" "$d/jobs-1.json"
FX="$TMP/fx" recap collect --until "$UNTIL" > "$TMP/v.json" 2>/dev/null || fail "collect"
[[ "$(v '.nightly | "\(.planned) \(.no_report | length)"')" == "3 0" ]] || fail "nightly: $(jq -c .nightly "$TMP/v.json")"
lacks "$(v '.items[].key')" nightly/
FX="$TMP/fx" recap classify "$TMP/v.json" --history "$FX/history" > "$TMP/vc.json" || fail "classify"
has "$(FX="$TMP/fx" recap report "$TMP/v.json" "$TMP/vc.json")" "Nightly (looper#220): every one of 3 repositories published a report."
# No nightly in the window: none, and no line.
lacks "$(recap report "$FX/expected.json" "$TMP/vc.json")" "Nightly (looper#220)"
pass

# A job's queue is its wait for a runner, GitLab's queued_duration (looper#206): a security-report created
# with its pipeline that waits 11 hours on its needs (the gates) is queued 30 s once they finish, not
# 660 min; created to started is its "waited" figure. A job without queued_duration (canceled while
# pending, an older API) is queued created to started.
NAME=queue-is-queued-duration
rm -rf "$TMP/fx"; cp -r "$FX" "$TMP/fx"; d="$TMP/fx/gitlab/tacplus-dev_build"
jq '. + [.[0] | .id = 2003 | .name = "security-report" | .status = "success" | .queued_duration = 30.4
         | .created_at = "2026-11-01T11:00:00.000Z" | .started_at = "2026-11-01T22:00:00.000Z" | .finished_at = "2026-11-01T22:05:00.000Z"
         | .web_url = "https://gitlab.com/tacplus-dev/build/-/jobs/2003"]' "$d/jobs-1.json" > "$TMP/jobs.json" && mv "$TMP/jobs.json" "$d/jobs-1.json"
FX="$TMP/fx" recap collect --until "$UNTIL" > "$TMP/v.json" 2>/dev/null || fail "collect"
[[ "$(v '.projects["tacplus-dev/build"] | "\(.queue_s.n) \(.queue_s.max) \(.waited_s.n) \(.waited_s.max)"')" == "3 30 3 39600" ]] || fail "build: $(v '.projects["tacplus-dev/build"]')"
lacks "$(v '.longest.queues[].job')" security-report
lacks "$(v '.items[].key')" "queue/tacplus-dev/build"
[[ "$(v .capacity.queue_minutes.max)" == 97 ]] || fail "capacity: $(v .capacity.queue_minutes)"
FX="$TMP/fx" recap classify "$TMP/v.json" --history "$FX/history" > "$TMP/vc.json" || fail "classify"
has "$(FX="$TMP/fx" recap report "$TMP/v.json" "$TMP/vc.json")" "| tacplus-dev/build | 3 | 1 | 0.5 | 660 |"
pass

# The plan pending 100 minutes behind reports (looper#104, 2026-11-06: 1h40m), and a kick
# 5 hours behind older kicks: each control job's queue its own item, over its threshold.
NAME=control-queues
variant 1600 "" 'map(if .id == 1600 then .created_at = "2026-11-01T21:20:00.000Z" | .started_at = "2026-11-01T23:00:00.000Z" | .status = "success"
                     elif .id == 1501 then .created_at = "2026-11-01T18:16:00.000Z" else . end)'
[[ "$(v '.control["looper-plan"] | "\(.unstarted) \(.queue_minutes.max)"')" == "0 100" ]] || fail "plan: $(v .control)"
has "$(v '.items[] | select(.key == "control-queue/looper-plan") | "\(.over) \(.summary)"')" "true looper-plan queued up to 100 min (p90 100, over 1 job; threshold 10 min): a control job waited for a runner, behind reports or an older kick"
has "$(v '.items[] | select(.key == "control-queue/looper-kick") | "\(.wait_hours) \(.summary)"')" "5.01 looper-kick queued up to 300 min (p90 300, over 2 jobs;"
pass

# A drift of a kind's requests from its use (looper#165): the request LOOPER_RECAP_REQUEST_RATIO times its
# pods' p90 or more (#84's 250m and 512Mi for a manager that used 20m and 90Mi: the pool full on paper,
# idle in fact), or the p90 over the request; a use under the floor (25m, 64Mi) counts as the floor.
NAME=requests-drift
variant 1703 's/requested cpu 50m, memory 256Mi$/requested cpu 250m, memory 512Mi/'
has "$(v '.items[] | select(.key == "requests/manager") | "\(.over) \(.summary)"')" "true manager pods (1): cpu requested 250m, used p50 20m, p90 20m, max 20m: the request 12.5 times the p90, the pool full on paper and idle in fact; memory requested 512Mi, used p50 90Mi, p90 90Mi, max 90Mi: the request 5.7 times the p90"
variant 1800 's/cpu 12m mean/cpu 180m mean/'
has "$(v '.items[] | select(.key == "requests/report") | .summary')" "report pods (1): cpu requested 100m, used p50 180m, p90 180m, max 180m: the p90 over the request by more than 10%, the scheduler holding less than the pods use (threshold 5 times, margin 10%;"
lacks "$(v '.items[] | select(.key == "requests/report") | .summary')" "memory"
# The p90 over its request by no more than LOOPER_RECAP_REQUEST_MARGIN (10%, cluster#53) is no item: 110m of 100m.
variant 1800 's/cpu 12m mean/cpu 110m mean/'
lacks "$(v '.items[].key')" "requests/report"
[[ "$(LOOPER_RECAP_REQUEST_MARGIN=0.05 FX="$TMP/fx" recap collect --until "$UNTIL" 2>/dev/null | jq -r '.items[] | select(.key == "requests/report") | .summary')" == *"over the request by more than 5%"*"margin 5%;"* ]] ||
  fail "LOOPER_RECAP_REQUEST_MARGIN=0.05: 110m is over 100m by more than 5%"
variant 1501 's/requested cpu 50m, memory 256Mi$/requested cpu 150m, memory 1Gi/'
has "$(v '.items[] | select(.key == "requests/control") | .summary')" "control pods (1): cpu requested 150m, used p50 6m, p90 6m, max 6m: the request 25 times the p90"
has "$(v '.items[] | select(.key == "requests/control") | .summary')" "memory requested 1024Mi"
[[ "$(LOOPER_RECAP_REQUEST_RATIO=7 FX="$TMP/fx" recap collect --until "$UNTIL" 2>/dev/null | jq -r '.items[] | select(.key == "requests/control") | .summary')" != *"cpu requested"* ]] ||
  fail "LOOPER_RECAP_REQUEST_RATIO=7: 150m is under 7 times the 25m floor"
pass

# The image at main's head is current only as main's build (looper#115): :main's digest that of
# main-<sha7>, which the pipelines run by digest; a :main pushed by another build is not.
image_variant() { # main-ccccccc's digest, none: not built
  rm -rf "$TMP/fx"; cp -r "$FX" "$TMP/fx"; local d="$TMP/fx/docker"
  sed -i 's/aaaaaaaaaaaa1111111111111111111111111111/cccccccccccc3333333333333333333333333333/' "$d/inspect.json"
  [[ -z "$1" ]] || jq --arg x "$1" '.digest = $x' "$d/manifest-main.json" > "$d/manifest-main-ccccccc.json"
  FX="$TMP/fx" recap collect --until "$UNTIL" > "$TMP/v.json" 2>/dev/null || fail "collect"
}
NAME=image-main-is-heads-build
image_variant "sha256:$(printf 'd1%.0s' {1..32})"
[[ "$(v '.image | "\(.current) \(.revision[0:12]) \(.digest == .head_digest) \(.missing)"')" == "true cccccccccccc true []" ]] || fail "image: $(v .image)"
[[ "$(v .sources.image)" == ok ]] || fail "sources: $(v .sources)"
lacks "$(v '.items[].key')" "image/"
recap report "$TMP/v.json" "$TMP/classes.json" > "$TMP/vr.md" || fail "report"
has "$(cat "$TMP/vr.md")" "Image: ghcr.io/tacplus-dev/looper:main is main's head's build (sha256:d1d1d1d1d1d1)."
pass

NAME=image-main-not-heads-build
image_variant "sha256:$(printf 'e2%.0s' {1..32})"
[[ "$(v '.image | "\(.current) \(.revision[0:12]) \(.digest[0:19]) \(.head_digest[0:19])"')" == "false cccccccccccc sha256:d1d1d1d1d1d1 sha256:e2e2e2e2e2e2" ]] || fail "image: $(v .image)"
has "$(v '.items[] | select(.key == "image/tacplus-dev/looper") | "\(.over) \(.count) \(.summary)"')" "true 1 ghcr.io/tacplus-dev/looper:main is not the build of main's head: its digest sha256:d1d1d1d1d1d1 against main-ccccccc's sha256:e2e2e2e2e2e2; the pipelines run main's attested build by digest (looper#115)"
recap report "$TMP/v.json" "$TMP/classes.json" > "$TMP/vr.md" || fail "report"
has "$(cat "$TMP/vr.md")" "Image: ghcr.io/tacplus-dev/looper:main is at main's head (cccccccccccc) but not its build: sha256:d1d1d1d1d1d1 against main-ccccccc's sha256:e2e2e2e2e2e2; the pipelines run main's attested build by digest (looper#115)."
# main-ccccccc not built yet: the same item, the source read.
image_variant ""
[[ "$(v '"\(.image.current) \(.image.head_digest) \(.sources.image)"')" == "false null ok" ]] || fail "image: $(v .image)"
has "$(v '.items[] | select(.key == "image/tacplus-dev/looper") | "\(.over) \(.summary)"')" "true ghcr.io/tacplus-dev/looper:main is not the build of main's head: its digest sha256:d1d1d1d1d1d1 against main-ccccccc not built;"
pass

# The release lines and backports (looper#275: thirty green backports sat two weeks unmerged and
# release/2.6 red unseen, its CI run only when dispatched). Every open pull request against a
# release/X.Y line, oldest first: ready when CLEAN (an UNKNOWN merge state read again), its checks
# green and its main issue (its branch's, else its description's "Backport of #n") closed, else why
# not; a pull request against main is none. Each line's newest patch tag (v2.6.10 past v2.6.9), its
# unreleased commits, and a supported line's (its .0 under twelve months old) latest completed CI run
# before the window's end: release/2.6's red since its last green, release/2.5's .0 too old to run.
NAME=backports-and-lines
J="$TMP/recap.json"
q() { jq -r "$1" "$J"; }
[[ "$(q '[.backports.tacplus.pulls[] | "\(.number) \(.ready) \(.age_days) \(.ready_days) \(.labelled)"] | join(", ")')" == \
   "371 false 18.1 null true, 367 true 12.7 12 false, 372 false 4.1 null false, 370 true 1.6 1.6 false" ]] || fail "pulls: $(q -c .backports.tacplus.pulls)"
[[ "$(q '[.backports.tacplus.pulls[] | "\(.number) #\(.issue) \(.why | join("; "))"] | join(", ")')" == \
   "371 #361 its merge state UNSTABLE; its checks not green, 367 #352 , 372 #362 its main issue #362 open, 370 #360 " ]] || fail "why: $(q -c .backports.tacplus.pulls)"
has "$(cat "$TMP/calls")" "gh api repos/tacplus-dev/tacplus/pulls/370"
lacks "$(q '.backports.tacplus.pulls[].number')" 373
[[ "$(q 'keys_unsorted | map(select(. == "backports")) | length') $(q '.backports | keys | join(" ")')" == "1 tacplus" ]] || fail "repos: $(q '.backports | keys')"
[[ "$(q '[.backports.tacplus.lines[] | "\(.line) \(.tag) \(.supported) \(.unreleased) \(.unreleased_days) \(.ci.state)"] | join(", ")')" == \
   "release/2.5 v2.5.3 false 0 null null, release/2.6 v2.6.10 true 2 5 red" ]] || fail "lines: $(q -c .backports.tacplus.lines)"
[[ "$(q '.backports.tacplus.lines[1].ci | "\(.run) \(.at) \(.last_green) \(.days)"')" == \
   "https://github.com/tacplus-dev/tacplus/actions/runs/30 2026-11-01T06:00:00Z 2026-10-25T06:00:00Z 0.9" ]] || fail "ci: $(q -c .backports.tacplus.lines[1].ci)"
has "$(q '.items[] | select(.key == "backports/tacplus") | "\(.count) \(.over) \(.summary)"')" \
  "2 true tacplus: 2 backport pull requests ready to merge (green, CLEAN, the main issue closed), the oldest #367 (release/2.6) 12.7 days old"
has "$(q '.items[] | select(.key == "unreleased/tacplus/release/2.6") | "\(.over) \(.summary)"')" "true tacplus release/2.6: 2 commits past v2.6.10, the oldest 5 days"
has "$(q '.items[] | select(.key == "line-red/tacplus/release/2.6") | .summary')" "its latest ci.yml run failed (2026-11-01T06:00:00Z); last green 2026-10-25T06:00:00Z"
lacks "$(q '.items[].key')" "release/2.5"
recap report "$J" "$TMP/classes.json" > "$TMP/br.md" || fail "report"
has "$(cat "$TMP/br.md")" 'Backports ready to merge (looper#275: green, CLEAN, their main issue closed; oldest first; `backport:ready` over 2 days ready): [tacplus#367](https://github.com/tacplus-dev/tacplus/pull/367) release/2.6 12.7 days (ready 12); [tacplus#370](https://github.com/tacplus-dev/tacplus/pull/370) release/2.5 1.6 days.'
has "$(cat "$TMP/br.md")" "Release lines with unreleased merges: tacplus release/2.6 2 commits past v2.6.10 (the oldest 5 days)."
has "$(cat "$TMP/br.md")" "Supported lines' CI (dispatched nightly): tacplus release/2.6 [red](https://github.com/tacplus-dev/tacplus/actions/runs/30) 2026-11-01 (last green 2026-10-25)."
# A supported line with no run lately is stale: its dispatch did not run it.
rm -rf "$TMP/fx"; cp -r "$FX" "$TMP/fx"
jq '.workflow_runs |= map(select(.id == 20))' "$FX/gh/lineruns-tacplus-release_2.6.json" > "$TMP/fx/gh/lineruns-tacplus-release_2.6.json"
FX="$TMP/fx" recap collect --until "$UNTIL" > "$TMP/v.json" 2>/dev/null || fail "collect"
has "$(v '.items[] | select(.key == "line-stale/tacplus/release/2.6") | .summary')" "tacplus release/2.6: no ci.yml run in 7.9 days: the nightly dispatch did not run it"
lacks "$(v '.items[].key')" "line-red/"
# A line unreadable leaves the repository out, named; the rest read.
rm "$TMP/fx/gh/compare-tacplus-v2.6.10...release_2.6.json"
FX="$TMP/fx" recap collect --until "$UNTIL" > "$TMP/v.json" 2>/dev/null || fail "collect"
[[ "$(v '"\(.backports) \(.sources["github-backports"])"')" == "{} partial: tacplus (gh exit 1: gh: Not Found (HTTP 404))" ]] || fail "unreadable: $(v -c '.backports, .sources')"
pass

# A line's own pin (looper#282: tacplus release/2.0 to 2.5, cut before the pin rule, red 'no pin' on
# every branch release): release/2.6 pins its build image (build.lock), release/2.5 none. A supported
# line with no pin is an item and the report's "unpinned, skipped"; an unsupported one is neither.
NAME=lines-pins
J="$TMP/recap.json"
q() { jq -r "$1" "$J"; }
[[ "$(q '[.backports.tacplus.lines[] | "\(.line) \(.pinned)"] | join(", ")')" == "release/2.5 false, release/2.6 true" ]] || fail "pins: $(q -c .backports.tacplus.lines)"
has "$(cat "$TMP/calls")" "gh api repos/tacplus-dev/tacplus/contents/build.lock?ref=release%2F2.6"
lacks "$(q '.items[].key')" "unpinned/"
lacks "$(cat "$TMP/br.md")" "unpinned"
rm -rf "$TMP/fx"; cp -r "$FX" "$TMP/fx"; rm "$TMP/fx/gh/contents-tacplus-build.lock@release_2.6.json"
FX="$TMP/fx" recap collect --until "$UNTIL" > "$TMP/up.json" 2>/dev/null || fail "collect"
[[ "$(jq -r '[.backports.tacplus.lines[] | "\(.line) \(.pinned)"] | join(", ")' "$TMP/up.json")" == "release/2.5 false, release/2.6 false" ]] || fail "pins: $(jq -c .backports "$TMP/up.json")"
has "$(jq -r '.items[] | select(.key == "unpinned/tacplus/release/2.6") | "\(.over) \(.summary)"' "$TMP/up.json")" \
  "true tacplus release/2.6: unpinned, skipped: no build.lock nor tacplus.lock at its head, so the branch release starts no job for it (looper#282)"
lacks "$(jq -r '.items[].key' "$TMP/up.json")" "unpinned/tacplus/release/2.5"
recap classify "$TMP/up.json" > "$TMP/up-classes.json" 2>/dev/null || fail "classify"
recap report "$TMP/up.json" "$TMP/up-classes.json" > "$TMP/up.md" || fail "report"
has "$(cat "$TMP/up.md")" "With no pin (looper#282; the branch release starts no job for them, each one's relock filed): tacplus release/2.6: unpinned, skipped."
lacks "$(sed -n '/^## Recurring/,$p' "$TMP/up.md")" "unpinned/"
(( $(wc -l < "$TMP/up.md") <= $(wc -l < "$TMP/br.md") )) || fail "the pins took a line of the screen"
# A line whose pin cannot be read (another answer than a 404: its fixture a directory) leaves the
# repository out, named, never guessed.
mkdir "$TMP/fx/gh/contents-tacplus-build.lock@release_2.6.json"
FX="$TMP/fx" recap collect --until "$UNTIL" > "$TMP/v.json" 2>/dev/null || fail "collect"
[[ "$(jq -r '.backports | keys | join(" ")' "$TMP/v.json")" == "" ]] && has "$(jq -r '.sources["github-backports"]' "$TMP/v.json")" "partial: tacplus" ||
  fail "unreadable pin: $(jq -c '.backports, .sources' "$TMP/v.json")"
rmdir "$TMP/fx/gh/contents-tacplus-build.lock@release_2.6.json"
pass

# A line retired before its year (looper#292: operator's release/0.1, red against today's registry):
# main's release-lines.yaml retires release/2.6, supported by its .0's age, red and unpinned. It is
# reported unsupported and retired, its decision named, its CI neither read nor dispatched, and
# nothing filed for it: no red-line issue, no relock, no unreleased item. A malformed file leaves
# the repository out, named, never read as none.
NAME=lines-retired
rm -rf "$TMP/fx"; cp -r "$FX" "$TMP/fx"; rm "$TMP/fx/gh/contents-tacplus-build.lock@release_2.6.json"
rl() { printf '{"content": "%s", "encoding": "base64"}\n' "$(printf '%s\n' "$@" | base64 -w0)" > "$TMP/fx/gh/contents-tacplus-release-lines.yaml@main.json"; }
rl '# Lines retired before their year.' 'retired:' '  release/2.6: "2026-11-29, Jody: v3.0.0 carries all of it (tacplus-dev/tacplus#600)"'
: > "$TMP/calls"; FX="$TMP/fx" recap collect --until "$UNTIL" > "$TMP/rt.json" 2>/dev/null || fail "collect"
r() { jq -r "$1" "$TMP/rt.json"; }
[[ "$(r '[.backports.tacplus.lines[] | "\(.line) \(.supported) \(.retired) \(.ci) \(.unreleased)"] | join(", ")')" == \
   "release/2.5 false null null 0, release/2.6 false 2026-11-29, Jody: v3.0.0 carries all of it (tacplus-dev/tacplus#600) null 0" ]] || fail "lines: $(r -c .backports.tacplus.lines)"
has "$(cat "$TMP/calls")" "gh api repos/tacplus-dev/tacplus/contents/release-lines.yaml?ref=main"
lacks "$(cat "$TMP/calls")" "branch=release/2.6"
lacks "$(r '.items[].key')" "release/2.6"
[[ "$(r '.sources["github-backports"]')" == ok ]] || fail "source: $(r -c .sources)"
recap classify "$TMP/rt.json" > "$TMP/rt-classes.json" 2>/dev/null || fail "classify"
recap report "$TMP/rt.json" "$TMP/rt-classes.json" > "$TMP/rt.md" || fail "report"
has "$(cat "$TMP/rt.md")" "Supported lines' CI (dispatched nightly): none. Retired (main's release-lines.yaml, looper#292; unsupported, nothing filed nor built for them): tacplus release/2.6 (2026-11-29, Jody: v3.0.0 carries all of it (tacplus-dev/tacplus#600))."
lacks "$(cat "$TMP/rt.md")" "unpinned"
: > "$TMP/calls"; FX="$TMP/fx" recap act "$TMP/rt.json" > "$TMP/act.out" 2> "$TMP/act.err" || fail "act retired: $(cat "$TMP/act.err")"
lacks "$(cat "$TMP/calls")" "gh issue create"; lacks "$(cat "$TMP/calls")" "gh workflow run"
# The main fixture has none: every line as it was, no line retired.
[[ "$(q '[.backports.tacplus.lines[].retired] | unique | join(",")')" == "" ]] || fail "retired with no release-lines.yaml: $(q -c .backports.tacplus.lines)"
# Malformed, each: the repository left out, the file named.
for bad in 'retired: release/2.6' $'retired:\n  release/2.6:' $'retired:\n  main: "no"' $'retired:\n  release/2.6: "a"\n  release/2.6: "b"' \
           $'lines:\n  release/2.6: "a"' '  release/2.6: "a"' $'retired:\n  - release/2.6' $'retired:\n  release/2.6: "a'; do
  rl "$bad"
  FX="$TMP/fx" recap collect --until "$UNTIL" > "$TMP/v.json" 2>/dev/null || fail "collect: $bad"
  [[ "$(jq -r '.backports | keys | join(" ")' "$TMP/v.json")" == "" ]] &&
    has "$(jq -r '.sources["github-backports"]' "$TMP/v.json")" "partial: tacplus (release-lines.yaml on main is malformed: line " ||
    fail "malformed ($bad): $(jq -c '.backports, .sources' "$TMP/v.json")"
done
pass

# The open issues whose every Blocked-by is closed (looper#276: on 2026-11-28
# seventeen, ten behind a merged pull request the kicker never read as closed),
# oldest first, with their age, how long since their last blocker closed, and
# what else holds them: an issue or a pull request, merged or not, as GitHub's
# issues API says; one blocker open, another org's or a sentence's is none.
# Each approved one held by nothing else for over an hour is an item.
NAME=blockers-closed
J="$TMP/recap.json"
q() { jq -r "$1" "$J"; }
[[ "$(q '[.blockers_closed[] | "\(.repo)#\(.number) \(.age_days) \(.waiting_hours) \(.held | join("+"))"] | join(", ")')" == \
   "llmproxy#14 31.2 234.96 not approved, stratum#36 13.1 137 , cloud#110 7.7 146.96 Backed-off, oauth#9 5.1 75 needs-decision, registry#9 2.6 5.48 " ]] || fail "blockers_closed: $(jq -c .blockers_closed "$J")"
[[ "$(q '.blockers_closed[] | select(.number == 36) | .blockers | join(", ")')" == "tacplus#502 (pull request, merged), stratum#3" ]] || fail "blockers: $(jq -c .blockers_closed "$J")"
[[ "$(q '.blockers_closed[] | select(.repo == "oauth") | .blockers[0]')" == "tacplus#505 (pull request, closed unmerged)" ]] || fail "unmerged: $(jq -c .blockers_closed "$J")"
[[ "$(q '.sources["github-blockers"]')" == ok ]] || fail "source: $(q .sources)"
has "$(q '.items[] | select(.key == "blockers-closed/registry") | "\(.count) \(.over) \(.summary)"')" \
  "1 true registry: 1 approved issue not started with every Blocked-by closed, #9 for 5.48 h (its blockers tacplus#501 (pull request, merged))"
has "$(q '.items[].key')" "blockers-closed/stratum"
lacks "$(q '.items[].key')" "blockers-closed/cloud"
lacks "$(q '.items[].key')" "blockers-closed/llmproxy"
recap report "$J" "$TMP/classes.json" > "$TMP/bc.md" || fail "report"
has "$(cat "$TMP/bc.md")" "Open issues with every Blocked-by closed (looper#276; oldest first): [llmproxy#14](https://github.com/tacplus-dev/llmproxy/issues/14) 31.2 days old, its blockers closed 234.96 h (tacplus#503), held: not approved; "
has "$(cat "$TMP/bc.md")" "[registry#9](https://github.com/tacplus-dev/registry/issues/9) 2.6 days old, its blockers closed 5.48 h (tacplus#501 (pull request, merged)), not held: the kicker should have started it."
lacks "$(sed -n '/^## Recurring/,$p' "$TMP/bc.md")" "blockers-closed/"
pass

# The open blockers the open approved issues wait on (looper#317: on 2026-12-01,
# 225 of 238 not-started approved issues named 234 blockers, two release-branch
# pull requests held about 50 and nobody saw it), from the same Blocked-by lines
# and blockers' states: the most waited on first (then the oldest), each with
# its kind, title, age and waiters; a waiter not approved is none, another org's
# blocker beside one of the org's leaves the org's counted. Every open pull
# request among them over a day old, all of them, with its base branch: an item
# each, the hub's (no advice).
NAME=blockers-top
J="$TMP/recap.json"
q() { jq -r "$1" "$J"; }
[[ "$(q '.blockers_open | "\(.issues) \(.blockers)"')" == "5 3" ]] || fail "counts: $(jq -c .blockers_open "$J")"
[[ "$(q '[.blockers_open.top[] | "\(.ref) \(.kind) \(.age_days) \(.waiters) \(.waiting | join("+"))"] | join(", ")')" == \
   "tacplus#506 issue 18.1 3 alpha#40+gamma#42+kernel#33, tacplus#504 pull request 13 3 kernel#32+alpha#40+gamma#41, tacplus#507 pull request 0.5 1 gamma#42" ]] ||
  fail "top: $(jq -c .blockers_open.top "$J")"
[[ "$(q '.blockers_open.top[0] | "\(.title) \(.state) \(.created) \(.url)"')" == "Split the accounting writer open 2026-10-15T00:00:00Z https://github.com/tacplus-dev/tacplus/issues/506" ]] ||
  fail "top's first: $(jq -c '.blockers_open.top[0]' "$J")"
[[ "$(q '[.blockers_open.pulls[] | "\(.ref) \(.base) \(.age_days) \(.waiters)"] | join(", ")')" == "tacplus#504 release/2.6 13 3" ]] ||
  fail "pulls: $(jq -c .blockers_open.pulls "$J")"
has "$(q '.items[] | select(.key == "blocker-pr/tacplus/504") | "\(.count) \(.over) \(.summary) \(.evidence[0])"')" \
  "3 true tacplus#504: a pull request against release/2.6, open 13 days, blocks 3 approved issues (kernel#32, alpha#40, gamma#41): Backport the PAM fix to 2.6 https://github.com/tacplus-dev/tacplus/pull/504"
lacks "$(q '.items[].key')" "blocker-pr/tacplus/507"
lacks "$(grep '^gh api' "$TMP/calls")" "pulls/507"
recap report "$J" "$TMP/classes.json" > "$TMP/bt.md" || fail "report"
has "$(cat "$TMP/bt.md")" "Top blockers (looper#317; 5 approved issues wait on 3 open blockers; by their waiters): [tacplus#506](https://github.com/tacplus-dev/tacplus/issues/506) issue, 18.1 days old, 3 waiting (alpha#40, gamma#42, kernel#33): Split the accounting writer; [tacplus#504](https://github.com/tacplus-dev/tacplus/pull/504) pull request, 13 days old, 3 waiting (kernel#32, alpha#40, gamma#41): Backport the PAM fix to 2.6; "
has "$(cat "$TMP/bt.md")" "Pull requests blocking issues, open over 1 day (looper#317; all of them): [tacplus#504](https://github.com/tacplus-dev/tacplus/pull/504) against release/2.6, 13 days old, 3 waiting (kernel#32, alpha#40, gamma#41): Backport the PAM fix to 2.6."
lacks "$(sed -n '/^## Recurring/,$p' "$TMP/bt.md")" "blocker-pr/"
# The top so many (LOOPER_RECAP_TOP_BLOCKERS), the pull requests all over LOOPER_RECAP_PR_BLOCKER_DAYS.
LOOPER_RECAP_TOP_BLOCKERS=1 LOOPER_RECAP_PR_BLOCKER_DAYS=0.4 recap collect --until "$UNTIL" > "$TMP/bt.json" 2>/dev/null || fail "collect"
[[ "$(jq -r '[.blockers_open.top[].ref] | join(" ")' "$TMP/bt.json") / $(jq -r '[.blockers_open.pulls[] | "\(.ref) \(.base)"] | join(", ")' "$TMP/bt.json")" == \
   "tacplus#506 / tacplus#504 release/2.6, tacplus#507 main" ]] || fail "thresholds: $(jq -c .blockers_open "$TMP/bt.json")"
has "$(jq -r '.items[].key' "$TMP/bt.json")" "blocker-pr/tacplus/507"
recap report "$TMP/bt.json" "$TMP/classes.json" > "$TMP/bt.md" || fail "report"
has "$(cat "$TMP/bt.md")" "by their waiters): [tacplus#506](https://github.com/tacplus-dev/tacplus/issues/506) issue, 18.1 days old, 3 waiting (alpha#40, gamma#42, kernel#33): Split the accounting writer."
has "$(cat "$TMP/bt.md")" "Pull requests blocking issues, open over 0.4 days (looper#317; all of them): "
pass

# The rolling check's lag (looper#295: the org's check, one build slot, hours
# behind main and the merger's gate closed), per repository with a main-green:
# each first-parent merge of main in the window to the check's first verdict on
# it or a later head (a pending is none, a verdict after the window's end none,
# a merge's second parent not a head of main), or to the window's end. Its p90
# over 30 minutes is an item; tacplus, with no main-green, is not checked.
NAME=check-lag
J="$TMP/recap.json"
q() { jq -r "$1" "$J"; }
[[ "$(q '.check_lag | keys | join(" ")')" == looper ]] || fail "repositories: $(jq -c .check_lag "$J")"
[[ "$(q '.check_lag.looper | "\(.merges) \(.lag_minutes.p50) \(.lag_minutes.max) \(.unchecked) \(.oldest_unchecked_minutes) \(.main_green)"')" == "3 60 110 1 60 dddd22200000" ]] ||
  fail "looper: $(jq -c .check_lag.looper "$J")"
has "$(q '.items[] | select(.key == "check-lag/looper") | "\(.over) \(.wait_hours) \(.summary)"')" \
  "true 2 looper: the rolling check's lag p90 110 min over 3 merges (p50 60, max 110; threshold 30 min), 1 unchecked at the window's end"
LOOPER_RECAP_CHECK_LAG_MINUTES=111 recap collect --until "$UNTIL" > "$TMP/cl.json" 2>/dev/null || fail "collect"
lacks "$(jq -r '.items[].key' "$TMP/cl.json")" "check-lag/"
recap report "$J" "$TMP/classes.json" > "$TMP/cl.md" || fail "report"
has "$(cat "$TMP/cl.md")" "Rolling check lag (looper#295; a merge on main to the check's verdict on it or a later head, the longest first): looper p50 60, p90 110, max 110 min over 3 merges, 1 unchecked (the oldest 60 min)."
pass

# act (looper#275): backport:ready on #367 (ready 12 days), not on #370 (ready 1.6), off #371 (red);
# the label made first; one issue for the red release/2.6, none for release/2.5 (not supported);
# release/2.6's CI dispatched, release/2.5's not. An open issue for a red line gets no second one;
# a line green again closes it. A refused write is named and the rest still done.
NAME=act
: > "$TMP/calls"
recap act "$J" > "$TMP/act.out" 2> "$TMP/act.err" || fail "act: $(cat "$TMP/act.err")"
w="$(grep -E '^gh (label|pr edit|issue|workflow)' "$TMP/calls")"
[[ "$(cut -c1-60 <<<"$w")" == "$(printf '%s\n' "gh label create backport:ready --repo tacplus-dev/tacplus --co" "gh pr edit 367 --repo tacplus-dev/tacplus --add-label backport:" \
    "gh pr edit 371 --repo tacplus-dev/tacplus --remove-label backpor" "gh issue list --repo tacplus-dev/tacplus --state open --limit 1" \
    "gh issue list --repo tacplus-dev/tacplus --state open --limit 1" "gh issue create --repo tacplus-dev/tacplus --title release/2.6: " "gh workflow run ci.yml --repo tacplus-dev/tacplus --ref release/" | cut -c1-60)" ]] || fail "writes: $w"
has "$w" "gh workflow run ci.yml --repo tacplus-dev/tacplus --ref release/2.6"; lacks "$w" "release/2.5"
has "$w" "--title release/2.6: its CI is red --label bug --body The latest \`ci.yml\` run on \`release/2.6\` failed: https://github.com/tacplus-dev/tacplus/actions/runs/30 (2026-11-01T06:00:00Z). Its last green run: 2026-10-25T06:00:00Z."
has "$(cat "$TMP/calls")" "files one issue per red line (tacplus-dev/looper#275)"
has "$(cat "$TMP/act.out")" "tacplus-dev/tacplus#367: backport:ready (ready 12 days)"
has "$(cat "$TMP/act.out")" "tacplus-dev/tacplus#371: backport:ready off (its merge state UNSTABLE; its checks not green)"
has "$(cat "$TMP/act.out")" "tacplus-dev/tacplus: release/2.6: its CI is red: an issue filed"
rm -rf "$TMP/fx"; cp -r "$FX" "$TMP/fx"
echo '[{"number": 77, "title": "release/2.6: its CI is red"}, {"number": 78, "title": "release/2.6: its CI is red, or not"}]' > "$TMP/fx/gh/red-issues-tacplus.json"
: > "$TMP/calls"; FX="$TMP/fx" recap act "$J" > /dev/null 2>&1 || fail "act with an open issue"
lacks "$(cat "$TMP/calls")" "gh issue create"; lacks "$(cat "$TMP/calls")" "gh issue close"
jq '.backports.tacplus.lines[1].ci |= (.state = "green" | .run = "https://github.com/tacplus-dev/tacplus/actions/runs/41")' "$J" > "$TMP/green.json"
: > "$TMP/calls"; FX="$TMP/fx" recap act "$TMP/green.json" > "$TMP/act.out" 2>/dev/null || fail "act green"
has "$(cat "$TMP/calls")" "gh issue close 77 --repo tacplus-dev/tacplus --comment \`release/2.6\` is green again: https://github.com/tacplus-dev/tacplus/actions/runs/41"
lacks "$(cat "$TMP/calls")" "issue close 78"; has "$(cat "$TMP/act.out")" "tacplus-dev/tacplus#77: release/2.6 green again: closed"
: > "$TMP/calls"; rc=0; GH_FAIL="pr edit 367" recap act "$J" > "$TMP/act.out" 2> "$TMP/act.err" || rc=$?
[[ "$rc" == 1 ]] || fail "act with a refused write: exit $rc"
has "$(cat "$TMP/act.err")" "looper-recap: act: tacplus-dev/tacplus#367: backport:ready (ready 12 days): gh exit 1: HTTP 403: Resource not accessible by integration"
has "$(cat "$TMP/calls")" "gh workflow run ci.yml"
lacks "$(cat "$TMP/calls")" "has no build.lock: pin it"
# A supported line with no pin gets its relock (looper#282), labelled bug and approved, once; the
# unsupported release/2.5 none; a line pinned since closes its open one.
: > "$TMP/calls"; recap act "$TMP/up.json" > "$TMP/act.out" 2> "$TMP/act.err" || fail "act unpinned: $(cat "$TMP/act.err")"
has "$(cat "$TMP/calls")" "gh issue list --repo tacplus-dev/tacplus --state open --limit 100 --search in:title \"has no build.lock\" --json number,title"
has "$(cat "$TMP/calls")" "gh issue create --repo tacplus-dev/tacplus --title release/2.6 has no build.lock: pin it to the line's build image --label bug --label approved --body \`release/2.6\` has no \`build.lock\` (nor \`tacplus.lock\`) at its head: the build pipeline's branch release skips it (\`release/2.6: unpinned, skipped\`, tacplus-dev/looper#282)"
lacks "$(cat "$TMP/calls")" "release/2.5 has no build.lock"
has "$(cat "$TMP/act.out")" "tacplus-dev/tacplus: release/2.6: unpinned: its relock filed"
echo '[{"number": 90, "title": "release/2.6 has no build.lock: pin it to the line'"'"'s build image"}, {"number": 91, "title": "release/2.5 has no build.lock: pin it to the line'"'"'s build image"}]' > "$TMP/fx/gh/relock-issues-tacplus.json"
: > "$TMP/calls"; FX="$TMP/fx" recap act "$TMP/up.json" > /dev/null 2>&1 || fail "act with an open relock"
lacks "$(cat "$TMP/calls")" "has no build.lock: pin it to the line's build image --label"; lacks "$(cat "$TMP/calls")" "gh issue close 9"
: > "$TMP/calls"; FX="$TMP/fx" recap act "$J" > "$TMP/act.out" 2>/dev/null || fail "act pinned"
has "$(cat "$TMP/calls")" "gh issue close 90 --repo tacplus-dev/tacplus --comment \`release/2.6\` pins its build image now"
lacks "$(cat "$TMP/calls")" "issue close 91"; has "$(cat "$TMP/act.out")" "tacplus-dev/tacplus#90: release/2.6 pinned: closed"
pass

NAME=collect-without-credentials
env -u GITLAB_TOKEN -u LOOPER_RECAP_BUILD_TOKEN_SECRET LOOPER_BUILD_API=https://gitlab.test/api/v4 PATH="$TMP/bin:$PATH" \
  "$ROOT/looper-recap" collect --until "$UNTIL" > "$TMP/none.json" 2>/dev/null || fail "collect without a token failed"
[[ "$(jq -r '.sources["gitlab:tacplus-dev/looper"]' "$TMP/none.json")" == "unavailable: no GITLAB_TOKEN" ]] || fail "$(jq .sources "$TMP/none.json")"
lacks "$(jq -r '.sources | keys[]' "$TMP/none.json")" cloud
pass

# The build token: without its secret tacplus-dev/build is read with GITLAB_TOKEN (which its
# project refuses); a secret that cannot be read, or is not a version, is named, and
# tacplus-dev/build is not read with GITLAB_TOKEN instead.
NAME=collect-build-token
src() { jq -r --arg k "gitlab:$1" '.sources[$k]' "$TMP/b.json"; }
: > "$TMP/calls"
env -u LOOPER_RECAP_BUILD_TOKEN_SECRET "${ENVS[@]:0:3}" LOOPER_RECAP_PROJECTS="tacplus-dev/build tacplus-dev/looper" \
  "$ROOT/looper-recap" collect --until "$UNTIL" > "$TMP/b.json" 2>/dev/null || fail "collect"
[[ "$(src tacplus-dev/build)" == "unavailable: GET projects/tacplus-dev%2Fbuild/jobs: curl exit 22" && "$(src tacplus-dev/looper)" == ok ]] || fail "$(jq .sources "$TMP/b.json")"
lacks "$(cat "$TMP/calls")" gcloud
: > "$TMP/calls"
env "${ENVS[@]:0:3}" LOOPER_RECAP_BUILD_TOKEN_SECRET=projects/p1/secrets/recap-build-token/versions/4 LOOPER_RECAP_PROJECTS="tacplus-dev/build tacplus-dev/looper" \
  "$ROOT/looper-recap" collect --until "$UNTIL" > "$TMP/b.json" 2>/dev/null || fail "collect"
[[ "$(src tacplus-dev/build)" == "unavailable: the build token (projects/p1/secrets/recap-build-token/versions/4): gcloud exit 1" && "$(src tacplus-dev/looper)" == ok ]] ||
  fail "$(jq .sources "$TMP/b.json")"
lacks "$(cat "$TMP/calls")" tacplus-dev%2Fbuild
env "${ENVS[@]:0:3}" LOOPER_RECAP_BUILD_TOKEN_SECRET=recap-build-token LOOPER_RECAP_PROJECTS=tacplus-dev/build \
  "$ROOT/looper-recap" collect --until "$UNTIL" > "$TMP/b.json" 2>/dev/null || fail "collect"
[[ "$(src tacplus-dev/build)" == "unavailable: LOOPER_RECAP_BUILD_TOKEN_SECRET is not projects/<project>/secrets/<secret>/versions/<version>" ]] || fail "$(jq .sources "$TMP/b.json")"
pass

echo "looper-recap: all scenarios pass"
