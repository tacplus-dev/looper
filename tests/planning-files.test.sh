#!/usr/bin/env bash
# Copyright (c) 2026 Jody Scott
# SPDX-License-Identifier: Apache-2.0
#
# planning-files-check, the CI check of the four planning files, against a
# scratch repository: it fails on a missing file and on an edited or removed
# HISTORY.md line, passes on an appended one, and only warns on a missing
# ROADMAP.md.
# Run: tests/planning-files.test.sh
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
unset PLANNING_FILES_REPO PLANNING_FILES_EXEMPTIONS BUILD_REPO   # each scenario names its own (a build sets BUILD_REPO)
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

fail() { echo "FAIL $NAME: $*" >&2; exit 1; }
pass() { echo "ok $NAME"; }
scenario() { # name: a repository with the four files, HISTORY.md with two entries
  NAME="$1"; R="$TMP/$1"; git init -q -b main "$R"; cd "$R"
  for f in ROADMAP STATE PROPOSALS; do echo "# $f" > "$f.md"; done
  printf '# History: x\n\n- 2026-10-01 agent decision one (a)\n- 2026-10-02 looper issue two (#2, abc1234)\n' > HISTORY.md
  git add -A && git commit -q -m base; BASE="$(git rev-parse HEAD)"
}
commit() { git add -A && git commit -q --allow-empty -m change; }
check() { OUT="$("$ROOT/planning-files-check" "$@" 2>&1)"; }
passes() { check "$@" || fail "expected a pass: $OUT"; }
fails() { if check "$@"; then fail "expected a failure: $OUT"; fi; }
has() { grep -qF -- "$1" <<<"$OUT" || fail "expected \"$1\" in: $OUT"; }

scenario appended
echo '- 2026-10-03 looper issue three (#3, def5678)' >> HISTORY.md; commit
passes "$BASE"; has "planning-files-check: ok"
pass

scenario unchanged
echo more >> STATE.md; commit
passes "$BASE"
pass

scenario edited
sed -i 's/decision one/decision 1/' HISTORY.md; commit
fails "$BASE"; has "::error file=HISTORY.md,line=3::"; has "append-only"
pass

scenario removed-line
sed -i '/issue two/d' HISTORY.md; commit
fails "$BASE"; has "HISTORY.md changed other than by lines added at its end"
pass

scenario inserted-line
sed -i '3i - 2026-10-01 agent decision zero (z)' HISTORY.md; commit
fails "$BASE"
pass

scenario removed-file
git rm -q HISTORY.md; commit
fails "$BASE"; has "HISTORY.md is missing"; has "HISTORY.md was removed"
pass

scenario missing-state
git rm -q STATE.md; commit
fails "$BASE"; has "::error file=STATE.md::"
fails; has "STATE.md is missing"
pass

scenario missing-proposals
git rm -q PROPOSALS.md; commit
fails
pass

# Bootstrap: no ROADMAP.md yet passes, with a warning.
scenario no-roadmap
git rm -q ROADMAP.md; commit
passes "$BASE"; has "::warning file=ROADMAP.md::"
pass

# HISTORY.md new since BASE (the repository's first) is all appended.
scenario created
git rm -q HISTORY.md; commit; BASE="$(git rev-parse HEAD)"
printf '# History: x\n\n- 2026-10-03 looper issue three (#3, def5678)\n' > HISTORY.md; commit
passes "$BASE"
pass

# A file without a final newline still takes lines at its end.
scenario no-final-newline
printf '%s' "$(cat HISTORY.md)" > HISTORY.md; commit; BASE="$(git rev-parse HEAD)"
printf '\n- 2026-10-03 looper issue three (#3, def5678)\n' >> HISTORY.md; commit
passes "$BASE"
pass

# No base (a new branch's push: all zeros, or none): only presence is checked.
scenario no-base
sed -i 's/decision one/decision 1/' HISTORY.md; commit
passes 0000000000000000000000000000000000000000
passes
check 1111111111111111111111111111111111111111 || fail "unknown base: $OUT"; has "::warning file=HISTORY.md::"
pass

# No GitHub Actions (looper#18; tacplus-dev/roadmap decisions/ci-on-gitlab-2026-10-27.md): a
# workflow fails unless the exemption list names it for this repository (or
# for every one, *), and an exempt one is listed with its why.
printf '%s\n' '# a comment' '' '* planning-files.yml looper#18: until each half' \
  'demo keep.yml decisions/x.md: the hub' 'other only-there.yml looper#18: not demo' > "$TMP/exemptions"
wf() { PLANNING_FILES_REPO=demo PLANNING_FILES_EXEMPTIONS="$TMP/exemptions" "$@"; }

scenario workflow-none
wf passes "$BASE"; has "planning-files-check: ok"
pass

scenario workflow-added
mkdir -p .github/workflows; echo 'name: ci' > .github/workflows/ci.yml; commit
wf fails "$BASE"; has "::error file=.github/workflows/ci.yml::"; has "GitHub Actions are retired"
wf fails; has "::error file=.github/workflows/ci.yml::"
pass

scenario workflow-nested
mkdir -p .github/workflows/sub; echo x > .github/workflows/sub/keep.yml; commit
wf fails "$BASE"; has "::error file=.github/workflows/sub/keep.yml::"
pass

scenario workflow-exempt
mkdir -p .github/workflows; for f in planning-files keep; do echo "name: $f" > ".github/workflows/$f.yml"; done; commit
wf passes "$BASE"; has "planning-files-check: ok"
has "::warning file=.github/workflows/keep.yml::exempt: decisions/x.md: the hub"
has "::warning file=.github/workflows/planning-files.yml::exempt: looper#18: until each half"
pass

scenario workflow-other-repository
mkdir -p .github/workflows; echo x > .github/workflows/only-there.yml; commit
wf fails "$BASE"; has "::error file=.github/workflows/only-there.yml::"
PLANNING_FILES_REPO=other PLANNING_FILES_EXEMPTIONS="$TMP/exemptions" passes "$BASE"
pass

# The repository is named, else read from origin's URL; an unknown one is
# exempt from nothing but *'s entries.
scenario workflow-origin
git remote add origin https://github.com/tacplus-dev/demo.git
mkdir -p .github/workflows; echo x > .github/workflows/keep.yml; commit
PLANNING_FILES_EXEMPTIONS="$TMP/exemptions" passes "$BASE"
git remote set-url origin git@github.com:tacplus-dev/stranger
PLANNING_FILES_EXEMPTIONS="$TMP/exemptions" fails "$BASE"; has "::error file=.github/workflows/keep.yml::"
pass

# An exemption list that cannot be read fails: no workflow passes unchecked.
scenario workflow-no-list
mkdir -p .github/workflows; echo x > .github/workflows/keep.yml; commit
PLANNING_FILES_REPO=demo PLANNING_FILES_EXEMPTIONS="$TMP/none" fails "$BASE"; has "exemption list"
pass

# This repository's own list: each entry a repository, a file and its why.
NAME=exemption-list
bad="$(awk '!/^#/ && NF && (NF < 3 || index($0, ": ") == 0)' "$ROOT/workflow-exemptions")"
[[ -z "$bad" ]] || fail "an entry without its why (<repository> <file> <decision or issue>: <why>): $bad"
pass

echo "planning-files-check: all scenarios pass"
