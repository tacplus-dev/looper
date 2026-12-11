#!/usr/bin/env bash
# Copyright (c) 2026 Jody Scott
# SPDX-License-Identifier: Apache-2.0
#
# The looper image's own Dockerfile (looper#258): its base, the tacplus build
# image, is a literal ref pinned by digest by default (looper#234: immutable
# bases only), so looper-scan finds no unpinned FROM and the nightly relock
# reads it and moves it (to its line's newest dated build); and the image's
# tacplus line is the base image's own (its TACPLUS_LINE), written nowhere
# else, so the line it says and the line it is built on cannot drift apart.
# Run: tests/dockerfile.test.sh
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DF="${DOCKERFILE_TEST_FILE:-$ROOT/Dockerfile}"
NAME=""
fail() { echo "FAIL $NAME: $*" >&2; exit 1; }
pass() { echo "ok $NAME"; }

# The FROMs as looper-scan and the relock read them (one program in both).
eval "$(sed -n "/^DOCKERFILE_FROMS_AWK='/,/^}'\$/p" "$ROOT/looper-scan")"
[[ -n "${DOCKERFILE_FROMS_AWK:-}" ]] || { echo "FAIL: looper-scan has no DOCKERFILE_FROMS_AWK" >&2; exit 1; }
[[ "$DOCKERFILE_FROMS_AWK" == "$(sed -n "/^DOCKERFILE_FROMS_AWK='/,/^}'\$/p" "$ROOT/repo-looper" | sed "1s/^DOCKERFILE_FROMS_AWK='//; \$s/'\$//")" ]] ||
  { echo "FAIL: looper-scan and repo-looper read FROMs differently" >&2; exit 1; }
froms="$(awk "$DOCKERFILE_FROMS_AWK" "$DF")"

NAME="every FROM of the Dockerfile is pinned by digest: looper-scan reports no unpinned-from"
[[ -n "$froms" ]] || fail "no FROM read"
while IFS=$'\t' read -r fl _ _ ref _; do
  [[ "$ref" == *@sha256:* ]] || fail "Dockerfile:$fl: FROM $ref"
done <<<"$froms"
pass

NAME="the base is BUILD_IMAGE's default, a literal ref the relock reads (no ARG in it)"
base="$(awk -F '\t' '$5 == "BUILD_IMAGE"' <<<"$froms" | head -n 1)"
[[ -n "$base" ]] || fail "no FROM \${BUILD_IMAGE} with a default: $froms"
IFS=$'\t' read -r _ pl raw ref _ <<<"$base"
[[ "$raw" == "$ref" ]] || fail "Dockerfile:$pl: $raw is built of ARGs ($ref)"
pass

NAME="BUILD_IMAGE is the tacplus build image at a line's tag, a patch's or a dated build's, by digest"
[[ "$ref" =~ ^ghcr\.io/tacplus-dev/tacplus/build:([0-9]+\.[0-9]+|[0-9]+\.[0-9]+\.[0-9]+|[0-9]{8}-[0-9a-f]{7,40})@sha256:[0-9a-f]{64}$ ]] ||
  fail "Dockerfile:$pl: $ref"
pass

NAME="the image's tacplus line is its base's TACPLUS_LINE, written nowhere else"
! grep -nE '^[[:space:]]*ARG[[:space:]].*\bTACPLUS_LINE\b' "$DF" || fail "an ARG TACPLUS_LINE can drift from BUILD_IMAGE's line"
grep -qE '^ENV .*\bLOOPER_TACPLUS_LINE=\$\{TACPLUS_LINE\}( |$)' "$DF" || fail "LOOPER_TACPLUS_LINE is not the base's TACPLUS_LINE"
grep -qF 'test -n "${TACPLUS_LINE:-}"' "$DF" || fail "the build does not fail on a base that names no TACPLUS_LINE"
pass

NAME="Codex's code-mode host is installed beside codex, from codex's release, verified for each architecture"
# Without it codex 0.174 answers text and runs no tool call (tacplus-dev/tacplus#1169, 2026-12-09).
for a in ARM64 AMD64; do
  grep -qE "^[[:space:]]*(ARG[[:space:]]+)?CODEX_HOST_${a}_SHA256=[0-9a-f]{64}( |\\\\|\$)" "$DF" || fail "no pinned CODEX_HOST_${a}_SHA256"
done
grep -qF 'host="codex-code-mode-host-$arch-unknown-linux-musl"' "$DF" || fail "the host is not the musl build for the image's architecture"
grep -qF '/releases/download/rust-v$CODEX_VERSION/$host.tar.gz' "$DF" || fail "the host is not fetched from codex's own release"
grep -qF 'echo "$hostsum  $d/host.tgz" | sha256sum -c -' "$DF" || fail "the host archive is not verified"
grep -qF 'install -m 0755 "$d/$host" /usr/local/bin/codex-code-mode-host' "$DF" || fail "the host is not at /usr/local/bin/codex-code-mode-host, where codex looks"
grep -qF "codex-code-mode-host --help | grep -q 'grpc+stdio'" "$DF" || fail "the build does not run the host it installed"
pass

NAME="the image's own go is GO_TOOLCHAIN, the Go looper-scan's govulncheck judges the standard library by (tacplus#1169)"
grep -q '^ARG GO_TOOLCHAIN=go[0-9]' "$DF" || fail "no ARG GO_TOOLCHAIN default"
grep -q 'cp -a "$r" /usr/local/go;' "$DF" || fail "the base's GOROOT is not replaced by GO_TOOLCHAIN's"
grep -q '"$(GOTOOLCHAIN=local go env GOVERSION)" = "$GO_TOOLCHAIN"' "$DF" || fail "the build does not check the image's go is GO_TOOLCHAIN"
pass

NAME="every Go program the image ships is built with GO_TOOLCHAIN and x/net X_NET_VERSION or later, the base's included (tacplus#1169)"
grep -q '^ARG GO_TOOLCHAIN=[^ ]* GLAB_VERSION=[^ ]* X_NET_VERSION=[0-9]' "$DF" || fail "no ARG X_NET_VERSION default beside GO_TOOLCHAIN"
grep -q "^ARG DOCKER_CLI_VERSION=" "$DF" || fail "no ARG DOCKER_CLI_VERSION: the base's docker is not rebuilt"
grep -q "for b in docker buildkit-runc rootlesskit protoc-gen-go protoc-gen-go-grpc; do" "$DF" || fail "the build does not check the base's programs it rebuilt"
for b in docker buildkit-runc rootlesskit; do grep -qF -- "-o /usr/local/bin/$b" "$DF" || fail "$b is not rebuilt into /usr/local/bin"; done
for m in protobuf/cmd/protoc-gen-go grpc/cmd/protoc-gen-go-grpc; do grep -qF "go-fetch install -n \"google.golang.org/$m@v" "$DF" || fail "google.golang.org/$m is not rebuilt"; done
grep -qF 'go version "/usr/local/bin/$b" | grep -qx "/usr/local/bin/$b: $GO_TOOLCHAIN"; done; \' "$DF" || fail "the rebuilt programs' Go is not checked"
grep -qF 'go version -m /usr/local/bin/docker | grep -q "github.com/docker/distribution[[:space:]]*v$DOCKER_DISTRIBUTION_VERSION+incompatible[[:space:]]"' "$DF" ||
  fail "docker's github.com/docker/distribution (GO-2026-6778) is not checked"
grep -q 'go install[^|]*glab@' "$DF" && fail "glab is installed from its release's go.mod, which cannot require X_NET_VERSION"
grep -q 'go install[^|]*syft@' "$DF" && fail "syft is installed from its release's go.mod, which cannot require X_NET_VERSION"
n="$(grep -c -- '-require "golang.org/x/net@v$X_NET_VERSION"' "$DF")"
[ "$n" -ge 6 ] || fail "x/net X_NET_VERSION is required in $n modules, not the 6 of glab, gh, buildkitd, Trivy, gosec, Syft"
for b in glab gh trivy; do
  grep -qF "go version -m /usr/local/bin/$b | grep -q \"golang.org/x/net[[:space:]]*v\$X_NET_VERSION[[:space:]]\"" "$DF" || fail "$b's x/net is not checked"
done
grep -qF 'go version -m "/usr/local/bin/$b" | grep -q "golang.org/x/net[[:space:]]*v$X_NET_VERSION[[:space:]]"' "$DF" || fail "buildkitd's x/net is not checked"
grep -qF 'for b in gosec syft; do atleast "$b" golang.org/x/net "$X_NET_VERSION"; done' "$DF" || fail "gosec's and syft's x/net are not checked"
pass
