# Copyright (c) 2026 Jody Scott
# SPDX-License-Identifier: Apache-2.0
#
# The looper image: the tacplus build image (every SDK, protoc and every
# plugin, just, gh, the docker CLI, gcloud: the complete build environment)
# plus the claude CLI and the looper scripts. Published as
# ghcr.io/tacplus-dev/looper.
#
# No tacplus binary (Jody 2026-10-26): `tacplus` here is a wrapper that runs the
# release the repository pins (else its MAJOR.MINOR floor's latest patch) in the
# build image of that line, as a sibling container on the host's docker socket
# (looper#27; the tacplus/tacplus compiler image is retired, tacplus#193);
# looper-smoke generates Go with it. No credential is baked in: GH_TOKEN,
# CLAUDE_CODE_OAUTH_TOKEN and GITLAB_TOKEN are the pipeline's CI variables,
# given at run time.
#
# The build pipeline's jobs (gitlab.com/tacplus-dev/build) run looper-build in
# this image too, with none of the loopers' credentials and no agent at work:
# its gates run in each repository's pinned build image (looper#17).
#
# The build pipeline's security checks run looper-scan in this image too, with
# its scanners (looper#49).
#
# The build environment follows the newest released tacplus line (the project's
# rule: a MAJOR.MINOR, never a patch pin), its build image pinned by digest
# (looper#234, #258: a release builds no floating tag), a literal the nightly
# relock reads and moves to the line's newest build. The line is written here
# alone: the image's (LOOPER_TACPLUS_LINE) is its base's own TACPLUS_LINE.
ARG BUILD_IMAGE=ghcr.io/tacplus-dev/tacplus/build:20261202-7b5a97d@sha256:94122edc10408bb0805862dad60b83c5a0be4255c35389d42c23618a37090118
ARG CLAUDE_CODE_VERSION=2.1.308

FROM ${BUILD_IMAGE}
ARG CLAUDE_CODE_VERSION
LABEL org.opencontainers.image.title="looper" \
      org.opencontainers.image.description="tacplus-dev looper: the tacplus build image plus the claude CLI and the per-repository looper; tacplus runs in the build image of its line" \
      org.opencontainers.image.source="https://github.com/tacplus-dev/looper" \
      org.opencontainers.image.licenses="Apache-2.0"
# The base image's own binaries, before this file adds any (looper#167): each
# file of its /usr/local/bin by sha256, under its name, for the scan below to
# say which of the image's binaries are tacplus-dev/tacplus's to fix.
ARG BUILD_IMAGE
RUN test -n "${TACPLUS_LINE:-}" || { echo "$BUILD_IMAGE names no TACPLUS_LINE: no tacplus build image" >&2; exit 1; }; \
    mkdir -p /usr/local/share/looper && \
    { echo "# $BUILD_IMAGE"; find /usr/local/bin -type f -exec sha256sum {} + | LC_ALL=C sort -k2; } > /usr/local/share/looper/base-image.sha256
RUN command -v jq >/dev/null || { apt-get update && apt-get install -y --no-install-recommends jq && rm -rf /var/lib/apt/lists/*; }
# openssl: the nonce of each prompt (repo-looper, looper#40).
RUN command -v openssl >/dev/null || { apt-get update && apt-get install -y --no-install-recommends openssl && rm -rf /var/lib/apt/lists/*; }
# npm, replaced by a fixed release (looper#186): build:2.8 ships npm 11.21.1, whose
# bundled ip-address 10.7.2 has GHSA-rxp7-6hxx-x8q5 (fixed in 10.7.4); 11.21.3
# bundles 10.7.5. Replaced before the claude CLI's install, which it runs; the
# build checks the bundled ip-address is 10.7.4 or later. Drop it when build:2.8
# itself carries npm 11.21.3 or later.
ARG NPM_VERSION=11.21.3
RUN npm install -g "npm@${NPM_VERSION}" && npm cache clean --force && \
    npm --version | grep -qxF "$NPM_VERSION" && \
    v="$(jq -r .version "$(npm root -g)/npm/node_modules/ip-address/package.json")"; \
    test -n "$v" && test "$(printf '%s\n' 10.7.4 "$v" | sort -V | head -n1)" = 10.7.4 || \
      { echo "npm $(npm --version 2>/dev/null || echo ?): ip-address ${v:-?}, not $NPM_VERSION with 10.7.4 or later (GHSA-rxp7-6hxx-x8q5)" >&2; exit 1; }
RUN npm install -g "@anthropic-ai/claude-code@${CLAUDE_CODE_VERSION}" && npm cache clean --force
# Codex's upstream release archives, pinned and verified for each image architecture:
# codex, and the code-mode host from the same release, beside it. codex 0.174 runs
# every tool call (a shell command included) through /usr/local/bin/codex-code-mode-host
# and, without it, answers text but runs nothing ("failed to spawn code-mode host";
# tacplus-dev/tacplus#1169, 2026-12-09).
ARG CODEX_VERSION=0.174.0 \
    CODEX_ARM64_SHA256=0e9d1672dababe7ff0acdb78126d44faefaba7481805e7f1adad6f96e371275f \
    CODEX_AMD64_SHA256=f724403204e9c42ce4d4f7d4a3de15b1d7aadb267cd0dd86e1f8d6e6da54aca1 \
    CODEX_HOST_ARM64_SHA256=3aa036ef5704bd69b6a879a2cd660269fb34419423773fbbe0fe491109b25198 \
    CODEX_HOST_AMD64_SHA256=9cdd310f36f72e7cab61856a9e21820512235bd41923eab1f86cf73623d11e74
RUN set -eu; case "$(dpkg --print-architecture)" in \
      arm64) arch=aarch64; sum="$CODEX_ARM64_SHA256"; hostsum="$CODEX_HOST_ARM64_SHA256" ;; \
      amd64) arch=x86_64; sum="$CODEX_AMD64_SHA256"; hostsum="$CODEX_HOST_AMD64_SHA256" ;; \
      *) exit 1 ;; esac; \
    d="$(mktemp -d)"; name="codex-$arch-unknown-linux-musl"; host="codex-code-mode-host-$arch-unknown-linux-musl"; \
    curl -fsSL -o "$d/codex.tgz" "https://github.com/openai/codex/releases/download/rust-v$CODEX_VERSION/$name.tar.gz"; \
    curl -fsSL -o "$d/host.tgz" "https://github.com/openai/codex/releases/download/rust-v$CODEX_VERSION/$host.tar.gz"; \
    echo "$sum  $d/codex.tgz" | sha256sum -c -; \
    echo "$hostsum  $d/host.tgz" | sha256sum -c -; \
    tar -xzf "$d/codex.tgz" -C "$d"; install -m 0755 "$d/$name" /usr/local/bin/codex; \
    tar -xzf "$d/host.tgz" -C "$d"; install -m 0755 "$d/$host" /usr/local/bin/codex-code-mode-host; \
    codex --version | grep -qx "codex-cli $CODEX_VERSION"; \
    codex-code-mode-host --help | grep -q 'grpc+stdio'; rm -rf "$d"
# glab: the model's way to GitLab issues on a GitLab-hosted instance (SeaBeam's,
# looper#29), as gh is on GitHub; the looper itself calls GitLab's API with curl.
# Built here with GO_TOOLCHAIN (below) by its module checksum, as the scanners
# are: the release binary is built with go1.27.3, whose net/http has GO-2026-6859
# (looper#159). Its version as the release sets it (.goreleaser.yml; glab prints
# it without the v), its symbol table kept as Trivy's.
# Each Go step fetches first, through go-fetch (looper#169): its toolchain, then
# every module it builds (go install -n, or the module made here's go mod tidy),
# over HTTP/1.1, each fetch retried: two builds in a row failed on an HTTP/2
# stream reset from proxy.golang.org and sum.golang.org. It builds from the
# module cache so filled, offline: a go install's GOPROXY is the cache's
# download directory (its checksums still checked by sum.golang.org's tiles
# there), and a module made here builds what its go mod tidy fetched.
COPY go-fetch /usr/local/lib/looper/
# The image's own go is GO_TOOLCHAIN too (tacplus#1169): looper-scan's govulncheck judges the standard
# library of every module it scans by the go on PATH, so a base whose go is older reports that go's
# advisories (GO-2026-7037..7052 on go1.27.4) against code the build image's newer go builds. The
# toolchain is go-fetch's download (its checksum from sum.golang.org), copied over the base's GOROOT.
# X_NET_VERSION: golang.org/x/net at least this in every Go program this file builds whose release
# requires an older one (GO-2026-7051, IDNA, fixed in v0.64.0; tacplus#1169): glab, gh, buildkitd,
# Trivy, gosec and Syft, each in a module that requires it, each checked below. Drop a program's
# requirement when its release requires X_NET_VERSION or later.
# glab in a module made here (as gh below), so that it can require X_NET_VERSION.
ARG GO_TOOLCHAIN=go1.27.5 GLAB_VERSION=1.130.0 X_NET_VERSION=0.64.0
RUN set -eu; d="$(mktemp -d)"; export PATH="$PATH:/usr/local/lib/looper"; \
    GOTOOLCHAIN="$GO_TOOLCHAIN" go-fetch version; \
    r="$(GOTOOLCHAIN="$GO_TOOLCHAIN" go env GOROOT)"; \
    if [ "$r" != /usr/local/go ]; then rm -rf /usr/local/go; cp -a "$r" /usr/local/go; chmod -R u+w /usr/local/go; fi; \
    [ "$(GOTOOLCHAIN=local go env GOVERSION)" = "$GO_TOOLCHAIN" ] || { echo "the image's go is not $GO_TOOLCHAIN" >&2; exit 1; }; \
    (cd "$d"; export GOTOOLCHAIN="$GO_TOOLCHAIN" GOFLAGS=-mod=mod; c=gitlab.com/gitlab-org/cli; \
      go mod init looper.local/glab 2>/dev/null; \
      go mod edit -require "$c@v$GLAB_VERSION" -tool "$c/cmd/glab" -require "golang.org/x/net@v$X_NET_VERSION"; \
      go-fetch mod tidy; go build -ldflags "-w -X main.version=v$GLAB_VERSION" -o /usr/local/bin/glab "$c/cmd/glab"); \
    go clean -cache -modcache; rm -rf "$d"; glab --version | grep -q "^glab $GLAB_VERSION "; \
    go version /usr/local/bin/glab | grep -qx "/usr/local/bin/glab: $GO_TOOLCHAIN"; \
    go version -m /usr/local/bin/glab | grep -q "golang.org/x/net[[:space:]]*v$X_NET_VERSION[[:space:]]"
# gh, replaced (looper#199): build:2.8's gh (2.103.2) has
# go.opentelemetry.io/otel/trace v1.44.0 (GO-2026-6974) and
# github.com/gorilla/websocket v1.5.3 (GO-2026-6278, fixed in an untagged
# commit). 2.105.0 requires otel v1.47.0 but still websocket v1.5.3: built here
# in a module made here with GH_WEBSOCKET_VERSION, a version upstream did not
# test (only gh codespace uses it), after the record above, so the scan says it
# is this image's. Its version as the release sets it (.goreleaser.yml), its
# symbol table kept as Trivy's. Drop the override when a gh release requires
# the fixed websocket, and the step when build:2.8 itself carries a fixed gh
# (tacplus-dev/tacplus#969).
ARG GH_VERSION=2.105.0 GH_WEBSOCKET_VERSION=1.5.4-0.20240701034025-d67f41855da4
RUN set -eu; d="$(mktemp -d)"; export PATH="$PATH:/usr/local/lib/looper"; \
    (cd "$d"; export GOTOOLCHAIN="$GO_TOOLCHAIN" GOFLAGS=-mod=mod; c=github.com/cli/cli/v2; \
      go-fetch version; go mod init looper.local/gh 2>/dev/null; \
      go mod edit -require "$c@v$GH_VERSION" -tool "$c/cmd/gh" -require "github.com/gorilla/websocket@v$GH_WEBSOCKET_VERSION" \
        -require "golang.org/x/net@v$X_NET_VERSION"; \
      go-fetch mod tidy; go build -ldflags "-w -X $c/internal/build.Version=$GH_VERSION" -o /usr/local/bin/gh "$c/cmd/gh"); \
    gh --version | grep -q "^gh version $GH_VERSION"; \
    go version /usr/local/bin/gh | grep -qx "/usr/local/bin/gh: $GO_TOOLCHAIN"; \
    go version -m /usr/local/bin/gh | grep -q "github.com/gorilla/websocket[[:space:]]*v$GH_WEBSOCKET_VERSION[[:space:]]"; \
    go version -m /usr/local/bin/gh | grep -q "golang.org/x/net[[:space:]]*v$X_NET_VERSION[[:space:]]"; \
    for m in otel otel/trace; do v="$(go version -m /usr/local/bin/gh | awk -v m="go.opentelemetry.io/$m" '$1 == "dep" && $2 == m { print $3 }')"; \
      test -n "$v" && test "$(printf '%s\n' v1.47.0 "$v" | sort -V | head -n1)" = v1.47.0 || \
        { echo "gh: go.opentelemetry.io/$m ${v:-missing}, not v1.47.0 or later" >&2; exit 1; }; done; \
    gh help api >/dev/null; \
    go clean -cache -modcache; rm -rf "$d"
# buildkitd and buildctl, replaced as gh is (looper#270): build:2.8's (BuildKit
# 0.34.2, tacplus-dev/tacplus#315) have go.opentelemetry.io/otel v1.46.0 and
# otel/sdk v1.46.0, and call their GO-2026-6975 (baggage.Parse) and
# GO-2026-6974 (attrnorm.Truncate), fixed in v1.47.0. Built here from BuildKit's
# module at the base's version, its source by its module checksum, in its own
# go.mod (its excludes kept) with BUILDKIT_OTEL_VERSION and the base's go-archive
# and x/net, the base's tags and version stamp (its tag's commit), after the
# record above, so the scan says they are this image's. Drop it when build:2.8
# itself carries otel v1.47.0 or later in both (tacplus-dev/tacplus#1109).
ARG BUILDKIT_VERSION=0.34.2 BUILDKIT_COMMIT=8c579433824224dc64a158cf8734495b6e2b186a BUILDKIT_OTEL_VERSION=1.47.0 \
    BUILDKIT_GO_ARCHIVE_VERSION=0.3.3
RUN set -eu; d="$(mktemp -d)"; export PATH="$PATH:/usr/local/lib/looper"; \
    (export GOTOOLCHAIN="$GO_TOOLCHAIN" GOFLAGS=-mod=mod; bk=github.com/moby/buildkit; o=go.opentelemetry.io/otel; \
      go-fetch version; go-fetch mod download "$bk@v$BUILDKIT_VERSION"; \
      cp -R "$(go mod download -json "$bk@v$BUILDKIT_VERSION" | jq -r .Dir)" "$d/buildkit"; chmod -R u+w "$d/buildkit"; cd "$d/buildkit"; \
      go mod edit -require "$o@v$BUILDKIT_OTEL_VERSION" -require "$o/sdk@v$BUILDKIT_OTEL_VERSION" -require "$o/trace@v$BUILDKIT_OTEL_VERSION" \
        -require "github.com/moby/go-archive@v$BUILDKIT_GO_ARCHIVE_VERSION" -require "golang.org/x/net@v$X_NET_VERSION"; \
      go-fetch mod tidy; \
      ldflags="-X $bk/version.Version=v$BUILDKIT_VERSION -X $bk/version.Revision=$BUILDKIT_COMMIT -X $bk/version.Package=$bk"; \
      CGO_ENABLED=0 go build -trimpath -ldflags "$ldflags" -tags "osusergo netgo static_build seccomp" -o /usr/local/bin/buildkitd ./cmd/buildkitd; \
      CGO_ENABLED=0 go build -trimpath -ldflags "$ldflags" -o /usr/local/bin/buildctl ./cmd/buildctl); \
    for b in buildkitd buildctl; do \
      "$b" --version | grep -qx "$b github.com/moby/buildkit v$BUILDKIT_VERSION $BUILDKIT_COMMIT"; \
      go version "/usr/local/bin/$b" | grep -qx "/usr/local/bin/$b: $GO_TOOLCHAIN"; \
      go version -m "/usr/local/bin/$b" | grep -q "golang.org/x/net[[:space:]]*v$X_NET_VERSION[[:space:]]"; \
      for m in otel otel/sdk otel/trace; do v="$(go version -m "/usr/local/bin/$b" | awk -v m="go.opentelemetry.io/$m" '$1 == "dep" && $2 == m { print $3 }')"; \
        test -n "$v" && test "$(printf '%s\n' "v$BUILDKIT_OTEL_VERSION" "$v" | sort -V | head -n1)" = "v$BUILDKIT_OTEL_VERSION" || \
          { echo "$b: go.opentelemetry.io/$m ${v:-missing}, not v$BUILDKIT_OTEL_VERSION or later (GO-2026-6974, GO-2026-6975)" >&2; exit 1; }; done; done; \
    go clean -cache -modcache; rm -rf "$d"
# The base image's other Go programs, rebuilt as buildkitd is (tacplus#1169): build:2.8's docker
# (docker:29-cli's), buildkit-runc, rootlesskit, protoc-gen-go and protoc-gen-go-grpc are built with
# go1.27.4 (GO-2026-7037..7052, its net/http, encoding/json and mime/multipart), so no looper image
# passes its own scan. Each at the base's version, from its module by its checksum, with GO_TOOLCHAIN,
# after the record above, so the scan says they are this image's. The docker CLI has no go.mod (its
# vendor.mod is one), so it builds in modules: its dependencies become visible to govulncheck, which
# then reports github.com/docker/distribution v2.8.3's GO-2026-6778 (client.manifests.Get), fixed in
# DOCKER_DISTRIBUTION_VERSION, an untagged commit upstream did not test with this CLI. runc as BuildKit's
# release builds it: cgo, libseccomp linked static. Drop this step when the base carries a build of each
# with GO_TOOLCHAIN or later (tacplus-dev/tacplus's build image 20261211-b087e16 does but docker's).
ARG DOCKER_CLI_VERSION=29.10.1 DOCKER_CLI_COMMIT=c48360f DOCKER_DISTRIBUTION_VERSION=2.8.4-0.20260923142519-db037680f2ac \
    RUNC_VERSION=1.5.2 RUNC_COMMIT=29dd3dc2b13b4123162e5fe132504bb4b15569f1 ROOTLESSKIT_VERSION=3.3.0 \
    PROTOC_GEN_GO_VERSION=1.36.11 PROTOC_GEN_GO_GRPC_VERSION=1.6.0
RUN set -eu; d="$(mktemp -d)"; export PATH="$PATH:/usr/local/lib/looper"; \
    apt-get update && apt-get install -y --no-install-recommends libseccomp-dev; \
    (export GOTOOLCHAIN="$GO_TOOLCHAIN" GOFLAGS=-mod=mod; go-fetch version; \
      src() { go-fetch mod download "$1"; cp -R "$(go mod download -json "$1" | jq -r .Dir)" "$d/$2"; chmod -R u+w "$d/$2"; }; \
      src "github.com/docker/cli@v$DOCKER_CLI_VERSION+incompatible" docker; \
      (cd "$d/docker"; cp vendor.mod go.mod; cp vendor.sum go.sum; \
        go mod edit -require "github.com/docker/distribution@v$DOCKER_DISTRIBUTION_VERSION+incompatible"; go-fetch mod tidy; \
        v=github.com/docker/cli/cli/version; \
        CGO_ENABLED=0 go build -trimpath -tags grpcnotrace -o /usr/local/bin/docker \
          -ldflags "-w -X $v.GitCommit=$DOCKER_CLI_COMMIT -X $v.Version=$DOCKER_CLI_VERSION -X '$v.PlatformName=Docker Engine - Community'" ./cmd/docker); \
      src "github.com/opencontainers/runc@v$RUNC_VERSION" runc; \
      (cd "$d/runc"; go-fetch mod download; \
        CGO_ENABLED=1 go build -trimpath -tags "apparmor seccomp netgo cgo static_build osusergo" -o /usr/local/bin/buildkit-runc \
          -ldflags "-X main.version=$RUNC_VERSION -X main.gitCommit=$RUNC_COMMIT -extldflags -static" .); \
      src "github.com/rootless-containers/rootlesskit/v3@v$ROOTLESSKIT_VERSION" rootlesskit; \
      (cd "$d/rootlesskit"; go-fetch mod download; CGO_ENABLED=0 go build -trimpath -o /usr/local/bin/rootlesskit ./cmd/rootlesskit); \
      go-fetch install -n "google.golang.org/protobuf/cmd/protoc-gen-go@v$PROTOC_GEN_GO_VERSION"; \
      go-fetch install -n "google.golang.org/grpc/cmd/protoc-gen-go-grpc@v$PROTOC_GEN_GO_GRPC_VERSION"; \
      for m in "google.golang.org/protobuf/cmd/protoc-gen-go@v$PROTOC_GEN_GO_VERSION" "google.golang.org/grpc/cmd/protoc-gen-go-grpc@v$PROTOC_GEN_GO_GRPC_VERSION"; do \
        GOPROXY="file://$(go env GOMODCACHE)/cache/download" GOBIN=/usr/local/bin CGO_ENABLED=0 go install "$m"; done); \
    apt-get purge -y libseccomp-dev && rm -rf /var/lib/apt/lists/*; \
    for b in docker buildkit-runc rootlesskit protoc-gen-go protoc-gen-go-grpc; do \
      go version "/usr/local/bin/$b" | grep -qx "/usr/local/bin/$b: $GO_TOOLCHAIN"; done; \
    docker --version | grep -qx "Docker version $DOCKER_CLI_VERSION, build $DOCKER_CLI_COMMIT"; \
    go version -m /usr/local/bin/docker | grep -q "github.com/docker/distribution[[:space:]]*v$DOCKER_DISTRIBUTION_VERSION+incompatible[[:space:]]"; \
    buildkit-runc --version | grep -qx "runc version $RUNC_VERSION"; buildkit-runc --version | grep -q '^libseccomp: '; \
    rootlesskit --version | grep -qx "rootlesskit version $ROOTLESSKIT_VERSION"; \
    protoc-gen-go --version | grep -qx "protoc-gen-go v$PROTOC_GEN_GO_VERSION"; \
    protoc-gen-go-grpc --version | grep -qx "protoc-gen-go-grpc $PROTOC_GEN_GO_GRPC_VERSION"; \
    go clean -cache -modcache; rm -rf "$d"
# The build pipeline's security checks (looper-scan, looper#49): every scanner
# pinned, each release archive checked against its sha256 here (linux/arm64,
# as the image), govulncheck, OSV-Scanner, Trivy and gosec by their module checksums
# (go install or a module made here, sum.golang.org). OSV-Scanner's and Trivy's release binaries carry
# reachable vulnerabilities (looper#63: its Go's stdlib; looper#64: x/net
# GO-2026-6860/6866, x/crypto's openpgp GO-2026-5932): they are built here with
# GO_TOOLCHAIN, a Go release the go command fetches and checks by its own checksum,
# and each so built must report it (looper#124: go1.27.4 for net/http's GO-2026-6859; go1.27.5, tacplus#1169).
# govulncheck too (looper#109): it type-checks a module with the Go it was built
# with, and the base image's go1.26 cannot load a `go 1.27` module; the smoke
# proves it scans one (vuln.go.dev: the network). It builds the call graph (SSA)
# only when a vulnerable package is imported, and govulncheck 1.1.4's x/tools
# v0.29.0 panics on go1.27's net/http there (looper#151): the smoke imports
# net/http beside x/text v0.3.0 and must report the call to its GO-2021-0113,
# so the image build fails when a govulncheck cannot build go1.27's call graph.
# GO_TOOLCHAIN is the newest Go release: bump it when one lands.
# gosec too (looper#159: its 2.30.0 release binary, go1.27.3, has GO-2026-6859, and
# upstream has not released since), its version as the release sets it (.goreleaser.yml).
# gitleaks too (looper#65: its 8.30.1 release binary, go1.24.11, has 70 reachable
# vulnerabilities, and upstream has not released since): built in a module made
# here, its go.sum from sum.golang.org, which replaces github.com/ulikunitz/xz
# with GITLEAKS_XZ_VERSION (gitleaks pins v0.5.12, GO-2025-3922), a version
# upstream did not test: the smoke below proves it still finds a secret.
# Syft too (looper#88: its 1.56.0 release binary had x/net v0.61.0, GO-2026-6860/6866;
# looper#101: brotli v1.2.0, GO-2026-6888), its version set as the release sets it
# (.goreleaser.yaml), its symbol table kept as Trivy's: 1.57.1 requires x/net v0.62.0
# and brotli v1.2.8, and OSV-Scanner 2.7.1 github.com/klauspost/compress v1.20.2
# (GO-2026-6865); the build checks each binary has that fixed version or later.
# Trivy and gitleaks are built in modules made here (looper#101): every release of
# Trivy requires a compress before v1.20.2, gitleaks' too (v1.17.11), and gitleaks'
# github.com/andybalholm/brotli is before v1.2.7 (GO-2026-6888). Each module requires
# the fixed version, its <TOOL>_COMPRESS_VERSION or <TOOL>_BROTLI_VERSION, and the
# build checks it is the one built in. Drop each when that tool's release requires
# the fixed version or later.
# OSV-Scanner and gosec too (looper#199), and Trivy's otel: Trivy 0.76.2 (containerd/v2
# v2.4.2, GO-2026-7007) and OSV-Scanner 2.7.1, the latest, require go.opentelemetry.io/otel
# before v1.47.0 (GO-2026-6974), and gosec 2.30.0, the latest, github.com/gorilla/websocket
# v1.5.3 (GO-2026-6278, fixed in an untagged commit): <TOOL>_OTEL_VERSION and
# GOSEC_WEBSOCKET_VERSION, versions upstream did not test, so the smoke below runs
# each. Syft 1.57.2 requires otel v1.47.0 itself.
# Trivy built so reports GO-2026-4919 alone, not applicable: the compromised
# v0.69.4 release (CVE-2026-33634), whose range has no fix event and so matches
# every later version. Trivy is a long build: its own layer, before the others,
# so that moving another scanner does not rebuild it. Its version as the release
# sets it (goreleaser.yml), else it reads "dev"; -w without the release's -s: its
# symbol table kept, which govulncheck -mode=binary reads to tell the vulnerable
# code it calls (stripped, the same build reports the x/net and openpgp ones).
# Semgrep CE and Bandit by every wheel's hash (scanners/requirements.txt) in a
# venv of their own. CodeQL (nightly and release) is fetched by looper-scan
# when a run needs it, checked against its pinned checksum there.
ARG TRIVY_VERSION=0.76.2 TRIVY_COMPRESS_VERSION=1.20.2 TRIVY_OTEL_VERSION=1.47.0
RUN set -eu; d="$(mktemp -d)"; export PATH="$PATH:/usr/local/lib/looper"; \
    (cd "$d"; export GOTOOLCHAIN="$GO_TOOLCHAIN" GOFLAGS=-mod=mod; tr=github.com/aquasecurity/trivy; \
      go-fetch version; go mod init looper.local/trivy 2>/dev/null; \
      go mod edit -require "$tr@v$TRIVY_VERSION" -require "github.com/klauspost/compress@v$TRIVY_COMPRESS_VERSION" -tool "$tr/cmd/trivy" \
        -require "go.opentelemetry.io/otel/sdk@v$TRIVY_OTEL_VERSION" -require "go.opentelemetry.io/otel/trace@v$TRIVY_OTEL_VERSION" \
        -require "golang.org/x/net@v$X_NET_VERSION"; \
      go-fetch mod tidy; go build -ldflags "-w -X $tr/pkg/version/app.ver=$TRIVY_VERSION" -o /usr/local/bin/trivy "$tr/cmd/trivy"); \
    trivy --version | grep -qx "Version: $TRIVY_VERSION"; \
    go version /usr/local/bin/trivy | grep -qx "/usr/local/bin/trivy: $GO_TOOLCHAIN"; \
    go version -m /usr/local/bin/trivy | grep -q "github.com/klauspost/compress[[:space:]]*v$TRIVY_COMPRESS_VERSION[[:space:]]"; \
    go version -m /usr/local/bin/trivy | grep -q "golang.org/x/net[[:space:]]*v$X_NET_VERSION[[:space:]]"; \
    for m in sdk trace; do go version -m /usr/local/bin/trivy | grep -q "go.opentelemetry.io/otel/$m[[:space:]]*v$TRIVY_OTEL_VERSION[[:space:]]"; done; \
    go clean -cache -modcache; rm -rf "$d"
ARG OSV_SCANNER_VERSION=2.7.1 OSV_SCANNER_OTEL_VERSION=1.47.0
ARG CARGO_DENY_VERSION=0.20.2 CARGO_DENY_SHA256=995c82be0defc7a025cae49a2aa2644ce8245c9a3318fc4103907c6a285e8c7d
ARG SYFT_VERSION=1.57.2
ARG GITLEAKS_VERSION=8.30.1 GITLEAKS_XZ_VERSION=0.5.15 GITLEAKS_COMPRESS_VERSION=1.20.2 GITLEAKS_BROTLI_VERSION=1.2.7
ARG GOSEC_VERSION=2.30.0 GOSEC_WEBSOCKET_VERSION=1.5.4-0.20240701034025-d67f41855da4
ARG SPOTBUGS_VERSION=4.10.5 SPOTBUGS_SHA256=cce3244900cc215ccd9f5a8db29ed9468fc47824faf662f4fad005343d96007e
ARG FINDSECBUGS_VERSION=1.14.0 FINDSECBUGS_SHA256=6fa340344fa433ff46c2985dab1010e8bc739f9395c983594a5240095e92abc8
ARG GOVULNCHECK_VERSION=1.9.0
RUN set -eu; test "$(dpkg --print-architecture)" = arm64; d="$(mktemp -d)"; gh=https://github.com; \
    export PATH="$PATH:/usr/local/lib/looper"; (export GOTOOLCHAIN="$GO_TOOLCHAIN" GOFLAGS=-mod=mod; go-fetch version; \
      go-fetch install -n "golang.org/x/vuln/cmd/govulncheck@v$GOVULNCHECK_VERSION"); \
    fetched="file://$(go env GOMODCACHE)/cache/download"; \
    get() { curl -fsSL -o "$d/$1" "$2"; echo "$3  $d/$1" | sha256sum -c -; }; \
    get deny.tgz "$gh/EmbarkStudios/cargo-deny/releases/download/$CARGO_DENY_VERSION/cargo-deny-$CARGO_DENY_VERSION-aarch64-unknown-linux-musl.tar.gz" "$CARGO_DENY_SHA256"; \
    tar -xzf "$d/deny.tgz" -C "$d"; install -m 0755 "$d/cargo-deny-$CARGO_DENY_VERSION-aarch64-unknown-linux-musl/cargo-deny" /usr/local/bin/cargo-deny; \
    get spotbugs.tgz "$gh/spotbugs/spotbugs/releases/download/$SPOTBUGS_VERSION/spotbugs-$SPOTBUGS_VERSION.tgz" "$SPOTBUGS_SHA256"; \
    mkdir -p /opt/scanners; tar -xzf "$d/spotbugs.tgz" -C /opt/scanners; ln -s "/opt/scanners/spotbugs-$SPOTBUGS_VERSION/bin/spotbugs" /usr/local/bin/spotbugs; \
    get findsecbugs-plugin.jar "https://repo1.maven.org/maven2/com/h3xstream/findsecbugs/findsecbugs-plugin/$FINDSECBUGS_VERSION/findsecbugs-plugin-$FINDSECBUGS_VERSION.jar" "$FINDSECBUGS_SHA256"; \
    install -m 0644 "$d/findsecbugs-plugin.jar" /opt/scanners/findsecbugs-plugin.jar; \
    GOPROXY="$fetched" GOTOOLCHAIN="$GO_TOOLCHAIN" GOBIN=/usr/local/bin GOFLAGS=-mod=mod go install "golang.org/x/vuln/cmd/govulncheck@v$GOVULNCHECK_VERSION"; \
    go version /usr/local/bin/govulncheck | grep -qx "/usr/local/bin/govulncheck: $GO_TOOLCHAIN"; \
    mkdir "$d/govulncheck"; printf 'module looper.local/smoke\n\ngo 1.27\n\ntoolchain %s\n\nrequire golang.org/x/text v0.3.0\n' "$GO_TOOLCHAIN" > "$d/govulncheck/go.mod"; \
    printf 'package main\n\nimport (\n\t"math/rand/v2"\n\t"net/http"\n\n\t"golang.org/x/text/language"\n)\n\nfunc main() {\n\t_, _ = language.Parse("en")\n\tprintln(rand.N(6))\n\t_ = http.ListenAndServe(":0", nil)\n}\n' > "$d/govulncheck/main.go"; \
    (cd "$d/govulncheck" && GOFLAGS=-mod=mod go-fetch mod tidy && GOFLAGS=-mod=mod govulncheck -format json ./... > "$d/govulncheck.json") || \
      { echo "govulncheck: a go 1.27 module importing net/http does not scan" >&2; exit 1; }; \
    jq -s -e --arg go "$GO_TOOLCHAIN" '[.[] | .config? // empty | .go_version] == [$go]' "$d/govulncheck.json" >/dev/null; \
    jq -s -e '[.[] | .finding? // empty | select(.trace[0].function == "Parse") | .osv] | index("GO-2021-0113")' "$d/govulncheck.json" >/dev/null; \
    mkdir "$d/gosec"; (cd "$d/gosec"; export GOTOOLCHAIN="$GO_TOOLCHAIN" GOFLAGS=-mod=mod; gs=github.com/securego/gosec/v2; \
      go-fetch version; go mod init looper.local/gosec 2>/dev/null; \
      go mod edit -require "$gs@v$GOSEC_VERSION" -tool "$gs/cmd/gosec" -require "github.com/gorilla/websocket@v$GOSEC_WEBSOCKET_VERSION" \
        -require "golang.org/x/net@v$X_NET_VERSION"; \
      go-fetch mod tidy; go build -ldflags "-w -X main.Version=$GOSEC_VERSION -X main.GitTag=v$GOSEC_VERSION" -o /usr/local/bin/gosec "$gs/cmd/gosec"); \
    gosec -version | grep -qx "Version: $GOSEC_VERSION"; \
    go version -m /usr/local/bin/gosec | grep -q "github.com/gorilla/websocket[[:space:]]*v$GOSEC_WEBSOCKET_VERSION[[:space:]]"; \
    mkdir "$d/osv-scanner"; (cd "$d/osv-scanner"; export GOTOOLCHAIN="$GO_TOOLCHAIN" GOFLAGS=-mod=mod; os=github.com/google/osv-scanner/v2; \
      go-fetch version; go mod init looper.local/osv-scanner 2>/dev/null; \
      go mod edit -require "$os@v$OSV_SCANNER_VERSION" -tool "$os/cmd/osv-scanner" -require "go.opentelemetry.io/otel/trace@v$OSV_SCANNER_OTEL_VERSION"; \
      go-fetch mod tidy; go build -ldflags -w -o /usr/local/bin/osv-scanner "$os/cmd/osv-scanner"); \
    osv-scanner --version | grep -qx "osv-scanner version: $OSV_SCANNER_VERSION"; \
    go version -m /usr/local/bin/osv-scanner | grep -q "go.opentelemetry.io/otel/trace[[:space:]]*v$OSV_SCANNER_OTEL_VERSION[[:space:]]"; \
    mkdir "$d/gitleaks"; (cd "$d/gitleaks"; export GOTOOLCHAIN="$GO_TOOLCHAIN" GOFLAGS=-mod=mod; gl=github.com/zricethezav/gitleaks/v8; \
      go-fetch version; go mod init looper.local/gitleaks 2>/dev/null; \
      go mod edit -require "$gl@v$GITLEAKS_VERSION" -tool "$gl" -replace "github.com/ulikunitz/xz=github.com/ulikunitz/xz@v$GITLEAKS_XZ_VERSION" \
        -require "github.com/klauspost/compress@v$GITLEAKS_COMPRESS_VERSION" -require "github.com/andybalholm/brotli@v$GITLEAKS_BROTLI_VERSION"; \
      go-fetch mod tidy; go build -ldflags "-w -X $gl/version.Version=$GITLEAKS_VERSION" -o /usr/local/bin/gitleaks "$gl"); \
    gitleaks version | grep -qx "$GITLEAKS_VERSION"; \
    go version -m /usr/local/bin/gitleaks | grep -q "github.com/klauspost/compress[[:space:]]*v$GITLEAKS_COMPRESS_VERSION[[:space:]]"; \
    go version -m /usr/local/bin/gitleaks | grep -q "github.com/andybalholm/brotli[[:space:]]*v$GITLEAKS_BROTLI_VERSION[[:space:]]"; \
    mkdir "$d/syft"; (cd "$d/syft"; export GOTOOLCHAIN="$GO_TOOLCHAIN" GOFLAGS=-mod=mod CGO_ENABLED=0; sy=github.com/anchore/syft; \
      go-fetch version; go mod init looper.local/syft 2>/dev/null; \
      go mod edit -require "$sy@v$SYFT_VERSION" -tool "$sy/cmd/syft" -require "golang.org/x/net@v$X_NET_VERSION"; \
      go-fetch mod tidy; go build -ldflags "-w -X main.version=$SYFT_VERSION" -o /usr/local/bin/syft "$sy/cmd/syft"); \
    syft --version | grep -qx "syft $SYFT_VERSION"; \
    atleast() { v="$(go version -m "/usr/local/bin/$1" | awk -v m="$2" '$1 == "dep" && $2 == m { print $3 }')"; \
      test -n "$v" && test "$(printf '%s\n' "v$3" "$v" | sort -V | head -n1)" = "v$3" || \
        { echo "$1: $2 ${v:-missing}, not v$3 or later" >&2; exit 1; }; }; \
    atleast osv-scanner github.com/klauspost/compress 1.20.2; \
    atleast syft github.com/andybalholm/brotli 1.2.7; \
    for b in gosec syft; do atleast "$b" golang.org/x/net "$X_NET_VERSION"; done; \
    atleast syft go.opentelemetry.io/otel/sdk 1.47.0; atleast syft go.opentelemetry.io/otel/trace 1.47.0; \
    for b in gosec osv-scanner gitleaks syft; do go version "/usr/local/bin/$b" | grep -qx "/usr/local/bin/$b: $GO_TOOLCHAIN"; done; \
    go clean -cache -modcache; \
    rm -rf "$d"
# clippy, of the image's Rust toolchain.
RUN rustup component add clippy && cargo clippy --version
# Semgrep runs on dependency versions it does not declare (scanners/requirements.txt,
# looper#53): it scans scanners/smoke/ here, offline, and must report its one finding.
# OSV-Scanner, built from source (looper#63), must find the vulnerable dependency
# planted in scanners/smoke/osv-smoke.pip (OSV's API: the network), and Trivy, built
# from source (looper#64), the same one in the SBOM scanners/smoke/trivy-smoke.json
# (its database fetched into a cache of its own and removed: the scans fetch theirs;
# the file's name keeps it out of the tree scans, which read SBOMs named *.cdx.json).
# gitleaks, built from source with xz replaced (looper#65), must find the AWS key
# planted in a repository made here (the key put together at run time: the tree's
# own scan finds no secret in this file), in its history and in its files, and
# exit as the release does: 1 on a leak, 0 with --exit-code 0 and on a clean file.
# gosec, built with GOSEC_WEBSOCKET_VERSION (looper#199), must report G204 in a Go
# file made here at run time, as the key is, so the tree scans do not report it.
COPY scanners/requirements.txt /opt/scanners/requirements.txt
COPY scanners/smoke/ /opt/scanners/smoke/
RUN set -eu; python3 -m venv /opt/scanners/venv; \
    /opt/scanners/venv/bin/pip install -q --no-cache-dir --require-hashes --no-deps -r /opt/scanners/requirements.txt; \
    ln -s /opt/scanners/venv/bin/semgrep /opt/scanners/venv/bin/bandit /usr/local/bin/; \
    for t in osv-scanner cargo-deny trivy syft gitleaks gosec spotbugs govulncheck semgrep bandit; do command -v "$t" >/dev/null; done; \
    s=/opt/scanners/smoke; semgrep scan --config "$s/rule.yaml" --metrics=off --disable-version-check --json -q "$s/smoke.py" > /tmp/smoke.json; \
    jq -e '[.results[].check_id | endswith("looper-smoke")] == [true] and .errors == []' /tmp/smoke.json >/dev/null || \
      { echo "semgrep: the smoke's finding is missing" >&2; cat /tmp/smoke.json >&2; exit 1; }; \
    osv-scanner scan source -L "requirements.txt:$s/osv-smoke.pip" --format json --output /tmp/smoke.json >/dev/null || test $? = 1; \
    jq -e '[.results[].packages[] | select(.package.name == "urllib3") | (.vulnerabilities | length) > 0] == [true]' /tmp/smoke.json >/dev/null || \
      { echo "osv-scanner: the planted urllib3 1.24.1 is not found vulnerable" >&2; cat /tmp/smoke.json >&2; exit 1; }; \
    trivy sbom -q --cache-dir /tmp/trivy-smoke --scanners vuln --format json -o /tmp/smoke.json "$s/trivy-smoke.json"; rm -rf /tmp/trivy-smoke; \
    jq -e '[.Results[]?.Vulnerabilities[]? | select(.PkgName == "urllib3")] | length > 0' /tmp/smoke.json >/dev/null || \
      { echo "trivy: the planted urllib3 1.24.1 is not found vulnerable" >&2; cat /tmp/smoke.json >&2; exit 1; }; \
    g="$(mktemp -d)"; git -C "$g" init -q; printf 'aws_access_key_id = %s%s\n' AKIA QYLPMN5HHHFPZAM2 > "$g/env.txt"; \
    git -C "$g" add env.txt; git -C "$g" -c user.name=smoke -c user.email=smoke@localhost commit -qm smoke; \
    for m in git dir; do rc=0; gitleaks "$m" --no-banner --redact -f json -r /tmp/smoke.json "$g" 2>/dev/null || rc=$?; \
      jq -e --argjson rc "$rc" '$rc == 1 and ([.[] | [.RuleID, (.File | sub(".*/"; "")), .StartLine]] == [["aws-access-token", "env.txt", 1]])' /tmp/smoke.json >/dev/null || \
        { echo "gitleaks $m: exited $rc, the planted AWS key is not found" >&2; cat /tmp/smoke.json >&2; exit 1; }; done; \
    gitleaks dir --no-banner --exit-code 0 "$g" 2>/dev/null || { echo "gitleaks: --exit-code 0 exited $?" >&2; exit 1; }; \
    rm "$g/env.txt"; echo clean > "$g/ok.txt"; \
    gitleaks dir --no-banner "$g/ok.txt" 2>/dev/null || { echo "gitleaks: a clean file exited $?" >&2; exit 1; }; \
    rm -rf "$g"; g="$(mktemp -d)"; (cd "$g" && go mod init looper.local/smoke 2>/dev/null); \
    printf 'package main\n\nimport (\n\t"os"\n\t"os/exec"\n)\n\nfunc main() {\n\t_ = exec.Command(os.Args[1]).Run()\n}\n' > "$g/main.go"; \
    rc=0; (cd "$g" && gosec -quiet -fmt json -out /tmp/smoke.json ./...) || rc=$?; \
    jq -e --argjson rc "$rc" '$rc == 1 and ([.Issues[].rule_id] | index("G204"))' /tmp/smoke.json >/dev/null || \
      { echo "gosec: exited $rc, the planted G204 is not found" >&2; cat /tmp/smoke.json >&2; exit 1; }; \
    rm -rf "$g" /tmp/smoke.json
COPY looper-lib.sh /usr/local/lib/looper/
# The runner VMs' startup-script and bake (runner-image, looper#43).
COPY runner/ /usr/local/lib/looper/runner/
COPY repo-looper looper-dispatch looper-build looper-scan looper-token looper-ruleset looper-suggest looper-recap looper-trace looper-verify looper-gatemiss tacplus looper-smoke looper-pkill runner-image looper-vm looper-merger looper-check /usr/local/bin/
# The project looper's goal file (looper#373), looper-vm project's default in the image.
COPY project/messages.py /usr/local/share/looper/project/
COPY project/GOAL.md /usr/local/share/looper/project/
# The image's Go binaries under the tree's policy (looper#167; README: Security
# checks): govulncheck -mode=binary on every one under /usr/local/bin, the
# tools above and the base image's, with this commit's security-exceptions.yaml
# (kept beside the record: what the image accepts). A reachable vulnerability
# with a fixed version fails the image build, here and in a release's publish,
# before anything is pushed; the summary is in the build's log. Last, so it
# reads every binary the image ships (vuln.go.dev: the network).
# REVISION: the commit, as a release's publish gives it (image.yml does not: unknown).
ARG REVISION
COPY security-exceptions.yaml /usr/local/share/looper/
RUN BUILD_REPO=looper BUILD_SHA="${REVISION:-unknown}" BUILD_OUT=/tmp/image-scan looper-scan image / /usr/local/share/looper && \
    rm -rf /tmp/image-scan
ENV LOOPER_IMAGE=1 LOOPER_TACPLUS_LINE=${TACPLUS_LINE} LOOPER_LIB=/usr/local/lib/looper/looper-lib.sh LOOPER_WORK=/work
WORKDIR /work
