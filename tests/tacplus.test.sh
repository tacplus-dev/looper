#!/usr/bin/env bash
# Copyright (c) 2026 Jody Scott
# SPDX-License-Identifier: Apache-2.0
#
# The looper image's tacplus (looper#15; tacplus-dev/roadmap
# decisions/deterministic-builds-2026-10-27.md): its base build image's own
# launcher, which runs the release a repository pins, natively, for a model to
# learn its commands; a build, never the model's run, is the verdict. The
# looper's wrapper (a release in a sibling container, looper#27) is gone: the
# repository holds none, the Dockerfile copies none, and looper-smoke refuses
# an image whose tacplus is not its base's.
# Run: tests/tacplus.test.sh
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/hermetic.sh"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
fail() { echo "FAIL: $NAME: $*" >&2; exit 1; }
pass() { echo "ok: $NAME"; }

NAME="no wrapper: the repository has no tacplus of its own, and the image copies none"
[[ ! -e "$ROOT/tacplus" ]] || fail "$ROOT/tacplus exists"
copied="$(sed -n -E 's/^COPY (--[^ ]+ )*//p' "$ROOT/Dockerfile")"
! grep -qE '(^| )tacplus( |$)' <<<"$copied" || fail "the Dockerfile copies a tacplus: $(grep -E '(^| )tacplus( |$)' <<<"$copied")"
pass

# looper-smoke with a stub PATH: its first check is tacplus against the base
# image's binaries; past it, it stops at the next tool the stub lacks.
mkdir -p "$TMP/bin"
for b in bash env sed awk cut sha256sum dirname cat head; do ln -s "$(command -v "$b")" "$TMP/bin/$b"; done
printf '#!/bin/sh\n# the base build image'"'"'s launcher\n' > "$TMP/base-tacplus"
printf '#!/bin/sh\n# a wrapper\n' > "$TMP/wrapper"
chmod +x "$TMP/base-tacplus" "$TMP/wrapper"
{ echo "# ghcr.io/tacplus-dev/tacplus/build:2.7@sha256:stub"; sha256sum "$TMP/base-tacplus" | sed "s|$TMP/base-tacplus|/usr/local/bin/tacplus|"; } > "$TMP/base.sha256"
smoke() { PATH="$TMP/bin" LOOPER_BASE_BINARIES="$TMP/base.sha256" "$ROOT/looper-smoke" 2>&1 || true; }

NAME="looper-smoke: a tacplus that is not the base image's own is refused"
cp "$TMP/wrapper" "$TMP/bin/tacplus"
out="$(smoke)"
grep -qF "is not the base build image's own launcher: the looper image adds no tacplus (looper#15)" <<<"$out" || fail "$out"
pass

NAME="looper-smoke: the base image's own tacplus passes its check"
cp "$TMP/base-tacplus" "$TMP/bin/tacplus"
out="$(smoke)"
! grep -qF "tacplus" <<<"$out" || fail "$out"
grep -qF "missing: claude" <<<"$out" || fail "it did not go on to the tools: $out"
pass

NAME="looper-smoke: no tacplus, or a base that names none, is refused"
rm "$TMP/bin/tacplus"
grep -qF "missing: tacplus (the base build image's launcher)" <<<"$(smoke)" || fail "$(smoke)"
cp "$TMP/base-tacplus" "$TMP/bin/tacplus"; echo "# not a tacplus build image" > "$TMP/base.sha256"
grep -qF "names no tacplus: the base is no tacplus build image" <<<"$(smoke)" || fail "$(smoke)"
pass
