#!/usr/bin/env bash
# Copyright (c) 2026 Jody Scott
# SPDX-License-Identifier: Apache-2.0
#
# The build pipeline (looper-build, looper#17) against a local origin:
# tests/git-server.py is GitHub's git (an HTTPS proxy for every host) and, as
# GitHub does for a read-only token, refuses a push from any password but the
# writers'; a stub curl is GitHub's API (it verifies the tacplus-reader app's
# JWT against the app's public key and records the token requests and commit
# statuses); stub docker and gcloud stand for buildx and Workload Identity
# Federation. The same commit gives the same verdict twice; a gate that
# changes a tracked file or pushes fails; a write credential, a credential
# that can push, a missing or bad pin are refused. The security checks
# (looper-scan, looper#49): a planted vulnerable pin and a planted secret
# fail, an unexpired exception passes and an expired one fails, with stub
# scanners shaped as the real ones' output, or the real ones when installed.
# Run: tests/looper-build.test.sh
set -euo pipefail
command -v just >/dev/null || { echo "FAIL: these tests run the gates with just, and there is none here" >&2; exit 1; }
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"; SRV="$(mktemp -d)"; pid=""
# Go's module cache, under the temporary home, is read-only: as a model user
# (looper#68), not root, rm -rf cannot remove it without u+w (looper#81).
trap '[[ -n "$pid" ]] && kill "$pid" 2>/dev/null; chmod -R u+w "$TMP" "$SRV" 2>/dev/null; rm -rf "$TMP" "$SRV"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
READ_TOKEN="ghs_read$RANDOM$RANDOM"; WRITE_TOKEN="ghs_write$RANDOM$RANDOM"
APP_ID=4242; INSTALLATION=777
DIGEST_A="sha256:$(printf 'a%.0s' {1..64})"

# --- GitHub's git: tacplus-dev/demo, one branch per case ----------------------
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj /CN=stub -keyout "$SRV/key.pem" -out "$SRV/cert.pem" \
  -addext "subjectAltName=DNS:github.com" 2>/dev/null
echo "$WRITE_TOKEN" > "$SRV/writers"
work="$TMP/demo"; git init -q "$work"
LOCK="tacplus: 2.6.1
build_image: us-docker.pkg.dev/tags-example/tacplus/build:2.6.1@$DIGEST_A"
declare -A SHA
case_commit() { # name justfile-body [lock]
  git -C "$work" checkout -q --orphan "$1"
  git -C "$work" rm -rqf --ignore-unmatch . >/dev/null
  printf 'tracked\n' > "$work/data.txt"
  printf '%s\n' "$2" > "$work/justfile"
  [[ $# -lt 3 ]] || printf '%s\n' "$3" > "$work/tacplus.lock"
  git -C "$work" add -A; git -C "$work" commit -qm "$1"
  SHA[$1]="$(git -C "$work" rev-parse HEAD)"
}
PASS_GATES='gates:
    echo "gates ok job-token=${CI_JOB_TOKEN:-none} key=${TACPLUS_READER_APP_KEY:-none} app=${TACPLUS_READER_APP_ID:-none} trigger=${BUILD_SEATRIALS_TRIGGER_TOKEN:-none}"
    mkdir -p target && echo built > target/out
    test "$(cat data.txt)" = tracked'
case_commit pass "$PASS_GATES" "$LOCK"
case_commit fail 'gates:
    echo "a gate fails"; exit 3' "$LOCK"
case_commit dirty 'gates:
    echo changed >> data.txt' "$LOCK"
case_commit push 'gates:
    git push origin HEAD:refs/heads/evil' "$LOCK"
case_commit nogates 'build:
    echo hi' "$LOCK"
case_commit hang 'gates:
    echo "a gate starts"; sleep 60; echo "never printed"' "$LOCK"
case_commit chatty 'gates:
    for i in 1 2 3 4 5; do echo "still going $i"; sleep 1; done' "$LOCK"
case_commit nopin "$PASS_GATES"
case_commit tagpin "$PASS_GATES" "tacplus: 2.6.1
build_image: us-docker.pkg.dev/tags-example/tacplus/build:2.6"
case_commit otherline "$PASS_GATES" "tacplus: 2.6.1
build_image: us-docker.pkg.dev/tags-example/tacplus/build:2.5.3@$DIGEST_A"
printf 'FROM scratch\nCOPY data.txt /\n' > "$work/Dockerfile"
git -C "$work" checkout -q pass; printf 'FROM scratch\nCOPY data.txt /\n' > "$work/Dockerfile"
git -C "$work" add Dockerfile; git -C "$work" commit -qm "a Dockerfile"; SHA[release]="$(git -C "$work" rev-parse HEAD)"
git -C "$work" tag -a v1.2.3 -m v1.2.3
# A release whose Dockerfile COPYs what its gates build (looper#287): a jar, a
# binary of target/release, a launcher by platform, a directory, in every form
# a COPY takes; beside a stage's, a URL's and a tracked file's, which are no output.
case_commit releasebuilt 'gates:
    mkdir -p server/target target/release/deps webapp-dist/js bin
    echo jar > server/target/app.jar; echo shaded > server/target/original-app.jar
    echo bin > target/release/app; echo dep > target/release/deps/libx.rlib; echo out > target/out
    echo amd > launcher-linux-amd64; echo arm > launcher-linux-arm64
    echo js > webapp-dist/js/app.js; echo op > bin/operator
    test "$(cat data.txt)" = tracked' "$LOCK"
cat > "$work/Dockerfile" <<'EOF'
# syntax=docker/dockerfile:1
FROM busybox AS setup
RUN mkdir /data
FROM scratch
COPY --from=setup /data /data
ADD --checksum=sha256:903693ab56879b5a5b54779c3e20efa3ddd5f1269fb0c2274882befb7df69e0f https://example.com/l /l
COPY data.txt /
copy server/target/app.jar /app/app.jar
COPY --chmod=0755 \
     target/release/app /usr/local/bin/app
COPY webapp-dist/ /opt/webapp/
COPY ["bin/operator", "/operator"]
ARG TARGETARCH
COPY --chmod=0755 launcher-linux-${TARGETARCH} /usr/local/bin/launcher
EOF
git -C "$work" add Dockerfile; git -C "$work" commit -qm "a Dockerfile of outputs"; SHA[releasebuilt]="$(git -C "$work" rev-parse HEAD)"
git -C "$work" tag -a v1.3.0 -m v1.3.0
# A repository that is no tacplus project (the looper's, looper#71): its gates
# are gates.yaml's sets, no justfile, and its pin build.lock, the image by digest.
BLOCK="build_image: ghcr.io/tacplus-dev/looper:main@$DIGEST_A"
git -C "$work" checkout -q --orphan mapped; git -C "$work" rm -rqf --ignore-unmatch . >/dev/null
printf 'tracked\n' > "$work/data.txt"; printf '# the pin\n%s\n' "$BLOCK" > "$work/build.lock"
cat > "$work/gates.yaml" <<'EOF'
# The gate map.
full:
  run: echo "full ran base=${LOOPER_GATES_BASE:-none}"
  minutes: 3
docs:
  run: 'echo "docs ran base=$LOOPER_GATES_BASE" && git diff --name-only "$LOOPER_GATES_BASE" HEAD | grep -qx gates.yaml'
  paths: ["*.md"]
red:
  run: echo "red ran"; exit 4
  paths: [red/]
# Its run needs a container runtime (looper#290), as tacplus's images set does.
images:
  run: 'docker version >/dev/null && echo "images ran DOCKER_HOST=${DOCKER_HOST:-none}"'
  docker: true
  paths: [images/]
EOF
git -C "$work" add -A; git -C "$work" commit -qm mapped; SHA[mapped]="$(git -C "$work" rev-parse HEAD)"
case_commit blocktag "$PASS_GATES"; printf 'build_image: ghcr.io/tacplus-dev/looper:main\n' > "$work/build.lock"
git -C "$work" add -A; git -C "$work" commit -qm blocktag; SHA[blocktag]="$(git -C "$work" rev-parse HEAD)"
case_commit generated "$PASS_GATES
    mkdir -p gen target/classes/x target/debug node_modules && echo 'package gen' > gen/spec.go
    echo class > target/classes/x/A.class && echo 'fn x() {}' > target/debug/x.rs && echo x > node_modules/a.js
    mkdir -p target/generated-sources/m && echo '[package]' > target/generated-sources/m/Cargo.toml
    mkdir -p target/lib svc/build/libs node_modules/x/target && echo jar > target/demo-1.0.jar && echo jar > svc/build/libs/svc-1.0.jar
    echo jar > target/demo-1.0-sources.jar && echo jar > target/original-demo-1.0.jar && echo jar > target/lib/dep.jar && echo jar > node_modules/x/target/x.jar
    mkdir -p target/generated-sources/model/src target/generated-sources/model/node_modules client/gen/model
    echo '{}' > target/generated-sources/model/registry.json && echo '# Agent' > target/generated-sources/model/AGENT.md
    : > target/generated-sources/model/src/lib.rs && echo x > target/generated-sources/model/node_modules/a.json
    echo '{}' > target/other.json && echo 'openapi: 3.0.0' > client/gen/model/openapi.yaml
generated out:
    mkdir -p {{out}}/model && printf 'package model\n' > {{out}}/model/model.go" "$LOCK"
# A tacplus project (gateway's shape, looper#155): its src/registry.rs compiles
# in files tacplus generates in its output-dir that are no source (.json, .md),
# and a client subproject's tacplus.yaml generates its own tree (looper#149).
mkdir -p "$work/src" "$work/client"
printf 'language: rust\noutput-dir: target/generated-sources/model  # the crates the gates generate\n' > "$work/tacplus.yaml"
printf 'language: go\noutput-dir: gen/\n' > "$work/client/tacplus.yaml"
printf 'const REGISTRY_JSON: &str = include_str!("../target/generated-sources/model/registry.json");\nconst AGENT_MD: &str = include_str!("../target/generated-sources/model/AGENT.md");\n' > "$work/src/registry.rs"
git -C "$work" add -A; git -C "$work" commit -qm "the tacplus configs"; SHA[generated]="$(git -C "$work" rev-parse HEAD)"
# A tacplus project whose justfile runs tacplus through a wrapper that needs
# Docker (kernel's, eventbus's tools/tacplus.sh) unless TACPLUS_BIN names one
# (looper#137): the build job, in the pinned image, has the image's own.
case_commit tacplus 'TACPLUS := env_var_or_default("TACPLUS_BIN", "tools/tacplus.sh")
gates:
    echo "tacplus=${TACPLUS_BIN:-none}"
    {{TACPLUS}} build --tag latest
generated out:
    echo "generated tacplus=${TACPLUS_BIN:-none}"' "$LOCK"
mkdir -p "$work/tools"; printf '#!/bin/sh\necho "tacplus.sh: docker run: no Docker here" >&2; exit 1\n' > "$work/tools/tacplus.sh"
chmod +x "$work/tools/tacplus.sh"; git -C "$work" add -A; git -C "$work" commit -qm "the wrapper"; SHA[tacplus]="$(git -C "$work" rev-parse HEAD)"

# The security checks' cases (looper-scan, looper#49): a Go module, clean or
# with a planted vulnerable pin (golang.org/x/text v0.3.0, its vulnerable
# Parse called), a planted secret (made here, never in this file), and the
# exceptions a repository accepts.
AKIA="AKIA""QYLPMN5HHHFPZAM2"
scan_commit() { # name [path content]...
  local name="$1"; shift
  git -C "$work" checkout -q --orphan "$name"
  git -C "$work" rm -rqf --ignore-unmatch . >/dev/null
  printf '%s\n' "$PASS_GATES" > "$work/justfile"; printf '%s\n' "$LOCK" > "$work/tacplus.lock"; printf 'tracked\n' > "$work/data.txt"
  printf 'module example.com/demo\n\ngo 1.22\n' > "$work/go.mod"
  printf 'package main\n\nimport "fmt"\n\nfunc main() { fmt.Println("demo") }\n' > "$work/main.go"
  while (($#)); do mkdir -p "$(dirname "$work/$1")"; printf '%s\n' "$2" > "$work/$1"; shift 2; done
  git -C "$work" add -A; git -C "$work" commit -qm "$name"
  SHA[$name]="$(git -C "$work" rev-parse HEAD)"
}
VULN=(go.mod 'module example.com/demo

go 1.22

require golang.org/x/text v0.3.0'
  go.sum 'golang.org/x/text v0.3.0 h1:g61tztE5qeGQ89tm6NTjjM9VPIm088od1l6aSorWRWg=
golang.org/x/text v0.3.0/go.mod h1:NqM8EUOU14njkJ3fqMW+pc6Ldnwhi/IjpwHt7yyuwOQ='
  main.go 'package main

import (
	"fmt"

	"golang.org/x/text/language"
)

func main() {
	t, _ := language.Parse("en-US")
	fmt.Println(t)
}')
exceptions() { # expires [decided_by [extra line]]
  printf '# Accepted findings.\nexceptions:\n'
  local extra="${3:+    $3$'\n'}"
  printf '  - id: %s\n    reason: "the planted pin of the tests"\n    decided_by: %s\n    expires: %s\n%s' \
    GO-2021-0113 "${2:-jodydadescott}" "$1" "$extra" CVE-2021-38561 "${2:-jodydadescott}" "$1" "$extra"
}
scan_commit scanclean
scan_commit scanvuln "${VULN[@]}"
scan_commit scansecret deploy/env.txt "aws_access_key_id = $AKIA"
scan_commit scanexcepted "${VULN[@]}" security-exceptions.yaml "$(exceptions 2099-12-31)"
scan_commit scanexpired "${VULN[@]}" security-exceptions.yaml "$(exceptions 2020-01-31)"
scan_commit scanbadexc "${VULN[@]}" security-exceptions.yaml "$(exceptions 2099-12-31 '""')"
# Exceptions scoped by a where (looper#182): the pin's file, a glob of it,
# another file; an empty where, and a key the format does not have.
scan_commit scanscoped "${VULN[@]}" security-exceptions.yaml "$(exceptions 2099-12-31 jodydadescott 'where: go.mod')"
scan_commit scanglob "${VULN[@]}" security-exceptions.yaml "$(exceptions 2099-12-31 jodydadescott 'where: "**/*.mod"')"
scan_commit scanelsewhere "${VULN[@]}" security-exceptions.yaml "$(exceptions 2099-12-31 jodydadescott 'where: tools/go.mod')"
scan_commit scanemptywhere "${VULN[@]}" security-exceptions.yaml "$(exceptions 2099-12-31 jodydadescott 'where: ""')"
scan_commit scanbadkey "${VULN[@]}" security-exceptions.yaml "$(exceptions 2099-12-31 jodydadescott 'path: go.mod')"
# CI tooling (looper#225): the planted pin in a module of the pipeline's tools
# (ci/tools/) and a CI image's Dockerfile (ci/), never shipped; the same base
# image in a Dockerfile at the root, shipped.
TOOLING=(); for ((i = 0; i < ${#VULN[@]}; i += 2)); do TOOLING+=("ci/tools/${VULN[i]}" "${VULN[i + 1]}"); done
scan_commit scantooling "${TOOLING[@]}" ci/Dockerfile 'FROM debian:12'
scan_commit scanshippedimage Dockerfile 'FROM debian:12'
# A release Dockerfile building its binary in a stage on the build image
# (looper#289, llmproxy#85): the image ships only what the last stage copies
# from it, so the build image is tooling and the last stage's base shipped; a
# stage a later stage is built FROM is shipped with it.
scan_commit scanbuilder Dockerfile "FROM scratch AS launcher
ADD --checksum=$DIGEST_A https://example.com/launcher-linux-amd64 /launcher-amd64
FROM ghcr.io/tacplus-dev/tacplus/build:2.6.14@$DIGEST_A AS build
RUN cargo build --release --locked
FROM debian:trixie-slim@$DIGEST_A
COPY --from=build /src/target/release/llmproxy /usr/local/bin/llmproxy
COPY --from=launcher /launcher-\${TARGETARCH} /usr/local/bin/launcher" \
  svc/Dockerfile "FROM alpine:3.24@$DIGEST_A AS base
FROM base AS app
FROM app" ci/Dockerfile "FROM debian:12 AS base
FROM base"
# A base image named through a global ARG (looper#398): its default, as
# ${NAME}, $NAME (behind a --platform) and a stage of it; an ARG with no
# default, a note.
scan_commit scanargbase Dockerfile "ARG BASE_IMAGE=alpine:3.24@$DIGEST_A
FROM \${BASE_IMAGE}" svc/Dockerfile "ARG BASE_IMAGE=\"debian:trixie-slim@$DIGEST_A\"
FROM --platform=\$BUILDPLATFORM \$BASE_IMAGE" stage/Dockerfile "ARG BASE_IMAGE=alpine:3.23@$DIGEST_A
FROM --platform=\$BUILDPLATFORM \${BASE_IMAGE} AS build
FROM build" nodefault/Dockerfile "ARG RUNTIME_IMAGE
FROM \${RUNTIME_IMAGE}"
scan_commit scanargnodefault Dockerfile "ARG BASE_IMAGE
FROM \${BASE_IMAGE} AS build
FROM build"
# CI tooling a repository names (looper#225, tacplus#1238): its CI images'
# Dockerfiles under images/, named in security-tooling.yaml, each without a
# USER (Trivy's DS-0002, planted: the stub reports it only where a Dockerfile
# says so); the same Dockerfile at the root too; a secret in one; a path
# naming no file; an entry missing a key.
NAMED_CI_IMAGE='# planted: DS-0002 (no USER)
FROM debian:12'
tooling_yaml() { # [extra entry lines]
  printf '# The CI images: every gate runs in them; nothing that ships is built FROM them.\npaths:\n  - path: images/*.Dockerfile\n    reason: "the CI base and build images (tacplus#1240)"\n    decided_by: jodydadescott\n%s' "${1:+$1$'\n'}"
}
scan_commit scannamedtooling images/build.Dockerfile "$NAMED_CI_IMAGE" security-tooling.yaml "$(tooling_yaml)"
scan_commit scannamedshipped images/build.Dockerfile "$NAMED_CI_IMAGE" Dockerfile "$NAMED_CI_IMAGE" security-tooling.yaml "$(tooling_yaml)"
scan_commit scannamedsecret images/build.Dockerfile "$NAMED_CI_IMAGE
# aws_access_key_id = $AKIA" security-tooling.yaml "$(tooling_yaml)"
scan_commit scannamednone images/build.Dockerfile "$NAMED_CI_IMAGE" security-tooling.yaml "$(tooling_yaml '  - path: ci/images/*.Dockerfile
    reason: "the CI images moved"
    decided_by: jodydadescott')"
scan_commit scannamednokey images/build.Dockerfile "$NAMED_CI_IMAGE" security-tooling.yaml "$(tooling_yaml '  - path: Dockerfile
    reason: "no one decided"')"
# Unpinned FROMs (looper#234): a release Dockerfile's builder stage at a tag, a
# stage by digest, a base through a global ARG's default, a stage of its own;
# a CI image's and a test's Dockerfiles, never a release's.
scan_commit scanpins Dockerfile "ARG BASE_IMAGE=alpine:3.24
FROM golang:1.25 AS build
FROM golang:1.25@$DIGEST_A AS vet
FROM \${BASE_IMAGE}
COPY --from=build /out /
FROM build AS again" ci/Dockerfile 'FROM debian:12' tests/fixture/Dockerfile 'FROM busybox'
# A Java service whose release jar shades a vulnerable dependency (kernel#59:
# Hazelcast's shaded Jackson, jackson-databind 2.9.8 here), and the exception
# a repository may take for it.
JAR_CVE=CVE-2020-36518
scan_commit scanjarexc security-exceptions.yaml "exceptions:
  - id: $JAR_CVE
    reason: \"the shaded jackson-databind of the tests\"
    decided_by: jodydadescott
    expires: 2099-12-31"
# A jar (stored, so its pom.properties reads as text) holding its own and a
# shaded dependency's Maven metadata.
shaded_jar() { # file group:artifact:version...
  mkdir -p "$(dirname "$1")"
  python3 -I - "$@" <<'EOF'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1], "w", zipfile.ZIP_STORED) as z:
    z.writestr("META-INF/MANIFEST.MF", "Manifest-Version: 1.0\n")
    for gav in sys.argv[2:]:
        g, a, v = gav.split(":")
        z.writestr(f"META-INF/maven/{g}/{a}/pom.properties", f"groupId={g}\nartifactId={a}\nversion={v}\n")
EOF
}
# A service's tacplus.yaml: its generated tree is the output-dir (looper#108),
# ending in the output-name as tacplus nests it (blobstore's).
scan_commit scangen tacplus.yaml 'language: go
output-dir: "tacplus"
output-name: tacplus
src: proto' .gitignore 'tacplus/'
# The output-dir's output-name (looper#152): operator's `output-dir: .` with
# `output-name: tacplus` (from the base it imports here) generates tacplus/; a
# client's `output-dir: gen` with no output-name, gen/model/.
scan_commit scangen3 tacplus.yaml 'import: tacplus-base.yaml
output-dir: .' tacplus-base.yaml 'language: go
output-name: "tacplus"  # the generated package' client/tacplus.yaml 'language: go
output-dir: gen/' .gitignore 'tacplus/
client/gen/model/'
# Two tacplus configs (looper#149): the root's output-dir from the base it
# imports, a client subproject's its own; server/ is the service's own codegen.
scan_commit scangen2 tacplus.yaml 'import: config/tacplus-base.yaml  # the shared fields
pkg: com.example.demo' config/tacplus-base.yaml 'language: java
output-dir: tacplus/target/generated-sources/' client/tacplus.yaml "language: go
output-dir: 'gen'" .gitignore 'target/
client/gen/'
# A Java project: SpotBugs reads the target/classes the gates compiled.
scan_commit scanjava src/main/java/demo/Main.java 'package demo;

public class Main { public static void main(String[] a) { } }' .gitignore 'target/'
# Test code (looper#179): a Rust file whose #[cfg(test)] modules hold the
# lines marked test, around and between the lines marked production; and the
# files #[cfg(test)] modules declare (gateway#101), test code whole: from a
# crate root (src/main.rs, a [[bin]] path), beside it (e2e.rs, e2e_dir/mod.rs
# and the helper.rs it declares, a #[path]); from any other file, under its
# stem (nested/t.rs, not t.rs); in a #[cfg(test)] mod x { mod y; }, x/y.rs.
# Not: a file declared without #[cfg(test)] (plain.rs, tests.rs), one declared
# both ways (nested/util.rs), nor one a comment or a string names.
RUST_DECLARED=(src/main.rs 'mod auth;
mod tests;
mod plain;
mod nested;
#[cfg(test)]
mod e2e;
#[cfg(test)]
#[allow(dead_code)]
pub(crate) mod e2e_dir;
#[cfg(test)]
#[path = "fixtures/e2e_path.rs"]
mod e2e_path;
#[cfg(test)]
#[path = "nested/util.rs"]
mod util_again;
#[cfg(test)]
mod x {
    mod y;
}
// #[cfg(test)] mod commented;
const NOT_A_DECLARATION: &str = "#[cfg(test)] mod stringed;";

fn main() {}'
  src/plain.rs 'pub const PLAIN: [u8; 4] = [0; 4];'
  src/e2e.rs 'const E2E: [u8; 4] = [0; 4];'
  src/e2e_dir/mod.rs 'mod helper;'
  src/e2e_dir/helper.rs 'const HELPER: [u8; 4] = [0; 4];'
  src/fixtures/e2e_path.rs 'const PATH: [u8; 4] = [0; 4];'
  src/x/y.rs 'const Y: [u8; 4] = [0; 4];'
  src/nested.rs 'pub mod util;
#[cfg(test)]
mod t;'
  src/nested/util.rs 'pub const UTIL: [u8; 4] = [0; 4];'
  src/nested/t.rs 'const T: [u8; 4] = [0; 4];'
  src/t.rs 'pub const NOT_NESTED_T: [u8; 4] = [0; 4];'
  src/commented.rs 'pub const COMMENTED: [u8; 4] = [0; 4];'
  src/stringed.rs 'pub const STRINGED: [u8; 4] = [0; 4];'
  svc/Cargo.toml '[package]
name = "svc"
version = "0.1.0"
edition = "2021"

[[bin]]
name = "svc"
path = "app/start.rs"'
  svc/app/start.rs '#[cfg(test)]
mod e2e;

fn main() {}'
  svc/app/e2e.rs 'const SVC_E2E: [u8; 4] = [0; 4];')
scan_commit scantest src/auth.rs 'pub fn nonce() -> [u8; 12] {
    let n = [0u8; 12]; // production
    n
}

#[cfg(test)]
#[allow(clippy::unwrap_used)]
mod tests {
    use super::*;
    const BRACE: &str = "}";
    const C: char = '"'"'}'"'"';
    /* } a brace /* nested } */ in a comment */
    fn life<'"'"'a>(x: &'"'"'a str) -> &'"'"'a str { x }
    #[test]
    fn empty_nonce() {
        let r = r#"{"nonce": "}"}"#;
        let s = "a line \
          and } its continuation";
        assert_eq!(nonce().len(), 12, "{r} {s}"); // test
    }
}

pub fn after() -> &'"'"'static str {
    "after the test module" // production
}

#[cfg(not(test))]
mod prod {
    pub const KEY: [u8; 4] = [0; 4]; // production
}

#[cfg(test)]
fn helper() -> [u8; 4] { [0; 4] }
pub const AFTER_A_TEST_FN: [u8; 4] = [0; 4]; // production

mod outer {
    #[cfg(test)]
    pub(crate) mod inner_tests
    {
        fn t() { let _ = [1u8; 4]; } // test
    }
    pub fn real() -> [u8; 4] { [0; 4] } // production
}' src/tests.rs 'pub const NOT_A_TEST: [u8; 4] = [0; 4];' "${RUST_DECLARED[@]}"
scan_commit scanpod k8s/pod.yaml 'apiVersion: v1
kind: Pod
metadata:
  name: p
spec:
  containers:
    - name: c
      image: nginx
      securityContext:
        privileged: true'
# Maven projects (tacplus-dev/tacplus#1238): a reactor whose module b depends
# on its sibling a, and a pom of its own in testdata; each dependency on a line.
pom() { # artifact [modules] [dependency g:a:v]...
  local a="$1" m="$2" d g v; shift 2
  printf '<project><modelVersion>4.0.0</modelVersion><groupId>com.example.demo</groupId><artifactId>%s</artifactId><version>1.0</version>\n' "$a"
  [[ -z "$m" ]] || printf '<modules>%s</modules>\n' "$(for d in $m; do printf '<module>%s</module>' "$d"; done)"
  echo '<dependencies>'
  for d; do IFS=: read -r g a v <<<"$d"; printf '<dependency><groupId>%s</groupId><artifactId>%s</artifactId><version>%s</version></dependency>\n' "$g" "$a" "$v"; done
  echo '</dependencies></project>'
}
scan_commit scanmaven pom.xml "$(pom root "a b")" a/pom.xml "$(pom a "" org.example:lib-a:1.0)" \
  b/pom.xml "$(pom b "" com.example.demo:a:1.0 org.example:lib-b:2.0)" tools/testdata/pom.xml "$(pom tool "" org.example:lib-c:3.0)"
# A repository's vendored releases, left out of Trivy's config scan
# (looper#190; tacplus-dev/cluster#33): upstream's chart, its templates with
# upstream's writable root, and the render the repository deploys.
VENDORED=(security-scan.yaml '# Vendored upstream releases, never edited (looper#190).
config_skip:
  - gitlab-runner/release/
  - "deploymentproxy/release"'
  gitlab-runner/release/Chart.lock 'dependencies: []'
  gitlab-runner/release/templates/deployment.yaml 'securityContext:
  readOnlyRootFilesystem: false'
  deploymentproxy/release/templates/deployment.yaml 'securityContext:
  readOnlyRootFilesystem: false'
  gitlab-runner/release-notes/deployment.yaml 'securityContext:
  readOnlyRootFilesystem: false')
scan_commit scanvendored "${VENDORED[@]:0:8}" tests/fixtures/render/out/20-ci.yaml 'securityContext:
  readOnlyRootFilesystem: true'
scan_commit scanvendoredrender "${VENDORED[@]:0:8}" tests/fixtures/render/out/20-ci.yaml 'securityContext:
  readOnlyRootFilesystem: false'
scan_commit scanvendorednear "${VENDORED[@]}"
scan_commit scanskipbad security-scan.yaml 'config_skip:
  - ../outside/' gitlab-runner/release/Chart.lock 'dependencies: []'
scan_commit scanskipmissing security-scan.yaml 'config_skip:
  - charts/gone/'
# A recorded baseline (looper#146): two files written 0644 (gosec's G306,
# MEDIUM), baselined; then the same two moved down by an edit above them and a
# third beside them; the planted pin with a baseline that names its HIGH
# finding too; a baseline without counts.
WRITES='	_ = os.WriteFile("a.txt", []byte("a"), 0644)
	_ = os.WriteFile("b.txt", []byte("b"), 0644)'
scan_commit scanbase main.go "package main

import \"os\"

func main() {
$WRITES
}"
G306_BASELINE='[
  {"count":2,"file":"main.go","id":"G306","tool":"gosec"}
]'
scan_commit scanbased main.go "package main

import \"os\"

// main writes three files,
// each readable by all.
func main() {
$WRITES
	_ = os.WriteFile(\"c.txt\", []byte(\"c\"), 0644)
}" security-baseline.json "$G306_BASELINE"
scan_commit scanvulnbase "${VULN[@]}" security-baseline.json '[{"tool":"osv-scanner","id":"GO-2021-0113","file":"golang.org/x/text@0.3.0 (go.mod)","count":1},
 {"tool":"osv-scanner","id":"GO-2026-5970","file":"golang.org/x/text@0.3.0 (go.mod)","count":1}]'
# A baseline as large as a generated tree's (tacplus#854: 8827 findings,
# looper#201): 20000 entries besides the two, past what one argument may hold.
BIG_BASELINE="$(jq -nc '[{count: 2, file: "main.go", id: "G306", tool: "gosec"}]
  + [range(20000) | {count: 1, file: "gen/f\(.).go", id: "G104", tool: "gosec"}]')"
scan_commit scanbigbase main.go "$(git -C "$work" show "${SHA[scanbased]}:main.go")" security-baseline.json "$BIG_BASELINE"
scan_commit scanbadbase security-baseline.json '[{"tool":"gosec","id":"G306","file":"main.go"}]'
# A Rust service as tacplus's are (gateway, looper#126): its Cargo.toml
# path-depends on the crates its tacplus.yaml output-dir holds, which only a
# build generates; its Cargo.lock locks what they depend on (rustix 1.1.4,
# RUSTSEC-2026-0486).
RUST_SVC=(tacplus.yaml 'language: rust
output-dir: target/generated-sources/model  # the crates the gates generate'
  Cargo.toml '[package]
name = "demo"
version = "1.0.0"
edition = "2021"
license = "Apache-2.0"

[dependencies]
demo-model = { path = "target/generated-sources/model" }
demo-grpcserver = { package = "grpcserver", path = "target/generated-sources/model/chassis/grpcserver" }'
  Cargo.lock 'version = 4

[[package]]
name = "demo"
version = "1.0.0"
dependencies = [
 "demo-model",
 "grpcserver",
]

[[package]]
name = "demo-model"
version = "1.0.0"

[[package]]
name = "grpcserver"
version = "1.0.0"
dependencies = [
 "rustix",
 "tacplus-chassis",
]

[[package]]
name = "rustix"
version = "1.1.4"
source = "registry+https://github.com/rust-lang/crates.io-index"
checksum = "0000000000000000000000000000000000000000000000000000000000000000"

[[package]]
name = "tacplus-chassis"
version = "0.3.0"
source = "git+https://github.com/tacplus-dev/chassis?tag=v0.3.0#0123456789abcdef0123456789abcdef01234567"'
  src/main.rs 'fn main() {}')
scan_commit scanrust "${RUST_SVC[@]}"
# What the gates generate for it: the output-dir's crates.
rust_generated() { # dir
  mkdir -p "$1/chassis/grpcserver/src" "$1/src"
  printf '[package]\nname = "demo-model"\nversion = "1.0.0"\nedition = "2021"\n' > "$1/Cargo.toml"
  printf '[package]\nname = "grpcserver"\nversion = "1.0.0"\nedition = "2021"\n\n[dependencies]\nrustix = "1"\n' > "$1/chassis/grpcserver/Cargo.toml"
  : > "$1/src/lib.rs"; : > "$1/chassis/grpcserver/src/lib.rs"
}
# Formal verification (looper#74; tacplus-dev/tacplus#275): `just verify` is
# red when the commit has a file red (printed as tacplus verify's report);
# `just verify-changed SHA` prints skip only when it has SHA (fetched) and
# deps/ is unchanged since, else run, as tacplus's does.
VERIFY_JUST='gates:
    echo gates
verify:
    echo "verify ran job-token=${CI_JOB_TOKEN:-none} key=${TACPLUS_READER_APP_KEY:-none}"
    echo "verify tacplus=${TACPLUS_BIN:-none}"
    if [ -f red ]; then cat red; exit 1; fi
verify-changed SHA="":
    @if [ -n "{{SHA}}" ] && git cat-file -e "{{SHA}}^{commit}" 2>/dev/null && git diff --quiet "{{SHA}}" -- deps/; then echo "skip: unchanged since {{SHA}}, verified then"; else echo run; fi'
case_commit verify1 "$VERIFY_JUST" "$LOCK"
vcommit() { # name path content
  mkdir -p "$(dirname "$work/$2")"; printf '%s\n' "$3" > "$work/$2"
  git -C "$work" add -A; git -C "$work" commit -qm "$1"; SHA[$1]="$(git -C "$work" rev-parse HEAD)"
}
vcommit verify1 deps/a 1
vcommit verify2 other.txt x     # nothing verification depends on
vcommit verify3 deps/a 2        # something it depends on
vcommit verifyred red '=== verify rust ===
## Rust -- kani (Bounded Model Checking)

### com.example.Msg -- verify_ok
**Status:** VERIFIED

### com.example.Msg -- verify_port_bounds
**Status:** FAILED
**Detail:**
```
Counterexample: port = 65536
```

=== verify rust: FAIL (rc=1; report: target/verify/rust/verification-report.md) ==='
git -C "$work" branch -q main scanclean
# Branch releases (looper#252): main-green, the commit of main the rolling
# check found green (the release commit, a Dockerfile and a pin), behind main's
# head; release/1.2, a commit after it; release/1.1, a line cut before the pin
# rule, its head no pin (looper#282).
git -C "$work" branch -q main-green "${SHA[release]}"
git -C "$work" branch -q release/1.1 "${SHA[nopin]}"
git -C "$work" checkout -q -b release/1.2 "${SHA[release]}"; echo next > "$work/next.txt"
git -C "$work" add next.txt; git -C "$work" commit -qm "a fix on 1.2"; SHA[relnext]="$(git -C "$work" rev-parse HEAD)"
git clone -q --bare "$work" "$SRV/repos/github.com/tacplus-dev/demo.git"
git -C "$SRV/repos/github.com/tacplus-dev/demo.git" config uploadpack.allowAnySHA1InWant true
# The tacplus a release is built with (looper#262): tacplus-dev/tacplus, its
# release v2.6.1 (demo's pin) an annotated tag; nolock, a repository pinned by
# build.lock (no compiler), its main-green that pin.
tp="$TMP/tacplus"; git init -q "$tp"; git -C "$tp" commit -q --allow-empty -m "tacplus 2.6.1"
git -C "$tp" tag -a v2.6.1 -m v2.6.1; TPC="$(git -C "$tp" rev-parse HEAD)"
git clone -q --bare "$tp" "$SRV/repos/github.com/tacplus-dev/tacplus.git"
git clone -q --bare "$work" "$SRV/repos/github.com/tacplus-dev/nolock.git"
git -C "$SRV/repos/github.com/tacplus-dev/nolock.git" update-ref refs/heads/main-green "${SHA[mapped]}"
git -C "$SRV/repos/github.com/tacplus-dev/nolock.git" config uploadpack.allowAnySHA1InWant true
: > "$SRV/log"
python3 -I "$ROOT/tests/git-server.py" "$SRV/repos" "$SRV/cert.pem" "$SRV/key.pem" "$SRV/log" "$SRV/writers" > "$SRV/port" &
pid=$!
for _ in $(seq 50); do [[ -s "$SRV/port" ]] && break; sleep 0.1; done
PORT="$(cat "$SRV/port")"; [[ -n "$PORT" ]] || { echo "FAIL: stub git server did not start" >&2; exit 1; }
# Git reaches github.com through the stub by its own config too: the real
# scanners (below) reach the internet, not through HTTPS_PROXY.
mkdir -p "$TMP/home"; git config --file "$TMP/home/.gitconfig" http.https://github.com/.proxy "http://127.0.0.1:$PORT"

# --- the tacplus-reader app and GitHub's API ---------------------------------
openssl genrsa -out "$TMP/app.pem" 2048 2>/dev/null
openssl rsa -in "$TMP/app.pem" -pubout -out "$TMP/app.pub" 2>/dev/null
mkdir -p "$TMP/bin"
echo "$READ_TOKEN" > "$TMP/token"   # what the app hands out
cat > "$TMP/bin/curl" <<EOF
#!/usr/bin/env bash
method=GET data="" auth="" url="" out="" w="" form=()
while ((\$#)); do
  case "\$1" in
    -X) method="\$2"; shift 2 ;;
    -F) [[ "\$2" != *'=<-' ]] && form+=("\$2") || form+=("\${2%%=*}=\$(cat)"); shift 2 ;;
    -w) w="\$2"; shift 2 ;;
    -H) [[ "\$2" == Authorization:* ]] && auth="\${2#Authorization: }"; [[ "\$2" == JOB-TOKEN:* ]] && auth="\$2"; shift 2 ;;
    --upload-file) method=PUT; up="\$2"; shift 2 ;;
    -d) data="\$2"; shift 2 ;;
    -o) out="\$2"; shift 2 ;;
    -*) shift ;;
    *) url="\$1"; shift ;;
  esac
done
b64d() { local s; s="\$(tr '_-' '/+' <<<"\$1")"; while ((\${#s} % 4)); do s+="="; done; base64 -d <<<"\$s"; }
case "\$method \$url" in
  "POST https://api.github.com/app/installations/$INSTALLATION/access_tokens")
    jwt="\${auth#Bearer }"; IFS=. read -r h p s <<<"\$jwt"
    b64d "\$s" > "$TMP/sig"
    printf '%s' "\$h.\$p" | openssl dgst -sha256 -verify "$TMP/app.pub" -signature "$TMP/sig" >/dev/null 2>&1 ||
      { echo "jwt-bad" >> "$TMP/api.log"; exit 22; }
    b64d "\$p" | grep -q '"iss":"$APP_ID"' || { echo "jwt-iss" >> "$TMP/api.log"; exit 22; }
    echo "token \$data" >> "$TMP/api.log"
    printf '{\n  "token": "%s",\n  "expires_at": "2026-10-29T20:00:00Z"\n}\n' "\$(cat "$TMP/token")" ;;
  "POST https://api.github.com/repos/tacplus-dev/demo/statuses/"*)
    echo "status \$auth \${url##*/} \$data" >> "$TMP/api.log" ;;
  "GET https://api.github.com/repos/tacplus-dev/demo/commits/"*"/statuses?per_page=100")   # the statuses set so far: \$TMP/statuses
    echo "statuses \$auth" >> "$TMP/api.log"; cat "$TMP/statuses" 2>/dev/null || echo '[]' ;;
  # The org's repositories, as the app's installation sees them (looper#164): \$TMP/installation-<page>.
  "GET https://api.github.com/installation/repositories?per_page=100&page="*)
    echo "installation-repos \$auth page=\${url##*page=}" >> "$TMP/api.log"
    [[ -f "$TMP/installation-\${url##*page=}" ]] || exit 22
    cat "$TMP/installation-\${url##*page=}" ;;
  # A repository's retired lines on its main (looper#292): \$TMP/release-lines/<repo> the file; <repo>.code another answer; none, 404.
  "GET https://api.github.com/repos/tacplus-dev/"*"/contents/release-lines.yaml?ref=main")
    p="\${url#https://api.github.com/repos/tacplus-dev/}"; r="\${p%%/*}"
    echo "release-lines \$auth \$r" >> "$TMP/api.log"
    if [[ -f "$TMP/release-lines/\$r.code" ]]; then code="\$(cat "$TMP/release-lines/\$r.code")"
    elif [[ -f "$TMP/release-lines/\$r" ]]; then code=200; if [[ -n "\$out" ]]; then cp "$TMP/release-lines/\$r" "\$out"; else cat "$TMP/release-lines/\$r"; fi
    else code=404; fi
    [[ -z "\$w" ]] || printf '%s' "\$code" ;;
  # A pin on a repository's main: \$TMP/pins/<repo>/<file> holds GitHub's answer, 200 or another; none, 404.
  "GET https://api.github.com/repos/tacplus-dev/"*"/contents/"*"?ref=main")
    p="\${url#https://api.github.com/repos/tacplus-dev/}"; p="\${p%%\?*}"; r="\${p%%/*}"; f="\${p##*/}"
    echo "contents \$auth \$r \$f" >> "$TMP/api.log"
    code="\$(cat "$TMP/pins/\$r/\$f" 2>/dev/null || echo 404)"
    [[ -z "\$w" ]] || printf '%s' "\$code" ;;
  # A pin on a commit (a release line's head, looper#282): the file in the served repository's commit.
  "GET https://api.github.com/repos/tacplus-dev/"*"/contents/"*"?ref="*)
    p="\${url#https://api.github.com/repos/tacplus-dev/}"; ref="\${p#*\?ref=}"; p="\${p%%\?*}"; r="\${p%%/*}"; f="\${p##*/}"
    echo "contents \$auth \$r \$f \$ref" >> "$TMP/api.log"
    if git -C "$SRV/repos/github.com/tacplus-dev/\$r.git" cat-file -e "\$ref:\$f" 2>/dev/null; then code=200; else code=404; fi
    [[ -z "\$w" ]] || printf '%s' "\$code" ;;
  "GET https://api.github.com/repos/tacplus-dev/demo")   # its visibility: CodeQL's terms (looper#49)
    echo "repo \$auth" >> "$TMP/api.log"; [[ -f "$TMP/private" ]] && echo '{"private": true}' || echo '{"private": false}' ;;
  # The build project's package registry (looper#49): the last nightly's findings
  # (looper#211), \$TMP/previous.json; the latest, \$TMP/latest.json; the SBOMs.
  "GET https://gitlab.example/api/v4/projects/42/packages/generic/security-demo/nightly/findings.json")
    echo "package-get \$auth \${url#*/generic/}" >> "$TMP/api.log"
    [[ -f "$TMP/previous.json" ]] || exit 22
    cp "$TMP/previous.json" "\$out" ;;
  "GET https://gitlab.example/api/v4/projects/42/packages/generic/security-demo/latest/findings.json")
    echo "package-get \$auth \${url#*/generic/}" >> "$TMP/api.log"
    [[ -f "$TMP/latest.json" ]] || exit 22
    cp "$TMP/latest.json" "\$out" ;;
  # The latest's summary (looper#210): \$TMP/latest-summary.md.
  "GET https://gitlab.example/api/v4/projects/42/packages/generic/security-demo/latest/summary.md")
    echo "package-get \$auth \${url#*/generic/}" >> "$TMP/api.log"
    [[ -f "$TMP/latest-summary.md" ]] || exit 22
    cp "$TMP/latest-summary.md" "\$out" ;;
  # A build's stored scan (looper#309): what a report put, kept while \$TMP/scans is there.
  "GET https://gitlab.example/api/v4/projects/42/packages/generic/security-demo/scan-"*)
    echo "package-get \$auth \${url#*/generic/}" >> "$TMP/api.log"
    f="$TMP/scans/\${url#*/generic/}"; [[ -f "\$f" ]] || exit 22
    cp "\$f" "\$out" ;;
  # A commit's Semgrep read of its generated code (looper#207): a land's base's, \$TMP/base-semgrep.sha256.
  "GET https://gitlab.example/api/v4/projects/42/packages/generic/security-demo/"*"/semgrep-generated.sha256")
    echo "package-get \$auth \${url#*/generic/}" >> "$TMP/api.log"
    [[ -f "$TMP/base-semgrep.sha256" ]] || exit 22
    cp "$TMP/base-semgrep.sha256" "\$out" ;;
  # The last nightly's summary (looper#217: the commit it names), \$TMP/previous-summary.md.
  "GET https://gitlab.example/api/v4/projects/42/packages/generic/security-demo/nightly/summary.md")
    echo "package-get \$auth \${url#*/generic/}" >> "$TMP/api.log"
    [[ -f "$TMP/previous-summary.md" ]] || exit 22
    cp "$TMP/previous-summary.md" "\$out" ;;
  # A commit's findings (looper#180): a land's base's, \$TMP/base-findings.json,
  # but for the commits \$TMP/unpublished lists (no build published theirs, looper#217).
  "GET https://gitlab.example/api/v4/projects/42/packages/generic/security-demo/"*"/findings.json")
    echo "package-get \$auth \${url#*/generic/}" >> "$TMP/api.log"
    [[ -f "$TMP/base-findings.json" ]] || exit 22
    v="\${url#*/security-demo/}"; ! grep -qxF "\${v%%/*}" "$TMP/unpublished" 2>/dev/null || exit 22
    cp "$TMP/base-findings.json" "\$out" ;;
  # The last formal verification's record (looper#74): \$TMP/verify-record.
  "GET https://gitlab.example/api/v4/projects/42/packages/generic/verify-demo/latest/record")
    echo "package-get \$auth \${url#*/generic/}" >> "$TMP/api.log"
    [[ -f "$TMP/verify-record" ]] || exit 22
    cp "$TMP/verify-record" "\$out" ;;
  # Artifact Registry's manifest of the release (publish's check for an image already there): \$TMP/existing, else 404;
  # \$TMP/registry-code another answer.
  "GET https://us-docker.pkg.dev/v2/tags-example/tacplus/demo/manifests/"*|"GET https://us-central1-docker.pkg.dev/v2/tacplus-ci/releases/demo/manifests/"*)
    echo "manifest \$auth\$([[ "\$url" != */tacplus-ci/releases/* ]] || echo " releases")" >> "$TMP/api.log"
    code=404; [[ -f "$TMP/existing" ]] && code=200; [[ -f "$TMP/registry-code" ]] && code="\$(cat "$TMP/registry-code")"
    [[ "\$code" != 200 ]] || cp "$TMP/existing" "\$out"
    printf '%s' "\$code" ;;
  # A branch release's records (looper#252): \$TMP/pkg/release-<repo>/<branch>/<file>.
  # And the nightly gates' last record (looper#253): \$TMP/pkg/gates-<repo>/latest/record.
  "GET https://gitlab.example/api/v4/projects/42/packages/generic/release-"*|"GET https://gitlab.example/api/v4/projects/42/packages/generic/gates-"*)
    echo "package-get \$auth \${url#*/generic/}" >> "$TMP/api.log"
    f="$TMP/pkg/\${url#*/generic/}"; [[ -f "\$f" ]] || exit 22
    if [[ -n "\$out" ]]; then cp "\$f" "\$out"; else cat "\$f"; fi ;;
  "PUT https://gitlab.example/api/v4/projects/42/packages/generic/"*)
    [[ "\$url" != */release-* ]] || { p="$TMP/put/\${url#*/generic/}"; mkdir -p "\${p%/*}"; cp "\$up" "\$p"; }
    [[ "\$url" != */security-demo/scan-* || ! -d "$TMP/scans" ]] || { p="$TMP/scans/\${url#*/generic/}"; mkdir -p "\${p%/*}"; cp "\$up" "\$p"; }
    echo "package-put \$auth \${url#*/generic/} \$(sha256sum < "\$up" | cut -c1-12)" >> "$TMP/api.log" ;;
  # fleet-seatrials' pipeline trigger (looper#262): \$TMP/trigger-refused, GitLab refuses it.
  "POST https://gitlab.example/api/v4/projects/tacplus-dev%2Ffleet-seatrials/trigger/pipeline")
    echo "trigger \${form[*]}" >> "$TMP/api.log"
    [[ ! -f "$TMP/trigger-refused" ]] || { echo "curl: (22) The requested URL returned error: 404" >&2; exit 22; }
    printf '{"id":7,"ref":"main","web_url":"https://gitlab.com/tacplus-dev/fleet-seatrials/-/pipelines/7","user":{"web_url":"https://gitlab.com/fleet-bot"}}\n' ;;
  *) echo "curl stub: \$method \$url" >&2; exit 22 ;;
esac
EOF

# --- buildx, rootless BuildKit and Workload Identity Federation -----------------
# The registry credential a client reads (\$DOCKER_CONFIG/config.json), its host and decoded, for a stub's log.
REGISTRY_AUTH='registry_auth() { jq -r '"'"'.auths | to_entries[] | "\(.key) \(.value.auth | @base64d)"'"'"' "${DOCKER_CONFIG:-$HOME/.docker}/config.json" 2>/dev/null | paste -sd" " | grep . || echo none; }'
cat > "$TMP/bin/docker" <<EOF
#!/usr/bin/env bash
$REGISTRY_AUTH
echo "docker \$*" >> "$TMP/docker.log"
case "\$1 \${2:-}" in
  "buildx inspect")   # amd64 once the emulators are installed
    echo "Platforms: linux/arm64*, linux/arm/v7\$( [[ -f "$TMP/emulated" ]] && echo ', linux/amd64, linux/amd64/v2' )" ;;
  "run --rm") [[ "\$*" == *binfmt*--install* ]] && touch "$TMP/emulated" ;;
  "version "*|"info "*) [[ ! -f "$TMP/no-dockerd" ]] ;;   # the gates' dockerd, unless it is down
  "buildx build")
    meta=""; push=""
    for a in "\$@"; do
      [[ -n "\$want" ]] && { meta="\$a"; want=""; }
      [[ "\$a" == --metadata-file ]] && want=1
      [[ "\$a" == *push=true* ]] && push=1
    done
    echo "SOURCE_DATE_EPOCH=\$SOURCE_DATE_EPOCH" >> "$TMP/docker.log"
    [[ -z "\$push" ]] || echo "auth \$(registry_auth)" >> "$TMP/docker.log"
    d="\$(cat "$TMP/digest")"; [[ -n "\$push" && -f "$TMP/push-digest" ]] && d="\$(cat "$TMP/push-digest")"
    printf '{"containerimage.digest": "%s"}\n' "\$d" > "\$meta" ;;
  *) ;;
esac
EOF
# Rootless BuildKit in the build image (tacplus-dev/tacplus#315): tacplus-image-build starts
# the daemon and prints its address; buildctl builds, as docker's stub does. In \$TMP/bk,
# on PATH only for a job in an image that has them.
mkdir -p "$TMP/bk"
cat > "$TMP/bk/tacplus-image-build" <<EOF
#!/usr/bin/env bash
echo "tacplus-image-build \$*" >> "$TMP/buildctl.log"
case "\$1" in
  start) [[ -f "$TMP/no-userns" ]] && { echo "tacplus-image-build: rootless BuildKit did not start" >&2; exit 2; }
         echo unix:///run/buildkit/buildkitd.sock ;;
  stop) ;;
  *) echo "tacplus-image-build stub: \$*" >&2; exit 2 ;;
esac
EOF
cat > "$TMP/bk/buildctl" <<EOF
#!/usr/bin/env bash
$REGISTRY_AUTH
echo "buildctl BUILDKIT_HOST=\${BUILDKIT_HOST:-} \$*" >> "$TMP/buildctl.log"
meta="" push="" dest=""
while ((\$#)); do
  case "\$1" in
    --metadata-file) meta="\$2"; shift ;;
    --output) [[ "\$2" == *push=true* ]] && push=1; [[ "\$2" == type=oci,dest=* ]] && { dest="\${2#type=oci,dest=}"; dest="\${dest%%,*}"; } ;;
  esac
  shift
done
[[ -z "\$push" ]] || echo "auth \$(registry_auth)" >> "$TMP/buildctl.log"
[[ -z "\$dest" ]] || echo "an oci archive" > "\$dest"
d="\$(cat "$TMP/digest")"; [[ -n "\$push" && -f "$TMP/push-digest" ]] && d="\$(cat "$TMP/push-digest")"
printf '{"containerimage.digest": "%s"}\n' "\$d" > "\$meta"
EOF
chmod +x "$TMP/bk/"*
cat > "$TMP/bin/gcloud" <<EOF
#!/usr/bin/env bash
echo "gcloud \$*" >> "$TMP/gcloud.log"
case "\$*" in
  "iam workload-identity-pools create-cred-config "*)
    for a in "\$@"; do
      case "\$a" in
        --credential-source-file=*) echo "id-token \$(cat "\${a#*=}")" >> "$TMP/gcloud.log" ;;
        --output-file=*) echo '{}' > "\${a#*=}" ;;
      esac
    done ;;
  "auth print-access-token") echo ya29.stub ;;
esac
EOF
# syft, for publish's SBOM: it writes each -o format=file it is given.
cat > "$TMP/bin/syft" <<EOF
#!/usr/bin/env bash
echo "syft \$*" >> "$TMP/syft.log"
while ((\$#)); do
  [[ "\$1" == -o ]] && { printf '{"stub": "%s"}\n' "\${2%%=*}" > "\${2#*=}"; shift; }
  shift
done
EOF
chmod +x "$TMP/bin/"*

# --- the scanners (looper-scan) --------------------------------------------------
# With every scanner installed (the looper image), the security checks run
# for real (the vulnerability databases of the day: the network); else these
# stubs stand for them, each writing what the real tool writes (its JSON, as
# captured from the pinned versions) for the planted pin and secret.
REAL_SCAN=1
for t in osv-scanner govulncheck semgrep gitleaks gosec syft; do command -v "$t" >/dev/null || REAL_SCAN=0; done
SB="$TMP/scanbin"; mkdir -p "$SB"
opt() { echo 'out=""; tree="${@: -1}"; a=("$@"); for ((i = 0; i < ${#a[@]}; i++)); do case "${a[i]}" in '"$1"') out="${a[i+1]}" ;; '"$1"'=*) out="${a[i]#*=}" ;; esac; done'; }
cat > "$SB/osv-scanner" <<EOF
#!/usr/bin/env bash
$(opt --output)
echo "osv-scanner job-token=\${CI_JOB_TOKEN:-none} key=\${TACPLUS_READER_APP_KEY:-none}" >> "$TMP/scan-env"
# Each go.mod with the planted pin (-r: at the root, ci/tools/go.mod).
mods=(); while read -r m; do mods+=("\$m"); done < <(grep -rls --include=go.mod 'golang.org/x/text v0.3.0' "\$tree" | LC_ALL=C sort)
if ((\${#mods[@]})); then
  for m in "\${mods[@]}"; do cat <<J
{"source":{"path":"\$m","type":"lockfile"},"packages":[{"package":{"name":"golang.org/x/text","version":"0.3.0","ecosystem":"Go"},
 "vulnerabilities":[{"id":"GO-2021-0113","summary":"Out-of-bounds read in golang.org/x/text/language","aliases":["CVE-2021-38561","GHSA-ppp9-7jff-5vj2"],"affected":[{"ranges":[{"type":"SEMVER","events":[{"introduced":"0"},{"fixed":"0.3.7"}]}]}]},
  {"id":"GO-2026-5970","aliases":["CVE-2026-56852"],"affected":[{"ranges":[{"type":"SEMVER","events":[{"introduced":"0"}]}]}]}],
 "groups":[{"ids":["GO-2021-0113","GHSA-ppp9-7jff-5vj2"],"aliases":["CVE-2021-38561","GHSA-ppp9-7jff-5vj2","GO-2021-0113"],"max_severity":"7.5"},
  {"ids":["GO-2026-5970"],"aliases":["CVE-2026-56852","GO-2026-5970"],"max_severity":""}]}]}
J
  done | jq -s '{results: .}' > "\$out"
  exit 1
fi
# A dependency another component of the org owns (looper#342): its planted pin.
mods=(); while read -r m; do mods+=("\$m"); done < <(grep -rls --include=go.mod 'github.com/tacplus-dev/chassis v0.1.0' "\$tree" | LC_ALL=C sort)
if ((\${#mods[@]})); then
  for m in "\${mods[@]}"; do cat <<J
{"source":{"path":"\$m","type":"lockfile"},"packages":[{"package":{"name":"github.com/tacplus-dev/chassis","version":"0.1.0","ecosystem":"Go"},
 "vulnerabilities":[{"id":"GO-2026-7001","summary":"The chassis' planted flaw","aliases":[],"affected":[{"ranges":[{"type":"SEMVER","events":[{"introduced":"0"},{"fixed":"0.1.1"}]}]}]}],
 "groups":[{"ids":["GO-2026-7001"],"aliases":["GO-2026-7001"],"max_severity":"8.1"}]}]}
J
  done | jq -s '{results: .}' > "\$out"
  exit 1
fi
echo '{"results": []}' > "\$out"
EOF
cat > "$SB/govulncheck" <<'EOF'
#!/usr/bin/env bash
echo '{"config":{"protocol_version":"v1.0.0","scanner_name":"govulncheck","scanner_version":"v1.1.4","db":"https://vuln.go.dev","db_last_modified":"2026-10-27T21:16:18Z"}}'
grep -qs 'golang.org/x/text v0.3.0' go.mod || exit 0
echo '{"osv":{"id":"GO-2021-0113","aliases":["CVE-2021-38561","GHSA-ppp9-7jff-5vj2"],"summary":"Out-of-bounds read in golang.org/x/text/language"}}'
echo '{"finding":{"osv":"GO-2021-0113","fixed_version":"v0.3.7","trace":[{"module":"golang.org/x/text","version":"v0.3.0","package":"golang.org/x/text/language","function":"Parse"},{"module":"example.com/demo","package":"example.com/demo","function":"main"}]}}'
echo '{"finding":{"osv":"GO-2021-0113","fixed_version":"v0.3.7","trace":[{"module":"golang.org/x/text","version":"v0.3.0"}]}}'
EOF
cat > "$SB/gitleaks" <<EOF
#!/usr/bin/env bash
$(opt -r)
{ echo '['; grep -rl --exclude-dir=.git AKIA "\$tree" | awk '{ printf "%s{\"RuleID\":\"aws-access-token\",\"Description\":\"AWS credentials\",\"StartLine\":1,\"File\":\"%s\",\"Secret\":\"REDACTED\",\"Fingerprint\":\"%s:aws-access-token:1\"}", (NR > 1 ? "," : ""), \$0, \$0 }'; echo ']'; } > "\$out"
EOF
cat > "$SB/semgrep" <<EOF
#!/usr/bin/env bash
$(opt -o)
echo '{"version":"1.183.0","results":[],"errors":[]}' > "\$out"
EOF
cat > "$SB/gosec" <<EOF
#!/usr/bin/env bash
$(opt -out)
[[ "\$1" == -version ]] && { echo "Version: 2.30.0"; exit; }
# G306 at each os.WriteFile (each writes 0644) and G402 at each InsecureSkipVerify, as gosec reports them.
grep -rn --include='*.go' -e 'os.WriteFile(' -e 'InsecureSkipVerify: true' . | jq -Rs --arg pwd "\$PWD" '{Issues: [split("\n")[] | capture("^[.]/(?<f>[^:]+):(?<l>[0-9]+):(?<t>.*)")
  | if (.t | contains("InsecureSkipVerify")) then {severity: "HIGH", cwe: {id: "295"}, rule_id: "G402", details: "TLS InsecureSkipVerify set true."}
    else {severity: "MEDIUM", cwe: {id: "276"}, rule_id: "G306", details: "Expect WriteFile permissions to be 0600 or less"} end
    + {confidence: "HIGH", file: (\$pwd + "/" + .f), line: .l}], Stats: {files: 1}}' > "\$out"
EOF
cat > "$SB/trivy" <<EOF
#!/usr/bin/env bash
$(opt -o)
case "\$1" in
  version) echo '{"Version":"0.76.1","VulnerabilityDB":{"UpdatedAt":"2026-11-01T19:08:08Z","DownloadedAt":"2026-11-01T21:04:18Z"}}'; exit ;;
  fs) { [[ ! -f "\$tree/k8s/pod.yaml" ]] ||
          echo '{"Target":"k8s/pod.yaml","Class":"config","Type":"kubernetes","Misconfigurations":[{"ID":"KSV-0017","Severity":"HIGH","Status":"FAIL","Title":"Privileged container"}]}'
        # A writable root filesystem (KSV-0014) in any manifest, and a chart's
        # dependency with an advisory (no fix) in any Chart.lock (looper#190).
        for f in \$(cd "\$tree" && grep -rl --include='*.yaml' 'readOnlyRootFilesystem: false' . | sed 's:^\./::' | LC_ALL=C sort); do
          jq -cn --arg t "\$f" '{Target: \$t, Class: "config", Type: "kubernetes",
            Misconfigurations: [{ID: "KSV-0014", Severity: "HIGH", Status: "FAIL", Title: "Root file system is not read-only"}]}'
        done
        for f in \$(cd "\$tree" && find . -name Chart.lock | sed 's:^\./::' | LC_ALL=C sort); do
          jq -cn --arg t "\$f" '{Target: \$t, Class: "lang-pkgs", Type: "helm",
            Vulnerabilities: [{VulnerabilityID: "CVE-2026-50001", PkgName: "redis", InstalledVersion: "17.0.0", Severity: "MEDIUM", Title: "a planted chart advisory"}]}'
        done
        # No non-root USER (DS-0002), as Trivy 0.76 reports it, in a Dockerfile
        # that says it is planted and has no USER (looper#225).
        for f in \$(cd "\$tree" && grep -rlx --include=Dockerfile --include='*.Dockerfile' '# planted: DS-0002 (no USER)' . | sed 's:^\./::' | LC_ALL=C sort); do
          grep -qi '^USER ' "\$tree/\$f" && continue
          jq -cn --arg t "\$f" '{Target: \$t, Class: "config", Type: "dockerfile", MisconfSummary: {Successes: 25, Failures: 1},
            Misconfigurations: [{Type: "Dockerfile Security Check", ID: "DS-0002", Title: "Image user should not be '"'"'root'"'"'",
              Message: "Specify at least 1 USER command in Dockerfile with non-root user as argument", Namespace: "builtin.dockerfile.DS002",
              Resolution: "Add '"'"'USER <non root user name>'"'"' line to the Dockerfile", Severity: "HIGH",
              PrimaryURL: "https://avd.aquasec.com/misconfig/ds-0002", Status: "FAIL", CauseMetadata: {Provider: "Dockerfile", Service: "general"}}]}'
        done; } | jq -s '{Results: .}' > "\$out" ;;
  # A Dockerfile's base image: a Debian package with a fixed version (krb5, as cloud#97's).
  image) jq -n --arg ref "\$tree" '{Results: [{Target: (\$ref + " (debian 12.11)"), Class: "os-pkgs", Type: "debian",
      Vulnerabilities: [{VulnerabilityID: "CVE-2026-40001", PkgName: "libkrb5-3", InstalledVersion: "1.20.1-2+deb12u3",
        FixedVersion: "1.20.1-2+deb12u4", Severity: "HIGH", Title: "krb5: a planted advisory"}]}]}' > "\$out" ;;
  # The release jars (looper#147): jackson-databind 2.9.8, shaded in a jar, has its CVE at the jar's path.
  rootfs) echo "trivy \$* (\$(cd "\$tree" && find . -type f | sed 's:^\./::' | LC_ALL=C sort | paste -sd ' ' -))" >> "$TMP/trivy.log"
    for j in \$(cd "\$tree" && grep -rla --include='*.jar' 'artifactId=jackson-databind' . | sed 's:^\./::' | LC_ALL=C sort); do
      grep -aq 'version=2.9.8' "\$tree/\$j" || continue
      jq -cn --arg p "\$j" '{VulnerabilityID: "$JAR_CVE", PkgName: "com.fasterxml.jackson.core:jackson-databind", PkgPath: \$p, InstalledVersion: "2.9.8",
        FixedVersion: "2.12.6.1, 2.13.2.1", Severity: "HIGH", Title: "jackson-databind: denial of service via a large depth of nested objects"}'
    done | jq -s '{Results: (if length > 0 then [{Target: "Java", Class: "lang-pkgs", Type: "jar", Vulnerabilities: .}] else [] end)}' > "\$out" ;;
  *) echo "trivy stub: \$*" >&2; exit 1 ;;
esac
EOF
cat > "$SB/codeql" <<EOF
#!/usr/bin/env bash
$(opt --output)
echo "codeql \$*" >> "$TMP/codeql.log"
case "\$1 \$2" in
  "database create") mkdir -p "\$3" ;;
  "database analyze") if [[ -f "$TMP/codeql.sarif" ]]; then cp "$TMP/codeql.sarif" "\$out"; exit; fi
    echo '{"version":"2.1.0","runs":[{"tool":{"driver":{"name":"CodeQL","rules":[{"id":"go/log-injection","properties":{"security-severity":"3.1"}}]}},"results":[{"ruleId":"go/log-injection","level":"error","message":{"text":"log entry from user input"},"locations":[{"physicalLocation":{"artifactLocation":{"uri":"main.go"},"region":{"startLine":5}}}]}]}]}' > "\$out" ;;
esac
EOF
cp "$TMP/bin/syft" "$SB/syft"
chmod +x "$SB/"*
# cargo-deny and cargo, stubs with the real scanners too (a build's clean
# environment has no rustup toolchain): cargo-deny starts with cargo
# metadata, which fails as cargo's does when a path dependency's manifest is
# not there, then reports what the real one does for the rustix 1.1.4 the
# manifest's Cargo.lock locks. CARGO_DENY_FAIL=1: it fails on any manifest.
RB="$TMP/scanbin-rust"; mkdir -p "$RB"
cat > "$RB/cargo-deny" <<EOF
#!/usr/bin/env bash
[[ "\$1" == --version ]] && { echo "cargo-deny 0.20.2"; exit; }
$(opt --manifest-path)
m="\$out"; d="\$(dirname "\$m")"; echo "\$m" >> "$TMP/cargo-deny.log"; cp "\$m" "$TMP/cargo-deny-\$(wc -l < "$TMP/cargo-deny.log").toml"
missing() { echo "{\"fields\":{\"level\":\"ERROR\",\"message\":\"\\\`cargo metadata\\\` exited with an error:     Updating crates.io index\\nerror: no matching package named \\\`\$1\\\` found\\nlocation searched: \$2\\nrequired by package \\\`demo v1.0.0 (\$d)\\\`\\n\"},\"type\":\"log\"}" >&2; exit 1; }
[[ -z "\${CARGO_DENY_FAIL:-}" ]] || missing grpcserver "\$d/target/generated-sources/model/chassis/grpcserver"
while read -r p; do
  [[ -f "\$d/\$p/Cargo.toml" ]] || missing "\$(basename "\$p")" "\$d/\$p"
done < <(sed -nE 's/.*\{.*path = "([^"]+)".*/\1/p' "\$m")
if grep -A1 '^name = "rustix"' "\$d/Cargo.lock" | grep -q '^version = "1.1.4"'; then
  echo '{"fields":{"advisory":{"aliases":["GHSA-jh2m-fhpj-3vr7"],"cvss":null,"id":"RUSTSEC-2026-0486","title":"xattr functions mark unwritten bytes as initialized when given a zero-length buffer"},"code":"unsound","graphs":[{"Krate":{"name":"rustix","version":"1.1.4"}}],"message":"xattr functions mark unwritten bytes as initialized when given a zero-length buffer","notes":["ID: RUSTSEC-2026-0486","Solution: Upgrade to >=1.1.6 (try \`cargo update -p rustix\`)"],"severity":"error"},"type":"diagnostic"}' >&2
fi
# The license check of a crate without one (the lock-only manifest's own).
crate="\$(sed -n 's/^name = "\\(.*\\)"\$/\\1/p' "\$m" | head -1)"
grep -q '^license' "\$m" || echo "{\"fields\":{\"code\":\"unlicensed\",\"graphs\":[{\"Krate\":{\"name\":\"\$crate\",\"version\":\"1.0.0\"}}],\"message\":\"unlicensed\",\"severity\":\"error\"},\"type\":\"diagnostic\"}" >&2
echo '{"fields":{"advisories":{"errors":1,"helps":0,"notes":0,"warnings":0}},"type":"summary"}' >&2
exit 1
EOF
cat > "$RB/cargo" <<'EOF'
#!/usr/bin/env bash
[[ "$1 $2" == "clippy --version" ]] && { echo "clippy 0.1.99"; exit; }
[[ "$1" == clippy ]] && exit 0
echo "cargo stub: $*" >&2; exit 1
EOF
chmod +x "$RB/"*

NAME=""
fail() { echo "FAIL $NAME: $*" >&2; for f in "$TMP/err" "$TMP/api.log" "$TMP/docker.log" "$TMP/buildctl.log"; do [[ -f "$f" ]] && cat "$f" >&2; done; exit 1; }
pass() { echo "ok $NAME"; }
n=0
# The directory a build runs in is a checkout whose own config sends GitHub
# another credential, as actions/checkout leaves one (looper#58): looper-build
# must not read it, whichever directory it is started in.
cwd="$TMP/checkout"; git init -q "$cwd"
git -C "$cwd" config http.https://github.com/.extraheader "AUTHORIZATION: basic $(printf x-access-token:ghs_checkout | base64)"
# looper-build, as a build job runs it: a clean environment (no looper's
# credentials) with the app's variables, a copy of its key file, the inputs.
build() { # [VAR=value...] -- args
  local e=(); while [[ "$1" != -- ]]; do e+=("$1"); shift; done; shift
  n=$((n + 1)); OUT="$TMP/out-$n"; KEY="$TMP/key-$n.pem"; mkdir -p "$OUT" "$TMP/home"
  cp "$TMP/app.pem" "$KEY"
  : > "$TMP/api.log"; : > "$TMP/docker.log"; : > "$TMP/buildctl.log"; : > "$TMP/gcloud.log"; : > "$TMP/syft.log"; : > "$SRV/log"
  (cd "$cwd" && env -i PATH="$TMP/bin:$PATH" HOME="$TMP/home" TMPDIR="$TMP" \
    HTTPS_PROXY="http://127.0.0.1:$PORT" GIT_SSL_CAINFO="$SRV/cert.pem" \
    GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t \
    TACPLUS_READER_APP_ID="$APP_ID" TACPLUS_READER_INSTALLATION_ID="$INSTALLATION" TACPLUS_READER_APP_KEY="$KEY" \
    CI_JOB_TOKEN=glcbt-stub CI_PIPELINE_URL=https://gitlab.com/tacplus-dev/build/-/pipelines/1 \
    BUILD_REPO=demo BUILD_OUT="$OUT" BUILD_REGISTRY=us-docker.pkg.dev/tags-example/tacplus "${e[@]}" "${CMD:-$ROOT/looper-build}" "$@")
}
verdict_is() { # expected (a prefix)
  [[ -f "$OUT/build-verdict" ]] || fail "no build-verdict"
  [[ "$(cat "$OUT/build-verdict")" == "$1"* ]] || fail "verdict '$(cat "$OUT/build-verdict")', expected '$1...'"
}

# --- plan ---------------------------------------------------------------------
NAME="plan: the gates job runs in the pinned image, on the build runner"
build BUILD_SHA="${SHA[pass]}" -- plan 2>"$TMP/err" || fail "plan failed"
y="$OUT/build-gates.yml"
grep -qxF "  image: \"us-docker.pkg.dev/tags-example/tacplus/build:2.6.1@$DIGEST_A\"" "$y" || fail "not the pinned image: $(cat "$y" | head -8)"
grep -qxF "  tags: [arm64, build]" "$y" || fail "not on the build runner"
grep -qxF "    BUILD_SHA: \"${SHA[pass]}\"" "$y" || fail "not the commit"
# Its own timeout, a report job's longest (looper#140): not the project's default.
sed -n '/^gates:$/,/^security-demo:$/p' "$y" > "$TMP/gates.yml"
grep -qxF '  timeout: 11h' "$TMP/gates.yml" || fail "the gates job sets no 11h timeout: $(head -8 "$TMP/gates.yml")"
# A job whose runner is lost (a spot VM preempted) runs again (looper#148), and
# one whose image could not be pulled or whose runner GitLab's API failed
# (looper#173): the parent's default retry does not reach its child pipeline's
# jobs. Not on its own timeout: the gates' 11h is their own.
grep -A3 -xF 'default:' "$y" | paste -sd'|' - | grep -qxF 'default:|  retry:|    max: 2|    when: [runner_system_failure, scheduler_failure, unknown_failure, runner_external_dependency_failure, api_failure]' ||
  fail "the child pipeline's jobs are not retried when their runner is lost: $(head -12 "$y")"
# The build pipeline's own jobs (ci/build.gitlab-ci.yml), pods on the spot pool (looper#84): retried the GitLab
# way on a preemption, runner_system_failure and stuck_or_timeout_failure, twice, on the build runner's tags;
# and on an image not pulled, runner_external_dependency_failure (tacplus#340's land, looper#173), and api_failure.
grep -A5 -xF 'default:' "$ROOT/ci/build.gitlab-ci.yml" | paste -sd'|' - | grep -qF '|  tags: [arm64, build]|  retry:|    max: 2|    when: [runner_system_failure, stuck_or_timeout_failure, scheduler_failure, unknown_failure, runner_external_dependency_failure, api_failure]' ||
  fail "ci/build.gitlab-ci.yml's default is not the build runner with a spot retry: $(grep -A5 -xF 'default:' "$ROOT/ci/build.gitlab-ci.yml")"
# The build's verdict is the security job's (looper-build scan, looper#237), after the gates, also when they
# fail, as the commit's status linking this (the parent's) pipeline; no job of its own.
sed -n '/^security-demo:$/,/^[^ ]/p' "$y" > "$TMP/security-job.yml"
for l in '  image: "ghcr.io/tacplus-dev/looper:main"' '  needs: [{job: gates, artifacts: true}]' '  when: always' \
         '    BUILD_STATUS_URL: "https://gitlab.com/tacplus-dev/build/-/pipelines/1"' '    BUILD_GATES: ""' '    BUILD_TAG: ""' \
         '    - looper-build scan'; do
  grep -qxF -- "$l" "$TMP/security-job.yml" || fail "the security job lacks '$l': $(cat "$TMP/security-job.yml")"
done
! grep -q 'BUILD_NIGHTLY' "$TMP/security-job.yml" || fail "a build's security job is a nightly's: $(cat "$TMP/security-job.yml")"
for j in gates-failed security-report security-failed; do
  ! grep -q "^$j:" "$y" || fail "the child pipeline still has $j: $(grep -n '^[a-z]' "$y")"
done
grep -qxF 'token {"permissions":{"contents":"read","metadata":"read"},"repositories":["demo"]}' "$TMP/api.log" ||
  fail "the plan's token is not contents read-only on the repository: $(cat "$TMP/api.log")"
[[ ! -e "$OUT/plan-src" ]] || fail "the plan left its checkout behind"
pass

NAME="plan: a missing pin is a fail verdict, not a guess"
if build BUILD_SHA="${SHA[nopin]}" -- plan 2>"$TMP/err"; then fail "planned without a pin"; fi
verdict_is "fail: no pin: demo has no tacplus.lock"
[[ ! -e "$OUT/build-gates.yml" ]] || fail "wrote a gates pipeline"
pass

NAME="plan: a pin by tag, not digest, fails"
if build BUILD_SHA="${SHA[tagpin]}" -- plan 2>"$TMP/err"; then fail "planned with a tag"; fi
verdict_is "fail: tacplus.lock: build_image: 'us-docker.pkg.dev/tags-example/tacplus/build:2.6' must name the image by digest"
pass

NAME="plan: an image of another line than the pin fails"
if build BUILD_SHA="${SHA[otherline]}" -- plan 2>"$TMP/err"; then fail "planned"; fi
verdict_is "fail: tacplus.lock: build_image"
grep -q "not of the pin's line 2.6" "$OUT/build-verdict" || fail "$(cat "$OUT/build-verdict")"
pass

NAME="plan: a repository that is no tacplus project pins its build image in build.lock (looper#71)"
build BUILD_SHA="${SHA[mapped]}" BUILD_GATES=docs BUILD_BASE="${SHA[pass]}" -- plan 2>"$TMP/err" || fail "plan failed: $(cat "$TMP/err")"
y="$OUT/build-gates.yml"
grep -qxF "  image: \"ghcr.io/tacplus-dev/looper:main@$DIGEST_A\"" "$y" || fail "not build.lock's image: $(head -8 "$y")"
grep -qxF '    BUILD_GATES: "docs"' "$y" && grep -qxF "    BUILD_BASE: \"${SHA[pass]}\"" "$y" || fail "the gate set is not the gates job's: $(head -16 "$y")"
if build BUILD_SHA="${SHA[blocktag]}" -- plan 2>"$TMP/err"; then fail "planned with a tag"; fi
verdict_is "fail: build.lock: build_image: 'ghcr.io/tacplus-dev/looper:main' must name the image by digest"
pass

# looper#290: tacplus's images set (docker build, docker run) failed in a build
# job, which had no container runtime ("failed to connect to the docker API").
NAME="plan: a gate set with docker: true gets a docker:dind service, on BUILD_DIND_TAGS; one without, none"
gates_job() { sed -n '/^gates:$/,/^  script:$/p' "$OUT/build-gates.yml"; }
for r in "" true; do
  build BUILD_SHA="${SHA[mapped]}" BUILD_GATES=docs+images BUILD_BASE="${SHA[pass]}" BUILD_REPORT="$r" BUILD_REPORT_TAGS="arm64, build-report" \
    BUILD_DIND_TAGS="arm64, build-dind" -- plan 2>"$TMP/err" || fail "plan failed: $(cat "$TMP/err")"
  g="$(gates_job)"
  grep -qxF "  tags: [arm64, build-dind]" <<<"$g" || fail "report '$r': the gates are not on BUILD_DIND_TAGS: $g"
  grep -A3 -xF "  services:" <<<"$g" | paste -sd'|' - |
    grep -qxF '  services:|    - name: "docker:29.10.1-dind@sha256:fbbc96e0af32cdc190aff92ba97a1281a115351a723afe21af78879cc55126b0"|      alias: docker|      command: ["--host=tcp://127.0.0.1:2375", "--tls=false"]' ||
    fail "report '$r': no docker:dind service by digest, on the pod's loopback alone: $g"
  for v in 'BUILD_GATES_DOCKER: "true"' 'DOCKER_HOST: "tcp://127.0.0.1:2375"' 'DOCKER_TLS_CERTDIR: ""'; do
    grep -qxF "    $v" <<<"$g" || fail "report '$r': the gates job has no $v: $g"
  done
  grep -qF "plan: the gates docs+images need a container runtime (gates.yaml: images, docker: true): a docker:dind service (docker:29.10.1-dind@sha256:" "$TMP/err" ||
    fail "the plan does not say so: $(cat "$TMP/err")"
  sed -n '/^security-demo:$/,/^  script:$/p' "$OUT/build-gates.yml" | grep -qE 'services:|build-dind|DOCKER_HOST' && fail "the security job got the runtime"
done
build BUILD_SHA="${SHA[mapped]}" BUILD_GATES=docs BUILD_BASE="${SHA[pass]}" BUILD_DIND_TAGS="arm64, build-dind" -- plan 2>"$TMP/err" || fail "plan failed: $(cat "$TMP/err")"
g="$(gates_job)"
grep -qxF "  tags: [arm64, build]" <<<"$g" || fail "docs alone is not on the build runner: $g"
grep -qE '^  services:|DOCKER_HOST|BUILD_GATES_DOCKER: "true"' <<<"$g" && fail "docs alone got a runtime: $g"
! grep -q "container runtime" "$TMP/err" || fail "the plan says docs needs a runtime: $(cat "$TMP/err")"
# No gates.yaml (just gates): none.
build BUILD_SHA="${SHA[pass]}" BUILD_DIND_TAGS="arm64, build-dind" -- plan 2>"$TMP/err" || fail "plan failed: $(cat "$TMP/err")"
gates_job | grep -qE '^  services:|DOCKER_HOST' && fail "a commit with no gates.yaml got a runtime"
# The service's image by digest, or no plan.
if build BUILD_SHA="${SHA[mapped]}" BUILD_GATES=images BUILD_DIND_IMAGE=docker:dind -- plan 2>"$TMP/err"; then fail "planned a dind by tag"; fi
verdict_is "fail: BUILD_DIND_IMAGE 'docker:dind' must name the image by digest"
pass

NAME="gates: a set with docker: true waits for its dockerd, and is red without one"
build BUILD_SHA="${SHA[mapped]}" BUILD_GATES=images BUILD_GATES_DOCKER=true DOCKER_HOST=tcp://127.0.0.1:2375 -- gates 2>"$TMP/err" ||
  fail "gates failed: $(cat "$TMP/err")"
verdict_is pass
grep -qxF "images ran DOCKER_HOST=tcp://127.0.0.1:2375" "$OUT/gates.log" || fail "$(cat "$OUT/gates.log")"
grep -qF "gates: their container runtime answers (the docker:dind service, DOCKER_HOST tcp://127.0.0.1:2375)" "$TMP/err" || fail "$(cat "$TMP/err")"
touch "$TMP/no-dockerd"
if build BUILD_SHA="${SHA[mapped]}" BUILD_GATES=images BUILD_GATES_DOCKER=true BUILD_DIND_WAIT=2 DOCKER_HOST=tcp://127.0.0.1:2375 -- gates 2>"$TMP/err"; then
  rm -f "$TMP/no-dockerd"; fail "gates passed with no dockerd"
fi
rm -f "$TMP/no-dockerd"
verdict_is "fail: its container runtime (the docker:dind service, DOCKER_HOST tcp://127.0.0.1:2375) did not answer within 2s"
[[ ! -s "$OUT/gates.log" ]] || fail "gates ran with no dockerd: $(cat "$OUT/gates.log")"
if build BUILD_SHA="${SHA[mapped]}" BUILD_GATES_DOCKER=yes -- gates 2>"$TMP/err"; then fail "passed"; fi
verdict_is "fail: BUILD_GATES_DOCKER 'yes' is not true or false"
pass

NAME="plan: a gate set or base that is not one is refused"
if build BUILD_SHA="${SHA[mapped]}" BUILD_GATES='docs;rm' -- plan 2>"$TMP/err"; then fail "planned"; fi
verdict_is "fail: BUILD_GATES 'docs;rm' is not a gate set"
if build BUILD_SHA="${SHA[mapped]}" BUILD_BASE=main -- plan 2>"$TMP/err"; then fail "planned"; fi
verdict_is "fail: BUILD_BASE 'main' is not a full commit hash"
pass

NAME="the looper repository's own pin: build.lock names the looper image by digest (looper#71)"
pin="$(cd "$TMP" && BUILD_OUT="$TMP/own-pin" BUILD_REPO=looper BUILD_SHA="$(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo HEAD)" \
         bash -c 'mkdir -p "$BUILD_OUT"; source "$1"; read_pin "$2"' _ "$ROOT/looper-build" "$ROOT" 2>"$TMP/err")" ||
  fail "$(cat "$TMP/own-pin/build-verdict" 2>/dev/null) $(cat "$TMP/err")"
[[ "$pin" =~ ^ghcr\.io/tacplus-dev/looper(:[A-Za-z0-9_.-]+)?@sha256:[0-9a-f]{64}$ ]] || fail "build.lock pins '$pin', not the looper image by digest"
[[ ! -e "$ROOT/tacplus.lock" ]] || fail "the looper repository has a tacplus.lock: it is no tacplus project, its pin is build.lock"
pass

NAME="a pin following tacplus main: tacplus: main with commit: <40 hex> and the image by digest, of no line (tacplus#1154)"
mkdir -p "$TMP/mainpin"
printf 'tacplus: main\ncommit: %s\nbuild_image: ghcr.io/tacplus-dev/tacplus/build:20261207-5728ae2@%s\n' "$(printf 'a%.0s' {1..40})" "$DIGEST_A" > "$TMP/mainpin/tacplus.lock"
pin="$(cd "$TMP" && BUILD_OUT="$TMP/mainpin-out" BUILD_REPO=demo BUILD_SHA="${SHA[pass]}" \
         bash -c 'mkdir -p "$BUILD_OUT"; source "$1"; read_pin "$2"; echo "commit=$(pin_commit "$2")"' _ "$ROOT/looper-build" "$TMP/mainpin" 2>"$TMP/err")" ||
  fail "$(cat "$TMP/mainpin-out/build-verdict" 2>/dev/null) $(cat "$TMP/err")"
[[ "$pin" == "ghcr.io/tacplus-dev/tacplus/build:20261207-5728ae2@$DIGEST_A
commit=$(printf 'a%.0s' {1..40})" ]] || fail "read_pin/pin_commit printed '$pin'"
# A release-line image under a main pin is of no line to check: it passes too.
printf 'tacplus: main\ncommit: %s\nbuild_image: us-docker.pkg.dev/tags-example/tacplus/build:2.5.3@%s\n' "$(printf 'a%.0s' {1..40})" "$DIGEST_A" > "$TMP/mainpin/tacplus.lock"
(cd "$TMP" && BUILD_OUT="$TMP/mainpin-out" BUILD_REPO=demo BUILD_SHA="${SHA[pass]}" \
   bash -c 'mkdir -p "$BUILD_OUT"; source "$1"; read_pin "$2" >/dev/null' _ "$ROOT/looper-build" "$TMP/mainpin" 2>"$TMP/err") ||
  fail "a main pin with a release-line image was refused: $(cat "$TMP/mainpin-out/build-verdict" 2>/dev/null)"
# Without commit: refused, naming what is missing.
printf 'tacplus: main\nbuild_image: ghcr.io/tacplus-dev/tacplus/build:20261207-5728ae2@%s\n' "$DIGEST_A" > "$TMP/mainpin/tacplus.lock"
if (cd "$TMP" && BUILD_OUT="$TMP/mainpin-out" BUILD_REPO=demo BUILD_SHA="${SHA[pass]}" \
      bash -c 'mkdir -p "$BUILD_OUT"; source "$1"; read_pin "$2"' _ "$ROOT/looper-build" "$TMP/mainpin" >/dev/null 2>"$TMP/err"); then
  fail "a main pin without commit: was accepted"
fi
grep -q "tacplus: main needs commit: <40 hex>" "$TMP/mainpin-out/build-verdict" || fail "$(cat "$TMP/mainpin-out/build-verdict")"
# A main pin by tag, not digest: refused as any pin.
printf 'tacplus: main\ncommit: %s\nbuild_image: ghcr.io/tacplus-dev/tacplus/build:latest\n' "$(printf 'a%.0s' {1..40})" > "$TMP/mainpin/tacplus.lock"
if (cd "$TMP" && BUILD_OUT="$TMP/mainpin-out" BUILD_REPO=demo BUILD_SHA="${SHA[pass]}" \
      bash -c 'mkdir -p "$BUILD_OUT"; source "$1"; read_pin "$2"' _ "$ROOT/looper-build" "$TMP/mainpin" >/dev/null 2>"$TMP/err"); then
  fail "a main pin by tag was accepted"
fi
grep -q "must name the image by digest" "$TMP/mainpin-out/build-verdict" || fail "$(cat "$TMP/mainpin-out/build-verdict")"
pass

NAME="plan: a commit that is not there fails"
if build BUILD_SHA="$(printf '1%.0s' {1..40})" -- plan 2>"$TMP/err"; then fail "planned"; fi
verdict_is "fail: tacplus-dev/demo has no commit"
pass

NAME="plan: inputs that are not a repository and a full hash are refused"
if build BUILD_REPO=../x BUILD_SHA="${SHA[pass]}" -- plan 2>"$TMP/err"; then fail "planned"; fi
verdict_is "fail: BUILD_REPO '../x'"
if build BUILD_SHA="${SHA[pass]:0:12}" -- plan 2>"$TMP/err"; then fail "planned"; fi
verdict_is "fail: BUILD_SHA"
pass

NAME="a job that holds a write credential refuses to run, and asks GitHub for nothing"
for c in GH_TOKEN=ghp_x GITHUB_TOKEN=x GITLAB_TOKEN=x CLAUDE_CODE_OAUTH_TOKEN=x GHCR_PUSH_TOKEN=x SOME_VAR=glpat-x OTHER=github_pat_x GCP_ID_TOKEN=x; do
  for cmd in plan gates verify "status success"; do
    # shellcheck disable=SC2086
    if build BUILD_SHA="${SHA[pass]}" "$c" -- $cmd 2>"$TMP/err"; then fail "$cmd ran with $c"; fi
    verdict_is "fail: this job holds a write credential (${c%%=*})"
    [[ ! -s "$TMP/api.log" ]] || fail "$cmd asked GitHub with $c: $(cat "$TMP/api.log")"
  done
done
pass

NAME="the child pipeline's script is this script, and runs the gates"
build BUILD_SHA="${SHA[pass]}" -- plan 2>"$TMP/err" || fail "plan failed"
child="$TMP/child"; mkdir -p "$child"
# The job's script block, as GitLab hands it to the shell.
sed -n '/^    - |$/,/^  artifacts:$/p' "$OUT/build-gates.yml" | sed '1d;$d' | sed 's/^      //' > "$TMP/child.sh"
cp "$TMP/app.pem" "$TMP/child-key.pem"
env -i PATH="$TMP/bin:$PATH" HOME="$TMP/home" TMPDIR="$TMP" HTTPS_PROXY="http://127.0.0.1:$PORT" GIT_SSL_CAINFO="$SRV/cert.pem" \
  TACPLUS_READER_APP_ID="$APP_ID" TACPLUS_READER_INSTALLATION_ID="$INSTALLATION" TACPLUS_READER_APP_KEY="$TMP/child-key.pem" \
  CI_PROJECT_DIR="$child" BUILD_OUT="$child" BUILD_REPO=demo BUILD_SHA="${SHA[pass]}" \
  bash -e "$TMP/child.sh" 2>"$TMP/err" || fail "the child job failed"
cmp -s "$child/looper-build" "$ROOT/looper-build" || fail "the embedded script differs from looper-build"
[[ "$(cat "$child/build-verdict")" == pass ]] || fail "child verdict $(cat "$child/build-verdict")"
pass

# --- gates ----------------------------------------------------------------------
NAME="gates: the same commit twice gives the same verdict (pass)"
build BUILD_SHA="${SHA[pass]}" -- gates 2>"$TMP/err" || fail "gates failed"
verdict_is pass; v1="$(cat "$OUT/build-verdict")"; log1="$OUT/gates.log"
build BUILD_SHA="${SHA[pass]}" -- gates 2>"$TMP/err" || fail "gates failed the second time"
[[ "$(cat "$OUT/build-verdict")" == "$v1" ]] || fail "second verdict $(cat "$OUT/build-verdict")"
cmp -s "$log1" "$OUT/gates.log" || fail "the gates' output differs"
grep -q "gates ok" "$OUT/gates.log" || fail "just gates did not run: $(cat "$OUT/gates.log")"
pass

NAME="gates: the repository's code sees no job token and no app key, and the key file is gone"
grep -qF "job-token=none key=none app=none" "$OUT/gates.log" || fail "$(cat "$OUT/gates.log")"
[[ ! -e "$KEY" ]] || fail "the app's key file is still there"
grep -qxF 'token {"permissions":{"contents":"read","metadata":"read"}}' "$TMP/api.log" || fail "$(cat "$TMP/api.log")"
pass

NAME="gates: the repository's code never sees fleet-seatrials' trigger token, even with its environment's scope lost (looper#262)"
build BUILD_SHA="${SHA[pass]}" BUILD_SEATRIALS_TRIGGER_TOKEN=glptt-stub -- gates 2>"$TMP/err" || fail "gates failed: $(cat "$TMP/err")"
grep -qF "job-token=none key=none app=none trigger=none" "$OUT/gates.log" || fail "$(cat "$OUT/gates.log")"
pass

NAME="gates: the same commit twice gives the same verdict (fail)"
if build BUILD_SHA="${SHA[fail]}" -- gates 2>"$TMP/err"; then fail "a failing gate passed"; fi
verdict_is "fail: just gates exited 3"; v1="$(cat "$OUT/build-verdict")"
if build BUILD_SHA="${SHA[fail]}" -- gates 2>"$TMP/err"; then fail "a failing gate passed"; fi
[[ "$(cat "$OUT/build-verdict")" == "$v1" ]] || fail "second verdict $(cat "$OUT/build-verdict")"
pass

NAME="gates: a red gate's verdict ends with the log's last lines, which a report can read (looper#144)"
verdict_is "fail: just gates exited 3: a gate fails; error: "
[[ "$(wc -l < "$OUT/build-verdict")" == 1 ]] || fail "not one line: $(cat "$OUT/build-verdict")"
pass

# A looper VM's local build (looper#238): the gates of a checkout on disk, in
# the image looper-vm started; no fetch, no token, the same checks and verdict.
local_wt() { rm -rf "$TMP/local-$1"; git -C "$work" worktree add -q --detach "$TMP/local-$1" "${SHA[$1]}"; } # commit
NAME="gates-local: a checkout on disk, its gates and verdict, nothing fetched"
local_wt pass; local_wt fail; local_wt dirty
build BUILD_SHA="${SHA[pass]}" BUILD_SRC="$TMP/local-pass" -- gates-local 2>"$TMP/err" || fail "gates-local failed: $(cat "$TMP/err")"
verdict_is pass
grep -q "gates ok" "$OUT/gates.log" || fail "just gates did not run: $(cat "$OUT/gates.log")"
[[ ! -s "$TMP/api.log" && ! -s "$SRV/log" ]] || fail "it reached GitHub: $(cat "$TMP/api.log" "$SRV/log")"
if build BUILD_SHA="${SHA[fail]}" BUILD_SRC="$TMP/local-fail" -- gates-local 2>"$TMP/err"; then fail "a failing gate passed"; fi
verdict_is "fail: just gates exited 3"
if build BUILD_SHA="${SHA[dirty]}" BUILD_SRC="$TMP/local-dirty" -- gates-local 2>"$TMP/err"; then fail "passed"; fi
verdict_is "fail: the build changed tracked files:  M data.txt"
if build BUILD_SHA="${SHA[fail]}" BUILD_SRC="$TMP/local-pass" -- gates-local 2>"$TMP/err"; then fail "another commit's checkout passed"; fi
verdict_is "fail: the build moved HEAD off ${SHA[fail]}"
if build BUILD_SHA="${SHA[pass]}" BUILD_SRC="$TMP/nowhere" -- gates-local 2>"$TMP/err"; then fail "no checkout passed"; fi
verdict_is "fail: BUILD_SRC '$TMP/nowhere' is not a checkout"
# A tacplus project's: the image looper-vm started (BUILD_IMAGE) must be the one tacplus.lock pins.
if build BUILD_SHA="${SHA[pass]}" BUILD_SRC="$TMP/local-pass" BUILD_IMAGE=ghcr.io/x/other@$DIGEST_A -- gates-local 2>"$TMP/err"; then fail "another image passed"; fi
verdict_is "fail: the job runs in ghcr.io/x/other@$DIGEST_A, not the build image tacplus.lock pins"
git -C "$work" worktree remove -f "$TMP/local-pass"; git -C "$work" worktree remove -f "$TMP/local-fail"; git -C "$work" worktree remove -f "$TMP/local-dirty"
pass

NAME="gates: a change to a tracked file fails the build"
if build BUILD_SHA="${SHA[dirty]}" -- gates 2>"$TMP/err"; then fail "passed"; fi
verdict_is "fail: the build changed tracked files:  M data.txt"
pass

NAME="gates: a build that pushes cannot: GitHub refuses the credential"
if build BUILD_SHA="${SHA[push]}" -- gates 2>"$TMP/err"; then fail "passed"; fi
verdict_is "fail: just gates exited"
grep -q "^github.com x-access-token:$READ_TOKEN push refused$" "$SRV/log" || fail "no refused push: $(cat "$SRV/log")"
[[ -z "$(git -C "$SRV/repos/github.com/tacplus-dev/demo.git" for-each-ref refs/heads/evil)" ]] || fail "the push landed"
pass

NAME="gates: a source credential that can push is refused before any gate runs"
echo "$WRITE_TOKEN" > "$TMP/token"
if build BUILD_SHA="${SHA[pass]}" -- gates 2>"$TMP/err"; then fail "ran with a credential that can push"; fi
echo "$READ_TOKEN" > "$TMP/token"
verdict_is "fail: the source credential can push to tacplus-dev/demo"
[[ ! -s "$OUT/gates.log" ]] || fail "the gates ran: $(cat "$OUT/gates.log")"
[[ -z "$(git -C "$SRV/repos/github.com/tacplus-dev/demo.git" for-each-ref refs/heads/looper-build-push-probe)" ]] ||
  fail "the probe pushed"
pass

NAME="gates: no gates recipe fails"
if build BUILD_SHA="${SHA[nogates]}" -- gates 2>"$TMP/err"; then fail "passed"; fi
verdict_is "fail: no gates: demo's justfile has no \`gates\` recipe"
pass

# Gate sets (looper#71): a build runs the set the manager's diff calls for,
# from the commit's own gates.yaml, with LOOPER_GATES_BASE its base.
NAME="gates: the gate set asked for, from the commit's gates.yaml, on its base"
build BUILD_SHA="${SHA[mapped]}" BUILD_GATES=docs BUILD_BASE="${SHA[pass]}" -- gates 2>"$TMP/err" || fail "gates failed: $(cat "$TMP/err")"
verdict_is pass
grep -qxF "docs ran base=${SHA[pass]}" "$OUT/gates.log" || fail "$(cat "$OUT/gates.log")"
! grep -q "full ran" "$OUT/gates.log" || fail "ran full too"
pass

NAME="gates: no set asked for in a repository with a gates.yaml runs its full, without just"
build BUILD_SHA="${SHA[mapped]}" -- gates 2>"$TMP/err" || fail "gates failed: $(cat "$TMP/err")"
verdict_is pass
grep -qxF "full ran base=none" "$OUT/gates.log" || fail "$(cat "$OUT/gates.log")"
pass

NAME="gates: a red set fails the build; sets run in turn; an unknown set fails"
if build BUILD_SHA="${SHA[mapped]}" BUILD_GATES=full+red -- gates 2>"$TMP/err"; then fail "red passed"; fi
verdict_is "fail: the gates full+red (gates.yaml) exited 4"
grep -q "full ran" "$OUT/gates.log" && grep -q "red ran" "$OUT/gates.log" || fail "$(cat "$OUT/gates.log")"
if build BUILD_SHA="${SHA[mapped]}" BUILD_GATES=nosuch -- gates 2>"$TMP/err"; then fail "passed"; fi
verdict_is "fail: gates.yaml has no gate set nosuch"
if build BUILD_SHA="${SHA[pass]}" BUILD_GATES=docs -- gates 2>"$TMP/err"; then fail "passed"; fi
verdict_is "fail: no gates.yaml: demo maps no gate set docs"
pass

# A build nobody waits for any more (looper#130): past the requester's wait,
# counted from the pipeline's creation, the gates job runs no gates.
ago() { date -u -d "@$(( $(date +%s) - $1 ))" +%Y-%m-%dT%H:%M:%SZ; } # seconds
NAME="gates: a pipeline older than its requester's wait exits at once, abandoned"
if build BUILD_SHA="${SHA[pass]}" BUILD_WAIT=10800 CI_PIPELINE_CREATED_AT="$(ago 10900)" -- gates 2>"$TMP/err"; then fail "built"; fi
verdict_is "fail: abandoned: no verdict wanted after 3h"
[[ ! -e "$OUT/gates.log" && ! -e "$OUT/src" ]] || fail "the gates ran: $(cat "$OUT/gates.log" 2>/dev/null)"
[[ ! -s "$TMP/api.log" && ! -s "$SRV/log" ]] || fail "it asked GitHub: $(cat "$TMP/api.log" "$SRV/log")"
if build BUILD_SHA="${SHA[pass]}" BUILD_WAIT=600 CI_PIPELINE_CREATED_AT="$(ago 700)" -- gates 2>"$TMP/err"; then fail "built"; fi
verdict_is "fail: abandoned: no verdict wanted after 10m"
pass

NAME="gates: a fresh pipeline builds; one with no wait, or no creation time, is never abandoned"
build BUILD_SHA="${SHA[pass]}" BUILD_WAIT=10800 CI_PIPELINE_CREATED_AT="$(ago 60)" -- gates 2>"$TMP/err" || fail "gates failed: $(cat "$TMP/err")"
verdict_is pass; grep -q "gates ok" "$OUT/gates.log" || fail "the gates did not run"
build BUILD_SHA="${SHA[pass]}" CI_PIPELINE_CREATED_AT="$(ago 999999)" -- gates 2>"$TMP/err" || fail "gates failed: $(cat "$TMP/err")"
verdict_is pass
build BUILD_SHA="${SHA[pass]}" BUILD_WAIT=10800 -- gates 2>"$TMP/err" || fail "gates failed: $(cat "$TMP/err")"
verdict_is pass
if build BUILD_SHA="${SHA[pass]}" BUILD_WAIT=3h -- gates 2>"$TMP/err"; then fail "built"; fi
verdict_is "fail: BUILD_WAIT '3h' is not a number of seconds"
pass

# A gate that hangs (looper#195: a report build's job sat 1h52m with no output
# after its test gate, holding a build slot until the hub cancelled it): gates
# that print nothing for BUILD_GATES_IDLE seconds are stopped, the whole of
# their process group, and the verdict says so.
NAME="gates: gates silent for BUILD_GATES_IDLE are stopped, with a verdict; gates that keep printing are not"
start=$SECONDS
if build BUILD_SHA="${SHA[hang]}" BUILD_GATES_IDLE=3 -- gates 2>"$TMP/err"; then fail "a hung gate passed"; fi
(( SECONDS - start < 30 )) || fail "a hung gate ran $(( SECONDS - start ))s"
verdict_is "fail: the gates printed nothing for 3s: stopped (BUILD_GATES_IDLE): echo \"a gate starts\"; sleep 60; echo \"never printed\"; a gate starts"
grep -qx "a gate starts" "$OUT/gates.log" && ! grep -qx "never printed" "$OUT/gates.log" || fail "$(cat "$OUT/gates.log")"
# The hung gate's own sleep, by its directory, the checkout: not any `sleep 60`
# of this user (looper-token's refresh sleeps 60 on the project machine).
src=$(readlink -f "$OUT/src")
for p in $(pgrep -u "$(id -u)" -x sleep); do
  [[ "$(readlink "/proc/$p/cwd" 2>/dev/null)" != "$src" ]] || fail "the hung gate's sleep still runs: $(ps -o pid=,args= -p "$p")"
done
build BUILD_SHA="${SHA[chatty]}" BUILD_GATES_IDLE=3 -- gates 2>"$TMP/err" || fail "gates failed: $(cat "$TMP/err")"
verdict_is pass; grep -q "still going 5" "$OUT/gates.log" || fail "$(cat "$OUT/gates.log")"
if build BUILD_SHA="${SHA[fail]}" BUILD_GATES_IDLE=3 -- gates 2>"$TMP/err"; then fail "red passed"; fi
verdict_is "fail: just gates exited 3"
if build BUILD_SHA="${SHA[pass]}" BUILD_GATES_IDLE=1h -- gates 2>"$TMP/err"; then fail "built"; fi
verdict_is "fail: BUILD_GATES_IDLE '1h' is not a number of seconds (1 or more)"
pass

# A build past its ceiling (looper#198: tacplus's batch build ran 2h22m, its
# gates hung, until the hub cancelled it; the trigger token cannot cancel
# one): gates still running BUILD_WAIT seconds after they started, the wait
# its requester gave up at, are stopped, printing or not, with a verdict.
NAME="gates: gates still running after their requester's wait are stopped, with a verdict; a nightly's never"
start=$SECONDS
if build BUILD_SHA="${SHA[chatty]}" BUILD_WAIT=2 -- gates 2>"$TMP/err"; then fail "gates past their wait passed"; fi
(( SECONDS - start < 30 )) || fail "the gates ran $(( SECONDS - start ))s"
grep -q "^fail: the gates ran past their requester's wait of 2s: stopped (BUILD_WAIT): still going [0-9]" "$OUT/build-verdict" || fail "verdict: $(cat "$OUT/build-verdict")"
grep -qx "still going 1" "$OUT/gates.log" && ! grep -qx "still going 5" "$OUT/gates.log" || fail "$(cat "$OUT/gates.log")"
build BUILD_SHA="${SHA[chatty]}" BUILD_WAIT=10800 -- gates 2>"$TMP/err" || fail "gates failed: $(cat "$TMP/err")"
verdict_is pass
build BUILD_SHA="${SHA[chatty]}" BUILD_WAIT= -- gates 2>"$TMP/err" || fail "gates with no wait failed: $(cat "$TMP/err")"
verdict_is pass
pass

# A land's build moves main; a report's only tells its run early (looper#195:
# tacplus's 18-land batch build waited 11 min behind six report builds holding
# every build slot ~55 min each). A report's gates job holds a resource group,
# report-slot-<its pipeline's id mod BUILD_REPORT_SLOTS>, so at most that many
# report gates run at once and the rest of the pool is the lands'; a land's
# build (no report input) holds none.
NAME="plan: a report's gates job holds one of BUILD_REPORT_SLOTS resource groups; a land's none (looper#195)"
rg_of() { sed -n "/^$1:\$/,/^[^ ]/p" "$OUT/build-gates.yml" | sed -n 's/^  resource_group: //p'; } # job
build BUILD_SHA="${SHA[pass]}" BUILD_REPORT=true CI_PIPELINE_ID=3086905974 -- plan 2>"$TMP/err" || fail "plan failed: $(cat "$OUT/build-verdict" "$TMP/err" 2>/dev/null)"
[[ "$(rg_of gates)" == report-slot-2 ]] || fail "a report's gates not in slot 2 of 4 (the default): '$(rg_of gates)'"
grep -q "plan: a report's build: its gates in report-slot-2, 4 report builds at a time" "$TMP/err" || fail "the plan does not say its slot: $(cat "$TMP/err")"
"$ROOT/looper-ci-lint" "$OUT/build-gates.yml" > "$TMP/lint" 2>&1 || fail "the report's pipeline is not valid GitLab CI: $(cat "$TMP/lint")"
for j in security-demo; do [[ -z "$(rg_of "$j")" ]] || fail "$j holds a slot: '$(rg_of "$j")'"; done
build BUILD_SHA="${SHA[pass]}" BUILD_REPORT=true BUILD_REPORT_SLOTS=5 CI_PIPELINE_ID=3086905974 -- plan 2>"$TMP/err" || fail "plan failed: $(cat "$TMP/err")"
[[ "$(rg_of gates)" == report-slot-4 ]] || fail "a report's gates not in slot 4 of 5: '$(rg_of gates)'"
build BUILD_SHA="${SHA[pass]}" BUILD_REPORT=true -- plan 2>"$TMP/err" || fail "plan failed: $(cat "$TMP/err")"
[[ "$(rg_of gates)" == report-slot-0 ]] || fail "a report's gates with no pipeline id not in slot 0: '$(rg_of gates)'"
for r in "" false; do
  build BUILD_SHA="${SHA[pass]}" BUILD_REPORT="$r" CI_PIPELINE_ID=3086905974 -- plan 2>"$TMP/err" || fail "plan failed: $(cat "$TMP/err")"
  ! grep -q '^  resource_group:' "$OUT/build-gates.yml" || fail "a land's build (report '$r') holds a slot: $(grep -n resource_group "$OUT/build-gates.yml")"
done
for s in 0 x -1 101; do
  if build BUILD_SHA="${SHA[pass]}" BUILD_REPORT=true BUILD_REPORT_SLOTS="$s" -- plan 2>"$TMP/err"; then fail "planned $s report builds at a time"; fi
  verdict_is "fail: BUILD_REPORT_SLOTS '$s' is not a number of report builds at a time (1 to 100)"
done
if build BUILD_SHA="${SHA[pass]}" BUILD_REPORT=yes -- plan 2>"$TMP/err"; then fail "planned"; fi
verdict_is "fail: BUILD_REPORT 'yes' is not true or false"
if build BUILD_SHA="${SHA[release]}" BUILD_TAG=v1.2.3 CI_COMMIT_TAG=demo/v1.2.3 BUILD_REPORT=true -- plan 2>"$TMP/err"; then fail "planned"; fi
verdict_is "fail: a report's build is not a release, a nightly or a verify run"
if build BUILD_SHA= BUILD_NIGHTLY=true BUILD_REPORT=true -- plan 2>"$TMP/err"; then fail "planned"; fi
verdict_is "fail: a report's build is not a release, a nightly or a verify run"
pass

# A report's builds fill no build pool (looper#209: on 2026-11-21 tacplus's
# 24-land batch got no pod for 15 min, the spot pool's 2 nodes held by report
# builds' gates, each a whole node): their slots stay below BUILD_POOL_NODES,
# at least one, and their jobs run on BUILD_REPORT_TAGS, a runner whose pods a
# land's build may preempt; a land's build's on the build runner's.
NAME="plan: a report's slots below the pool's nodes, its jobs on BUILD_REPORT_TAGS; a land's on the build runner's (looper#209)"
tags_of() { sed -n "/^$1:\$/,/^[^ ]/p" "$OUT/build-gates.yml" | sed -n 's/^  tags: //p'; } # job
build BUILD_SHA="${SHA[pass]}" BUILD_REPORT=true BUILD_POOL_NODES=2 CI_PIPELINE_ID=3086905975 -- plan 2>"$TMP/err" || fail "plan failed: $(cat "$OUT/build-verdict" "$TMP/err" 2>/dev/null)"
[[ "$(rg_of gates)" == report-slot-0 ]] || fail "a report's gates with 2 nodes not in the one slot: '$(rg_of gates)'"
grep -qF "plan: a report's build: its gates in report-slot-0, 1 report builds at a time (BUILD_REPORT_SLOTS 4, held below the build pool's 2 nodes, BUILD_POOL_NODES: a node is left to a land's build)" "$TMP/err" ||
  fail "the plan does not say its bound: $(cat "$TMP/err")"
build BUILD_SHA="${SHA[pass]}" BUILD_REPORT=true BUILD_POOL_NODES=4 CI_PIPELINE_ID=3086905975 -- plan 2>"$TMP/err" || fail "plan failed: $(cat "$TMP/err")"
[[ "$(rg_of gates)" == report-slot-1 ]] || fail "a report's gates with 4 nodes not in slot 1 of 3: '$(rg_of gates)'"
build BUILD_SHA="${SHA[pass]}" BUILD_REPORT=true BUILD_POOL_NODES=1 CI_PIPELINE_ID=3086905975 -- plan 2>"$TMP/err" || fail "plan failed: $(cat "$TMP/err")"
[[ "$(rg_of gates)" == report-slot-0 ]] || fail "a report's gates with 1 node not in the one slot: '$(rg_of gates)'"
build BUILD_SHA="${SHA[pass]}" BUILD_REPORT=true BUILD_POOL_NODES=9 CI_PIPELINE_ID=3086905975 -- plan 2>"$TMP/err" || fail "plan failed: $(cat "$TMP/err")"
[[ "$(rg_of gates)" == report-slot-3 ]] || fail "a report's gates with 9 nodes not in slot 3 of 4: '$(rg_of gates)'"
! grep -q "held below" "$TMP/err" || fail "the plan says a bound it did not apply: $(cat "$TMP/err")"
for s in 0 x -1 1000; do
  if build BUILD_SHA="${SHA[pass]}" BUILD_REPORT=true BUILD_POOL_NODES="$s" -- plan 2>"$TMP/err"; then fail "planned with $s pool nodes"; fi
  verdict_is "fail: BUILD_POOL_NODES '$s' is not a number of build pool nodes (1 to 999)"
done
build BUILD_SHA="${SHA[pass]}" BUILD_REPORT=true BUILD_REPORT_TAGS="arm64, build-report" -- plan 2>"$TMP/err" || fail "plan failed: $(cat "$TMP/err")"
for j in gates security-demo; do
  [[ "$(tags_of "$j")" == "[arm64, build-report]" ]] || fail "a report's $j not on BUILD_REPORT_TAGS: '$(tags_of "$j")'"
done
grep -q "its jobs on arm64, build-report" "$TMP/err" || fail "the plan does not say its tags: $(cat "$TMP/err")"
"$ROOT/looper-ci-lint" "$OUT/build-gates.yml" > "$TMP/lint" 2>&1 || fail "the report's pipeline is not valid GitLab CI: $(cat "$TMP/lint")"
build BUILD_SHA="${SHA[pass]}" BUILD_REPORT=true -- plan 2>"$TMP/err" || fail "plan failed: $(cat "$TMP/err")"
[[ "$(tags_of gates)" == "[arm64, build]" ]] || fail "a report's gates with no BUILD_REPORT_TAGS not on the build runner's: '$(tags_of gates)'"
# A repository's nightly is no land's build either: its gates hold a report slot, its jobs on BUILD_NIGHTLY_TAGS.
build BUILD_SHA= BUILD_NIGHTLY=true BUILD_POOL_NODES=2 BUILD_NIGHTLY_TAGS="arm64, build-nightly" BUILD_REPORT_TAGS="arm64, build-report" CI_PIPELINE_ID=3086905975 -- plan 2>"$TMP/err" ||
  fail "nightly plan failed: $(cat "$OUT/build-verdict" "$TMP/err" 2>/dev/null)"
[[ "$(rg_of gates)" == report-slot-0 ]] || fail "a nightly's gates not in the one report slot: '$(rg_of gates)'"
[[ "$(tags_of gates)" == "[arm64, build-nightly]" ]] || fail "a nightly's gates not on BUILD_NIGHTLY_TAGS: '$(tags_of gates)'"
grep -q "plan: a nightly: its gates in report-slot-0, 1 report builds at a time" "$TMP/err" || fail "the nightly's plan does not say its slot: $(cat "$TMP/err")"
if build BUILD_SHA= BUILD_NIGHTLY=true BUILD_POOL_NODES=0 -- plan 2>"$TMP/err"; then fail "planned a nightly with 0 pool nodes"; fi
verdict_is "fail: BUILD_POOL_NODES '0' is not a number of build pool nodes (1 to 999)"
for r in "" false; do
  build BUILD_SHA="${SHA[pass]}" BUILD_REPORT="$r" BUILD_REPORT_TAGS="arm64, build-report" BUILD_POOL_NODES=x -- plan 2>"$TMP/err" || fail "plan failed: $(cat "$TMP/err")"
  for j in gates security-demo; do
    [[ "$(tags_of "$j")" == "[arm64, build]" ]] || fail "a land's $j (report '$r') not on the build runner's: '$(tags_of "$j")'"
  done
done
pass

NAME="ci/build.gitlab-ci.yml: the report input, passed to the plan, and four report builds at a time (looper#195)"
c="$ROOT/ci/build.gitlab-ci.yml"
sed -n '/^spec:$/,/^---$/p' "$c" | grep -A3 '^    report:$' | grep -qxF '      type: boolean' || fail "no boolean input report: $(sed -n '/^spec:$/,/^---$/p' "$c")"
grep -qxF '  BUILD_REPORT: "$[[ inputs.report ]]"' "$c" || fail "the plan does not get the report input"
[[ "$(sed -n 's/^  BUILD_REPORT_SLOTS: "\(.*\)"$/\1/p' "$c")" == 4 ]] || fail "BUILD_REPORT_SLOTS is not 4"
# Below the spot pool's 2 nodes, the report builds' jobs on the build runner's tags until the cluster's report entry (looper#209).
[[ "$(sed -n 's/^  BUILD_POOL_NODES: "\(.*\)"$/\1/p' "$c")" == 2 ]] || fail "BUILD_POOL_NODES is not 2"
[[ "$(sed -n 's/^  BUILD_REPORT_TAGS: "\(.*\)"$/\1/p' "$c")" == "arm64, build" ]] || fail "BUILD_REPORT_TAGS is not the build runner's"
# The nightly's jobs on the cluster's nightly entry, registered by tacplus-dev/cloud#116 (looper#220).
[[ "$(sed -n 's/^  BUILD_NIGHTLY_TAGS: "\(.*\)"$/\1/p' "$c")" == "arm64, build-nightly" ]] || fail "BUILD_NIGHTLY_TAGS is not the nightly entry's"
pass

# The light jobs, looper-build alone in the looper image, on the light runner (looper#224, tacplus-dev/cloud#100):
# never behind the build runner's slots. No other job is: gates is a trigger, the rest keep default's build runner.
NAME="ci/build.gitlab-ci.yml: pending, plan, report-pass and report-fail on arm64, build-light, and no other job"
c="$ROOT/ci/build.gitlab-ci.yml"
for j in pending plan report-pass report-fail; do
  [[ "$(sed -n "/^$j:\$/,/^[^ ]/p" "$c" | sed -n 's/^  tags: //p')" == "[arm64, build-light]" ]] ||
    fail "$j is not on arm64, build-light: $(sed -n "/^$j:\$/,/^[^ ]/p" "$c")"
done
[[ "$(grep -c '^ *tags: .*build-light' "$c")" == 4 ]] || fail "build-light is not the four light jobs' alone: $(grep -n '^ *tags: .*build-light' "$c")"
pass

# Fewer jobs a build (looper#237): GitLab's free plan counts every job of the alive pipelines, bridges and the
# child's too, against ~500. With BUILD_CHILD_VERDICT "true" (the CI file's, with its image pin that has scan) an
# ordinary build (no release, nightly or verify run) is at most 4: plan and the gates trigger here, gates and
# security-<repo> in the child; a release's report-pass and report-fail are its alone. Unset, the parent is as it
# was (the old image's child sets no success), and the new child works under it.
# The rules: if: of a CI file as GitLab evaluates them (looper#279; its lib/gitlab/ci/pipeline/expression): && and
# || are Ruby's, so "" is true to them, and `$V && x` with $V empty is x; only the whole expression's value is
# checked for presence (nil, false and "" do not hold). Every variable starts as the CI file has it, each input's
# default in its $[[ inputs.x ]]; the VAR=value given override them. Reads "label<TAB>if" lines and prints the
# label of each that holds, or "error: ..." for an expression it cannot read. A CI file whose rule reads $V for "$V
# is not empty" refused every manager's build (looper#279): this, not a reading of $V as -n, is what a test holds.
GL_RULES="$(cat <<'EOF'
import re, sys
text = open(sys.argv[1]).read()
inputs, cur = {}, None
for line in text.split("\n---\n")[0].splitlines():
    m = re.match(r"^    ([a-z_]+):$", line)
    if m: cur = m.group(1); inputs[cur] = ""; continue
    m = re.match(r"^      default: (.*)$", line)
    if m and cur: inputs[cur] = m.group(1).strip().strip('"')
v, top = {}, None
for line in text.split("\n---\n", 1)[1].splitlines():
    m = re.match(r"^([A-Za-z.][^:]*):", line)
    if m: top = m.group(1); continue
    m = re.match(r'^  ([A-Z_][A-Z0-9_]*): "(.*)"$', line)
    if top == "variables" and m:
        v[m.group(1)] = re.sub(r"\$\[\[ inputs\.([a-z_]+) \]\]", lambda x: inputs[x.group(1)], m.group(2))
for a in sys.argv[2:]:
    k, _, val = a.partition("="); v[k] = val
TOK = re.compile(r'\s*(?:(\$\w+)|"([^"]*)"|\'([^\']*)\'|/((?:\\.|[^/])*)/|(==|!=|=~|!~|&&|\|\||\(|\)))')
def lex(s):
    out, i = [], 0
    while i < len(s.rstrip()):
        m = TOK.match(s, i)
        if not m: raise ValueError(f"cannot read at {s[i:]!r}")
        if m.group(1): out.append(("var", m.group(1)[1:]))
        elif m.group(2) is not None or m.group(3) is not None: out.append(("str", m.group(2) if m.group(2) is not None else m.group(3)))
        elif m.group(4) is not None: out.append(("re", m.group(4)))
        else: out.append(("op", m.group(5)))
        i = m.end()
    return out
def truthy(x): return x is not None and x is not False  # Ruby's
def parse(t):
    def expr(p):  # || binds looser than &&
        l, p = conj(p)
        while p < len(t) and t[p] == ("op", "||"):
            r, p = conj(p + 1); l = ("||", l, r)
        return l, p
    def conj(p):
        l, p = cmp(p)
        while p < len(t) and t[p] == ("op", "&&"):
            r, p = cmp(p + 1); l = ("&&", l, r)
        return l, p
    def cmp(p):
        l, p = atom(p)
        if p < len(t) and t[p][0] == "op" and t[p][1] in ("==", "!=", "=~", "!~"):
            r, q = atom(p + 1); return (t[p][1], l, r), q
        return l, p
    def atom(p):
        if t[p] == ("op", "("):
            e, p = expr(p + 1)
            if t[p] != ("op", ")"): raise ValueError("no )")
            return e, p + 1
        if t[p][0] in ("var", "str", "re"): return t[p], p + 1
        raise ValueError(f"unexpected {t[p]}")
    e, p = expr(0)
    if p != len(t): raise ValueError("trailing tokens")
    return e
def ev(e):
    k = e[0]
    if k == "var": return v.get(e[1])
    if k in ("str", "re"): return e[1]
    if k == "&&": l = ev(e[1]); return ev(e[2]) if truthy(l) else l
    if k == "||": l = ev(e[1]); return l if truthy(l) else ev(e[2])
    l, r = ev(e[1]), ev(e[2])
    if k == "==": return l == r
    if k == "!=": return l != r
    hit = re.search(r, "" if l is None else l) is not None
    return hit if k == "=~" else not hit
for line in sys.stdin:
    label, _, cond = line.rstrip("\n").partition("\t")
    try: x = ev(parse(lex(cond)))
    except (ValueError, IndexError) as err: print(f"error: {cond}: {err}"); continue
    if truthy(x) and x != "": print(label)
EOF
)"
gl_rules() { # file inputs(VAR=value...)
  python3 -I -c "$GL_RULES" "$@"
}
# Whether a rules: if: holds for a build of these inputs, as GitLab reads it (gl_rules).
rule_holds() { # if inputs(VAR=value...)
  local r
  r="$(printf 'holds\t%s\n' "$1" | gl_rules "$c" "${@:2}")"
  [[ "$r" != error:* ]] || fail "a rule this test cannot read: $r"
  [[ "$r" == holds ]]
}
# The CI file's jobs a build of these inputs creates: a job (no hidden one) with no rules, or one of whose rules
# (its own, or .build-run's it extends) holds.
parent_jobs() { # inputs(VAR=value...)
  local j body ifs r
  for j in $(sed -n '/^---$/,$p' "$c" | sed -n 's/^\([a-z][A-Za-z0-9_-]*\):$/\1/p' | grep -vxE 'workflow|variables|default'); do
    body="$(sed -n "/^$j:\$/,/^[^ ]/p" "$c")"
    ! grep -qxF '  extends: .build-run' <<<"$body" || body+=$'\n'"$(sed -n '/^\.build-run:$/,/^[^ ]/p' "$c")"
    ifs="$(sed -n 's/^    - if: //p' <<<"$body")"
    if [[ -z "$ifs" ]]; then echo "$j"; continue; fi
    r="$(sed "s/^/$j\t/" <<<"$ifs" | gl_rules "$c" "$@")"
    [[ "$r" != *error:* ]] || fail "a rule of $j this test cannot read: $r"
    [[ -z "$r" ]] || echo "$j"
  done
}
# The pipeline GitLab creates for a call (looper#279): its workflow's rules in order, the first that holds decides;
# when: never, or none holding, is no pipeline ("refused", GitLab's 400 "The pipeline did not run"); else the
# pipeline's name, the rule's BUILD_PIPELINE_NAME with the call's inputs.
workflow_of() { # inputs(VAR=value...)
  local w cond lines=() r i body name
  w="$(sed -n '/^workflow:$/,/^[^ w]/p' "$c")"
  while IFS= read -r cond; do lines+=("$cond"); done < <(sed -n 's/^    - if: //p' <<<"$w")
  r="$(for i in "${!lines[@]}"; do printf '%s\t%s\n' "$i" "${lines[$i]}"; done | gl_rules "$c" "$@")"
  [[ "$r" != *error:* ]] || fail "a workflow rule this test cannot read: $r"
  [[ -n "$r" ]] || { echo refused; return; }
  i="$(head -1 <<<"$r")"
  # The rule's own lines: up to the next "- if:".
  body="$(awk -v n="$i" '/^    - if: /{k++} k==n+1' <<<"$w")"
  if grep -qxF '      when: never' <<<"$body"; then echo refused; return; fi
  name="$(sed -n 's/^        BUILD_PIPELINE_NAME: "\(.*\)"$/\1/p' <<<"$body")"
  local -A in=(); local a
  for a in "$@"; do in[${a%%=*}]="${a#*=}"; done
  while [[ "$name" =~ \$\[\[\ inputs\.([a-z_]+)\ \]\] ]]; do
    a="BUILD_${BASH_REMATCH[1]^^}"; name="${name/"${BASH_REMATCH[0]}"/${in[$a]-}}"
  done
  echo "${name:-unnamed}"
}
NAME="an ordinary build is at most 4 jobs, parent and child, with BUILD_CHILD_VERDICT; a release's verdict waits for its publish (looper#237)"
c="$ROOT/ci/build.gitlab-ci.yml"
grep -qxF '  BUILD_CHILD_VERDICT: "true"' "$c" ||
  fail "BUILD_CHILD_VERDICT is not declared \"true\": $(grep -n BUILD_CHILD_VERDICT "$c")"
BUILD_IN=(BUILD_REPO=demo BUILD_SHA="${SHA[pass]}" BUILD_TAG= BUILD_SMOKE=false BUILD_RUNNER_IMAGE=false BUILD_NIGHTLY=false BUILD_VERIFY=false)
for cv in "" false; do
  [[ "$(parent_jobs "${BUILD_IN[@]}" BUILD_CHILD_VERDICT="$cv" | paste -sd' ')" == "pending plan gates report-pass report-fail" ]] ||
    fail "the parent with BUILD_CHILD_VERDICT '$cv' is not as it was: '$(parent_jobs "${BUILD_IN[@]}" BUILD_CHILD_VERDICT="$cv" | paste -sd' ')'"
  [[ "$(parent_jobs "${BUILD_IN[@]}" BUILD_CHILD_VERDICT="$cv" BUILD_NIGHTLY=true | paste -sd' ')" == "plan gates" ]] ||
    fail "a nightly's parent jobs: '$(parent_jobs "${BUILD_IN[@]}" BUILD_CHILD_VERDICT="$cv" BUILD_NIGHTLY=true | paste -sd' ')'"
done
BUILD_IN+=(BUILD_CHILD_VERDICT=true)
parent="$(parent_jobs "${BUILD_IN[@]}" | paste -sd' ')"
[[ "$parent" == "plan gates" ]] || fail "an ordinary build's parent jobs: '$parent'"
[[ "$(parent_jobs "${BUILD_IN[@]}" BUILD_TAG=v1.2.3 | paste -sd' ')" == "plan gates report-pass report-fail" ]] ||
  fail "a release's parent jobs: '$(parent_jobs "${BUILD_IN[@]}" BUILD_TAG=v1.2.3 | paste -sd' ')'"
[[ "$(parent_jobs "${BUILD_IN[@]}" BUILD_SMOKE=true BUILD_REPO= BUILD_SHA= | paste -sd' ')" == "macos-smoke" ]] ||
  fail "the smoke's jobs: '$(parent_jobs "${BUILD_IN[@]}" BUILD_SMOKE=true BUILD_REPO= BUILD_SHA= | paste -sd' ')'"
for r in false true; do
  build BUILD_SHA="${SHA[pass]}" BUILD_REPORT="$r" BUILD_GATES=docs -- plan 2>"$TMP/err" || fail "plan failed: $(cat "$TMP/err")"
  child="$(sed -n 's/^\([a-z][A-Za-z0-9_-]*\):$/\1/p' "$OUT/build-gates.yml" | grep -vxF default | paste -sd' ')"
  [[ "$child" == "gates security-demo" ]] || fail "an ordinary build's child jobs (report $r): '$child'"
  read -ra all <<<"$parent $child"
  (( ${#all[@]} <= 4 )) || fail "an ordinary build is ${#all[@]} jobs: ${all[*]}"
done
pass

# Each caller's real call against the workflow's rules, as GitLab reads them (looper#279: b40b42b's copy refused
# every manager's build, its release rule's `$BUILD_RELEASE && (...)` holding with release empty). The calls are
# repo-looper's start_build (a manager's land: gates and wait, a base; a report's, a pre-land gate's and a red
# round's add report), looper-dispatch's mr_status (the hub's gate of a merge request, with its base), the
# schedules (a nightly of one repository and the fan-out, a verify, the branches' release), the API's (a build main
# now, a tag's release on the project's tag) and the web's (the smoke, the runner image).
NAME="ci/build.gitlab-ci.yml: each caller's call starts its pipeline, and every call the workflow refuses is refused (looper#279)"
c="$ROOT/ci/build.gitlab-ci.yml"
s="${SHA[pass]}"; b="${SHA[release]}"
TRIG=(CI_PIPELINE_SOURCE=trigger CI_COMMIT_REF_NAME=main BUILD_REPO=demo BUILD_SHA="$s")
calls=(
  "build demo $s  full|${TRIG[*]} BUILD_GATES=full BUILD_WAIT=5400"
  "build demo $s  docs+build|${TRIG[*]} BUILD_GATES=docs+build BUILD_BASE=$b BUILD_WAIT=5400"
  "build demo $s  full|${TRIG[*]} BUILD_GATES=full BUILD_BASE=$b BUILD_WAIT=5400 BUILD_REPORT=true"
  "merge request demo $s docs|${TRIG[*]} BUILD_GATES=docs BUILD_BASE=$b BUILD_CONTEXT=looper/gates"
  "build demo $s v1.2.3 |CI_PIPELINE_SOURCE=api CI_COMMIT_REF_NAME=demo/v1.2.3 BUILD_REPO=demo BUILD_SHA=$s BUILD_TAG=v1.2.3"
  "nightly demo |CI_PIPELINE_SOURCE=schedule CI_COMMIT_REF_NAME=main BUILD_REPO=demo BUILD_NIGHTLY=true"
  "nightly|CI_PIPELINE_SOURCE=schedule CI_COMMIT_REF_NAME=main BUILD_NIGHTLY=true"
  "verify demo |CI_PIPELINE_SOURCE=schedule CI_COMMIT_REF_NAME=main BUILD_REPO=demo BUILD_VERIFY=true"
  "release demo main|CI_PIPELINE_SOURCE=api CI_COMMIT_REF_NAME=main BUILD_REPO=demo BUILD_RELEASE=main"
  "release demo release/1.2|CI_PIPELINE_SOURCE=api CI_COMMIT_REF_NAME=main BUILD_REPO=demo BUILD_RELEASE=release/1.2"
  "release  branches|CI_PIPELINE_SOURCE=schedule CI_COMMIT_REF_NAME=main BUILD_RELEASE=branches"
  "release  main|CI_PIPELINE_SOURCE=schedule CI_COMMIT_REF_NAME=main BUILD_RELEASE=main"
  "macos smoke|CI_PIPELINE_SOURCE=web CI_COMMIT_REF_NAME=main BUILD_SMOKE=true"
  "runner image|CI_PIPELINE_SOURCE=schedule CI_COMMIT_REF_NAME=main BUILD_RUNNER_IMAGE=true"
  "refused|CI_PIPELINE_SOURCE=push CI_COMMIT_REF_NAME=main"
  "refused|${TRIG[*]} BUILD_RELEASE=main"
  "refused|CI_PIPELINE_SOURCE=api CI_COMMIT_REF_NAME=main BUILD_REPO=demo BUILD_RELEASE=main BUILD_TAG=v1.2.3"
  "refused|CI_PIPELINE_SOURCE=api CI_COMMIT_REF_NAME=main BUILD_REPO=demo BUILD_RELEASE=main BUILD_GATES=full"
  "refused|CI_PIPELINE_SOURCE=api CI_COMMIT_REF_NAME=main BUILD_REPO=demo BUILD_RELEASE=main BUILD_WAIT=60"
  "refused|CI_PIPELINE_SOURCE=api CI_COMMIT_REF_NAME=main BUILD_REPO=demo BUILD_RELEASE=main BUILD_REPORT=true"
  "refused|CI_PIPELINE_SOURCE=api CI_COMMIT_REF_NAME=main BUILD_REPO=demo BUILD_RELEASE=main BUILD_NIGHTLY=true"
  "refused|CI_PIPELINE_SOURCE=api CI_COMMIT_REF_NAME=other BUILD_REPO=demo BUILD_RELEASE=main"
  "refused|CI_PIPELINE_SOURCE=web CI_COMMIT_REF_NAME=main BUILD_SMOKE=true BUILD_TAG=v1.2.3"
  "refused|CI_PIPELINE_SOURCE=schedule CI_COMMIT_REF_NAME=main BUILD_RUNNER_IMAGE=true BUILD_SHA=$s"
  "refused|CI_PIPELINE_SOURCE=schedule CI_COMMIT_REF_NAME=main BUILD_REPO=demo BUILD_NIGHTLY=true BUILD_TAG=v1.2.3"
  "refused|CI_PIPELINE_SOURCE=schedule CI_COMMIT_REF_NAME=main BUILD_REPO=demo BUILD_VERIFY=true BUILD_TAG=v1.2.3"
  "refused|CI_PIPELINE_SOURCE=api CI_COMMIT_REF_NAME=main BUILD_SHA=$s"
  "refused|${TRIG[*]} BUILD_GATES=docs BUILD_BASE=$b BUILD_CONTEXT=looper/gates BUILD_REPORT=true"
  "refused|${TRIG[*]} BUILD_GATES=docs BUILD_CONTEXT=looper/gates"
  "refused|${TRIG[*]} BUILD_GATES=docs BUILD_BASE=$b BUILD_CONTEXT=looper/gates BUILD_TAG=v1.2.3"
  "refused|CI_PIPELINE_SOURCE=schedule CI_COMMIT_REF_NAME=main BUILD_REPO=demo BUILD_NIGHTLY=true BUILD_CONTEXT=looper/gates"
  "refused|CI_PIPELINE_SOURCE=schedule CI_COMMIT_REF_NAME=main BUILD_REPO=demo BUILD_VERIFY=true BUILD_CONTEXT=looper/gates"
  "refused|CI_PIPELINE_SOURCE=api CI_COMMIT_REF_NAME=main BUILD_REPO=demo BUILD_RELEASE=main BUILD_CONTEXT=looper/gates"
  "refused|CI_PIPELINE_SOURCE=web CI_COMMIT_REF_NAME=main BUILD_SMOKE=true BUILD_CONTEXT=looper/gates"
  "refused|CI_PIPELINE_SOURCE=schedule CI_COMMIT_REF_NAME=main BUILD_RUNNER_IMAGE=true BUILD_CONTEXT=looper/gates"
)
for call in "${calls[@]}"; do
  read -ra in <<<"${call#*|}"
  got="$(workflow_of "${in[@]}")"
  [[ "$got" == "${call%%|*}" ]] || fail "the call ${call#*|}: '$got', not '${call%%|*}'"
done
# The context input (looper#285) is the merger's looper/gates or nothing, as GitLab checks it before any job.
sed -n '/^    context:$/,/^    [a-z_]*:$/p' "$c" | grep -qxF "      regex: '^(looper/gates)?\$'" ||
  fail "the context input is not looper/gates or empty: $(sed -n '/^    context:$/,/^    [a-z_]*:$/p' "$c")"
grep -qxF '  BUILD_CONTEXT: "$[[ inputs.context ]]"' "$c" || fail "the plan does not get the context input"
pass

# With BUILD_CHILD_VERDICT the plan job marks the commit pending itself (no pending job), allowed to fail, and a
# failed plan's verdict is its own (no report-fail but a release's); without, it plans alone, as it did: its script,
# as GitLab runs it, with a looper-build that records its calls.
NAME="ci/build.gitlab-ci.yml: with BUILD_CHILD_VERDICT plan sets the pending status, then plans; a failed plan sets the failure (looper#237)"
mkdir -p "$TMP/planbin"
cat > "$TMP/planbin/looper-build" <<EOF
#!/usr/bin/env bash
echo "\$*" >> "$TMP/plan-calls"
[[ "\$*" == "status pending" && -n "\${PENDING_FAILS:-}" ]] && exit 1
[[ "\$1" == plan && -n "\${PLAN_FAILS:-}" ]] && exit 1
exit 0
EOF
chmod +x "$TMP/planbin/looper-build"
sed -n '/^plan:$/,/^[^ ]/p' "$c" | sed -n '/^  script:$/,/^  [a-z]/p' | sed -n 's/^    - //p' > "$TMP/plan-script.sh"
[[ -s "$TMP/plan-script.sh" ]] || fail "no plan script: $(sed -n '/^plan:$/,/^[^ ]/p' "$c")"
plan_job() { : > "$TMP/plan-calls"; env -u BUILD_CHILD_VERDICT PATH="$TMP/planbin:$PATH" "$@" bash -e "$TMP/plan-script.sh" >/dev/null 2>&1; }
plan_job || fail "a plan that passed failed its job: $(cat "$TMP/plan-calls")"
[[ "$(paste -sd'|' "$TMP/plan-calls")" == "plan" ]] || fail "calls with no BUILD_CHILD_VERDICT: $(cat "$TMP/plan-calls")"
if plan_job PLAN_FAILS=1; then fail "a failed plan passed its job"; fi
[[ "$(paste -sd'|' "$TMP/plan-calls")" == "plan" ]] || fail "calls with no BUILD_CHILD_VERDICT: $(cat "$TMP/plan-calls")"
plan_job() { : > "$TMP/plan-calls"; env PATH="$TMP/planbin:$PATH" BUILD_CHILD_VERDICT=true "$@" bash -e "$TMP/plan-script.sh" >/dev/null 2>&1; }
plan_job || fail "a plan that passed failed its job: $(cat "$TMP/plan-calls")"
[[ "$(paste -sd'|' "$TMP/plan-calls")" == "status pending|plan" ]] || fail "calls: $(cat "$TMP/plan-calls")"
plan_job PENDING_FAILS=1 || fail "a pending status GitHub refused failed the plan: $(cat "$TMP/plan-calls")"
[[ "$(paste -sd'|' "$TMP/plan-calls")" == "status pending|plan" ]] || fail "calls: $(cat "$TMP/plan-calls")"
if plan_job PLAN_FAILS=1; then fail "a failed plan passed its job"; fi
[[ "$(paste -sd'|' "$TMP/plan-calls")" == "status pending|plan|status failure" ]] || fail "calls: $(cat "$TMP/plan-calls")"
pass

NAME="plan: the gates job has a build's wait; a nightly's and a release's never"
build BUILD_SHA="${SHA[pass]}" BUILD_WAIT=10800 -- plan 2>"$TMP/err" || fail "plan failed"
grep -qxF '    BUILD_WAIT: "10800"' <(sed -n '/^gates:$/,/^security-demo:$/p' "$OUT/build-gates.yml") || fail "no wait: $(head -16 "$OUT/build-gates.yml")"
build BUILD_SHA="${SHA[release]}" BUILD_TAG=v1.2.3 CI_COMMIT_TAG=demo/v1.2.3 BUILD_WAIT=10800 -- plan 2>"$TMP/err" || fail "release plan failed"
grep -qxF '    BUILD_WAIT: ""' "$OUT/build-gates.yml" || fail "a release has a wait: $(grep BUILD_WAIT "$OUT/build-gates.yml")"
build BUILD_SHA= BUILD_NIGHTLY=true BUILD_WAIT=10800 -- plan 2>"$TMP/err" || fail "nightly plan failed"
grep -qxF '    BUILD_WAIT: ""' "$OUT/build-gates.yml" || fail "a nightly has a wait: $(grep BUILD_WAIT "$OUT/build-gates.yml")"
pass

# The pinned image's own tacplus (looper#137): a tacplus project's gates run
# with TACPLUS_BIN=tacplus, once the job's image is the one tacplus.lock pins.
PINNED="us-docker.pkg.dev/tags-example/tacplus/build:2.6.1@$DIGEST_A"
mkdir -p "$TMP/image-bin"
printf '#!/bin/sh\necho "image tacplus $*"\n' > "$TMP/image-bin/tacplus"; chmod +x "$TMP/image-bin/tacplus"
NAME="gates: a tacplus project's gates run the pinned image's own tacplus, not a wrapper that needs Docker"
build BUILD_SHA="${SHA[tacplus]}" CI_JOB_IMAGE="$PINNED" PATH="$TMP/image-bin:$TMP/bin:$PATH" -- gates 2>"$TMP/err" ||
  fail "gates failed: $(cat "$OUT/build-verdict" "$OUT/gates.log" 2>/dev/null)"
verdict_is pass
grep -qxF "tacplus=tacplus" "$OUT/gates.log" && grep -qxF "image tacplus build --tag latest" "$OUT/gates.log" ||
  fail "not the image's tacplus: $(cat "$OUT/gates.log")"
grep -qxF "generated tacplus=tacplus" "$OUT/gates.log" || fail "just generated ran another tacplus: $(cat "$OUT/gates.log")"
pass

NAME="gates: a job in another image than tacplus.lock pins fails, and runs no gate"
if build BUILD_SHA="${SHA[tacplus]}" CI_JOB_IMAGE="us-docker.pkg.dev/tags-example/tacplus/build:2.6.2@$DIGEST_A" \
     PATH="$TMP/image-bin:$TMP/bin:$PATH" -- gates 2>"$TMP/err"; then fail "passed"; fi
verdict_is "fail: the job runs in us-docker.pkg.dev/tags-example/tacplus/build:2.6.2@$DIGEST_A, not the build image tacplus.lock pins ($PINNED)"
[[ ! -s "$OUT/gates.log" ]] || fail "the gates ran: $(cat "$OUT/gates.log")"
pass

NAME="gates: a pinned image with no tacplus fails, and runs no gate"
# This machine's PATH, with every tool but a tacplus (the looper image has one).
nt="$TMP/no-tacplus"; mkdir -p "$nt"; ntpath="$TMP/bin"
IFS=: read -ra dirs <<< "$PATH"
for d in "${dirs[@]}"; do
  if [[ -x "$d/tacplus" ]]; then
    for f in "$d"/*; do [[ "${f##*/}" == tacplus || -e "$nt/${f##*/}" ]] || ln -s "$f" "$nt/${f##*/}"; done
  else ntpath+=":$d"; fi
done
if build BUILD_SHA="${SHA[tacplus]}" CI_JOB_IMAGE="$PINNED" PATH="$ntpath:$nt" -- gates 2>"$TMP/err"; then fail "passed"; fi
verdict_is "fail: the build image tacplus.lock pins ($PINNED) has no tacplus"
[[ ! -s "$OUT/gates.log" ]] || fail "the gates ran: $(cat "$OUT/gates.log")"
pass

NAME="gates: a repository that is no tacplus project (build.lock) gets no TACPLUS_BIN"
build BUILD_SHA="${SHA[mapped]}" CI_JOB_IMAGE="ghcr.io/tacplus-dev/looper:main@$DIGEST_A" -- gates 2>"$TMP/err" || fail "gates failed: $(cat "$TMP/err")"
verdict_is pass
! grep -q "the image's own tacplus" "$TMP/err" || fail "$(cat "$TMP/err")"
pass

# --- status ---------------------------------------------------------------------
NAME="status: the commit status, with a token that can only write statuses on the repository"
build BUILD_SHA="${SHA[pass]}" -- status pending 2>"$TMP/err" || fail "status failed"
grep -qxF 'token {"permissions":{"statuses":"write","metadata":"read"},"repositories":["demo"]}' "$TMP/api.log" || fail "$(cat "$TMP/api.log")"
line="$(grep '^status ' "$TMP/api.log")"
[[ "$line" == "status Bearer $READ_TOKEN ${SHA[pass]} "* ]] || fail "$line"
body="${line#status Bearer "$READ_TOKEN" "${SHA[pass]}" }"
[[ "$(jq -r '[.state, .context, .description, .target_url] | join("|")' <<<"$body")" == \
   "pending|tacplus-dev/build|building|https://gitlab.com/tacplus-dev/build/-/pipelines/1" ]] || fail "$body"
build BUILD_SHA="${SHA[mapped]}" BUILD_GATES=docs -- status success 2>"$TMP/err" || fail "status failed"
[[ "$(grep '^status ' "$TMP/api.log" | sed 's/^status [^{]*//' | jq -r '.state + "|" + .description')" == "success|pass: gates docs" ]] ||
  fail "a gate set's pass does not name it: $(cat "$TMP/api.log")"
# The status names the build's key (looper#134), the gate set and its base: a
# request for the same key finds it, pending or green, and builds nothing again.
B="$(printf 'b%.0s' {1..40})"
for st in pending:building success:pass; do
  : > "$TMP/api.log"
  build BUILD_SHA="${SHA[mapped]}" BUILD_GATES=docs BUILD_BASE="$B" -- status "${st%%:*}" 2>"$TMP/err" || fail "status failed"
  [[ "$(grep '^status ' "$TMP/api.log" | sed 's/^status [^{]*//' | jq -r '.state + "|" + .description')" == "${st%%:*}|${st#*:}: gates docs on base $B" ]] ||
    fail "the ${st%%:*} status does not name its key: $(cat "$TMP/api.log")"
done
pass

# A merge request's build (looper#285): the kicker's, with the context input, sets looper/gates, the merger's
# status (looper-merger's LOOPER_MERGER_CONTEXT, by this app: LOOPER_MERGER_TRUSTED tacplus-reader[bot]), never
# tacplus-dev/build, which any build sets; its plan forwards it to the security job, which sets the verdict.
NAME="status: a merge request's build sets looper/gates, the merger's context, and its child's verdict does too"
for st in pending:building success:pass "failure:the build failed"; do
  : > "$TMP/api.log"
  build BUILD_SHA="${SHA[mapped]}" BUILD_GATES=docs BUILD_BASE="$B" BUILD_CONTEXT=looper/gates -- status "${st%%:*}" 2>"$TMP/err" ||
    fail "status failed: $(cat "$TMP/err")"
  key=": gates docs on base $B"; [[ "${st%%:*}" != failure ]] || key=""
  [[ "$(grep '^status ' "$TMP/api.log" | sed 's/^status [^{]*//' | jq -r '.state + "|" + .context + "|" + .description')" == \
     "${st%%:*}|looper/gates|${st#*:}$key" ]] || fail "the ${st%%:*} status of a merge request's build: $(cat "$TMP/api.log")"
done
build BUILD_SHA="${SHA[pass]}" BUILD_GATES=docs BUILD_BASE="$B" BUILD_CONTEXT=looper/gates -- plan 2>"$TMP/err" || fail "plan failed: $(cat "$TMP/err")"
job_of() { awk -v j="$1:" '$0 == j { p = 1; next } p && /^[a-z][A-Za-z0-9_-]*:$/ { p = 0 } p' "$OUT/build-gates.yml"; } # job
for j in gates security-demo; do
  job_of "$j" > "$TMP/child-job.yml"
  grep -qxF '    BUILD_CONTEXT: "looper/gates"' "$TMP/child-job.yml" || fail "the child's $j job lacks the context: $(cat "$TMP/child-job.yml")"
done
build BUILD_SHA="${SHA[pass]}" BUILD_GATES=docs BUILD_BASE="$B" -- plan 2>"$TMP/err" || fail "plan failed: $(cat "$TMP/err")"
grep -qxF '    BUILD_CONTEXT: ""' "$OUT/build-gates.yml" || fail "an ordinary build's child has a context: $(grep -n CONTEXT "$OUT/build-gates.yml")"
pass

# No build but a merge request's may set looper/gates (looper#285): a report's --build passes report (looper#195),
# a release, a nightly and a verify run are no merge request's, and a context is the merger's alone. A refused
# one's plan fails and sets no status, the merger's context least of all.
NAME="plan, status: the context input is looper/gates alone, on a merge request's build alone"
for bad in "BUILD_CONTEXT=tacplus-dev/build" "BUILD_CONTEXT=looper/other" "BUILD_CONTEXT=looper/gates BUILD_REPORT=true" \
           "BUILD_CONTEXT=looper/gates BUILD_BASE=" "BUILD_CONTEXT=looper/gates BUILD_TAG=v1.2.3" \
           "BUILD_CONTEXT=looper/gates BUILD_NIGHTLY=true" "BUILD_CONTEXT=looper/gates BUILD_VERIFY=true"; do
  # shellcheck disable=SC2086
  if build BUILD_SHA="${SHA[pass]}" BUILD_GATES=docs BUILD_BASE="$B" $bad -- plan 2>"$TMP/err"; then fail "planned with $bad"; fi
  verdict_is "fail: "
  for cmd in "status success" "status pending" "status failure"; do
    # shellcheck disable=SC2086
    build BUILD_SHA="${SHA[pass]}" BUILD_GATES=docs BUILD_BASE="$B" $bad -- $cmd 2>"$TMP/err" || true
    ! grep -q '^status ' "$TMP/api.log" || fail "$cmd with $bad set a status: $(cat "$TMP/api.log")"
  done
done
if build BUILD_SHA= BUILD_RELEASE=main BUILD_CONTEXT=looper/gates CI_COMMIT_REF_NAME=main -- plan 2>"$TMP/err"; then fail "a release planned with a context"; fi
verdict_is "fail: "
! grep -q '^status ' "$TMP/api.log" || fail "a release with a context set a status: $(cat "$TMP/api.log")"
pass

NAME="status: a failure says why"
OUT="$TMP/out-status"; mkdir -p "$OUT"; : > "$TMP/api.log"
echo "fail: no pin: demo has no tacplus.lock at x" > "$OUT/build-verdict"   # the plan's
env -i PATH="$TMP/bin:$PATH" HOME="$TMP/home" TACPLUS_READER_APP_ID="$APP_ID" TACPLUS_READER_INSTALLATION_ID="$INSTALLATION" \
  TACPLUS_READER_APP_KEY="$TMP/app.pem" BUILD_REPO=demo BUILD_SHA="${SHA[pass]}" BUILD_OUT="$OUT" \
  "$ROOT/looper-build" status failure 2>"$TMP/err" || fail "status failed"
[[ "$(grep '^status ' "$TMP/api.log" | sed 's/^status [^{]*//' | jq -r '.state + "|" + .description')" == \
   "failure|no pin: demo has no tacplus.lock at x" ]] || fail "$(cat "$TMP/api.log")"
pass

NAME="status: a failure with no verdict file (the gates' child pipeline failed) is still reported"
OUT="$TMP/out-status-none"; mkdir -p "$OUT"; : > "$TMP/api.log"
env -i PATH="$TMP/bin:$PATH" HOME="$TMP/home" TACPLUS_READER_APP_ID="$APP_ID" TACPLUS_READER_INSTALLATION_ID="$INSTALLATION" \
  TACPLUS_READER_APP_KEY="$TMP/app.pem" BUILD_REPO=demo BUILD_SHA="${SHA[pass]}" BUILD_OUT="$OUT" \
  "$ROOT/looper-build" status failure 2>"$TMP/err" || fail "status failed: $(cat "$TMP/err")"
[[ "$(grep '^status ' "$TMP/api.log" | sed 's/^status [^{]*//' | jq -r '.state + "|" + .description')" == \
   "failure|the build failed" ]] || fail "$(cat "$TMP/api.log")"
pass

NAME="status: report-fail's own failure (a release's, or an old parent's) does not overwrite the reason the security job set"
OUT="$TMP/out-status-set"; mkdir -p "$OUT"; : > "$TMP/api.log"
jq -n '[{state: "failure", context: "tacplus-dev/build", description: "the gates exited 1", target_url: "https://gitlab.com/tacplus-dev/build/-/pipelines/1"}]' > "$TMP/statuses"
env -i PATH="$TMP/bin:$PATH" HOME="$TMP/home" TACPLUS_READER_APP_ID="$APP_ID" TACPLUS_READER_INSTALLATION_ID="$INSTALLATION" \
  TACPLUS_READER_APP_KEY="$TMP/app.pem" BUILD_REPO=demo BUILD_SHA="${SHA[pass]}" BUILD_OUT="$OUT" \
  CI_PIPELINE_URL=https://gitlab.com/tacplus-dev/build/-/pipelines/1 \
  "$ROOT/looper-build" status failure 2>"$TMP/err" || fail "status failed: $(cat "$TMP/err")"
grep -q '^statuses ' "$TMP/api.log" || fail "the statuses were not read: $(cat "$TMP/api.log")"
! grep -q '^status ' "$TMP/api.log" || fail "overwrote the gates' reason: $(cat "$TMP/api.log")"
grep -q "already" "$TMP/err" || fail "$(cat "$TMP/err")"
rm "$TMP/statuses"
pass

# The plan sets pending on every run (looper#237), a nightly's fan-out with no repository too: no commit's
# verdict but a build's, and nothing asked of GitHub.
NAME="status: a nightly, a verify run, a smoke or a runner image run sets no commit status (looper#237)"
for v in "BUILD_NIGHTLY=true BUILD_REPO=" "BUILD_NIGHTLY=true" "BUILD_VERIFY=true" "BUILD_SMOKE=true BUILD_REPO=" "BUILD_RUNNER_IMAGE=true BUILD_REPO="; do
  for st in pending failure; do
    # shellcheck disable=SC2086
    build BUILD_SHA= $v -- status "$st" 2>"$TMP/err" || fail "status $st with $v failed: $(cat "$TMP/err")"
    [[ ! -s "$TMP/api.log" ]] || fail "status $st with $v asked GitHub: $(cat "$TMP/api.log")"
    grep -q "sets no commit status: $st not set" "$TMP/err" || fail "$(cat "$TMP/err")"
  done
done
pass

NAME="plan: a nightly's security job sets no commit status (looper#144)"
build BUILD_SHA="${SHA[pass]}" BUILD_NIGHTLY=true -- plan 2>"$TMP/err" || fail "nightly plan failed: $(cat "$TMP/err")"
sed -n '/^security-demo:$/,/^[^ ]/p' "$OUT/build-gates.yml" > "$TMP/security-job.yml"
grep -qxF '    BUILD_NIGHTLY: "true"' "$TMP/security-job.yml" && grep -qxF '    - looper-build scan' "$TMP/security-job.yml" ||
  fail "the nightly's security job: $(cat "$TMP/security-job.yml")"
! grep -qE '^(gates-failed|security-failed):' "$OUT/build-gates.yml" || fail "a nightly's checks set a commit status: $(grep -n '^[a-z]' "$OUT/build-gates.yml")"
pass

# The security job (looper-build scan, looper#237): looper-scan run and report (a stub here: the scanners'
# tests are below), then the build's verdict, one job where gates-failed, security-report, security-failed
# and report-pass were: the gates' reason (looper#148), the security checks' (looper#144), or pass.
mkdir -p "$TMP/scanstub"
cat > "$TMP/scanstub/looper-scan" <<EOF
#!/usr/bin/env bash
echo "\$*" >> "$TMP/scan-calls"
case "\$1" in
  # As the real one: the app's key is gone before the repository's code runs, and the status's token is not here.
  run) [[ -z "\${TACPLUS_READER_APP_KEY:-}" ]] || rm -f "\$TACPLUS_READER_APP_KEY"
       [[ -z "\${BUILD_STATUS_TOKEN:-}\${token:-}" ]] || { echo "the scan was given the status token" >&2; exit 9; }
       [[ -z "\${SCAN_VERDICT:-}" ]] || { mkdir -p "\$BUILD_OUT/security"; echo "\$SCAN_VERDICT" > "\$BUILD_OUT/security/verdict"; }
       exit "\${SCAN_RC:-0}" ;;
  report) exit "\${REPORT_RC:-0}" ;;
esac
exit 2
EOF
chmod +x "$TMP/scanstub/looper-scan"
# The security job as the child pipeline runs it, its gates' artifact build-verdict (none: none), the parent's pipeline 1.
scan_job() { # gates-verdict [VAR=value...]
  OUT="$TMP/out-scan"; rm -rf "$OUT"; mkdir -p "$OUT"; : > "$TMP/api.log"; : > "$TMP/scan-calls"
  [[ "$1" == none ]] || echo "$1" > "$OUT/build-verdict"
  scan_rc=0; cp "$TMP/app.pem" "$OUT/app.pem"   # the job's file variable: the scan removes it
  env -i PATH="$TMP/scanstub:$TMP/bin:$PATH" HOME="$TMP/home" TACPLUS_READER_APP_ID="$APP_ID" TACPLUS_READER_INSTALLATION_ID="$INSTALLATION" \
    TACPLUS_READER_APP_KEY="$OUT/app.pem" BUILD_REPO=demo BUILD_SHA="${SHA[pass]}" BUILD_OUT="$OUT" BUILD_SCAN_KIND=build \
    CI_PIPELINE_URL=https://gitlab.com/tacplus-dev/build/-/pipelines/2 BUILD_STATUS_URL=https://gitlab.com/tacplus-dev/build/-/pipelines/1 \
    "${@:2}" "$ROOT/looper-build" scan 2>"$TMP/err" || scan_rc=$?
}
status_is() { # state|description (the one status set, linking the parent's pipeline)
  [[ "$(grep -c '^status ' "$TMP/api.log")" == 1 ]] || fail "not one status: $(cat "$TMP/api.log")"
  [[ "$(grep '^status ' "$TMP/api.log" | sed 's/^status [^{]*//' | jq -r '.state + "|" + .description + "|" + .target_url')" == \
     "$1|https://gitlab.com/tacplus-dev/build/-/pipelines/1" ]] || fail "status: $(cat "$TMP/api.log")"
}
NAME="scan: the security checks, their report, then the build's verdict: pass (looper#237)"
scan_job pass BUILD_GATES=docs
(( scan_rc == 0 )) || fail "a green build's scan exited $scan_rc: $(cat "$TMP/err")"
[[ "$(paste -sd'|' "$TMP/scan-calls")" == "run|report" ]] || fail "looper-scan: $(cat "$TMP/scan-calls")"
status_is "success|pass: gates docs"
# The report's failure fails no build (security-report was allowed to fail).
scan_job pass REPORT_RC=1
(( scan_rc == 0 )) || fail "a failed report failed the build: $(cat "$TMP/err")"
status_is "success|pass"
pass

NAME="scan: red gates' own reason, or that their job left no verdict, on the parent's pipeline (looper#148)"
scan_job "fail: the gates docs (gates.yaml) exited 1 (gates.log)" SCAN_RC=1 SCAN_VERDICT="fail: no gates artifacts"
(( scan_rc == 1 )) || fail "exited $scan_rc, not the scan's 1"
[[ "$(paste -sd'|' "$TMP/scan-calls")" == "run|report" ]] || fail "looper-scan: $(cat "$TMP/scan-calls")"
status_is "failure|the gates docs (gates.yaml) exited 1 (gates.log)"
scan_job none SCAN_RC=1 SCAN_VERDICT="fail: no gates artifacts"   # the gates' runner lost, its retries too
(( scan_rc == 1 )) || fail "exited $scan_rc, not the scan's 1"
status_is "failure|no gates verdict: the gates job's runner was lost (runner_system_failure, after GitLab's retries) or it timed out"
# Red gates, a green scan: still red, the scan's 0 its exit.
scan_job "fail: just gates exited 127: sh: 1: trivy: not found"
(( scan_rc == 0 )) || fail "exited $scan_rc, not the scan's 0"
status_is "failure|just gates exited 127: sh: 1: trivy: not found"
pass

NAME="scan: the gates green, the security checks' verdict, or that they left none (looper#144)"
scan_job pass SCAN_RC=1 SCAN_VERDICT="fail: govulncheck: loading packages: file requires newer Go version go1.27"
(( scan_rc == 1 )) || fail "exited $scan_rc, not the scan's 1"
status_is "failure|security: govulncheck: loading packages: file requires newer Go version go1.27"
scan_job pass SCAN_RC=3
(( scan_rc == 3 )) || fail "exited $scan_rc, not the scan's 3"
status_is "failure|no security verdict: the security checks exited 3 and left no verdict"
pass

# A release's checks (CodeQL, Trivy) outlast a token minted before them (an hour: tacplus-dev/tacplus#1238, 74
# minutes and a 401): its security job mints none and sets no status; scan-status does, minting its own.
NAME="scan: a release's security job mints no status token and sets no status, red or green; scan-status does"
scan_job pass BUILD_TAG=v1.2.3
(( scan_rc == 0 )) || fail "exited $scan_rc: $(cat "$TMP/err")"
! grep -q '^status \|statuses' "$TMP/api.log" || fail "a release's security job set a status or minted its token: $(cat "$TMP/api.log")"
grep -q "a release: its commit status is scan-status's" "$TMP/err" || fail "$(cat "$TMP/err")"
scan_job pass BUILD_TAG=v1.2.3 SCAN_RC=1 SCAN_VERDICT="fail: trivy: CVE-2026-1 in libfoo"
(( scan_rc == 1 )) || fail "exited $scan_rc"
! grep -q '^status \|statuses' "$TMP/api.log" || fail "a release's security job set a status or minted its token: $(cat "$TMP/api.log")"
scan_job pass BUILD_RELEASE=main SCAN_RC=1 SCAN_VERDICT="fail: trivy: CVE-2026-1 in libfoo"
(( scan_rc == 1 )) && ! grep -q '^status \|statuses' "$TMP/api.log" || fail "a branch release's: $scan_rc $(cat "$TMP/api.log")"
pass

# scan-status as the child pipeline runs it: the gates' and the security job's artifacts (none: none), the
# app's key its own (no looper-scan run removed it), the parent's pipeline 1.
status_job() { # gates-verdict security-verdict [VAR=value...]
  OUT="$TMP/out-status"; rm -rf "$OUT"; mkdir -p "$OUT"; : > "$TMP/api.log"; : > "$TMP/scan-calls"
  [[ "$1" == none ]] || echo "$1" > "$OUT/build-verdict"
  [[ "$2" == none ]] || { mkdir -p "$OUT/security"; echo "$2" > "$OUT/security/verdict"; }
  scan_rc=0; cp "$TMP/app.pem" "$OUT/app.pem"
  env -i PATH="$TMP/scanstub:$TMP/bin:$PATH" HOME="$TMP/home" TACPLUS_READER_APP_ID="$APP_ID" TACPLUS_READER_INSTALLATION_ID="$INSTALLATION" \
    TACPLUS_READER_APP_KEY="$OUT/app.pem" BUILD_REPO=demo BUILD_SHA="${SHA[pass]}" BUILD_OUT="$OUT" BUILD_TAG=v1.2.3 \
    CI_PIPELINE_URL=https://gitlab.com/tacplus-dev/build/-/pipelines/2 BUILD_STATUS_URL=https://gitlab.com/tacplus-dev/build/-/pipelines/1 \
    "${@:3}" "$ROOT/looper-build" scan-status 2>"$TMP/err" || scan_rc=$?
}
NAME="scan-status: a release's status after its checks, with a token minted when it posts (tacplus-dev/tacplus#1238)"
status_job pass "fail: trivy: CVE-2026-1 in libfoo"
(( scan_rc == 0 )) || fail "exited $scan_rc: $(cat "$TMP/err")"
status_is "failure|security: trivy: CVE-2026-1 in libfoo"
[[ "$(grep -o '^token .*\|^status ' "$TMP/api.log" | paste -sd'|')" == 'token {"permissions":{"statuses":"write","metadata":"read"},"repositories":["demo"]}|status ' ]] ||
  fail "not a statuses token minted for the status: $(cat "$TMP/api.log")"
[[ ! -s "$TMP/scan-calls" ]] || fail "it ran the checks: $(cat "$TMP/scan-calls")"
status_job pass none
status_is "failure|no security verdict: the security job left none: it failed before its verdict, was killed or timed out"
status_job "fail: the gates docs (gates.yaml) exited 1 (gates.log)" "fail: no gates artifacts"
status_is "failure|the gates docs (gates.yaml) exited 1 (gates.log)"
# Green: a release's pass is report-pass's (a tag) or release-report's (a branch), once publish passed.
status_job pass pass
(( scan_rc == 0 )) && ! grep -q '^status ' "$TMP/api.log" || fail "a release's pass set before its publish: $scan_rc $(cat "$TMP/api.log")"
status_job pass pass BUILD_TAG= BUILD_RELEASE=main
(( scan_rc == 0 )) && ! grep -q '^status ' "$TMP/api.log" || fail "a branch release's pass set before its publish: $scan_rc $(cat "$TMP/api.log")"
# A status it cannot set fails it.
status_job pass "fail: trivy: CVE-2026-1 in libfoo" TACPLUS_READER_APP_KEY="$TMP/no-such-key.pem"
(( scan_rc == 1 )) && grep -q "scan-status: the commit status was not set" "$TMP/err" || fail "$scan_rc: $(cat "$TMP/err")"
pass

NAME="plan: a release's scan-status job, after its security job, also when it failed; an ordinary build's and a nightly's none"
build BUILD_SHA="${SHA[release]}" BUILD_TAG=v1.2.3 CI_COMMIT_TAG=demo/v1.2.3 -- plan 2>"$TMP/err" || fail "plan failed: $(cat "$OUT/build-verdict" "$TMP/err" 2>/dev/null)"
sed -n '/^scan-status:$/,/^[^ ]/p' "$OUT/build-gates.yml" > "$TMP/status.yml"
for l in '  needs: [{job: gates, artifacts: true}, {job: "security-demo", artifacts: true}]' '  when: always' \
         '    BUILD_TAG: "v1.2.3"' "    BUILD_SHA: \"${SHA[release]}\"" '    BUILD_STATUS_URL: "https://gitlab.com/tacplus-dev/build/-/pipelines/1"' \
         '    - looper-build scan-status'; do
  grep -qxF -- "$l" "$TMP/status.yml" || fail "the scan-status job lacks '$l': $(cat "$TMP/status.yml")"
done
"$ROOT/looper-ci-lint" "$OUT/build-gates.yml" > "$TMP/lint" 2>&1 || fail "not valid GitLab CI: $(cat "$TMP/lint")"
build BUILD_SHA="${SHA[pass]}" -- plan 2>"$TMP/err" || fail "plan failed: $(cat "$TMP/err")"
! grep -q '^scan-status:$' "$OUT/build-gates.yml" || fail "an ordinary build has a scan-status job"
build BUILD_SHA= BUILD_NIGHTLY=true -- plan 2>"$TMP/err" || fail "nightly plan failed: $(cat "$TMP/err")"
! grep -q '^scan-status:$' "$OUT/build-gates.yml" || fail "a nightly has a scan-status job"
pass

NAME="scan: a nightly's sets no commit status, red or green"
scan_job "fail: a gate fails" BUILD_NIGHTLY=true SCAN_RC=1 SCAN_VERDICT="fail: gitleaks: a secret"
(( scan_rc == 1 )) || fail "exited $scan_rc, not the scan's 1"
[[ "$(paste -sd'|' "$TMP/scan-calls")" == "run|report" ]] || fail "looper-scan: $(cat "$TMP/scan-calls")"
[[ ! -s "$TMP/api.log" ]] || fail "a nightly set a status: $(cat "$TMP/api.log")"
scan_job pass BUILD_NIGHTLY=true
(( scan_rc == 0 )) && [[ ! -s "$TMP/api.log" ]] || fail "a green nightly: $scan_rc $(cat "$TMP/api.log")"
pass

NAME="scan: a status that could not be set fails the job"
scan_job pass TACPLUS_READER_APP_KEY="$TMP/no-such-key.pem"
(( scan_rc == 1 )) || fail "exited $scan_rc with no status set: $(cat "$TMP/err")"
grep -q "the commit status was not set" "$TMP/err" || fail "$(cat "$TMP/err")"
pass

# --- publish --------------------------------------------------------------------
echo "sha256:$(printf 'b%.0s' {1..64})" > "$TMP/digest"
REL=(BUILD_SHA="${SHA[release]}" BUILD_TAG=v1.2.3 CI_COMMIT_TAG=demo/v1.2.3 CI_COMMIT_REF_NAME=demo/v1.2.3
     GCP_ID_TOKEN=eyJ.stub.id GCP_WIF_PROVIDER=projects/1/locations/global/workloadIdentityPools/p/providers/g
     CI_API_V4_URL=https://gitlab.example/api/v4 CI_PROJECT_ID=42)
# A job in a build image with rootless BuildKit (tacplus-dev/tacplus#315).
BK=(PATH="$TMP/bk:$TMP/bin:$PATH")
BUILDER="ghcr.io/tacplus-dev/tacplus/build:latest@sha256:$(printf 'd%.0s' {1..64})"

NAME="plan: a release publishes in the builder image, rootless BuildKit on the build runner, after every check; its SBOM in the looper image"
build BUILD_SHA="${SHA[release]}" BUILD_TAG=v1.2.3 CI_COMMIT_TAG=demo/v1.2.3 BUILD_BUILDER_IMAGE="$BUILDER" -- plan 2>"$TMP/err" ||
  fail "plan failed: $(cat "$OUT/build-verdict" "$TMP/err" 2>/dev/null)"
y="$OUT/build-gates.yml"
sed -n '/^publish-demo:$/,/^[^ ]/p' "$y" | sed '$d' > "$TMP/publish.yml"
for l in "  image: \"$BUILDER\"" '  tags: [arm64, build]' \
         '  needs: [{job: gates, artifacts: true}, {job: "security-demo", artifacts: false}, {job: "verify-demo", artifacts: false}]' \
         '  environment:' '    name: registry' '  id_tokens:' '    GCP_ID_TOKEN:' '      aud: https://iam.googleapis.com/$GCP_WIF_PROVIDER' \
         '    BUILD_TAG: "v1.2.3"' "    BUILD_SHA: \"${SHA[release]}\"" '      bash "$CI_PROJECT_DIR/looper-build" publish' \
         '    when: always' '    paths: [image, image.tar, verdicts/]'; do
  grep -qxF -- "$l" "$TMP/publish.yml" || fail "the publish job lacks '$l': $(grep -v '^      ' "$TMP/publish.yml")"
done
sed -n '/^sbom-demo:$/,/^[^ ]/p' "$y" > "$TMP/sbom.yml"
for l in '  image: "ghcr.io/tacplus-dev/looper:main"' '  tags: [arm64, build]' '  needs: [{job: "publish-demo", artifacts: true}]' \
         '    - looper-build sbom' '    when: always' '    paths: [image, sbom.cdx.json, sbom.spdx.json, verdicts/]'; do
  grep -qxF -- "$l" "$TMP/sbom.yml" || fail "the sbom job lacks '$l': $(cat "$TMP/sbom.yml")"
done
# A tag's SBOM runs once publish passed alone: only a branch release's carries a failed publish's verdict on (looper#319).
! grep -qxF '  when: always' "$TMP/sbom.yml" || fail "a tag's sbom job runs after a failed publish: $(cat "$TMP/sbom.yml")"
grep -q "publish in $BUILDER (rootless BuildKit)" "$TMP/err" || fail "the plan does not say where publish builds: $(cat "$TMP/err")"
# The parent pipeline publishes no more: the plan's child does (ci/build.gitlab-ci.yml).
! grep -q '^publish:' "$ROOT/ci/build.gitlab-ci.yml" || fail "ci/build.gitlab-ci.yml still has its own publish job"
build BUILD_SHA="${SHA[pass]}" BUILD_BUILDER_IMAGE="$BUILDER" -- plan 2>"$TMP/err" || fail "plan failed"
! grep -q '^publish-\|^sbom-' "$OUT/build-gates.yml" || fail "a build that is no release publishes"
pass

NAME="plan: with no builder image, publish still needs host Docker: the looper image on the Docker tags, said so"
build BUILD_SHA="${SHA[release]}" BUILD_TAG=v1.2.3 CI_COMMIT_TAG=demo/v1.2.3 BUILD_DOCKER_TAGS="arm64, build, docker" -- plan 2>"$TMP/err" ||
  fail "plan failed: $(cat "$OUT/build-verdict" "$TMP/err" 2>/dev/null)"
sed -n '/^publish-demo:$/,/^[^ ]/p' "$OUT/build-gates.yml" | sed '$d' > "$TMP/publish.yml"
grep -qxF '  image: "ghcr.io/tacplus-dev/looper:main"' "$TMP/publish.yml" || fail "not the looper image: $(grep -v '^      ' "$TMP/publish.yml")"
grep -qxF '  tags: [arm64, build, docker]' "$TMP/publish.yml" || fail "not on the Docker tags: $(grep -v '^      ' "$TMP/publish.yml")"
grep -q "publish needs host Docker (no BUILD_BUILDER_IMAGE.*): on arm64, build, docker" "$TMP/err" || fail "the plan does not say so: $(cat "$TMP/err")"
pass

# The values the hub's copy runs with (looper#172): the builder image is tacplus's build image with
# tacplus-image-build and rootless BuildKit, pinned by digest (Images run 46617104304, tacplus#830), so publish
# runs on the in-cluster build runner (tags arm64, build, no socket) and no job names the Docker tags.
NAME="ci/build.gitlab-ci.yml: publish in the pinned builder image on the build runner; no job on build-docker"
civar() { sed -n "s/^  $1: \"\(.*\)\"\$/\1/p" "$ROOT/ci/build.gitlab-ci.yml"; }
[[ "$(civar BUILD_DOCKER_TAGS)" == "arm64, build-docker" ]] || fail "BUILD_DOCKER_TAGS is '$(civar BUILD_DOCKER_TAGS)', not 'arm64, build-docker'"
b="$(civar BUILD_BUILDER_IMAGE)"
[[ "$b" == "ghcr.io/tacplus-dev/tacplus/build:20261201-8e908bc@sha256:4bcbec56f1ab4522d2ee6ca5cc28ff43d9ca038401e801a3f0f73c6427219d54" ]] ||
  fail "BUILD_BUILDER_IMAGE is '$b', not tacplus's build image 20261201-8e908bc by digest"
# A gate set's dockerd (looper#290) is a privileged service: its runner's tags are its own, never build's.
[[ "$(civar BUILD_DIND_TAGS)" == "arm64, build-dind" ]] || fail "BUILD_DIND_TAGS is '$(civar BUILD_DIND_TAGS)', not 'arm64, build-dind'"
build BUILD_SHA="${SHA[release]}" BUILD_TAG=v1.2.3 CI_COMMIT_TAG=demo/v1.2.3 BUILD_BUILDER_IMAGE="$b" BUILD_DOCKER_TAGS="$(civar BUILD_DOCKER_TAGS)" -- plan 2>"$TMP/err" ||
  fail "plan failed: $(cat "$OUT/build-verdict" "$TMP/err" 2>/dev/null)"
# Every job, publish too, is on the build runner's tags, in the builder image; none names build-docker.
grep '^  tags: ' "$OUT/build-gates.yml" | sort | uniq -c > "$TMP/tags"
sed -n '/^publish-demo:$/,/^[^ ]/p' "$OUT/build-gates.yml" > "$TMP/publish.yml"
grep -qxF "  image: \"$b\"" "$TMP/publish.yml" || fail "publish not in the builder image: $(grep -v '^      ' "$TMP/publish.yml")"
grep -qxF '  tags: [arm64, build]' "$TMP/publish.yml" || fail "publish not on the build runner: $(cat "$TMP/tags")"
! grep -q 'build-docker' "$OUT/build-gates.yml" || fail "a job on build-docker with a builder image: $(cat "$TMP/tags")"
! grep '^  tags: ' "$OUT/build-gates.yml" | grep -vxF '  tags: [arm64, build]' || fail "a job on other tags: $(cat "$TMP/tags")"
pass

NAME="publish: rootless BuildKit, reproducible, pushed with a federated token, its digest and archive kept; no Docker"
build "${REL[@]}" "${BK[@]}" -- publish 2>"$TMP/err" || fail "publish failed"
img="us-docker.pkg.dev/tags-example/tacplus/demo:1.2.3@$(cat "$TMP/digest")"
[[ "$(cat "$OUT/image")" == "$img" ]] || fail "image $(cat "$OUT/image")"
[[ -s "$OUT/image.tar" ]] || fail "no image.tar for the SBOM job"
[[ ! -s "$TMP/docker.log" ]] || fail "used Docker: $(cat "$TMP/docker.log")"
epoch="$(git -C "$work" log -1 --format=%ct "${SHA[release]}")"
[[ "$(grep -c "^buildctl BUILDKIT_HOST=unix:///run/buildkit/buildkitd.sock build " "$TMP/buildctl.log")" == 2 ]] ||
  fail "not built twice on the rootless daemon"
for o in "--frontend dockerfile.v0" "--opt platform=linux/amd64,linux/arm64" "--opt image-resolve-mode=pull" \
         "--opt build-arg:SOURCE_DATE_EPOCH=$epoch" "--opt build-arg:VERSION=v1.2.3" "--opt build-arg:REVISION=${SHA[release]}" \
         "--opt label:org.opencontainers.image.revision=${SHA[release]}" \
         "--opt label:org.opencontainers.image.source=https://github.com/tacplus-dev/demo" \
         "--output type=oci,dest=$OUT/image.tar,rewrite-timestamp=true" \
         "--output type=image,name=us-docker.pkg.dev/tags-example/tacplus/demo:1.2.3,push=true,oci-mediatypes=true,rewrite-timestamp=true"; do
  grep -q -- " $o" "$TMP/buildctl.log" || fail "buildctl without $o: $(cat "$TMP/buildctl.log")"
done
grep -qxF "auth us-docker.pkg.dev oauth2accesstoken:ya29.stub" "$TMP/buildctl.log" || fail "not pushed with the federated token"
grep -qxF "manifest Bearer ya29.stub" "$TMP/api.log" || fail "the registry was not asked for the release with the token: $(cat "$TMP/api.log")"
grep -qxF "id-token eyJ.stub.id" "$TMP/gcloud.log" || fail "the id token was not exchanged"
grep -qxF "tacplus-image-build stop" "$TMP/buildctl.log" || fail "the daemon was left running"
! grep -q "^syft" "$TMP/syft.log" || fail "the SBOM is the sbom job's, not publish's"
pass

NAME="publish: rootless BuildKit that cannot start fails, and does not fall back to Docker"
touch "$TMP/no-userns"
if build "${REL[@]}" "${BK[@]}" -- publish 2>"$TMP/err"; then fail "published"; fi
rm "$TMP/no-userns"
verdict_is "fail: rootless BuildKit did not start"
[[ ! -s "$TMP/docker.log" ]] || fail "fell back to Docker: $(cat "$TMP/docker.log")"
pass

NAME="gates: a release keeps what its Dockerfile COPYs from the checkout that the commit does not track, for publish (looper#287); no other build does"
build BUILD_SHA="${SHA[releasebuilt]}" BUILD_TAG=v1.3.0 CI_COMMIT_TAG=demo/v1.3.0 -- gates 2>"$TMP/err" || fail "gates failed: $(cat "$OUT/build-verdict" "$TMP/err" 2>/dev/null)"
[[ "$(cd "$OUT/context" && find . -type f | LC_ALL=C sort | tr '\n' ' ')" == "./bin/operator ./launcher-linux-amd64 ./launcher-linux-arm64 ./server/target/app.jar ./target/release/app ./webapp-dist/js/app.js " ]] ||
  fail "context: $(cd "$OUT/context" && find . -type f)"
[[ "$(cat "$OUT/context/target/release/app")" == bin ]] || fail "target/release/app not kept as built"
grep -q "for publish: 6 files the Dockerfile COPYs" "$TMP/err" || fail "the gates do not say what they keep: $(cat "$TMP/err")"
ctx="$OUT/context"   # the gates job's artifact, as publish gets it
build BUILD_SHA="${SHA[releasebuilt]}" -- gates 2>"$TMP/err" || fail "gates failed: $(cat "$TMP/err")"
[[ ! -e "$OUT/context" ]] || fail "a build that is no release keeps a context: $(ls -R "$OUT/context")"
pass

NAME="publish: the image is built of the commit with what its gates built laid over it (looper#287)"
PUB_REL=(BUILD_SHA="${SHA[releasebuilt]}" BUILD_TAG=v1.3.0 CI_COMMIT_TAG=demo/v1.3.0 CI_COMMIT_REF_NAME=demo/v1.3.0)
n1="$TMP/out-$((n + 1))"; mkdir -p "$n1"; cp -a "$ctx" "$n1/context"
build "${PUB_REL[@]}" "${BK[@]}" -- publish --dry-run 2>"$TMP/err" || fail "publish failed: $(cat "$OUT/build-verdict" "$TMP/err" 2>/dev/null)"
[[ "$(cat "$OUT/publish-src/server/target/app.jar")" == jar && "$(cat "$OUT/publish-src/launcher-linux-arm64")" == arm ]] ||
  fail "the gates' outputs are not in the image's context: $(ls -R "$OUT/publish-src")"
grep -q -- "--local context=$OUT/publish-src " "$TMP/buildctl.log" || fail "not built of that context: $(cat "$TMP/buildctl.log")"
grep -q "with what the gates built for it (6 files)" "$TMP/err" || fail "publish does not say so: $(cat "$TMP/err")"
pass

NAME="publish: a Dockerfile that COPYs what the commit does not track and its gates did not build fails, and says which, before any build"
if build "${PUB_REL[@]}" "${BK[@]}" -- publish --dry-run 2>"$TMP/err"; then fail "published with no outputs"; fi
verdict_is "fail: the Dockerfile COPYs server/target/app.jar, which demo does not track at ${SHA[releasebuilt]} and its gates did not build"
! grep -q "^buildctl .* build " "$TMP/buildctl.log" || fail "built: $(cat "$TMP/buildctl.log")"
n1="$TMP/out-$((n + 1))"; mkdir -p "$n1"; cp -a "$ctx" "$n1/context"; rm "$n1/context/launcher-linux-amd64" "$n1/context/launcher-linux-arm64"
if build "${PUB_REL[@]}" "${BK[@]}" -- publish --dry-run 2>"$TMP/err"; then fail "published with no launcher"; fi
verdict_is "fail: the Dockerfile COPYs launcher-linux-*, which demo does not track"
n1="$TMP/out-$((n + 1))"; mkdir -p "$n1/context"; printf 'changed\n' > "$n1/context/data.txt"
if build "${PUB_REL[@]}" "${BK[@]}" -- publish --dry-run 2>"$TMP/err"; then fail "published over a tracked file"; fi
verdict_is "fail: the gates' outputs for publish change tracked files"
# A binary the gates built on their runner, copied into every platform's image, would not run on the other.
n1="$TMP/out-$((n + 1))"; mkdir -p "$n1"; cp -a "$ctx" "$n1/context"; printf '\177ELF\002\001\001' > "$n1/context/target/release/app"
if build "${PUB_REL[@]}" "${BK[@]}" -- publish --dry-run 2>"$TMP/err"; then fail "published one machine's binary for every platform"; fi
verdict_is "fail: the Dockerfile COPYs target/release/app, a binary the gates built for their runner's machine alone, into the image of every platform (linux/amd64,linux/arm64)"
n1="$TMP/out-$((n + 1))"; mkdir -p "$n1"; cp -a "$ctx" "$n1/context"; printf '\177ELF\002\001\001' > "$n1/context/target/release/app"
printf '\177ELF\002\001\001' > "$n1/context/launcher-linux-arm64"
build "${PUB_REL[@]}" "${BK[@]}" BUILD_PLATFORMS=linux/arm64 -- publish --dry-run 2>"$TMP/err" ||
  fail "an image of one platform not built with its binary: $(cat "$OUT/build-verdict" "$TMP/err" 2>/dev/null)"
pass

NAME="sbom: the release's SBOM, of the image publish built, CycloneDX and SPDX, kept and published"
build "${REL[@]}" "${BK[@]}" -- publish 2>"$TMP/err" || fail "publish failed"
PUB="$OUT"   # the publish job's artifacts, image and image.tar, as the sbom job gets them
# The sbom job holds no GCP identity: only publish has one.
SBOM_ENV=(BUILD_SHA="${SHA[release]}" BUILD_TAG=v1.2.3 CI_API_V4_URL=https://gitlab.example/api/v4 CI_PROJECT_ID=42 BUILD_OUT="$PUB")
if build "${SBOM_ENV[@]}" GCP_ID_TOKEN=eyJ.stub.id -- sbom 2>"$TMP/err"; then fail "an SBOM job with the GCP identity"; fi
build "${SBOM_ENV[@]}" -- sbom 2>"$TMP/err" || fail "sbom failed: $(cat "$TMP/err")"
jq -e '.stub == "cyclonedx-json"' "$PUB/sbom.cdx.json" >/dev/null && jq -e '.stub == "spdx-json"' "$PUB/sbom.spdx.json" >/dev/null ||
  fail "no SBOM: $(ls "$PUB")"
grep -q "^syft scan -q oci-archive:$PUB/image.tar " "$TMP/syft.log" || fail "not of the image: $(cat "$TMP/syft.log")"
for f in sbom.cdx.json sbom.spdx.json; do
  grep -qxF "package-put JOB-TOKEN: glcbt-stub sbom-demo/1.2.3/$f $(sha256sum < "$PUB/$f" | cut -c1-12)" "$TMP/api.log" ||
    fail "$f not published: $(cat "$TMP/api.log")"
done
rm "$PUB/image.tar"
if build "${SBOM_ENV[@]}" -- sbom 2>"$TMP/err"; then fail "an SBOM of no image"; fi
OUT="$PUB" verdict_is "fail: no image.tar"
pass

NAME="publish: with no rootless BuildKit, host Docker (buildx), said so; the same token, by its config"
build "${REL[@]}" -- publish 2>"$TMP/err" || fail "publish failed"
[[ "$(cat "$OUT/image")" == "$img" ]] || fail "image $(cat "$OUT/image")"
grep -q "no tacplus-image-build in this image: host Docker" "$TMP/err" || fail "does not say it uses Docker: $(cat "$TMP/err")"
[[ "$(grep -c "^SOURCE_DATE_EPOCH=$epoch\$" "$TMP/docker.log")" == 2 ]] || fail "not built twice at the commit's time"
grep -q -- "--provenance=false --sbom=false" "$TMP/docker.log" || fail "attestations"
grep -q -- "--output type=oci,dest=$OUT/image.tar,rewrite-timestamp=true" "$TMP/docker.log" || fail "no reproducible oci build"
grep -q -- "--output type=image,name=us-docker.pkg.dev/tags-example/tacplus/demo:1.2.3,push=true,oci-mediatypes=true,rewrite-timestamp=true" \
  "$TMP/docker.log" || fail "no reproducible push"
grep -q -- "--driver-opt image=moby/buildkit:v[0-9.]*@sha256:" "$TMP/docker.log" || fail "the builder is not pinned"
grep -qxF "auth us-docker.pkg.dev oauth2accesstoken:ya29.stub" "$TMP/docker.log" || fail "not pushed with the federated token"
! grep -q "^docker login" "$TMP/docker.log" || fail "docker login: the token is the config's"
pass

NAME="publish: the emulators are installed once, when the Docker builder lacks a platform"
grep -q "^docker run --rm --privileged tonistiigi/binfmt:[^ ]*@sha256:[0-9a-f]* --install all$" "$TMP/docker.log" ||
  fail "no emulators installed"
[[ "$(grep -c "^docker buildx create" "$TMP/docker.log")" == 2 ]] || fail "the builder was not made again"
build "${REL[@]}" -- publish 2>"$TMP/err" || fail "publish failed"
! grep -q "binfmt" "$TMP/docker.log" || fail "installed the emulators again"
pass

NAME="publish: a build that does not reproduce is not published"
echo "sha256:$(printf 'c%.0s' {1..64})" > "$TMP/push-digest"
if build "${REL[@]}" "${BK[@]}" -- publish 2>"$TMP/err"; then fail "published"; fi
rm "$TMP/push-digest"
verdict_is "fail: not reproducible"
pass

NAME="publish: a release already published with this digest is not pushed again; another digest fails"
printf '{"schemaVersion":2}' > "$TMP/existing"
echo "sha256:$(printf '{"schemaVersion":2}' | sha256sum | cut -d' ' -f1)" > "$TMP/digest"
build "${REL[@]}" "${BK[@]}" -- publish 2>"$TMP/err" || fail "publish failed"
! grep -q "push=true" "$TMP/buildctl.log" || fail "pushed again"
echo "sha256:$(printf 'b%.0s' {1..64})" > "$TMP/digest"
if build "${REL[@]}" "${BK[@]}" -- publish 2>"$TMP/err"; then fail "published over another digest"; fi
verdict_is "fail: us-docker.pkg.dev/tags-example/tacplus/demo:1.2.3 is already published as"
rm "$TMP/existing"
pass

NAME="publish: a registry that cannot say whether the release is there publishes nothing"
echo 500 > "$TMP/registry-code"
if build "${REL[@]}" "${BK[@]}" -- publish 2>"$TMP/err"; then fail "published"; fi
rm "$TMP/registry-code"
verdict_is "fail: the registry answered 500 for us-docker.pkg.dev/tags-example/tacplus/demo:1.2.3"
! grep -q "push=true" "$TMP/buildctl.log" || fail "pushed"
pass

NAME="publish: --dry-run builds and pushes nothing, with no GCP identity"
build BUILD_SHA="${SHA[release]}" BUILD_TAG=v1.2.3 CI_COMMIT_TAG=demo/v1.2.3 "${BK[@]}" -- publish --dry-run 2>"$TMP/err" || fail "dry run failed"
[[ "$(cat "$OUT/image")" == "us-docker.pkg.dev/tags-example/tacplus/demo:1.2.3@$(cat "$TMP/digest")" ]] || fail "$(cat "$OUT/image")"
! grep -q "push=true" "$TMP/buildctl.log" || fail "pushed"
[[ ! -s "$TMP/gcloud.log" ]] || fail "federated: $(cat "$TMP/gcloud.log")"
pass

NAME="publish: only on the build project's protected tag, for the repository's tag at that commit"
if build "${REL[@]}" "${BK[@]}" CI_COMMIT_TAG= CI_COMMIT_REF_NAME=main -- publish 2>"$TMP/err"; then fail "published from main"; fi
verdict_is "fail: a release build of demo v1.2.3 runs on the build project's protected tag demo/v1.2.3, not 'main'"
if build "${REL[@]}" "${BK[@]}" BUILD_SHA="${SHA[pass]}" -- publish 2>"$TMP/err"; then fail "published another commit"; fi
verdict_is "fail: demo's tag v1.2.3 is at '${SHA[release]}', not ${SHA[pass]}"
if build "${REL[@]}" "${BK[@]}" BUILD_TAG= -- publish 2>"$TMP/err"; then fail "published without a tag"; fi
verdict_is "fail: publish needs a release tag"
[[ ! -s "$TMP/docker.log" && ! -s "$TMP/buildctl.log" ]] || fail "built: $(cat "$TMP/docker.log" "$TMP/buildctl.log")"
pass

NAME="publish: no write credential either, but its GCP identity"
if build "${REL[@]}" "${BK[@]}" GH_TOKEN=ghp_x -- publish 2>"$TMP/err"; then fail "published with GH_TOKEN"; fi
verdict_is "fail: this job holds a write credential (GH_TOKEN)"
pass

# --- formal verification (looper#74) -------------------------------------------------
# The build project's API (its package registry, the last record) at gitlab.example.
VAPI=(CI_API_V4_URL=https://gitlab.example/api/v4 CI_PROJECT_ID=42)
RUN400=https://gitlab.com/tacplus-dev/build/-/pipelines/400
rec() { sed -n "s/^$1 //p" "$OUT/verify/record" | tail -n 1; } # key

NAME="plan: a verify run is the verify job alone, of main's head, with the last record's commit and result"
printf 'repo demo\nkind nightly\nchecked %s\nverified %s\nresult pass\nrun %s\n' "${SHA[verify1]}" "${SHA[verify1]}" "$RUN400" > "$TMP/verify-record"
build BUILD_SHA= BUILD_VERIFY=true "${VAPI[@]}" -- plan 2>"$TMP/err" || fail "verify plan failed: $(cat "$OUT/build-verdict" "$TMP/err" 2>/dev/null)"
y="$OUT/build-gates.yml"
sed -n '/^verify-demo:$/,/^verify-report:$/p' "$y" > "$TMP/v.yml"
grep -qxF "  image: \"us-docker.pkg.dev/tags-example/tacplus/build:2.6.1@$DIGEST_A\"" "$TMP/v.yml" || fail "not the pinned image: $(cat "$TMP/v.yml" | head -20)"
grep -qxF "  tags: [arm64, build]" "$TMP/v.yml" || fail "not on the build runner"
grep -qxF "    BUILD_SHA: \"$(git -C "$work" rev-parse main)\"" "$TMP/v.yml" || fail "not main's head"
grep -qxF "    BUILD_VERIFY_SINCE: \"${SHA[verify1]}\"" "$TMP/v.yml" || fail "not the last verified commit: $(grep BUILD_ "$TMP/v.yml")"
grep -qxF '    BUILD_VERIFY_RESULT: "pass"' "$TMP/v.yml" && grep -qxF "    BUILD_VERIFY_RUN: \"$RUN400\"" "$TMP/v.yml" || fail "not the last result and run"
grep -qF 'bash "$CI_PROJECT_DIR/looper-build" verify' "$TMP/v.yml" || fail "the job does not run looper-build verify"
grep -qxF '    paths: [verify/, verdicts/]' "$TMP/v.yml" || fail "the record and the verdict are not the job's artifacts"
sed -n '/^verify-report:$/,$p' "$y" | grep -qxF '    - looper-build verify-report' || fail "no report job"
sed -n '/^verify-report:$/,$p' "$y" | grep -qxF '  needs: [{job: "verify-demo", artifacts: true}]' || fail "the report does not read the verify job's record"
! grep -qE '^(gates|security-demo):$' "$y" || fail "a verify run runs the gates or the security checks: $(grep -E '^[a-z]' "$y")"
grep -qxF "package-get JOB-TOKEN: glcbt-stub verify-demo/latest/record" "$TMP/api.log" || fail "the record was not read with the job token: $(cat "$TMP/api.log")"
pass

NAME="plan: a missing or unreadable record leaves no last commit: the job runs"
rm -f "$TMP/verify-record"
build BUILD_SHA= BUILD_VERIFY=true "${VAPI[@]}" -- plan 2>"$TMP/err" || fail "plan failed"
grep -qxF '    BUILD_VERIFY_SINCE: ""' "$OUT/build-gates.yml" || fail "$(grep BUILD_VERIFY "$OUT/build-gates.yml")"
printf 'verified %s\nresult maybe\nrun %s\n' "${SHA[verify1]}" "$RUN400" > "$TMP/verify-record"
build BUILD_SHA= BUILD_VERIFY=true "${VAPI[@]}" -- plan 2>"$TMP/err" || fail "plan failed"
grep -qxF '    BUILD_VERIFY_SINCE: ""' "$OUT/build-gates.yml" || fail "an unreadable record: $(grep BUILD_VERIFY "$OUT/build-gates.yml")"
printf 'verified %s\nresult pass\nrun "; evil\n' "${SHA[verify1]}" > "$TMP/verify-record"
build BUILD_SHA= BUILD_VERIFY=true "${VAPI[@]}" -- plan 2>"$TMP/err" || fail "plan failed"
grep -qxF '    BUILD_VERIFY_SINCE: ""' "$OUT/build-gates.yml" || fail "a record whose run is no URL: $(grep BUILD_VERIFY "$OUT/build-gates.yml")"
rm -f "$TMP/verify-record"
pass

NAME="plan: a release runs the verification beside the gates, with no change check; a verify run is no release, nor a nightly scan"
printf 'verified %s\nresult pass\nrun %s\n' "${SHA[verify1]}" "$RUN400" > "$TMP/verify-record"
build BUILD_SHA="${SHA[release]}" BUILD_TAG=v1.2.3 CI_COMMIT_TAG=demo/v1.2.3 "${VAPI[@]}" -- plan 2>"$TMP/err" || fail "release plan failed"
y="$OUT/build-gates.yml"
grep -qx 'gates:' "$y" && grep -qx 'security-demo:' "$y" && grep -qx 'verify-demo:' "$y" && grep -qx 'verify-report:' "$y" ||
  fail "a release lacks a job: $(grep -E '^[a-z]' "$y")"
grep -qxF '    BUILD_VERIFY_SINCE: ""' "$y" || fail "a release asked for a change check: $(grep BUILD_VERIFY "$y")"
grep -qxF '    BUILD_TAG: "v1.2.3"' <(sed -n '/^verify-demo:$/,/^verify-report:$/p' "$y") || fail "the verify job is not the release's"
build BUILD_SHA="${SHA[pass]}" "${VAPI[@]}" -- plan 2>"$TMP/err" || fail "build plan failed"
! grep -q '^verify' "$OUT/build-gates.yml" || fail "a build runs the verification"
build BUILD_SHA= BUILD_NIGHTLY=true "${VAPI[@]}" -- plan 2>"$TMP/err" || fail "nightly plan failed"
! grep -q '^verify' "$OUT/build-gates.yml" || fail "the nightly security checks run the verification"
rm -f "$TMP/verify-record"
if build BUILD_SHA="${SHA[release]}" BUILD_VERIFY=true BUILD_TAG=v1.2.3 -- plan 2>"$TMP/err"; then fail "a verify run that is a release"; fi
verdict_is "fail: a verify run is not a release"
if build BUILD_SHA= BUILD_VERIFY=true BUILD_NIGHTLY=true -- plan 2>"$TMP/err"; then fail "a verify run that is a nightly scan"; fi
verdict_is "fail: a verify run is not the nightly security checks"
if build BUILD_SHA="${SHA[verify2]}" BUILD_VERIFY=true BUILD_VERIFY_SINCE=main -- verify 2>"$TMP/err"; then fail "verified"; fi
verdict_is "fail: BUILD_VERIFY_SINCE 'main' is not a full commit hash"
pass

NAME="verify: a nightly with nothing changed since the last verified commit skips, its record that one's"
build BUILD_SHA="${SHA[verify2]}" BUILD_VERIFY=true BUILD_VERIFY_SINCE="${SHA[verify1]}" BUILD_VERIFY_RESULT=pass BUILD_VERIFY_RUN="$RUN400" \
  -- verify 2>"$TMP/err" || fail "the skip failed: $(cat "$TMP/err")"
verdict_is pass
! grep -q "verify ran" "$TMP/err" || fail "just verify ran"
[[ "$(rec verified) $(rec result) $(rec run) $(rec checked)" == "${SHA[verify1]} pass $RUN400 ${SHA[verify2]}" ]] || fail "$(cat "$OUT/verify/record")"
grep -q "^skipped unchanged since ${SHA[verify1]}" "$OUT/verify/record" || fail "$(cat "$OUT/verify/record")"
build BUILD_SHA="${SHA[verify2]}" BUILD_VERIFY=true BUILD_VERIFY_SINCE="${SHA[verify1]}" BUILD_VERIFY_RESULT=fail BUILD_VERIFY_RUN="$RUN400" \
  -- verify 2>"$TMP/err" || fail "the skip failed"
[[ "$(rec result)" == fail ]] || fail "a skip did not keep the last result: $(cat "$OUT/verify/record")"
pass

NAME="verify: a nightly runs on a change, with no record, and when the change check cannot tell"
for since in "${SHA[verify2]}" "" "$(printf '9%.0s' {1..40})"; do
  build BUILD_SHA="${SHA[verify3]}" BUILD_VERIFY=true BUILD_VERIFY_SINCE="$since" BUILD_VERIFY_RESULT="${since:+pass}" BUILD_VERIFY_RUN="${since:+$RUN400}" \
    CI_PIPELINE_URL=https://gitlab.com/tacplus-dev/build/-/pipelines/401 -- verify 2>"$TMP/err" || fail "since '$since': $(cat "$TMP/err")"
  verdict_is pass
  grep -qxF "verify ran job-token=none key=none" "$OUT/verify/verify.log" || fail "since '$since': $(cat "$OUT/verify/verify.log" 2>/dev/null)"
  [[ "$(rec verified) $(rec result) $(rec run)" == "${SHA[verify3]} pass https://gitlab.com/tacplus-dev/build/-/pipelines/401" ]] || fail "$(cat "$OUT/verify/record")"
  ! grep -q '^skipped' "$OUT/verify/record" || fail "$(cat "$OUT/verify/record")"
done
pass

NAME="verify: a release tag always runs, with no change check"
build BUILD_SHA="${SHA[verify2]}" BUILD_TAG=v1.2.3 BUILD_VERIFY_SINCE="${SHA[verify1]}" BUILD_VERIFY_RESULT=pass BUILD_VERIFY_RUN="$RUN400" \
  -- verify 2>"$TMP/err" || fail "the release's verification failed: $(cat "$TMP/err")"
grep -qxF "verify ran job-token=none key=none" "$OUT/verify/verify.log" || fail "just verify did not run"
[[ "$(rec kind) $(rec verified) $(rec result)" == "release ${SHA[verify2]} pass" ]] || fail "$(cat "$OUT/verify/record")"
pass

NAME="verify: in the pinned image, just verify runs the image's own tacplus (looper#137)"
build BUILD_SHA="${SHA[verify2]}" BUILD_TAG=v1.2.3 CI_JOB_IMAGE="us-docker.pkg.dev/tags-example/tacplus/build:2.6.1@$DIGEST_A" \
  PATH="$TMP/image-bin:$TMP/bin:$PATH" -- verify 2>"$TMP/err" || fail "the verification failed: $(cat "$TMP/err")"
grep -qxF "verify tacplus=tacplus" "$OUT/verify/verify.log" || fail "not the image's tacplus: $(cat "$OUT/verify/verify.log")"
pass

NAME="verify: a red run fails, its record red, its failed harness and counterexample kept"
if build BUILD_SHA="${SHA[verifyred]}" BUILD_VERIFY=true -- verify 2>"$TMP/err"; then fail "a red verification passed"; fi
verdict_is "fail: just verify exited 1"
cmp -s "$OUT/build-verdict" "$OUT/verdicts/verify" || fail "the verify job's verdict is not kept for release-report: $(cat "$OUT/verdicts/verify" 2>&1)"
[[ "$(rec verified) $(rec result)" == "${SHA[verifyred]} fail" ]] || fail "$(cat "$OUT/verify/record")"
grep -qxF '### com.example.Msg -- verify_port_bounds' "$OUT/verify/failures.md" && grep -qxF 'Counterexample: port = 65536' "$OUT/verify/failures.md" ||
  fail "failures: $(cat "$OUT/verify/failures.md")"
! grep -q verify_ok "$OUT/verify/failures.md" || fail "a verified harness is a failure: $(cat "$OUT/verify/failures.md")"
grep -q 'verify rust: FAIL' "$OUT/verify/log-tail" || fail "no log tail"
RED_OUT="$OUT"
pass

NAME="verify: a repository with no verify recipe has nothing to verify"
build BUILD_SHA="${SHA[pass]}" BUILD_TAG=v1.2.3 -- verify 2>"$TMP/err" || fail "failed: $(cat "$TMP/err")"
verdict_is pass
[[ "$(cat "$OUT/verdicts/verify" 2>&1)" == pass ]] || fail "the verify job's verdict: $(cat "$OUT/verdicts/verify" 2>&1)"
[[ "$(rec result)" == none ]] || fail "$(cat "$OUT/verify/record")"
pass

NAME="verify-report: the record, the failures and the log's tail as the repository's latest, with the job's token"
build BUILD_SHA="${SHA[verifyred]}" BUILD_OUT="$RED_OUT" "${VAPI[@]}" -- verify-report 2>"$TMP/err" || fail "the report failed: $(cat "$TMP/err")"
for f in record failures.md log-tail; do
  grep -q "^package-put JOB-TOKEN: glcbt-stub verify-demo/latest/$f " "$TMP/api.log" || fail "$f not published: $(cat "$TMP/api.log")"
done
build BUILD_SHA="${SHA[verify2]}" BUILD_VERIFY=true BUILD_VERIFY_SINCE="${SHA[verify1]}" BUILD_VERIFY_RESULT=fail BUILD_VERIFY_RUN="$RUN400" -- verify 2>"$TMP/err"
SKIP_OUT="$OUT"
build BUILD_SHA="${SHA[verify2]}" BUILD_OUT="$SKIP_OUT" "${VAPI[@]}" -- verify-report 2>"$TMP/err" || fail "the report failed"
[[ "$(grep -c '^package-put' "$TMP/api.log")" == 1 ]] && grep -q "verify-demo/latest/record " "$TMP/api.log" ||
  fail "a skip publishes more than its record (the last run's failures stand): $(cat "$TMP/api.log")"
build BUILD_SHA="${SHA[verify2]}" "${VAPI[@]}" -- verify-report 2>"$TMP/err" || fail "no record failed the report"
! grep -q '^package-put' "$TMP/api.log" || fail "published without a record: $(cat "$TMP/api.log")"
pass

# --- the nightly's gates, the scan's item 3 (looper#73) -------------------------------
grec() { sed -n "s/^$1 //p" "$OUT/gates-report/record" | tail -n 1; } # key

NAME="plan: a nightly publishes its gates' verdict on main for the scan (gates-report), a build and a release do not"
build BUILD_SHA= BUILD_NIGHTLY=true -- plan 2>"$TMP/err" || fail "nightly plan failed: $(cat "$TMP/err")"
y="$OUT/build-gates.yml"
sed -n '/^gates-report:$/,/^[^ ]/p' "$y" > "$TMP/gr.yml"
[[ -s "$TMP/gr.yml" ]] || fail "no gates-report job: $(cat "$y")"
for l in '  image: "ghcr.io/tacplus-dev/looper:main"' '  needs: [{job: gates, artifacts: true}]' '  when: always' '  allow_failure: true' \
         '    BUILD_NIGHTLY: "true"' '    - looper-build gates-report'; do
  grep -qxF -- "$l" "$TMP/gr.yml" || fail "the gates-report job lacks '$l': $(cat "$TMP/gr.yml")"
done
grep -qxF "$(sed -n '/^gates:$/,/^[^ ]/p' "$y" | grep -m1 '^    BUILD_SHA: ')" "$TMP/gr.yml" || fail "not the gates' commit: $(cat "$TMP/gr.yml")"
build BUILD_SHA="${SHA[pass]}" -- plan 2>"$TMP/err" || fail "plan failed"
! grep -q '^gates-report:' "$OUT/build-gates.yml" || fail "a build's gates published as main's nightly"
build BUILD_SHA="${SHA[release]}" BUILD_TAG=v1.2.3 CI_COMMIT_TAG=demo/v1.2.3 -- plan 2>"$TMP/err" || fail "release plan failed"
! grep -q '^gates-report:' "$OUT/build-gates.yml" || fail "a release's gates published as main's nightly"
pass

NAME="gates-report: the nightly's verdict, its commit and run, and the gates' log tail, as the repository's latest"
build BUILD_SHA="${SHA[pass]}" -- gates 2>"$TMP/err" || fail "gates failed"
GREEN_OUT="$OUT"
build BUILD_SHA="${SHA[pass]}" BUILD_NIGHTLY=true BUILD_OUT="$GREEN_OUT" "${VAPI[@]}" -- gates-report 2>"$TMP/err" ||
  fail "the report failed: $(cat "$TMP/err")"
OUT="$GREEN_OUT"
[[ "$(grec repo) $(grec kind) $(grec checked) $(grec result) $(grec run)" == "demo nightly ${SHA[pass]} pass https://gitlab.com/tacplus-dev/build/-/pipelines/1" ]] ||
  fail "$(cat "$OUT/gates-report/record")"
[[ "$(grec at)" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}Z$ ]] || fail "no time: $(cat "$OUT/gates-report/record")"
grep -q "gates ok" "$OUT/gates-report/log-tail" || fail "no log tail: $(cat "$OUT/gates-report/log-tail")"
for f in record log-tail; do
  grep -q "^package-put JOB-TOKEN: glcbt-stub gates-demo/latest/$f " "$TMP/api.log" || fail "$f not published: $(cat "$TMP/api.log")"
done
pass

NAME="gates-report: red gates, their reason; none when the gates job left no verdict (its runner lost)"
if build BUILD_SHA="${SHA[fail]}" -- gates 2>"$TMP/err"; then fail "a failing gate passed"; fi
RED_GATES="$OUT"
build BUILD_SHA="${SHA[fail]}" BUILD_NIGHTLY=true BUILD_OUT="$RED_GATES" "${VAPI[@]}" -- gates-report 2>"$TMP/err" || fail "the report failed: $(cat "$TMP/err")"
OUT="$RED_GATES"
[[ "$(grec result)" == fail && "$(grec why)" == "just gates exited 3"* ]] || fail "$(cat "$OUT/gates-report/record")"
build BUILD_SHA="${SHA[pass]}" BUILD_NIGHTLY=true "${VAPI[@]}" -- gates-report 2>"$TMP/err" || fail "the report failed: $(cat "$TMP/err")"
[[ "$(grec result)" == none && "$(grec why)" == "the gates job left no verdict"* ]] || fail "$(cat "$OUT/gates-report/record")"
grep -q "gates-demo/latest/record " "$TMP/api.log" || fail "no verdict is not published: $(cat "$TMP/api.log")"
pass

NAME="gates-report: the last green full check and the reds since, carried from the last record (looper#253)"
mkdir -p "$TMP/pkg/gates-demo/latest"
build BUILD_SHA="${SHA[pass]}" BUILD_NIGHTLY=true BUILD_OUT="$GREEN_OUT" "${VAPI[@]}" -- gates-report 2>"$TMP/err" || fail "the report failed: $(cat "$TMP/err")"
OUT="$GREEN_OUT"
[[ "$(grec green) $(grec reds)" == "${SHA[pass]} 0" ]] || fail "a green record is not its own last green: $(cat "$OUT/gates-report/record")"
grep -q "^package-get JOB-TOKEN: glcbt-stub gates-demo/latest/record" "$TMP/api.log" || fail "the last record is not read: $(cat "$TMP/api.log")"
cp "$OUT/gates-report/record" "$TMP/pkg/gates-demo/latest/record"
build BUILD_SHA="${SHA[fail]}" BUILD_NIGHTLY=true BUILD_OUT="$RED_GATES" "${VAPI[@]}" -- gates-report 2>"$TMP/err" || fail "the report failed: $(cat "$TMP/err")"
OUT="$RED_GATES"
[[ "$(grec result) $(grec green) $(grec reds)" == "fail ${SHA[pass]} 1" ]] || fail "a first red: $(cat "$OUT/gates-report/record")"
cp "$OUT/gates-report/record" "$TMP/pkg/gates-demo/latest/record"
build BUILD_SHA="${SHA[fail]}" BUILD_NIGHTLY=true BUILD_OUT="$RED_GATES" "${VAPI[@]}" -- gates-report 2>"$TMP/err" || fail "the report failed: $(cat "$TMP/err")"
OUT="$RED_GATES"
[[ "$(grec green) $(grec reds)" == "${SHA[pass]} 2" ]] || fail "a red run again: $(cat "$OUT/gates-report/record")"
cp "$OUT/gates-report/record" "$TMP/pkg/gates-demo/latest/record"
build BUILD_SHA="${SHA[pass]}" BUILD_NIGHTLY=true "${VAPI[@]}" -- gates-report 2>"$TMP/err" || fail "the report failed: $(cat "$TMP/err")"
[[ "$(grec result) $(grec green) $(grec reds)" == "none ${SHA[pass]} 2" ]] || fail "no verdict changes neither: $(cat "$OUT/gates-report/record")"
printf 'repo demo\nresult fail\ngreen not-a-commit\nreds many\n' > "$TMP/pkg/gates-demo/latest/record"
build BUILD_SHA="${SHA[fail]}" BUILD_NIGHTLY=true BUILD_OUT="$RED_GATES" "${VAPI[@]}" -- gates-report 2>"$TMP/err" || fail "the report failed: $(cat "$TMP/err")"
OUT="$RED_GATES"
[[ "$(grec reds)" == 1 && -z "$(grec green)" ]] || fail "an unreadable last record is taken: $(cat "$OUT/gates-report/record")"
rm -rf "$TMP/pkg/gates-demo"
pass

NAME="gates-report: only a nightly's: a build's or a release's gates are no verdict on main"
build BUILD_SHA="${SHA[pass]}" BUILD_OUT="$GREEN_OUT" "${VAPI[@]}" -- gates-report 2>"$TMP/err" || fail "the report failed: $(cat "$TMP/err")"
! grep -q '^package-put' "$TMP/api.log" || fail "published a build's gates: $(cat "$TMP/api.log")"
grep -q "not a nightly" "$TMP/err" || fail "$(cat "$TMP/err")"
pass

# --- the security checks (looper-scan, looper#49) ------------------------------------
NAME="plan: the child pipeline runs the security checks in the looper image, after the gates, of the run's kind"
build BUILD_SHA="${SHA[pass]}" -- plan 2>"$TMP/err" || fail "plan failed"
y="$OUT/build-gates.yml"
sed -n '/^security-demo:$/,/^[^ ]/p' "$y" > "$TMP/sec.yml"
grep -qxF '  image: "ghcr.io/tacplus-dev/looper:main"' "$TMP/sec.yml" || fail "not in the looper image: $(cat "$TMP/sec.yml")"
grep -qxF '  needs: [{job: gates, artifacts: true}]' "$TMP/sec.yml" || fail "not after the gates, with their generated code"
grep -qxF '  when: always' "$TMP/sec.yml" || fail "not run when the gates fail"
grep -qxF '    BUILD_SCAN_KIND: "build"' "$TMP/sec.yml" || fail "not a build's checks"
grep -qxF '    BUILD_BASE: ""' "$TMP/sec.yml" || fail "the security job is not given the base: $(cat "$TMP/sec.yml")"
grep -qxF '    - looper-build scan' "$TMP/sec.yml" || fail "does not run the security checks (looper-build scan): $(cat "$TMP/sec.yml")"
grep -qxF '    paths: [gates.log, build-verdict, built/, generated/, context/]' "$y" || fail "the gates keep no generated code"
grep -qxF '    KUBERNETES_CPU_REQUEST: "2"' "$TMP/sec.yml" || fail "a build's security job is not sized (BUILD_SCAN_REQUESTS, looper#207): $(cat "$TMP/sec.yml")"
build BUILD_SHA="${SHA[release]}" BUILD_TAG=v1.2.3 CI_COMMIT_TAG=demo/v1.2.3 -- plan 2>"$TMP/err" || fail "release plan failed"
grep -qxF '    BUILD_SCAN_KIND: "release"' "$OUT/build-gates.yml" || fail "not a release's checks"
sed -n '/^security-demo:$/,/^  script:$/p' "$OUT/build-gates.yml" | grep -qxF '    KUBERNETES_MEMORY_REQUEST: "10Gi"' || fail "release security request is not 10Gi"
pass

# looper#189: CodeQL ran out of memory in the build runner's default pod.
NAME="plan: a nightly's and a release's security job (CodeQL's) asks BUILD_SCAN_CODEQL_REQUESTS"
sec_vars() { sed -n '/^security-demo:$/,/^  script:$/p' "$OUT/build-gates.yml" | grep '^    KUBERNETES_' | sed 's/^ *//' | paste -sd' '; }
build BUILD_SHA= BUILD_NIGHTLY=true -- plan 2>"$TMP/err" || fail "nightly plan failed: $(cat "$TMP/err")"
[[ "$(sec_vars)" == 'KUBERNETES_CPU_REQUEST: "2" KUBERNETES_MEMORY_REQUEST: "10Gi" KUBERNETES_CPU_LIMIT: "3500m" KUBERNETES_MEMORY_LIMIT: "12Gi"' ]] ||
  fail "nightly: $(sec_vars)"
build BUILD_SHA="${SHA[release]}" BUILD_TAG=v1.2.3 CI_COMMIT_TAG=demo/v1.2.3 BUILD_SCAN_CODEQL_REQUESTS="1500m 6Gi 3 8Gi" -- plan 2>"$TMP/err" ||
  fail "release plan failed: $(cat "$TMP/err")"
[[ "$(sec_vars)" == 'KUBERNETES_CPU_REQUEST: "1500m" KUBERNETES_MEMORY_REQUEST: "6Gi" KUBERNETES_CPU_LIMIT: "3" KUBERNETES_MEMORY_LIMIT: "8Gi"' ]] ||
  fail "release: $(sec_vars)"
if build BUILD_SHA= BUILD_NIGHTLY=true BUILD_SCAN_CODEQL_REQUESTS="2 12Gi" -- plan 2>"$TMP/err"; then fail "planned with two of four"; fi
verdict_is "fail: BUILD_SCAN_CODEQL_REQUESTS '2 12Gi' is not"
if build BUILD_SHA= BUILD_NIGHTLY=true BUILD_SCAN_CODEQL_REQUESTS="2 16Gi 3500m 16Gi" -- plan 2>"$TMP/err"; then fail "planned past the ceilings"; fi
verdict_is "fail: BUILD_SCAN_CODEQL_REQUESTS '2 16Gi 3500m 16Gi' is past the build runner's ceilings (3500m 12Gi)"
pass

# looper#207: tacplus's security job ran 49 minutes in the runner's default 1-CPU pod.
NAME="plan: a build's security job asks BUILD_SCAN_REQUESTS_<repo>, else BUILD_SCAN_REQUESTS, never the runner's 1-CPU default"
build BUILD_SHA="${SHA[pass]}" -- plan 2>"$TMP/err" || fail "plan failed: $(cat "$TMP/err")"
[[ "$(sec_vars)" == 'KUBERNETES_CPU_REQUEST: "2" KUBERNETES_MEMORY_REQUEST: "8Gi" KUBERNETES_CPU_LIMIT: "3500m" KUBERNETES_MEMORY_LIMIT: "12Gi"' ]] ||
  fail "build: $(sec_vars)"
build BUILD_SHA="${SHA[pass]}" BUILD_SCAN_REQUESTS="1 4Gi 2 6Gi" BUILD_SCAN_REQUESTS_other="3 10Gi 3500m 12Gi" -- plan 2>"$TMP/err" ||
  fail "plan failed: $(cat "$TMP/err")"
[[ "$(sec_vars)" == 'KUBERNETES_CPU_REQUEST: "1" KUBERNETES_MEMORY_REQUEST: "4Gi" KUBERNETES_CPU_LIMIT: "2" KUBERNETES_MEMORY_LIMIT: "6Gi"' ]] ||
  fail "BUILD_SCAN_REQUESTS, another repository's set: $(sec_vars)"
build BUILD_SHA="${SHA[pass]}" BUILD_SCAN_REQUESTS="1 4Gi 2 6Gi" BUILD_SCAN_REQUESTS_demo="3 10Gi 3500m 12Gi" -- plan 2>"$TMP/err" ||
  fail "plan failed: $(cat "$TMP/err")"
[[ "$(sec_vars)" == 'KUBERNETES_CPU_REQUEST: "3" KUBERNETES_MEMORY_REQUEST: "10Gi" KUBERNETES_CPU_LIMIT: "3500m" KUBERNETES_MEMORY_LIMIT: "12Gi"' ]] ||
  fail "BUILD_SCAN_REQUESTS_demo: $(sec_vars)"
# A nightly's and a release's run CodeQL: BUILD_SCAN_CODEQL_REQUESTS sizes them.
build BUILD_SHA= BUILD_NIGHTLY=true BUILD_SCAN_REQUESTS_demo="3 10Gi 3500m 12Gi" -- plan 2>"$TMP/err" || fail "nightly plan failed: $(cat "$TMP/err")"
[[ "$(sec_vars)" == 'KUBERNETES_CPU_REQUEST: "2" KUBERNETES_MEMORY_REQUEST: "10Gi" KUBERNETES_CPU_LIMIT: "3500m" KUBERNETES_MEMORY_LIMIT: "12Gi"' ]] ||
  fail "nightly: $(sec_vars)"
if build BUILD_SHA="${SHA[pass]}" BUILD_SCAN_REQUESTS="2 8Gi" -- plan 2>"$TMP/err"; then fail "planned with two of four"; fi
verdict_is "fail: BUILD_SCAN_REQUESTS '2 8Gi' is not"
if build BUILD_SHA="${SHA[pass]}" BUILD_SCAN_REQUESTS_demo="2 8Gi 4 12Gi" -- plan 2>"$TMP/err"; then fail "planned past the ceilings"; fi
verdict_is "fail: BUILD_SCAN_REQUESTS_demo '2 8Gi 4 12Gi' is past the build runner's ceilings (3500m 12Gi)"
pass

# looper#202: tacplus's gates were OOM-killed in the runner's default pod (8Gi).
NAME="plan: the gates job asks BUILD_GATES_REQUESTS_<repo>, else the runner's defaults"
gates_vars() { sed -n '/^gates:$/,/^  script:$/p' "$OUT/build-gates.yml" | grep '^    KUBERNETES_' | sed 's/^ *//' | paste -sd' '; }
build BUILD_SHA="${SHA[pass]}" -- plan 2>"$TMP/err" || fail "plan failed: $(cat "$TMP/err")"
[[ -z "$(gates_vars)" ]] || fail "unset, the gates job is sized: $(gates_vars)"
build BUILD_SHA="${SHA[pass]}" BUILD_GATES_REQUESTS_other="1 1Gi 1 1Gi" -- plan 2>"$TMP/err" || fail "plan failed: $(cat "$TMP/err")"
[[ -z "$(gates_vars)" ]] || fail "another repository's setting sized it: $(gates_vars)"
build BUILD_SHA="${SHA[pass]}" BUILD_GATES_REQUESTS_demo="3 12Gi 3500m 12Gi" -- plan 2>"$TMP/err" || fail "plan failed: $(cat "$TMP/err")"
[[ "$(gates_vars)" == 'KUBERNETES_CPU_REQUEST: "3" KUBERNETES_MEMORY_REQUEST: "12Gi" KUBERNETES_CPU_LIMIT: "3500m" KUBERNETES_MEMORY_LIMIT: "12Gi"' ]] ||
  fail "build: $(gates_vars)"
sed -n '/^security-demo:$/,/^  script:$/p' "$OUT/build-gates.yml" | grep -q 'KUBERNETES_MEMORY_REQUEST: "12Gi"' && fail "the security job took the gates' size"
build BUILD_SHA= BUILD_NIGHTLY=true BUILD_GATES_REQUESTS_demo="1500m 10Gi 3 10Gi" -- plan 2>"$TMP/err" || fail "nightly plan failed: $(cat "$TMP/err")"
[[ "$(gates_vars)" == 'KUBERNETES_CPU_REQUEST: "1500m" KUBERNETES_MEMORY_REQUEST: "10Gi" KUBERNETES_CPU_LIMIT: "3" KUBERNETES_MEMORY_LIMIT: "10Gi"' ]] ||
  fail "nightly: $(gates_vars)"
if build BUILD_SHA="${SHA[pass]}" BUILD_GATES_REQUESTS_demo="2 12Gi" -- plan 2>"$TMP/err"; then fail "planned with two of four"; fi
verdict_is "fail: BUILD_GATES_REQUESTS_demo '2 12Gi' is not \"<cpu> <memory> <cpu limit> <memory limit>\""
if build BUILD_SHA="${SHA[pass]}" BUILD_GATES_REQUESTS_demo="2 12Gi 4 12Gi" -- plan 2>"$TMP/err"; then fail "planned past the CPU ceiling"; fi
verdict_is "fail: BUILD_GATES_REQUESTS_demo '2 12Gi 4 12Gi' is past the build runner's ceilings (3500m 12Gi)"
if build BUILD_SHA="${SHA[pass]}" BUILD_GATES_REQUESTS_demo="2 13000Mi 3 13000Mi" -- plan 2>"$TMP/err"; then fail "planned past the memory ceiling"; fi
verdict_is "fail: BUILD_GATES_REQUESTS_demo '2 13000Mi 3 13000Mi' is past the build runner's ceilings"
if build BUILD_SHA="${SHA[pass]}" BUILD_GATES_REQUESTS_demo="3 8Gi 2 8Gi" -- plan 2>"$TMP/err"; then fail "planned a request over its limit"; fi
verdict_is "fail: BUILD_GATES_REQUESTS_demo '3 8Gi 2 8Gi' asks more than its limit"
build BUILD_SHA="${SHA[pass]}" BUILD_RUNNER_CEILINGS="8 32Gi" BUILD_GATES_REQUESTS_demo="4 16G 8 32Gi" -- plan 2>"$TMP/err" ||
  fail "plan failed within BUILD_RUNNER_CEILINGS: $(cat "$TMP/err")"
pass

NAME="plan: a nightly scans the main branch as it is, and is no release"
build BUILD_SHA= BUILD_NIGHTLY=true -- plan 2>"$TMP/err" || fail "nightly plan failed: $(cat "$OUT/build-verdict" "$TMP/err" 2>/dev/null)"
! grep -q ghs_checkout "$SRV/log" || fail "GitHub got the checkout's credential: $(cat "$SRV/log")"
main_sha="$(git -C "$work" rev-parse main)"
grep -qxF "    BUILD_SHA: \"$main_sha\"" "$OUT/build-gates.yml" || fail "not main's head $main_sha"
grep -qxF '    BUILD_SCAN_KIND: "nightly"' "$OUT/build-gates.yml" || fail "not a nightly's checks"
if build BUILD_SHA= -- plan 2>"$TMP/err"; then fail "planned without a commit"; fi
verdict_is "fail: BUILD_SHA ''"
if build BUILD_SHA="${SHA[pass]}" BUILD_NIGHTLY=true BUILD_TAG=v1.2.3 -- plan 2>"$TMP/err"; then fail "a nightly release"; fi
verdict_is "fail: a nightly build is not a release"
pass

# One nightly for the org (looper#164): GitLab allows a project 10 pipeline
# schedules (tacplus-dev/cloud#65), so a nightly with no repository is one
# pipeline whose plan lists the repositories that pin their build image on
# main, as the cutover reads a pin, and fans out a child pipeline to each.
# The installation's repositories: page 1 full (100), page 2 the rest; demo
# pins with tacplus.lock, late with build.lock, other with both; bare pins
# nothing; old is archived and elsewhere another owner's: neither is read.
fanout_repos() { # page name[:archived|:owner]...
  local page="$1" r; shift
  { printf '{"total_count": 101, "repositories": ['
    for r in "$@"; do
      printf '{"name": "%s", "owner": {"login": "%s"}, "archived": %s},' "${r%%:*}" \
        "$([[ "$r" == *:owner ]] && echo someone || echo tacplus-dev)" "$([[ "$r" == *:archived ]] && echo true || echo false)"
    done | sed 's/,$//'
    printf ']}\n'; } > "$TMP/installation-$page"
}
fanout_fixture() {
  rm -rf "$TMP/pins"; mkdir -p "$TMP/pins/demo" "$TMP/pins/late" "$TMP/pins/other" "$TMP/pins/old"
  echo 200 > "$TMP/pins/demo/tacplus.lock"; echo 200 > "$TMP/pins/late/build.lock"
  echo 200 > "$TMP/pins/other/tacplus.lock"; echo 200 > "$TMP/pins/other/build.lock"; echo 200 > "$TMP/pins/old/tacplus.lock"
  local fill=() i; for i in $(seq 95); do fill+=("unpinned-$i"); done
  fanout_repos 1 other bare old:archived demo elsewhere:owner "${fill[@]}"
  fanout_repos 2 late
}
FANOUT=(BUILD_REPO= BUILD_SHA= BUILD_NIGHTLY=true CI_JOB_IMAGE="ghcr.io/tacplus-dev/looper@$DIGEST_A")

NAME="plan: a nightly with no repository fans out, one child pipeline per pinned repository, none for another (looper#164)"
fanout_fixture
build "${FANOUT[@]}" -- plan 2>"$TMP/err" || fail "fan-out plan failed: $(cat "$OUT/build-verdict" "$TMP/err" 2>/dev/null)"
y="$OUT/build-gates.yml"
jobs="$(grep -oE '^[A-Za-z][^:]*:' "$y" | paste -sd' ' -)"
[[ "$jobs" == "default: stages: nightly-plan-demo: nightly-demo: nightly-plan-late: nightly-late: nightly-plan-other: nightly-other:" ]] ||
  fail "not one child per pinned repository: $jobs"
grep -qxF 'token {"permissions":{"contents":"read","metadata":"read"}}' "$TMP/api.log" ||
  fail "the listing's token is not contents read-only: $(grep '^token' "$TMP/api.log")"
grep -qF 'installation-repos Bearer '"$READ_TOKEN"' page=2' "$TMP/api.log" || fail "the listing's second page was not read"
! grep -qE '^contents .* (old|elsewhere) ' "$TMP/api.log" || fail "read the pin of an archived or another owner's repository"
grep -qxF "contents Bearer $READ_TOKEN bare build.lock" "$TMP/api.log" || fail "bare's build.lock was not read"
grep -qxF "contents Bearer $READ_TOKEN other tacplus.lock" "$TMP/api.log" || fail "other's tacplus.lock was not read"
for r in demo late other; do
  sed -n "/^nightly-plan-$r:\$/,/^[^ ]/p" "$y" | sed '$d' > "$TMP/plan-$r.yml"
  for l in "  stage: plan" "  image: \"ghcr.io/tacplus-dev/looper@$DIGEST_A\"" '  tags: [arm64, build]' '    GIT_STRATEGY: none' \
           "    BUILD_REPO: \"$r\"" '    BUILD_SHA: ""' '    BUILD_ORG: "tacplus-dev"' '    BUILD_NIGHTLY: "true"' \
           '    - looper-build plan' '    paths: [build-gates.yml, build-verdict]'; do
    grep -qxF -- "$l" "$TMP/plan-$r.yml" || fail "nightly-plan-$r lacks '$l': $(cat "$TMP/plan-$r.yml")"
  done
  sed -n "/^nightly-$r:\$/,/^[^ ]/p" "$y" > "$TMP/child-$r.yml"
  for l in "  stage: nightly" '      - artifact: build-gates.yml' "        job: nightly-plan-$r" '    strategy: depend' \
           '    forward:' '      yaml_variables: false' '      pipeline_variables: false'; do
    grep -qxF -- "$l" "$TMP/child-$r.yml" || fail "nightly-$r lacks '$l': $(cat "$TMP/child-$r.yml")"
  done
done
# A nightly sets no commit status: it is no commit's verdict.
! grep -q 'looper-build status' "$y" || fail "the fan-out sets a commit status: $(grep -n 'looper-build status' "$y")"
[[ ! -e "$OUT/build-verdict" ]] || fail "the fan-out plan wrote a verdict: $(cat "$OUT/build-verdict")"
# Valid as GitLab reads it (its schema, looper-ci-lint, looper#94).
"$ROOT/looper-ci-lint" "$y" > "$TMP/lint" 2>&1 || fail "the fan-out pipeline is not valid GitLab CI: $(cat "$TMP/lint")"
pass

NAME="fan-out: each child is exactly today's nightly of its repository, and one's failure does not stop the others"
# Each child needs its own plan alone: GitLab runs a job once its needs are
# done, whatever another child's plan or pipeline did (strategy: depend: its
# pipeline's result is its trigger job's, the fan-out's red when one is).
for r in demo late other; do
  needs="$(grep '^  needs:' "$TMP/child-$r.yml")"
  [[ "$needs" == "  needs: [nightly-plan-$r]" ]] || fail "nightly-$r needs more than its own plan: $needs"
  ! grep -q '^  needs:\|^  when:\|^  allow_failure:' "$TMP/plan-$r.yml" || fail "nightly-plan-$r waits on another job: $(cat "$TMP/plan-$r.yml")"
done
grep -qxF 'stages: [plan, nightly]' "$y" || fail "no stages: $(grep stages "$y")"
# Its jobs retried as the child's: a job whose image could not be pulled too (looper#173).
grep -A3 -xF 'default:' "$y" | paste -sd'|' - | grep -qxF 'default:|  retry:|    max: 2|    when: [runner_system_failure, scheduler_failure, unknown_failure, runner_external_dependency_failure, api_failure]' ||
  fail "the fan-out's jobs are not retried when their runner is lost or their image not pulled: $(head -8 "$y")"
cp "$y" "$TMP/fanout.yml"
# demo's plan job, as the child pipeline runs it, writes today's nightly of demo.
build BUILD_SHA= BUILD_NIGHTLY=true -- plan 2>"$TMP/err" || fail "the nightly of demo failed: $(cat "$TMP/err")"
cp "$OUT/build-gates.yml" "$TMP/nightly-demo.yml"
v=(); while read -r l; do v+=("$l"); done < <(sed -n 's/^    \(BUILD_[A-Z]*\): "\(.*\)"$/\1=\2/p' "$TMP/plan-demo.yml")
build "${v[@]}" -- plan 2>"$TMP/err" || fail "demo's plan job failed: $(cat "$TMP/err")"
cmp -s "$OUT/build-gates.yml" "$TMP/nightly-demo.yml" || fail "demo's child is not its nightly: $(diff "$TMP/nightly-demo.yml" "$OUT/build-gates.yml" | head)"
# late's (no main to read here) fails in its own plan job, with its own verdict.
v=(); while read -r l; do v+=("$l"); done < <(sed -n 's/^    \(BUILD_[A-Z]*\): "\(.*\)"$/\1=\2/p' "$TMP/plan-late.yml")
if build "${v[@]}" -- plan 2>"$TMP/err"; then fail "late's plan passed with no repository"; fi
verdict_is "fail: tacplus-dev/late has no main branch to scan"
pass

NAME="fan-out: a listing or a pin it cannot read, or no pinned repository, is a fail verdict, never a nightly of fewer"
fanout_fixture; rm "$TMP/installation-2"
if build "${FANOUT[@]}" -- plan 2>"$TMP/err"; then fail "fanned out without the listing's second page"; fi
verdict_is "fail: cannot list the repositories of tacplus-dev"
[[ ! -e "$OUT/build-gates.yml" ]] || fail "wrote a fan-out"
fanout_fixture; mkdir -p "$TMP/pins/bare"; echo 502 > "$TMP/pins/bare/build.lock"
if build "${FANOUT[@]}" -- plan 2>"$TMP/err"; then fail "fanned out without bare's pin"; fi
verdict_is "fail: cannot tell whether tacplus-dev/bare pins its build image: GitHub answered 502 for build.lock"
fanout_fixture; rm -rf "$TMP/pins"
if build "${FANOUT[@]}" -- plan 2>"$TMP/err"; then fail "fanned out to nothing"; fi
verdict_is "fail: no repository of tacplus-dev pins its build image on main"
# A nightly names a repository, or none and no commit: a commit with no repository is refused.
if build "${FANOUT[@]}" BUILD_SHA="${SHA[pass]}" -- plan 2>"$TMP/err"; then fail "a nightly of a commit of no repository"; fi
verdict_is "fail: BUILD_REPO ''"
rm -rf "$TMP/pins" "$TMP/installation-"*
pass

# The nightly never takes every build slot (looper#185: at 03:00Z its children
# held all of them, and tacplus#340's land build got no runner in 15 min): it
# runs BUILD_NIGHTLY_SLOTS repositories at a time, each one's plan and child
# pipeline holding its slot's resource group (a trigger with strategy: depend
# holds it until its pipeline is done), and the next waits for the slot.
NAME="fan-out: a few repositories at a time, each in its slot's resource group, its plan and its child pipeline (looper#185)"
fanout_fixture
build "${FANOUT[@]}" -- plan 2>"$TMP/err" || fail "fan-out plan failed: $(cat "$OUT/build-verdict" "$TMP/err" 2>/dev/null)"
y="$OUT/build-gates.yml"
for j in nightly-plan-demo nightly-demo nightly-plan-late nightly-late nightly-plan-other nightly-other; do
  rg="$(sed -n "/^$j:\$/,/^[^ ]/p" "$y" | grep '^  resource_group:')"
  [[ "$rg" == "  resource_group: nightly-slot-0" ]] || fail "$j is not in the one slot by default: '$rg'"
done
grep -q "plan: the nightly of 3 repositories .* 1 at a time" "$TMP/err" || fail "the plan does not say how many at a time: $(cat "$TMP/err")"
# Each repository's plan gets the report slots its gates hold (looper#209): the child has none of the root's variables.
fanout_fixture
build "${FANOUT[@]}" BUILD_REPORT_SLOTS=3 BUILD_POOL_NODES=2 -- plan 2>"$TMP/err" || fail "fan-out plan failed: $(cat "$OUT/build-verdict" "$TMP/err" 2>/dev/null)"
v="$(sed -n "/^nightly-plan-demo:\$/,/^[^ ]/p" "$OUT/build-gates.yml")"
grep -qxF '    BUILD_REPORT_SLOTS: "3"' <<<"$v" && grep -qxF '    BUILD_POOL_NODES: "2"' <<<"$v" || fail "a repository's nightly plan lacks the report slots: $v"
fanout_fixture
build "${FANOUT[@]}" BUILD_NIGHTLY_SLOTS=2 -- plan 2>"$TMP/err" || fail "fan-out plan failed: $(cat "$OUT/build-verdict" "$TMP/err" 2>/dev/null)"
y="$OUT/build-gates.yml"
for js in demo:0 late:1 other:0; do
  for j in "nightly-plan-${js%:*}" "nightly-${js%:*}"; do
    rg="$(sed -n "/^$j:\$/,/^[^ ]/p" "$y" | grep '^  resource_group:')"
    [[ "$rg" == "  resource_group: nightly-slot-${js#*:}" ]] || fail "$j is not in slot ${js#*:} of 2: '$rg'"
  done
done
"$ROOT/looper-ci-lint" "$y" > "$TMP/lint" 2>&1 || fail "the fan-out pipeline is not valid GitLab CI: $(cat "$TMP/lint")"
for s in 0 x -1 101; do
  fanout_fixture
  if build "${FANOUT[@]}" BUILD_NIGHTLY_SLOTS="$s" -- plan 2>"$TMP/err"; then fail "fanned out $s at a time"; fi
  verdict_is "fail: BUILD_NIGHTLY_SLOTS '$s' is not a number of repositories at a time (1 to 100)"
done
rm -rf "$TMP/pins" "$TMP/installation-"*
pass

# A nightly that starts a day late is superseded (looper#281: the 2026-11-27
# 03:08Z nightly waited for a runner until 2026-11-28 17:13Z, and held its
# slot's queue behind it): a repository's plan, once its pipeline is
# BUILD_NIGHTLY_STALE seconds old (default 20h, under the day between two
# nightlies), builds nothing and lets its slot go at once, green: the next
# nightly scans main as it is then.
NAME="plan: a repository's nightly that starts BUILD_NIGHTLY_STALE after its pipeline was made builds nothing, so a stale nightly cannot hold the queue past the next one (looper#281)"
for h in 21 25; do
  build BUILD_SHA= BUILD_NIGHTLY=true CI_PIPELINE_CREATED_AT="$(date -u -d "-$h hours" +%Y-%m-%dT%H:%M:%SZ)" -- plan 2>"$TMP/err" ||
    fail "a stale nightly's plan failed: $(cat "$OUT/build-verdict" "$TMP/err" 2>/dev/null)"
  jobs="$(grep -oE '^[A-Za-z][^:]*:' "$OUT/build-gates.yml" | paste -sd' ' -)"
  [[ "$jobs" == "default: superseded:" ]] || fail "a nightly ${h}h late still builds: $jobs"
  grep -qxF '  tags: [arm64, build]' "$OUT/build-gates.yml" || fail "superseded is not on the nightly's tags: $(cat "$OUT/build-gates.yml")"
  ! grep -q 'resource_group' "$OUT/build-gates.yml" || fail "superseded holds a slot: $(cat "$OUT/build-gates.yml")"
  grep -q "nightly: demo's pipeline was made ${h}h.* ago: superseded by the next nightly (BUILD_NIGHTLY_STALE 20h)" "$TMP/err" || fail "not said: $(cat "$TMP/err")"
  [[ ! -e "$OUT/build-verdict" ]] || fail "a superseded nightly wrote a verdict: $(cat "$OUT/build-verdict")"
  ! grep -q '^token ' "$TMP/api.log" || fail "a superseded nightly asked for a token: $(cat "$TMP/api.log")"
  "$ROOT/looper-ci-lint" "$OUT/build-gates.yml" > "$TMP/lint" 2>&1 || fail "not valid GitLab CI: $(cat "$TMP/lint")"
done
# On time, late but under it, or an unreadable creation time: it builds.
for c in "$(date -u -d '-19 hours' +%Y-%m-%dT%H:%M:%SZ)" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" garbage ""; do
  build BUILD_SHA= BUILD_NIGHTLY=true CI_PIPELINE_CREATED_AT="$c" -- plan 2>"$TMP/err" || fail "the nightly ('$c') failed: $(cat "$TMP/err")"
  grep -q '^gates:$' "$OUT/build-gates.yml" || fail "a nightly made at '$c' does not build: $(grep -oE '^[a-z][^:]*:' "$OUT/build-gates.yml")"
done
build BUILD_SHA= BUILD_NIGHTLY=true BUILD_NIGHTLY_STALE=3600 CI_PIPELINE_CREATED_AT="$(date -u -d '-2 hours' +%Y-%m-%dT%H:%M:%SZ)" -- plan 2>"$TMP/err" || fail "$(cat "$TMP/err")"
grep -q '^superseded:$' "$OUT/build-gates.yml" || fail "BUILD_NIGHTLY_STALE is not read: $(grep -oE '^[a-z][^:]*:' "$OUT/build-gates.yml")"
# Never a verify run, a release, a report's or a land's build: only a nightly is superseded by the next.
build BUILD_SHA= BUILD_VERIFY=true "${VAPI[@]}" CI_PIPELINE_CREATED_AT="$(date -u -d '-25 hours' +%Y-%m-%dT%H:%M:%SZ)" -- plan 2>"$TMP/err" || fail "$(cat "$TMP/err")"
! grep -q '^superseded:$' "$OUT/build-gates.yml" || fail "a verify run was superseded"
build BUILD_SHA="${SHA[pass]}" CI_PIPELINE_CREATED_AT="$(date -u -d '-25 hours' +%Y-%m-%dT%H:%M:%SZ)" -- plan 2>"$TMP/err" || fail "$(cat "$TMP/err")"
! grep -q '^superseded:$' "$OUT/build-gates.yml" || fail "a build was superseded"
for s in 0 x -1; do
  if build BUILD_SHA= BUILD_NIGHTLY=true BUILD_NIGHTLY_STALE="$s" -- plan 2>"$TMP/err"; then fail "a nightly stale after '$s'"; fi
  verdict_is "fail: BUILD_NIGHTLY_STALE '$s' is not a number of seconds"
done
pass

# Its jobs run on the nightly's tags, BUILD_NIGHTLY_TAGS (default the build
# runner's): a runner entry of their own, whose concurrent leaves the build
# pool to the lands (the cluster's runner file). A build, a land's, never does.
NAME="plan: a nightly's jobs, the fan-out's and each child's, on the nightly's tags; a build's never (looper#185)"
fanout_fixture
build "${FANOUT[@]}" BUILD_NIGHTLY_TAGS="arm64, build-nightly" -- plan 2>"$TMP/err" || fail "fan-out plan failed: $(cat "$OUT/build-verdict" "$TMP/err" 2>/dev/null)"
y="$OUT/build-gates.yml"
[[ "$(grep '^  tags:' "$y" | sort -u)" == "  tags: [arm64, build-nightly]" ]] || fail "the fan-out's jobs not on the nightly's tags: $(grep -n '^  tags:' "$y")"
grep -qxF '    BUILD_NIGHTLY_TAGS: "arm64, build-nightly"' "$y" || fail "the child plans do not get the nightly's tags: $(cat "$y")"
build BUILD_SHA= BUILD_NIGHTLY=true BUILD_NIGHTLY_TAGS="arm64, build-nightly" -- plan 2>"$TMP/err" || fail "nightly plan failed: $(cat "$TMP/err")"
[[ "$(grep '^  tags:' "$OUT/build-gates.yml" | sort -u)" == "  tags: [arm64, build-nightly]" ]] ||
  fail "a nightly's jobs not on the nightly's tags: $(grep -n '^  tags:' "$OUT/build-gates.yml")"
build BUILD_SHA= BUILD_NIGHTLY=true -- plan 2>"$TMP/err" || fail "nightly plan failed: $(cat "$TMP/err")"
[[ "$(grep '^  tags:' "$OUT/build-gates.yml" | sort -u)" == "  tags: [arm64, build]" ]] ||
  fail "a nightly's jobs not on the build runner's tags by default: $(grep -n '^  tags:' "$OUT/build-gates.yml")"
build BUILD_SHA="${SHA[pass]}" BUILD_NIGHTLY_TAGS="arm64, build-nightly" -- plan 2>"$TMP/err" || fail "plan failed: $(cat "$TMP/err")"
[[ "$(grep '^  tags:' "$OUT/build-gates.yml" | sort -u)" == "  tags: [arm64, build]" ]] ||
  fail "a build's jobs on the nightly's tags: $(grep -n '^  tags:' "$OUT/build-gates.yml")"
rm -rf "$TMP/pins" "$TMP/installation-"*
pass

NAME="ci/build.gitlab-ci.yml: the nightly runs one repository at a time, on its tags"
civar() { sed -n "s/^  $1: \"\(.*\)\"\$/\1/p" "$ROOT/ci/build.gitlab-ci.yml"; }
[[ "$(civar BUILD_NIGHTLY_SLOTS)" == 1 ]] || fail "BUILD_NIGHTLY_SLOTS is '$(civar BUILD_NIGHTLY_SLOTS)', not 1"
[[ "$(civar BUILD_NIGHTLY_TAGS)" =~ ^arm64,\ build(-nightly)?$ ]] || fail "BUILD_NIGHTLY_TAGS is '$(civar BUILD_NIGHTLY_TAGS)'"
pass

NAME="pipeline: a nightly with no repository (a schedule, or the API) is the fan-out, from the sources a nightly has"
w="$(sed -n '/^workflow:$/,/^[^ w]/p' "$ROOT/ci/build.gitlab-ci.yml")"
grep -qF '    - if: $CI_PIPELINE_SOURCE =~ /^(api|web|trigger|schedule)$/ && $BUILD_REPO == "" && $BUILD_SHA == "" && $BUILD_NIGHTLY == "true"' <<<"$w" ||
  fail "no fan-out rule: $w"
grep -qF '    - if: $CI_PIPELINE_SOURCE =~ /^(api|web|trigger|schedule)$/ && $BUILD_REPO != "" && $BUILD_NIGHTLY == "true"' <<<"$w" ||
  fail "the nightly of one repository is gone: $w"
pass

# GitLab passes a trigger job's variables, the pipeline's global ones among
# them, to the child pipeline, over the child's own: a nightly's BUILD_SHA, ""
# in the parent, would undo the sha the plan wrote (looper#138).
NAME="pipeline: the child pipeline runs on the commit the plan resolved, not the parent's empty sha"
g="$(sed -n '/^gates:$/,/^[^ ]/p' "$ROOT/ci/build.gitlab-ci.yml" | sed '$d')"
grep -qxF '        job: plan' <<<"$g" || fail "no gates trigger job: $g"
grep -qxF '    forward:' <<<"$g" || fail "the gates trigger forwards the parent's variables: $g"
grep -qxF '      yaml_variables: false' <<<"$g" || fail "the gates trigger forwards the parent's BUILD_SHA: $g"
grep -qxF '      pipeline_variables: false' <<<"$g" || fail "the gates trigger forwards the parent's pipeline variables: $g"
pass

NAME="gates: the code a generated recipe writes, the release jars and every tacplus.yaml's generated tree whole are the gates' artifact, for the security checks"
build BUILD_SHA="${SHA[generated]}" -- gates 2>"$TMP/err" || fail "gates failed: $(cat "$TMP/err")"
[[ "$(cat "$OUT/generated/model/model.go")" == "package model" ]] || fail "no generated code: $(ls -R "$OUT")"
# The generated tree's .json and .md a src/registry.rs include_str!s (looper#155), a .yaml a client's generates;
# not a .json outside a generated tree, nor a generated tree's dependencies.
[[ "$(cd "$OUT/built" && find . -type f | LC_ALL=C sort | tr '\n' ' ')" == "./client/gen/model/openapi.yaml ./gen/spec.go ./svc/build/libs/svc-1.0.jar ./target/classes/x/A.class ./target/demo-1.0.jar ./target/generated-sources/m/Cargo.toml ./target/generated-sources/model/AGENT.md ./target/generated-sources/model/registry.json ./target/generated-sources/model/src/lib.rs " ]] ||
  fail "built: $(cd "$OUT/built" && find . -type f)"
[[ "$(cat "$OUT/built/target/generated-sources/model/registry.json")" == "{}" ]] || fail "registry.json not kept as written"
build BUILD_SHA="${SHA[pass]}" -- gates 2>"$TMP/err" || fail "gates failed"
[[ ! -e "$OUT/generated" ]] || fail "generated code without a recipe"
pass

# looper-scan, as the security job runs it: the stub scanners unless the real
# ones are here, the build project's API (its package registry) at gitlab.example.
SCAN_API=(CI_API_V4_URL=https://gitlab.example/api/v4 CI_PROJECT_ID=42)
scan() { # [VAR=value...] -- args
  local e=(); while [[ "$1" != -- ]]; do e+=("$1"); shift; done; shift
  local p=(PATH="$TMP/bin:$SB:$PATH")
  ((REAL_SCAN)) && p=(PATH="$TMP/bin:$PATH" HTTPS_PROXY=)
  : > "$TMP/scan-env"; : > "$TMP/codeql.log"
  CMD="$ROOT/looper-scan" build "${p[@]}" "${SCAN_API[@]}" "${e[@]}" -- "$@"
}
scan_verdict_is() { # expected (a prefix)
  [[ -f "$OUT/security/verdict" ]] || fail "no security/verdict: $(tail -5 "$TMP/err")"
  [[ "$(cat "$OUT/security/verdict")" == "$1"* ]] || fail "verdict '$(cat "$OUT/security/verdict")', expected '$1...'"
}
blocking() { jq -r '[.[] | select(.blocking) | .tool + " " + .id + " " + .where] | join("\n")' "$OUT/security/findings.json"; }
echo "(security checks with $( ((REAL_SCAN)) && echo "the real scanners" || echo "stub scanners"))"

NAME="security: a clean commit passes, with its reports, SBOM and what it was checked against"
scan BUILD_SHA="${SHA[scanclean]}" -- run 2>"$TMP/err" || fail "the clean commit failed: $(tail -20 "$TMP/err")"
scan_verdict_is pass
s="$OUT/security"
jq -e 'type == "array" and length == 0' "$s/findings.json" >/dev/null || fail "findings: $(cat "$s/findings.json")"
jq -e '.version == "2.1.0" and (.runs | type == "array")' "$s/findings.sarif" >/dev/null || fail "no SARIF"
[[ -s "$s/sbom.cdx.json" && -s "$s/sbom.spdx.json" ]] || fail "no SBOM"
jq -e '."osv-scanner".queried_at and .govulncheck.db_last_modified and .semgrep.rules' "$s/databases.json" >/dev/null ||
  fail "databases: $(cat "$s/databases.json")"
grep -q '^### Checked against' "$s/summary.md" || fail "summary: $(cat "$s/summary.md")"
# Its run, under its header (looper#210): the commit is main's night after night, the pipeline and the time are not.
sed -n 3p "$s/summary.md" | grep -qE '^Pipeline https://gitlab\.com/tacplus-dev/build/-/pipelines/1, started [0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}Z\.$' ||
  fail "no run under its header: $(head -4 "$s/summary.md")"
ls "$s/raw" | grep -q '^osv-scanner-source.json$' || fail "no raw report: $(ls "$s/raw")"
! ls "$s/raw" | grep -q '^trivy\|^codeql' || fail "a build ran the nightly's tools: $(ls "$s/raw")"
grep -qxF "package-get JOB-TOKEN: glcbt-stub security-demo/nightly/findings.json" "$TMP/api.log" ||
  fail "the last nightly's findings were not asked for with the job token: $(cat "$TMP/api.log")"
[[ ! -e "$KEY" ]] || fail "the app's key file is still there"
((REAL_SCAN)) || grep -qxF "osv-scanner job-token=none key=none" "$TMP/scan-env" || fail "a scanner saw: $(cat "$TMP/scan-env")"
pass

NAME="security: a planted vulnerable pin fails the build"
if scan BUILD_SHA="${SHA[scanvuln]}" -- run 2>"$TMP/err"; then fail "passed"; fi
scan_verdict_is "fail: "
grep -q "security finding(s) the policy fails" "$OUT/security/verdict" || fail "$(cat "$OUT/security/verdict")"
blocking | grep -q '^osv-scanner GO-[0-9-]* golang.org/x/text@0.3.0 (go.mod)$' || fail "no blocking OSV finding: $(blocking)"
if ((REAL_SCAN)); then
  blocking | grep -q '^govulncheck GO-2021-0113 golang.org/x/text@v0.3.0 (go.mod, called: golang.org/x/text/language.Parse)$' || fail "$(blocking)"
else
  [[ "$(blocking)" == "govulncheck GO-2021-0113 golang.org/x/text@v0.3.0 (go.mod, called: golang.org/x/text/language.Parse)
osv-scanner GO-2021-0113 golang.org/x/text@0.3.0 (go.mod)" ]] || fail "blocking: $(blocking)"
  # Without a score, or a fix, a finding is reported and does not fail.
  jq -e '.[] | select(.id == "GO-2026-5970") | .severity == "UNKNOWN" and .fix == false and .blocking == false' \
    "$OUT/security/findings.json" >/dev/null || fail "$(cat "$OUT/security/findings.json")"
  jq -e '.[] | select(.tool == "osv-scanner" and .id == "GO-2021-0113") | .aliases == ["CVE-2021-38561", "GHSA-ppp9-7jff-5vj2"] and .new' \
    "$OUT/security/findings.json" >/dev/null || fail "aliases: $(cat "$OUT/security/findings.json")"
fi
jq -e '[.runs[].results[] | select(.level == "error")] | length >= 2' "$OUT/security/findings.sarif" >/dev/null || fail "SARIF"
grep -q '^### Failing the policy' "$OUT/security/summary.md" || fail "$(cat "$OUT/security/summary.md")"
cp "$OUT/security/findings.json" "$TMP/vuln-findings.json"
pass

NAME="security: a finding in CI tooling is reported, never failing; a shipped one stays red (looper#225)"
jq -e '[.[] | select(.id == "GO-2021-0113")] | length >= 2 and all(.scope == "shipped" and .blocking)' "$TMP/vuln-findings.json" >/dev/null ||
  fail "the planted pin at the root is not shipped and blocking: $(cat "$TMP/vuln-findings.json")"
scan BUILD_SHA="${SHA[scantooling]}" -- run 2>"$TMP/err" || fail "a finding in CI tooling failed the build: $(cat "$OUT/security/verdict")"
scan_verdict_is pass
jq -e '[.[] | select(.id == "GO-2021-0113")] | length >= 2 and all(.scope == "tooling" and (.blocking | not))' "$OUT/security/findings.json" >/dev/null ||
  fail "$(cat "$OUT/security/findings.json")"
[[ -z "$(blocking)" ]] || fail "blocking: $(blocking)"
sed -n '/^### CI tooling (reported, never failing; looper#225)$/,/^$/p' "$OUT/security/summary.md" |
  grep -qxF -- "- HIGH osv-scanner GO-2021-0113: golang.org/x/text@0.3.0 (ci/tools/go.mod): Out-of-bounds read in golang.org/x/text/language" ||
  fail "not listed: $(cat "$OUT/security/summary.md")"
grep -q '^[0-9]* finding(s): 0 failing the policy, .*, [1-9][0-9]* in CI tooling (reported, never failing)\.$' "$OUT/security/summary.md" ||
  fail "$(cat "$OUT/security/summary.md")"
jq -e '[.runs[].results[] | select(.ruleId == "GO-2021-0113") | .level == "warning" and .properties.scope == "tooling"] | length >= 2 and all' \
  "$OUT/security/findings.sarif" >/dev/null || fail "SARIF: $(cat "$OUT/security/findings.sarif")"
pass

NAME="security: an unpinned FROM of a release Dockerfile is a HIGH finding to file, a builder stage's too, never failing; one by digest, a CI image's or a test's is none (looper#234)"
scan BUILD_SHA="${SHA[scanpins]}" -- run 2>"$TMP/err" || fail "an unpinned FROM failed the build: $(cat "$OUT/security/verdict")"
scan_verdict_is pass
[[ "$(jq -r '[.[] | select(.kind == "pin") | "\(.tool) \(.id) \(.severity) \(.scope) \(.blocking) \(.where)"] | sort | join(";")' "$OUT/security/findings.json")" == \
   "pins unpinned-from HIGH shipped false Dockerfile:2;pins unpinned-from HIGH shipped false Dockerfile:4" ]] || fail "$(cat "$OUT/security/findings.json")"
jq -e '.[] | select(.where == "Dockerfile:4") | .title | startswith("FROM alpine:3.24 (its ARG'"'"'s default, line 1): a floating tag")' "$OUT/security/findings.json" >/dev/null ||
  fail "$(cat "$OUT/security/findings.json")"
sed -n '/^### Unpinned FROMs of the release Dockerfiles (filed, never failing; looper#234)$/,/^$/p' "$OUT/security/summary.md" |
  grep -q '^- Dockerfile:2: FROM golang:1.25: a floating tag, not pinned by digest' || fail "not listed: $(cat "$OUT/security/summary.md")"
pass

NAME="security: a planted secret fails the build, and no report holds it"
if scan BUILD_SHA="${SHA[scansecret]}" -- run 2>"$TMP/err"; then fail "passed"; fi
scan_verdict_is "fail: "
blocking | grep -q '^gitleaks deploy/env.txt:aws-access-token:1 deploy/env.txt:1$' || fail "no blocking secret: $(blocking)"
! grep -qF "$AKIA" "$OUT/security/findings.json" "$OUT/security/findings.sarif" "$OUT/security/summary.md" "$OUT/security"/raw/gitleaks-* ||
  fail "a report holds the secret"
pass

# looper#207: the scanners one after another took tacplus's security job 49
# minutes. Each of two is wrapped to take two seconds, its start and end logged.
NAME="security: the scanners run side by side, BUILD_SCAN_JOBS at a time, each one's duration in the summary"
W="$TMP/slow"; mkdir -p "$W"
for t in gitleaks semgrep; do
  printf '#!/usr/bin/env bash\n[[ "$1" != scan && "$1" != dir ]] || { echo "start %s $(date +%%s%%N)" >> "%s/slow.log"; sleep 2; echo "end %s $(date +%%s%%N)" >> "%s/slow.log"; }\nPATH="${PATH#*:}" exec %s "$@"\n' \
    "$t" "$TMP" "$t" "$TMP" "$t" > "$W/$t"
  chmod +x "$W/$t"
done
at() { awk -v e="$1" '$1 " " $2 == e { print $3 }' "$TMP/slow.log"; }
slow_path() { local p="$TMP/bin:$SB:$PATH"; ((REAL_SCAN)) && p="$TMP/bin:$PATH"; echo "PATH=$W:$p"; }
: > "$TMP/slow.log"
scan BUILD_SHA="${SHA[scanclean]}" "$(slow_path)" BUILD_SCAN_JOBS=3 -- run 2>"$TMP/err" || fail "failed: $(tail -5 "$TMP/err")"
(( $(at "start gitleaks") < $(at "end semgrep") && $(at "start semgrep") < $(at "end gitleaks") )) ||
  fail "gitleaks and semgrep ran one after the other: $(cat "$TMP/slow.log")"
grep -q '^\[.*\] the scanners: 3 at a time' "$TMP/err" || fail "$(grep 'the scanners' "$TMP/err")"
grep -qx '### Durations (looper#207)' "$OUT/security/summary.md" || fail "no durations: $(cat "$OUT/security/summary.md")"
grep -qE '^The scanners: [0-9]+s, 3 at a time; one after another, [0-9]+s\.$' "$OUT/security/summary.md" || fail "$(cat "$OUT/security/summary.md")"
for t in gitleaks semgrep; do grep -qE "^- $t: ([2-9]|[1-9][0-9]+)s\$|^- $t: [0-9]+m [0-9]+s\$" "$OUT/security/summary.md" || fail "no duration of $t: $(cat "$OUT/security/summary.md")"; done
for t in osv-scanner govulncheck cargo-deny gosec clippy bandit spotbugs syft; do
  grep -qE "^- $t: ([0-9]+m )?[0-9]+s\$" "$OUT/security/summary.md" || fail "no duration of $t: $(cat "$OUT/security/summary.md")"
done
jq -e '.jobs == 3 and .seconds >= 2 and any(.tools[]; .tool == "gitleaks" and .tree == "source" and .seconds >= 2)' "$OUT/security/durations.json" >/dev/null ||
  fail "durations.json: $(cat "$OUT/security/durations.json")"
: > "$TMP/slow.log"
scan BUILD_SHA="${SHA[scanclean]}" "$(slow_path)" BUILD_SCAN_JOBS=1 -- run 2>"$TMP/err" || fail "failed: $(tail -5 "$TMP/err")"
(( $(at "start gitleaks") > $(at "end semgrep") || $(at "start semgrep") > $(at "end gitleaks") )) ||
  fail "BUILD_SCAN_JOBS=1 ran them side by side: $(cat "$TMP/slow.log")"
if scan BUILD_SHA="${SHA[scanclean]}" BUILD_SCAN_JOBS=two -- run 2>"$TMP/err"; then fail "passed with BUILD_SCAN_JOBS=two"; fi
scan_verdict_is "fail: BUILD_SCAN_JOBS 'two' is not a count"
# A tool that stops before it finishes (its report unreadable, a set -e exit) fails the run, the others' reports kept.
printf '#!/usr/bin/env bash\nwhile (($#)); do [[ "$1" == -o ]] && echo "not json" > "$2"; shift; done\n' > "$W/semgrep"
if scan BUILD_SHA="${SHA[scansecret]}" "$(slow_path)" -- run 2>"$TMP/err"; then fail "passed"; fi
scan_verdict_is "fail: semgrep: source: it stopped before it finished"
blocking | grep -q '^gitleaks deploy/env.txt:aws-access-token:1 deploy/env.txt:1$' || fail "the other tools' findings: $(blocking)"
pass

# looper-scan local on a checkout, by hand (looper#161): each scanner is
# wrapped to record whether the checkout held the run's reports when it ran.
NAME="security: looper-scan local . scans the checkout, never its own reports, and leaves it as it was"
CO="$TMP/local-co"; git clone -q -b scansecret "$work" "$CO"
REC="$TMP/rec"; mkdir -p "$REC"
for t in osv-scanner govulncheck semgrep gitleaks gosec syft; do
  printf '#!/usr/bin/env bash\n[[ -e "%s/security" ]] && echo %s >> "%s/saw-reports"\nPATH="${PATH#*:}" exec %s "$@"\n' "$CO" "$t" "$TMP" "$t" > "$REC/$t"
  chmod +x "$REC/$t"
done
local_scan() { # [VAR=value...]
  local p="$TMP/bin:$SB:$PATH"; ((REAL_SCAN)) && p="$TMP/bin:$PATH"
  rm -f "$TMP/saw-reports"
  (cd "$CO" && env -i PATH="$REC:$p" HOME="$TMP/home" TMPDIR="$TMP" "$@" "$ROOT/looper-scan" local .)
}
found() { jq -r '[.[] | .tool + " " + .id + " " + .where] | sort | join("\n")' "$1/findings.json"; }
if local_scan BUILD_OUT="$TMP/local-out" 2>"$TMP/err"; then fail "the planted secret passed"; fi
OUTSIDE="$(found "$TMP/local-out/security")"
grep -q '^gitleaks deploy/env.txt:aws-access-token:1 ' <<<"$OUTSIDE" || fail "no secret: $OUTSIDE"
if local_scan 2>"$TMP/err"; then fail "the planted secret passed"; fi
[[ ! -e "$TMP/saw-reports" ]] || fail "scanned with the reports in the checkout: $(sort -u "$TMP/saw-reports" | paste -sd' ')"
[[ -z "$(git -C "$CO" status --porcelain --ignored)" ]] || fail "the checkout changed: $(git -C "$CO" status --porcelain --ignored)"
r="$(sed -n 's/^Reports: //p' "$TMP/err")"
[[ -n "$r" && "$r" != "$CO"* && -f "$r/findings.json" ]] || fail "where the reports went: '$r': $(tail -5 "$TMP/err")"
grep -qxF "Reports: $r" "$r/summary.md" || fail "the summary does not say where the reports went: $(cat "$r/summary.md")"
[[ "$(found "$r")" == "$OUTSIDE" ]] || fail "findings: $(found "$r") (with the reports outside: $OUTSIDE)"
# A BUILD_OUT inside the checkout, given: the reports go there once the scan is done.
if local_scan BUILD_OUT="$CO" 2>"$TMP/err"; then fail "the planted secret passed"; fi
[[ ! -e "$TMP/saw-reports" ]] || fail "scanned with the reports in the checkout: $(sort -u "$TMP/saw-reports" | paste -sd' ')"
[[ "$(found "$CO/security")" == "$OUTSIDE" ]] || fail "findings: $(found "$CO/security") (with the reports outside: $OUTSIDE)"
grep -qxF "Reports: $CO/security" "$CO/security/summary.md" || fail "$(cat "$CO/security/summary.md")"
grep -q '^fail: ' "$CO/security/verdict" || fail "verdict: $(cat "$CO/security/verdict")"
pass

# A nightly's security checks, its own tools (CodeQL, Trivy) the stubs.
mkdir -p "$TMP/scanbin-nightly"; cp "$SB/codeql" "$SB/trivy" "$TMP/scanbin-nightly/"
NIGHTLY=(BUILD_SCAN_KIND=nightly PATH="$TMP/bin:$TMP/scanbin-nightly:$( ((REAL_SCAN)) || echo "$SB:")$PATH")
NAME="security: a nightly fails on no finding in CI tooling either: a CI image's base image (a Dockerfile under ci/) is tooling, the same image shipped is not (looper#225)"
scan BUILD_SHA="${SHA[scantooling]}" "${NIGHTLY[@]}" -- run 2>"$TMP/err" || fail "a nightly failed on CI tooling: $(cat "$OUT/security/verdict")"
jq -e '.[] | select(.id == "CVE-2026-40001") | .scope == "tooling" and .blocking == false and .where == "libkrb5-3@1.20.1-2+deb12u3 (image debian:12: debian:12 (debian 12.11))"' \
  "$OUT/security/findings.json" >/dev/null || fail "$(cat "$OUT/security/findings.json")"
if scan BUILD_SHA="${SHA[scanshippedimage]}" "${NIGHTLY[@]}" -- run 2>"$TMP/err"; then fail "a shipped image's finding passed"; fi
scan_verdict_is "fail: "
blocking | grep -qxF 'trivy CVE-2026-40001 libkrb5-3@1.20.1-2+deb12u3 (image debian:12: debian:12 (debian 12.11))' || fail "$(blocking)"
pass

NAME="security: a builder stage only COPY --from'd is tooling, the last stage's base shipped (looper#289)"
if scan BUILD_SHA="${SHA[scanbuilder]}" "${NIGHTLY[@]}" -- run 2>"$TMP/err"; then fail "the shipped base's finding passed"; fi
scan_verdict_is "fail: "
got="$(jq -r '[.[] | select(.id == "CVE-2026-40001") | (.where | capture("[(]image (?<r>[^ ]+): ").r) + " " + .scope + " " + (.blocking | tostring)] | sort | join("\n")' "$OUT/security/findings.json")"
want="alpine:3.24@$DIGEST_A shipped true
debian:12 tooling false
debian:trixie-slim@$DIGEST_A shipped true
ghcr.io/tacplus-dev/tacplus/build:2.6.14@$DIGEST_A tooling false"
[[ "$got" == "$want" ]] || fail "$got"
pass

NAME="security: a base image named through a global ARG is its default, scanned (\${X}, \$X, a --platform, a stage of it); one with no default is a note, not a scan (looper#398)"
if scan BUILD_SHA="${SHA[scanargbase]}" "${NIGHTLY[@]}" -- run 2>"$TMP/err"; then fail "the ARG's base's finding passed"; fi
scan_verdict_is "fail: "
got="$(jq -r '[.[] | select(.id == "CVE-2026-40001") | (.where | capture("[(]image (?<r>[^ ]+): ").r) + " " + .scope + " " + (.blocking | tostring)] | sort | join("\n")' "$OUT/security/findings.json")"
want="alpine:3.23@$DIGEST_A shipped true
alpine:3.24@$DIGEST_A shipped true
debian:trixie-slim@$DIGEST_A shipped true"
[[ "$got" == "$want" ]] || fail "$got"
# Three images, each scanned once: the stage FROM build is no image.
[[ "$(ls "$OUT/security/raw" | grep -c -- '-image-[0-9]*\.json$')" == 3 ]] || fail "not three scans: $(ls "$OUT/security/raw")"
grep -qxF -- '- trivy: base image not analyzed: FROM ${RUNTIME_IMAGE} has no default in nodefault/Dockerfile' "$OUT/security/summary.md" ||
  fail "no note: $(cat "$OUT/security/summary.md")"
# Alone, an ARG with no default fails nothing: the note, no image scanned.
scan BUILD_SHA="${SHA[scanargnodefault]}" "${NIGHTLY[@]}" -- run 2>"$TMP/err" || fail "an ARG with no default failed the run: $(cat "$OUT/security/verdict")"
scan_verdict_is pass
[[ -z "$(ls "$OUT/security/raw" | grep -- '-image-')" ]] || fail "an image was scanned: $(ls "$OUT/security/raw")"
[[ "$(grep -c 'base image not analyzed' "$OUT/security/summary.md")" == 1 ]] &&
  grep -qxF -- '- trivy: base image not analyzed: FROM ${BASE_IMAGE} has no default in Dockerfile' "$OUT/security/summary.md" ||
  fail "not one note: $(cat "$OUT/security/summary.md")"
pass

NAME="security: a CI image's Dockerfile security-tooling.yaml names: its misconfigurations and base images are tooling, never failing; the same at the root fails; a secret there fails; a path naming no file or an entry missing a key fails (looper#225, tacplus#1238)"
ds2() { jq -r '[.[] | select(.id == "DS-0002") | "\(.where) \(.scope) \(.blocking)"] | sort | join("\n")' "$OUT/security/findings.json"; }
scan BUILD_SHA="${SHA[scannamedtooling]}" "${NIGHTLY[@]}" -- run 2>"$TMP/err" || fail "a named CI image failed the nightly: $(cat "$OUT/security/verdict")"
scan_verdict_is pass
[[ "$(ds2)" == "images/build.Dockerfile tooling false" ]] || fail "DS-0002: $(ds2)"
jq -e '[.[] | select(.id == "CVE-2026-40001")] | length == 1 and all(.scope == "tooling" and (.blocking | not)
         and .where == "libkrb5-3@1.20.1-2+deb12u3 (image debian:12: debian:12 (debian 12.11))")' "$OUT/security/findings.json" >/dev/null ||
  fail "its base image: $(cat "$OUT/security/findings.json")"
sed -n '/^### CI tooling (reported, never failing; looper#225)$/,/^$/p' "$OUT/security/summary.md" > "$TMP/tooling.md"
grep -qxF -- "- HIGH trivy DS-0002: images/build.Dockerfile: Image user should not be 'root'" "$TMP/tooling.md" &&
  grep -qxF -- "The paths security-tooling.yaml names (Trivy's misconfigurations in them, a Dockerfile's base images): images/*.Dockerfile (jodydadescott: the CI base and build images (tacplus#1240))." "$TMP/tooling.md" ||
  fail "not listed: $(cat "$OUT/security/summary.md")"
grep -q '^[0-9]* finding(s): 0 failing the policy, .*, 2 in CI tooling (reported, never failing)\.$' "$OUT/security/summary.md" || fail "$(cat "$OUT/security/summary.md")"
jq -e '[.runs[].results[] | select(.ruleId == "DS-0002")] | length == 1 and all(.level == "warning" and .properties.scope == "tooling")' \
  "$OUT/security/findings.sarif" >/dev/null || fail "SARIF: $(cat "$OUT/security/findings.sarif")"
# The same Dockerfile at the root ships: its DS-0002 and its base image fail.
if scan BUILD_SHA="${SHA[scannamedshipped]}" "${NIGHTLY[@]}" -- run 2>"$TMP/err"; then fail "a shipped Dockerfile's DS-0002 passed"; fi
scan_verdict_is "fail: "
[[ "$(ds2)" == "Dockerfile shipped true
images/build.Dockerfile tooling false" ]] || fail "DS-0002: $(ds2)"
[[ "$(blocking | LC_ALL=C sort)" == "trivy CVE-2026-40001 libkrb5-3@1.20.1-2+deb12u3 (image debian:12: debian:12 (debian 12.11))
trivy DS-0002 Dockerfile" ]] || fail "blocking: $(blocking)"
# A secret in a named file fails as anywhere.
if scan BUILD_SHA="${SHA[scannamedsecret]}" "${NIGHTLY[@]}" -- run 2>"$TMP/err"; then fail "a secret in a named file passed"; fi
scan_verdict_is "fail: "
blocking | grep -q '^gitleaks images/build.Dockerfile:aws-access-token:[0-9]* images/build.Dockerfile:[0-9]*$' || fail "no blocking secret: $(blocking)"
jq -e '[.[] | select(.kind == "secret")] | length >= 1 and all(.scope == "shipped")' "$OUT/security/findings.json" >/dev/null ||
  fail "$(cat "$OUT/security/findings.json")"
# A path naming no file of the tree, an entry missing a key: the scan fails, named.
if scan BUILD_SHA="${SHA[scannamednone]}" "${NIGHTLY[@]}" -- run 2>"$TMP/err"; then fail "a path naming no file passed"; fi
scan_verdict_is "fail: security-tooling.yaml: ci/images/*.Dockerfile names no file of the tree"
grep -qxF -- "- security-tooling.yaml: ci/images/*.Dockerfile names no file of the tree" "$OUT/security/summary.md" || fail "$(cat "$OUT/security/summary.md")"
if scan BUILD_SHA="${SHA[scannamednokey]}" "${NIGHTLY[@]}" -- run 2>"$TMP/err"; then fail "an entry missing a key passed"; fi
scan_verdict_is "fail: security-tooling.yaml: Dockerfile: it needs a reason and who decided (decided_by)"
pass

NAME="security: code the gates generated is scanned too; a build's gitleaks reads the commit's templates, not it, a nightly's reads it (looper#207)"
mkdir -p "$TMP/out-$((n + 1))/generated/model"; printf 'key = "%s"\n' "$AKIA" > "$TMP/out-$((n + 1))/generated/model/keys.txt"
scan BUILD_SHA="${SHA[scanclean]}" -- run 2>"$TMP/err" || fail "a build's gitleaks read the generated code: $(blocking)"
grep -qxF -- "- gitleaks: generated: not read in a build (the commit's templates are; the nightly and a release read it)" "$OUT/security/summary.md" ||
  fail "$(cat "$OUT/security/summary.md")"
jq -e 'any(.tools[]; .tool == "semgrep" and .tree == "generated")' "$OUT/security/durations.json" >/dev/null || fail "the generated code was not scanned"
mkdir -p "$TMP/out-$((n + 1))/generated/model"; printf 'key = "%s"\n' "$AKIA" > "$TMP/out-$((n + 1))/generated/model/keys.txt"
if scan BUILD_SHA="${SHA[scanclean]}" "${NIGHTLY[@]}" -- run 2>"$TMP/err"; then fail "passed"; fi
blocking | grep -q '^gitleaks generated/model/keys.txt:aws-access-token:1 generated/model/keys.txt:1$' || fail "$(blocking)"
pass

NAME="security: the checkout is scanned as the gates built it (built/ laid over it)"
mkdir -p "$TMP/out-$((n + 1))/built/gen"; printf 'key = "%s"\n' "$AKIA" > "$TMP/out-$((n + 1))/built/gen/keys.txt"
if scan BUILD_SHA="${SHA[scanclean]}" -- run 2>"$TMP/err"; then fail "passed"; fi
blocking | grep -q '^gitleaks gen/keys.txt:aws-access-token:1 gen/keys.txt:1$' || fail "$(blocking)"
mkdir -p "$TMP/out-$((n + 1))/built"; printf 'changed\n' > "$TMP/out-$((n + 1))/built/main.go"
if scan BUILD_SHA="${SHA[scanclean]}" -- run 2>"$TMP/err"; then fail "passed"; fi
scan_verdict_is "fail: the gates' built files change tracked files"
pass

NAME="security: a service's generated tree (tacplus.yaml's output-dir) is tacplus's to scan: its SAST findings and secrets do not fail the run, hand-written code's do"
TLS_GO='package tlsconf

import "crypto/tls"

// Config is a planted finding (gosec G402).
func Config() *tls.Config {
	return &tls.Config{InsecureSkipVerify: true}
}'
plant() { # dir: a secret and a gosec finding in dir, among what the gates built
  mkdir -p "$TMP/out-$((n + 1))/built/$1"
  printf 'key = "%s"\n' "$AKIA" > "$TMP/out-$((n + 1))/built/$1/keys.txt"
  printf '%s\n' "$TLS_GO" > "$TMP/out-$((n + 1))/built/$1/tls.go"
}
plant tacplus/chassis/tlsconf
scan BUILD_SHA="${SHA[scangen]}" -- run 2>"$TMP/err" || fail "the generated tree's findings failed it: $(cat "$OUT/security/verdict")"
scan_verdict_is pass
! jq -e '.[] | select(.where | startswith("tacplus/"))' "$OUT/security/findings.json" >/dev/null ||
  fail "the generated tree's findings are counted: $(cat "$OUT/security/findings.json")"
jq -e 'any(.tool == "gosec" and .id == "G402" and .where == "tacplus/chassis/tlsconf/tls.go:7") and
       any(.tool == "gitleaks" and .where == "tacplus/chassis/tlsconf/keys.txt:1") and all(.kind == "sast" or .kind == "secret")' \
  "$OUT/security/generated.json" >/dev/null || fail "not kept aside: $(cat "$OUT/security/generated.json" 2>&1)"
grep -q '^### Not counted: the generated tree (tacplus/)' "$OUT/security/summary.md" || fail "$(cat "$OUT/security/summary.md")"
plant internal/tlsconf
if scan BUILD_SHA="${SHA[scangen]}" -- run 2>"$TMP/err"; then fail "hand-written findings passed"; fi
scan_verdict_is "fail: "
blocking | grep -qxF 'gosec G402 internal/tlsconf/tls.go:7' || fail "no blocking gosec finding: $(blocking)"
blocking | grep -qxF 'gitleaks internal/tlsconf/keys.txt:aws-access-token:1 internal/tlsconf/keys.txt:1' || fail "no blocking secret: $(blocking)"
# Without a tacplus.yaml nothing is skipped; and what a `generated` recipe
# gives (tacplus's own output, scanned at the source) is counted.
plant tacplus/chassis/tlsconf
if scan BUILD_SHA="${SHA[scanclean]}" -- run 2>"$TMP/err"; then fail "passed without a tacplus.yaml"; fi
blocking | grep -qxF 'gosec G402 tacplus/chassis/tlsconf/tls.go:7' || fail "$(blocking)"
mkdir -p "$TMP/out-$((n + 1))/generated/tacplus"; printf 'key = "%s"\n' "$AKIA" > "$TMP/out-$((n + 1))/generated/tacplus/keys.txt"
if scan BUILD_SHA="${SHA[scangen]}" "${NIGHTLY[@]}" -- run 2>"$TMP/err"; then fail "the output of a generated recipe passed"; fi
blocking | grep -q '^gitleaks generated/tacplus/keys.txt:aws-access-token:1 ' || fail "$(blocking)"
pass

NAME="security: the generated trees are every tacplus.yaml's output-dir, through its import; a service's own codegen is counted"
for d in tacplus/target/generated-sources/model/chassis client/gen/model/chassis server/target/generated-sources/tacplus-backend; do
  mkdir -p "$TMP/out-$((n + 1))/built/$d"; printf 'key = "%s"\n' "$AKIA" > "$TMP/out-$((n + 1))/built/$d/keys.txt"
done
if scan BUILD_SHA="${SHA[scangen2]}" -- run 2>"$TMP/err"; then fail "the service's own codegen passed"; fi
[[ "$(blocking)" == "gitleaks server/target/generated-sources/tacplus-backend/keys.txt:aws-access-token:1 server/target/generated-sources/tacplus-backend/keys.txt:1" ]] ||
  fail "blocking: $(blocking)"
[[ "$(jq -r '[.[] | select(.tool == "gitleaks") | .where] | join(" ")' "$OUT/security/generated.json")" == \
   "client/gen/model/chassis/keys.txt:1 tacplus/target/generated-sources/model/chassis/keys.txt:1" ]] ||
  fail "not kept aside: $(cat "$OUT/security/generated.json" 2>&1)"
grep -qxF '### Not counted: the generated tree (client/gen/model/, tacplus/target/generated-sources/model/)' "$OUT/security/summary.md" ||
  fail "$(cat "$OUT/security/summary.md")"
pass

NAME="security: a generated tree is the output-dir's output-name, as tacplus writes it: operator's output-dir . is tacplus/ (looper#152)"
for d in tacplus/types/services client/gen/model/chassis client/gen/hand; do
  mkdir -p "$TMP/out-$((n + 1))/built/$d"; printf 'key = "%s"\n' "$AKIA" > "$TMP/out-$((n + 1))/built/$d/keys.txt"
done
if scan BUILD_SHA="${SHA[scangen3]}" -- run 2>"$TMP/err"; then fail "the hand-written secret passed"; fi
[[ "$(blocking)" == "gitleaks client/gen/hand/keys.txt:aws-access-token:1 client/gen/hand/keys.txt:1" ]] || fail "blocking: $(blocking)"
[[ "$(jq -r '[.[] | select(.tool == "gitleaks") | .where] | join(" ")' "$OUT/security/generated.json")" == \
   "client/gen/model/chassis/keys.txt:1 tacplus/types/services/keys.txt:1" ]] ||
  fail "not kept aside: $(cat "$OUT/security/generated.json" 2>&1)"
grep -qxF '### Not counted: the generated tree (client/gen/model/, tacplus/)' "$OUT/security/summary.md" ||
  fail "$(cat "$OUT/security/summary.md")"
grep -q 'the generated tree (client/gen/model/, tacplus/): 2 SAST finding(s) and secret(s) not counted' "$TMP/err" || fail "$(cat "$TMP/err")"
pass

# SpotBugs (looper#149): a stub that records how it ran, and throws as the
# real one did on kernel (its heap exhausted writing the SARIF) when told to.
JB="$TMP/scanbin-java"; mkdir -p "$JB"; : > "$TMP/findsecbugs.jar"
cat > "$JB/spotbugs" <<EOF
#!/usr/bin/env bash
[[ "\$1" == -version ]] && { echo 4.10.5; exit; }
$(opt -sarif)
echo "spotbugs \$*" >> "$TMP/spotbugs.log"
if [[ -n "\${SPOTBUGS_THROW:-}" ]]; then
  printf 'Out of memory\nTotal memory: 805M\n free memory: 169M\nAnalyzed: %s\n' "\$tree" >&2
  printf 'Exception in thread "main" java.lang.OutOfMemoryError: Java heap space\n' >&2
  printf '\tat edu.umd.cs.findbugs.sarif.SarifBugReporter.finish(SarifBugReporter.java:43)\n' >&2
  printf '\tat edu.umd.cs.findbugs.FindBugs2.analyzeApplication(FindBugs2.java:1166)\n' >&2
  printf '\tat edu.umd.cs.findbugs.FindBugs2.main(FindBugs2.java:1232)\n' >&2
  exit 1
fi
echo '{"version":"2.1.0","runs":[{"tool":{"driver":{"name":"SpotBugs","rules":[]}},"results":[]}]}' > "\$out"
EOF
chmod +x "$JB/spotbugs"
JAVA_SCAN=(PATH="$JB:$TMP/bin:$( ((REAL_SCAN)) || echo "$SB:")$PATH" BUILD_FINDSECBUGS="$TMP/findsecbugs.jar")
scan_java() { # [VAR=value...]: scan the Java project, its classes compiled
  mkdir -p "$TMP/out-$((n + 1))/built/target/classes/demo"; : > "$TMP/out-$((n + 1))/built/target/classes/demo/Main.class"
  : > "$TMP/spotbugs.log"
  scan "${JAVA_SCAN[@]}" BUILD_SHA="${SHA[scanjava]}" "$@" -- run 2>"$TMP/err"
}

NAME="security: SpotBugs' heap is sized to the job's memory, or BUILD_SPOTBUGS_MAXHEAP"
scan_java || fail "$(cat "$OUT/security/verdict")"
heap="$(sed -nE 's/^spotbugs .*-maxHeap ([0-9]+) .*/\1/p' "$TMP/spotbugs.log")"
[[ -n "$heap" ]] && ((heap >= 768)) || fail "SpotBugs ran with no heap of at least 768 MB: $(cat "$TMP/spotbugs.log")"
grep -q ' [^ ]*/target/classes$' "$TMP/spotbugs.log" || fail "not on the classes: $(cat "$TMP/spotbugs.log")"
scan_java BUILD_SPOTBUGS_MAXHEAP=6144 || fail "$(cat "$OUT/security/verdict")"
grep -q '^spotbugs .*-maxHeap 6144 ' "$TMP/spotbugs.log" || fail "not the heap asked for: $(cat "$TMP/spotbugs.log")"
if scan_java BUILD_SPOTBUGS_MAXHEAP=6g; then fail "passed with a heap that is no size"; fi
scan_verdict_is "fail: spotbugs: BUILD_SPOTBUGS_MAXHEAP '6g' is not a size in MB"
[[ ! -s "$TMP/spotbugs.log" ]] || fail "SpotBugs ran: $(cat "$TMP/spotbugs.log")"
pass

NAME="security: a tool that throws fails the run with its exception's first line, not its stack's last"
if scan_java SPOTBUGS_THROW=1; then fail "passed"; fi
scan_verdict_is 'fail: spotbugs: exited 1: Exception in thread "main" java.lang.OutOfMemoryError: Java heap space'
grep -qxF -- '- spotbugs: exited 1: Exception in thread "main" java.lang.OutOfMemoryError: Java heap space' "$OUT/security/summary.md" ||
  fail "$(cat "$OUT/security/summary.md")"
pass

# cargo-deny on a service whose Cargo.toml path-depends on the crates its
# gates generate (looper#126): the stub cargo-deny and cargo, the other
# scanners as above.
RUST_PATH=(PATH="$RB:$TMP/bin:$( ((REAL_SCAN)) || echo "$SB:")$PATH")
deny_finding() { # the RUSTSEC finding cargo-deny reported, on the source Cargo.lock
  jq -e 'map(select(.tool == "cargo-deny")) | map(.id) == ["RUSTSEC-2026-0486"] and .[0].where == "rustix@1.1.4 (Cargo.lock)" and .[0].fix' \
    "$OUT/security/findings.json" >/dev/null ||
    fail "cargo-deny's findings: $(jq -c '[.[] | select(.tool == "cargo-deny")]' "$OUT/security/findings.json"); $(cat "$OUT/security/summary.md")"
  ! sed -n '/^### Problems/,/^$/p' "$OUT/security/summary.md" | grep -q '^- cargo-deny:' || fail "a cargo-deny problem: $(cat "$OUT/security/summary.md")"
  ls "$OUT/security/raw" | grep -q '^cargo-deny-source-1.json$' || fail "no raw report: $(ls "$OUT/security/raw")"
}

NAME="security: cargo-deny reads a service that path-depends on its output-dir, with what the gates built laid over it"
rust_generated "$TMP/out-$((n + 1))/built/target/generated-sources/model"
: > "$TMP/cargo-deny.log"
scan "${RUST_PATH[@]}" BUILD_SHA="${SHA[scanrust]}" -- run 2>"$TMP/err" || true
deny_finding
[[ "$(wc -l < "$TMP/cargo-deny.log")" == 1 ]] || fail "cargo-deny ran on: $(cat "$TMP/cargo-deny.log")"
! grep -q "crates alone" "$OUT/security/summary.md" || fail "$(cat "$OUT/security/summary.md")"
pass

NAME="security: cargo-deny reads a service that path-depends on its output-dir, with the gates' generated/ laid at it"
rust_generated "$TMP/out-$((n + 1))/generated"
: > "$TMP/cargo-deny.log"
scan "${RUST_PATH[@]}" BUILD_SHA="${SHA[scanrust]}" -- run 2>"$TMP/err" || true
deny_finding
[[ "$(wc -l < "$TMP/cargo-deny.log")" == 2 ]] || fail "cargo-deny ran on: $(cat "$TMP/cargo-deny.log")"
grep -qF 'path = "target/generated-sources/model/chassis/grpcserver"' "$TMP/cargo-deny-2.toml" || fail "not the service's manifest: $(cat "$TMP/cargo-deny-2.toml")"
! grep -q "crates alone" "$OUT/security/summary.md" || fail "$(cat "$OUT/security/summary.md")"
pass

NAME="security: without the generated crates, cargo-deny checks the Cargo.lock's crates alone, and the summary says so"
: > "$TMP/cargo-deny.log"
scan "${RUST_PATH[@]}" BUILD_SHA="${SHA[scanrust]}" -- run 2>"$TMP/err" || true
deny_finding
m="$TMP/cargo-deny-$(wc -l < "$TMP/cargo-deny.log").toml"
grep -qxF 'lock-1 = { package = "rustix", version = "=1.1.4", default-features = false }' "$m" &&
  grep -qxF 'lock-2 = { package = "tacplus-chassis", git = "https://github.com/tacplus-dev/chassis", rev = "0123456789abcdef0123456789abcdef01234567", default-features = false }' "$m" &&
  ! grep -q 'demo\|grpcserver' <(sed -n '/^\[dependencies\]/,$p' "$m") || fail "the lock's manifest: $(cat "$m")"
grep -qF "cargo-deny: Cargo.lock: its crates alone, not the build's graph (Cargo.toml does not load: error: no matching package named \`" \
  "$OUT/security/summary.md" || fail "$(cat "$OUT/security/summary.md")"
pass

NAME="security: cargo-deny that cannot run fails the run with its reason"
if scan "${RUST_PATH[@]}" CARGO_DENY_FAIL=1 BUILD_SHA="${SHA[scanrust]}" -- run 2>"$TMP/err"; then fail "passed"; fi
scan_verdict_is "fail: "
grep -qF -- "- cargo-deny: exited 1: error: no matching package named \`grpcserver\` found; location searched: " \
  "$OUT/security/summary.md" || fail "$(cat "$OUT/security/summary.md")"
pass

NAME="security: an unexpired exception passes; an expired one, or one that does not say who decided, fails"
if ((REAL_SCAN)); then
  # The real databases name more than the planted findings: an exception for
  # each the planted pin's run failed on, in a commit pushed to the origin now.
  git -C "$work" checkout -q scanvuln && git -C "$work" checkout -q -b scanreal
  { printf 'exceptions:\n'
    jq -r '[.[] | select(.blocking) | .id] | unique[] | "  - id: \(.)\n    reason: \"the planted pin of the tests\"\n    decided_by: jodydadescott\n    expires: 2099-12-31"' \
      "$TMP/vuln-findings.json"; } > "$work/security-exceptions.yaml"
  git -C "$work" add -A; git -C "$work" commit -qm scanreal
  git -C "$work" push -q "$SRV/repos/github.com/tacplus-dev/demo.git" HEAD:refs/heads/scanreal
  scan BUILD_SHA="$(git -C "$work" rev-parse HEAD)" -- run 2>"$TMP/err" || fail "the excepted commit failed: $(cat "$OUT/security/verdict")"
  scan_verdict_is pass
  jq -e '[.[] | select(.excepted)] | length > 0' "$OUT/security/findings.json" >/dev/null || fail "nothing accepted"
else
  scan BUILD_SHA="${SHA[scanexcepted]}" -- run 2>"$TMP/err" || fail "the excepted commit failed: $(cat "$OUT/security/verdict")"
  scan_verdict_is pass
  [[ "$(jq -r '[.[] | select(.excepted) | .tool + ":" + .excepted] | join(" ")' "$OUT/security/findings.json")" == \
     "govulncheck:GO-2021-0113 osv-scanner:GO-2021-0113" ]] || fail "$(cat "$OUT/security/findings.json")"
  grep -q '^### Accepted (security-exceptions.yaml)' "$OUT/security/summary.md" || fail "$(cat "$OUT/security/summary.md")"
fi
if scan BUILD_SHA="${SHA[scanexpired]}" -- run 2>"$TMP/err"; then fail "an expired exception passed"; fi
scan_verdict_is "fail: exception GO-2021-0113 expired on 2020-01-31 (jodydadescott: the planted pin of the tests)"
blocking | grep -q '^osv-scanner GO-2021-0113' || fail "an expired exception still accepts: $(blocking)"
if scan BUILD_SHA="${SHA[scanbadexc]}" -- run 2>"$TMP/err"; then fail "an exception without decided_by passed"; fi
scan_verdict_is "fail: exception GO-2021-0113: it needs a reason and who decided (decided_by)"
pass

NAME="security: an exception with a where accepts its id in that file (a path or a glob) and not in another; without one it warns"
scoped=(scanscoped scanglob)
if ((REAL_SCAN)); then
  # The real databases name more than the planted findings: an entry for each
  # the planted pin's run failed on, scoped to its file (a dependency's, the
  # path in its where's parentheses: looper#183), then by a glob of it.
  scoped=()
  for g in '' '**/'; do
    git -C "$work" checkout -q scanvuln && git -C "$work" checkout -q -b "scanrealscoped${#scoped[@]}"
    { printf 'exceptions:\n'
      jq -r --arg g "$g" 'def file_of: .where | sub(":[0-9]+(-[0-9]+)?$"; "") | (capture("^[^ ]+ \\((?<p>[^,)]+)[,)]").p // .);
        [.[] | select(.blocking) | {id, file: file_of}] | unique[]
        | "  - id: \(.id)\n    reason: \"the planted pin of the tests\"\n    decided_by: jodydadescott\n    expires: 2099-12-31\n    where: \"\(if $g == "" then .file else $g + (.file | split("/") | last) end)\""' \
        "$TMP/vuln-findings.json"; } > "$work/security-exceptions.yaml"
    git -C "$work" add -A; git -C "$work" commit -qm "scanrealscoped$g"
    git -C "$work" push -q "$SRV/repos/github.com/tacplus-dev/demo.git" "HEAD:refs/heads/scanrealscoped${#scoped[@]}"
    c="scanrealscoped${#scoped[@]}"; SHA[$c]="$(git -C "$work" rev-parse HEAD)"; scoped+=("$c")
  done
fi
for c in "${scoped[@]}"; do
  scan BUILD_SHA="${SHA[$c]}" -- run 2>"$TMP/err" || fail "$c failed: $(cat "$OUT/security/verdict")"
  scan_verdict_is pass
  jq -e '[.[] | select(.excepted and .id == "GO-2021-0113") | .tool] | index("osv-scanner")' "$OUT/security/findings.json" >/dev/null ||
    fail "$c: $(cat "$OUT/security/findings.json")"
  grep -q '^### Warnings' "$OUT/security/summary.md" && fail "$c: a scoped exception warned: $(cat "$OUT/security/summary.md")"
done
# Unscoped, the same entries accept everywhere, and the report says so.
scan BUILD_SHA="${SHA[scanexcepted]}" -- run 2>"$TMP/err" || ((REAL_SCAN)) || fail "the excepted commit failed: $(cat "$OUT/security/verdict")"
sed -n '/^### Warnings (none fails the run)/,/^$/p' "$OUT/security/summary.md" |
  grep -qxF -- "- exception GO-2021-0113 has no where: it accepts GO-2021-0113 in every file (scope it: where)" ||
  fail "no warning: $(cat "$OUT/security/summary.md")"
if scan BUILD_SHA="${SHA[scanelsewhere]}" -- run 2>"$TMP/err"; then fail "an exception scoped to another file passed"; fi
scan_verdict_is "fail: "
blocking | grep -q '^osv-scanner GO-2021-0113 ' || fail "an exception scoped to tools/go.mod accepts go.mod's: $(blocking)"
jq -e 'all(.excepted == null)' "$OUT/security/findings.json" >/dev/null || fail "accepted elsewhere: $(cat "$OUT/security/findings.json")"
if scan BUILD_SHA="${SHA[scanemptywhere]}" -- run 2>"$TMP/err"; then fail "an empty where passed"; fi
scan_verdict_is "fail: exception GO-2021-0113: its where is empty (a path or a path glob, or no where)"
if scan BUILD_SHA="${SHA[scanbadkey]}" -- run 2>"$TMP/err"; then fail "an unknown key passed"; fi
scan_verdict_is "fail: security-exceptions.yaml: line 7: unknown key \"path\""
pass

NAME="security: findings are compared with the last nightly's: the new ones are listed"
if ((REAL_SCAN)); then
  jq '[.[] | select(.tool != "govulncheck")]' "$TMP/vuln-findings.json" > "$TMP/previous.json"
else
  jq '[.[] | select(.tool == "osv-scanner")]' "$TMP/vuln-findings.json" > "$TMP/previous.json"
fi
if scan BUILD_SHA="${SHA[scanvuln]}" -- run 2>"$TMP/err"; then fail "passed"; fi
rm "$TMP/previous.json"
[[ "$(jq -r '[.[] | select(.new) | .tool] | unique | join(" ")' "$OUT/security/findings.json")" == govulncheck ]] ||
  fail "new: $(jq -c '[.[] | select(.new)]' "$OUT/security/findings.json")"
sed -n '/^### New since the last nightly/,/^$/p' "$OUT/security/summary.md" | grep -q '^- HIGH govulncheck GO-2021-0113' ||
  fail "$(cat "$OUT/security/summary.md")"
pass

# A land (looper#180): a build with a base (BUILD_BASE, main's commit) fails
# only on the blocking findings its change adds; the base's are standing.
BASE_SHA="${SHA[scanclean]}"
standing() { jq -r '[.[] | select(.blocking) | "\(.tool) \(.id) \(.standing)"] | unique | join("\n")' "$OUT/security/findings.json"; }
NAME="security: a land adding no blocking finding passes on a red base, the base's marked standing"
cp "$TMP/vuln-findings.json" "$TMP/base-findings.json"
scan BUILD_SHA="${SHA[scanvuln]}" BUILD_BASE="$BASE_SHA" -- run 2>"$TMP/err" || fail "the land failed on the base's findings: $(cat "$OUT/security/verdict")"
scan_verdict_is pass
grep -qxF "package-get JOB-TOKEN: glcbt-stub security-demo/$BASE_SHA/findings.json" "$TMP/api.log" ||
  fail "the base's findings were not asked for with the job token: $(cat "$TMP/api.log")"
jq -e '[.[] | select(.blocking)] | length >= 2 and all(.standing)' "$OUT/security/findings.json" >/dev/null || fail "standing: $(standing)"
grep -q "standing (the base ${BASE_SHA:0:12}'s)" "$OUT/security/summary.md" || fail "$(cat "$OUT/security/summary.md")"
sed -n '/^### Failing the policy/,/^$/p' "$OUT/security/summary.md" | grep -q '^- HIGH osv-scanner GO-2021-0113: .* (standing)$' ||
  fail "$(cat "$OUT/security/summary.md")"
jq -e '[.runs[].results[] | select(.properties.standing)] | length >= 2' "$OUT/security/findings.sarif" >/dev/null || fail "SARIF"
pass

NAME="security: a land adding a blocking finding fails on it alone"
jq '[.[] | select(.tool != "govulncheck")]' "$TMP/vuln-findings.json" > "$TMP/base-findings.json"
if scan BUILD_SHA="${SHA[scanvuln]}" BUILD_BASE="$BASE_SHA" -- run 2>"$TMP/err"; then fail "passed"; fi
scan_verdict_is "fail: "
grep -q "security finding(s) the policy fails, not the base's: GO-2021-0113" "$OUT/security/verdict" || fail "$(cat "$OUT/security/verdict")"
[[ "$(jq -r '[.[] | select(.blocking and (.standing | not)) | .tool] | unique | join(" ")' "$OUT/security/findings.json")" == govulncheck ]] ||
  fail "$(standing)"
jq -e '.[] | select(.tool == "osv-scanner" and .id == "GO-2021-0113") | .standing' "$OUT/security/findings.json" >/dev/null || fail "$(standing)"
pass

NAME="security: standing is by tool, rule and file up to the base's count, wherever the lines move"
scan BUILD_SHA="${SHA[scanbase]}" -- run 2>"$TMP/err" || fail "$(cat "$OUT/security/verdict")"
cp "$OUT/security/findings.json" "$TMP/base-findings.json"
scan BUILD_SHA="${SHA[scanbased]}" BUILD_BASE="$BASE_SHA" -- run 2>"$TMP/err" || fail "$(cat "$OUT/security/verdict")"
[[ "$(jq -c '[.[] | select(.tool == "gosec" and .id == "G306") | [.where, .standing]]' "$OUT/security/findings.json")" == \
   '[["main.go:8",true],["main.go:9",true],["main.go:10",false]]' ]] || fail "$(jq -c . "$OUT/security/findings.json")"
pass

# The security gate's pre-release mode (looper#342; tacplus-dev/roadmap
# decisions/release-cycle-2026-12-01.md, rule 7): BUILD_SECURITY_PRE_RELEASE=1,
# a land's build fails only on what its change adds in its own code, and
# always on a secret; what is another's (generated code, a base image, a
# dependency another component owns) or in a file its change did not touch is
# reported with its owner, never failing. Off, the policy as it was.
# The stub scanners, whatever is installed: the planted findings, known to them.
PRE=(PATH="$TMP/bin:$SB:$PATH" BUILD_SECURITY_PRE_RELEASE=1); STUBS=(PATH="$TMP/bin:$SB:$PATH")
pre_commit() { # name parent [path content]...
  local name="$1" parent="$2"; shift 2
  git -C "$work" checkout -q -b "$name" "$parent"
  while (($#)); do mkdir -p "$(dirname "$work/$1")"; printf '%s\n' "$2" > "$work/$1"; shift 2; done
  git -C "$work" add -A; git -C "$work" commit -qm "$name"; SHA[$name]="$(git -C "$work" rev-parse HEAD)"
  git -C "$work" push -q "$SRV/repos/github.com/tacplus-dev/demo.git" "HEAD:refs/heads/$name"
}
outside() { jq -r '[.[] | select(.blocking) | "\(.tool) \(.id) \(.outside) \(.owner)"] | unique | join("\n")' "$OUT/security/findings.json"; }
# A land on a base with the planted pin, its change elsewhere; the base's
# build published before the advisory was known (no findings).
pre_commit scanvulnnext "${SHA[scanvuln]}" data.txt changed
pre_commit scansecretnext "${SHA[scansecret]}" data.txt changed
pre_commit scanchassis "${SHA[scanclean]}" go.mod 'module example.com/demo

go 1.22

require github.com/tacplus-dev/chassis v0.1.0'
NAME="security: pre-release off, a land red on an advisory against its base's code fails as before"
echo '[]' > "$TMP/base-findings.json"
if scan BUILD_SHA="${SHA[scanvulnnext]}" BUILD_BASE="${SHA[scanvuln]}" "${STUBS[@]}" -- run 2>"$TMP/err"; then fail "passed with the switch off"; fi
scan_verdict_is "fail: "
jq -e 'all(.[]; has("owner") and .owner == "demo" and (has("outside") | not))' "$OUT/security/findings.json" >/dev/null || fail "$(outside)"
! grep -q "^### Not this change's" "$OUT/security/summary.md" || fail "$(cat "$OUT/security/summary.md")"
pass

NAME="security: pre-release, a land red only on a finding in a file its change did not touch passes, reported with its owner"
scan BUILD_SHA="${SHA[scanvulnnext]}" BUILD_BASE="${SHA[scanvuln]}" "${PRE[@]}" -- run 2>"$TMP/err" || fail "failed: $(cat "$OUT/security/verdict")"
scan_verdict_is pass
jq -e '[.[] | select(.blocking)] | length >= 2 and all(.outside == "untouched" and .owner == "demo")' "$OUT/security/findings.json" >/dev/null || fail "$(outside)"
sed -n "/^### Not this change's/,/^\$/p" "$OUT/security/summary.md" > "$TMP/outside.md"
grep -qF "decisions/release-cycle-2026-12-01.md" "$TMP/outside.md" &&
  grep -q '^- HIGH osv-scanner GO-2021-0113: golang.org/x/text@0.3.0 (go.mod) (untouched: demo'"'"'s)$' "$TMP/outside.md" || fail "$(cat "$OUT/security/summary.md")"
pass

NAME="security: pre-release, a land adding a vulnerable pin in its own files fails on it"
echo '[]' > "$TMP/base-findings.json"
if scan BUILD_SHA="${SHA[scanvuln]}" BUILD_BASE="$BASE_SHA" "${PRE[@]}" -- run 2>"$TMP/err"; then fail "passed"; fi
scan_verdict_is "fail: "
grep -q "security finding(s) the policy fails, not the base's: GO-2021-0113" "$OUT/security/verdict" || fail "$(cat "$OUT/security/verdict")"
jq -e '[.[] | select(.blocking)] | length >= 2 and all(.outside == null)' "$OUT/security/findings.json" >/dev/null || fail "$(outside)"
pass

NAME="security: pre-release, a secret fails even in a file its change did not touch"
if scan BUILD_SHA="${SHA[scansecretnext]}" BUILD_BASE="${SHA[scansecret]}" "${PRE[@]}" -- run 2>"$TMP/err"; then fail "a secret passed"; fi
scan_verdict_is "fail: "
blocking | grep -q '^gitleaks [^ ]*aws-access-token[^ ]* deploy/env.txt:1$' || fail "$(blocking)"
pass

NAME="security: pre-release, a dependency another component owns is reported on its owner, never failing"
if scan BUILD_SHA="${SHA[scanchassis]}" BUILD_BASE="$BASE_SHA" "${STUBS[@]}" -- run 2>"$TMP/err"; then fail "passed with the switch off"; fi
scan BUILD_SHA="${SHA[scanchassis]}" BUILD_BASE="$BASE_SHA" "${PRE[@]}" -- run 2>"$TMP/err" || fail "failed: $(cat "$OUT/security/verdict")"
[[ "$(outside)" == "osv-scanner GO-2026-7001 dependency chassis" ]] || fail "$(outside)"
grep -q '^- HIGH osv-scanner GO-2026-7001: github.com/tacplus-dev/chassis@0.1.0 (go.mod) (dependency: chassis'"'"'s)$' "$OUT/security/summary.md" || fail "$(cat "$OUT/security/summary.md")"
pass

NAME="security: pre-release, a finding in the code the gates generated is tacplus's, never failing"
mkdir -p "$TMP/out-$((n + 1))/generated/m"; printf '%s\n' "${VULN[1]}" > "$TMP/out-$((n + 1))/generated/m/go.mod"
if scan BUILD_SHA="${SHA[scanclean]}" BUILD_BASE="$BASE_SHA" "${STUBS[@]}" -- run 2>"$TMP/err"; then fail "passed with the switch off"; fi
mkdir -p "$TMP/out-$((n + 1))/generated/m"; printf '%s\n' "${VULN[1]}" > "$TMP/out-$((n + 1))/generated/m/go.mod"
scan BUILD_SHA="${SHA[scanclean]}" BUILD_BASE="$BASE_SHA" "${PRE[@]}" -- run 2>"$TMP/err" || fail "failed: $(cat "$OUT/security/verdict")"
jq -e '[.[] | select(.blocking)] | length >= 1 and all(.outside == "generated" and .owner == "tacplus")' "$OUT/security/findings.json" >/dev/null || fail "$(outside)"
pass

NAME="security: pre-release, a nightly and a release keep the full policy"
for kind in nightly release; do
  e=(BUILD_SCAN_KIND="$kind"); [[ "$kind" == release ]] && e+=(BUILD_TAG=v1.2.3)
  if scan BUILD_SHA="${SHA[scanvulnnext]}" BUILD_BASE="${SHA[scanvuln]}" "${PRE[@]}" "${e[@]}" PATH="$TMP/bin:$TMP/scanbin-nightly:$SB:$PATH" -- run 2>"$TMP/err"; then fail "$kind passed"; fi
  scan_verdict_is "fail: "
  jq -e 'all(.[]; has("outside") | not)' "$OUT/security/findings.json" >/dev/null || fail "$kind: $(outside)"
done
rm -f "$TMP/base-findings.json"
pass

NAME="security: the build pipeline turns the pre-release mode on, in one line, and the plan hands it to the security job"
[[ "$(civar BUILD_SECURITY_PRE_RELEASE)" == 1 ]] || fail "ci/build.gitlab-ci.yml does not set BUILD_SECURITY_PRE_RELEASE: '$(civar BUILD_SECURITY_PRE_RELEASE)'"
[[ "$(grep -c 'BUILD_SECURITY_PRE_RELEASE' "$ROOT/ci/build.gitlab-ci.yml")" == 1 ]] || fail "not one line: $(grep -n BUILD_SECURITY_PRE_RELEASE "$ROOT/ci/build.gitlab-ci.yml")"
build BUILD_SHA="${SHA[pass]}" BUILD_SECURITY_PRE_RELEASE=1 -- plan 2>"$TMP/err" || fail "plan failed"
sed -n '/^security-demo:$/,/^[^ ]/p' "$OUT/build-gates.yml" | grep -qxF '    BUILD_SECURITY_PRE_RELEASE: "1"' || fail "$(sed -n '/^security-demo:$/,/^[^ ]/p' "$OUT/build-gates.yml")"
build BUILD_SHA="${SHA[pass]}" -- plan 2>"$TMP/err" || fail "plan failed"
sed -n '/^security-demo:$/,/^[^ ]/p' "$OUT/build-gates.yml" | grep -qxF '    BUILD_SECURITY_PRE_RELEASE: ""' || fail "$(sed -n '/^security-demo:$/,/^[^ ]/p' "$OUT/build-gates.yml")"
pass

# looper#217: a land's base no build published (the manager's HISTORY.md push,
# the nightly's PROPOSALS.md) compares with its nearest first-parent ancestor
# that one did, else the last nightly's: never with nothing.
git -C "$work" checkout -q -b scanhistory "$BASE_SHA"
printf 'history\n' > "$work/HISTORY.md"; git -C "$work" add -A; git -C "$work" commit -qm "HISTORY.md"
printf 'proposals\n' > "$work/PROPOSALS.md"; git -C "$work" add -A; git -C "$work" commit -qm "PROPOSALS.md"
git -C "$work" push -q "$SRV/repos/github.com/tacplus-dev/demo.git" HEAD:refs/heads/scanhistory
H1="$(git -C "$work" rev-parse HEAD~1)"; H2="$(git -C "$work" rev-parse HEAD)"
NAME="security: a land on a HISTORY.md-only head keeps main's findings standing, its nearest published ancestor's"
cp "$TMP/vuln-findings.json" "$TMP/base-findings.json"; printf '%s\n' "$H2" "$H1" > "$TMP/unpublished"
scan BUILD_SHA="${SHA[scanvuln]}" BUILD_BASE="$H2" -- run 2>"$TMP/err" || fail "the land failed on main's findings: $(cat "$OUT/security/verdict")"
scan_verdict_is pass
[[ "$(grep -o 'security-demo/[^ ]*/findings.json' "$TMP/api.log" | grep -v nightly)" == \
   "$(printf 'security-demo/%s/findings.json\n' "$H2" "$H1" "$BASE_SHA")" ]] || fail "asked for: $(cat "$TMP/api.log")"
jq -e '[.[] | select(.blocking)] | length >= 2 and all(.standing)' "$OUT/security/findings.json" >/dev/null || fail "standing: $(standing)"
grep -q "standing (${BASE_SHA:0:12}'s)" "$OUT/security/summary.md" &&
  grep -qF "The base ${H2:0:12} published no findings (no build ran on it): its findings are its nearest first-parent ancestor with a report, $BASE_SHA, 2 commit(s) before it (looper#217)." \
    "$OUT/security/summary.md" || fail "$(cat "$OUT/security/summary.md")"
pass

NAME="security: a land whose base and its ancestors published nothing compares with the last nightly's, and names its commit"
printf '%s\n' "$H2" "$H1" "$BASE_SHA" > "$TMP/unpublished"
cp "$TMP/vuln-findings.json" "$TMP/previous.json"; printf '## Security checks: demo %s (nightly)\n' "$BASE_SHA" > "$TMP/previous-summary.md"
scan BUILD_SHA="${SHA[scanvuln]}" BUILD_BASE="$H2" -- run 2>"$TMP/err" || fail "the land failed on the nightly's findings: $(cat "$OUT/security/verdict")"
scan_verdict_is pass
jq -e '[.[] | select(.blocking)] | length >= 2 and all(.standing)' "$OUT/security/findings.json" >/dev/null || fail "standing: $(standing)"
grep -qF "its findings are the last nightly's, of ${BASE_SHA:0:12}: none of its last 20 first-parent commits has one (looper#217)." "$OUT/security/summary.md" ||
  fail "$(cat "$OUT/security/summary.md")"
pass

NAME="security: with no findings of the base, its ancestors or a nightly, every blocking finding fails, and the summary says so"
rm -f "$TMP/previous.json" "$TMP/previous-summary.md"
if scan BUILD_SHA="${SHA[scanvuln]}" BUILD_BASE="$H2" -- run 2>"$TMP/err"; then fail "passed with nothing to compare with"; fi
scan_verdict_is "fail: "
jq -e 'all(.standing | not)' "$OUT/security/findings.json" >/dev/null || fail "standing: $(standing)"
grep -qF "No findings of the base ${H2:0:12} (its build published none), of its last 20 first-parent commits or of a nightly" "$OUT/security/summary.md" ||
  fail "$(cat "$OUT/security/summary.md")"
rm -f "$TMP/unpublished" "$TMP/base-findings.json"
pass

# looper#207: Semgrep took 29 of a tacplus land's 49 security minutes on the
# code its gates generated, of which a land changes few files. A wrapper logs
# the files each Semgrep run is given to read, by its target's name.
NAME="security: a land's Semgrep reads only the generated files its base's read differently, and takes the base's findings for the rest"
W="$TMP/semgrep-read"; mkdir -p "$W"
printf '#!/usr/bin/env bash\nfor a; do t="$a"; done\n[[ "$1" == --version ]] || echo "$(basename "$t"): $(cd "$t" && find . -type f | sed "s#^[.]/##" | LC_ALL=C sort | paste -sd" " -)" >> "%s/semgrep-read.log"\nPATH="${PATH#*:}" exec semgrep "$@"\n' "$TMP" > "$W/semgrep"
chmod +x "$W/semgrep"
read_path() { local p="$TMP/bin:$SB:$PATH"; ((REAL_SCAN)) && p="$TMP/bin:$PATH"; echo "PATH=$W:$p"; }
gen_tree() { # changed-content
  mkdir -p "$TMP/out-$((n + 1))/generated/a" "$TMP/out-$((n + 1))/generated/b"
  printf 'package a\n\nconst A = 1\n' > "$TMP/out-$((n + 1))/generated/a/same.go"
  printf 'package b\n\nconst B = %s\n' "$1" > "$TMP/out-$((n + 1))/generated/b/changed.go"
}
# The base's build: it reads every generated file, and says what it read.
gen_tree 1; : > "$TMP/semgrep-read.log"
scan BUILD_SHA="${SHA[scanclean]}" "$(read_path)" -- run 2>"$TMP/err" || fail "the base's build failed: $(cat "$OUT/security/verdict")"
grep -qxF "generated: a/same.go b/changed.go" "$TMP/semgrep-read.log" || fail "the base's read: $(cat "$TMP/semgrep-read.log")"
[[ "$(sed 1d "$OUT/security/semgrep-generated.sha256")" == "$(cd "$OUT/generated" && sha256sum a/same.go b/changed.go)" ]] &&
  head -1 "$OUT/security/semgrep-generated.sha256" | grep -q '^# .* p/default$' || fail "what it read: $(cat "$OUT/security/semgrep-generated.sha256")"
cp "$OUT/security/semgrep-generated.sha256" "$TMP/base-semgrep.sha256"
jq '. + [{tool: "semgrep", kind: "sast", id: "rule.from.base", aliases: [], severity: "MEDIUM", fix: true, where: "generated/a/same.go:3", title: "the base'"'"'s",
          excepted: null, blocking: false, new: true, baselined: false, standing: false, test: false},
         {tool: "semgrep", kind: "sast", id: "rule.from.base", aliases: [], severity: "MEDIUM", fix: true, where: "generated/b/changed.go:3", title: "the base'"'"'s",
          excepted: null, blocking: false, new: true, baselined: false, standing: false, test: false}]' "$OUT/security/findings.json" > "$TMP/base-findings.json"
# A land on it, one generated file changed: Semgrep reads that one; the other keeps the base's finding.
gen_tree 2; : > "$TMP/semgrep-read.log"
scan BUILD_SHA="${SHA[scanclean]}" BUILD_BASE="$BASE_SHA" "$(read_path)" -- run 2>"$TMP/err" || fail "the land failed: $(cat "$OUT/security/verdict")"
grep -qxF "package-get JOB-TOKEN: glcbt-stub security-demo/$BASE_SHA/semgrep-generated.sha256" "$TMP/api.log" || fail "$(cat "$TMP/api.log")"
grep -qxF "semgrep-changed-generated: b/changed.go" "$TMP/semgrep-read.log" || fail "the land's read: $(cat "$TMP/semgrep-read.log")"
! grep -q '^generated: ' "$TMP/semgrep-read.log" || fail "it read the whole generated tree: $(cat "$TMP/semgrep-read.log")"
[[ "$(jq -c '[.[] | select(.id == "rule.from.base") | {where, title, standing}]' "$OUT/security/findings.json")" == \
   '[{"where":"generated/a/same.go:3","title":"the base'"'"'s","standing":true}]' ]] || fail "the base's findings: $(jq -c . "$OUT/security/findings.json")"
grep -qxF -- "- semgrep: generated: 1 file(s) read the same in the base's build (${BASE_SHA:0:12}): its findings there; 1 read here" "$OUT/security/summary.md" ||
  fail "$(cat "$OUT/security/summary.md")"
[[ "$(sed 1d "$OUT/security/semgrep-generated.sha256")" == "$(cd "$OUT/generated" && sha256sum a/same.go b/changed.go)" ]] || fail "what it read: $(cat "$OUT/security/semgrep-generated.sha256")"
# The report publishes it, as the latest and as its commit's.
v="$OUT"
scan BUILD_SHA="${SHA[scanclean]}" BUILD_OUT="$v" -- report 2>"$TMP/err" >/dev/null || fail "report failed: $(cat "$TMP/err")"
for r in latest "${SHA[scanclean]}"; do
  grep -qxF "package-put JOB-TOKEN: glcbt-stub security-demo/$r/semgrep-generated.sha256 $(sha256sum < "$v/security/semgrep-generated.sha256" | cut -c1-12)" "$TMP/api.log" ||
    fail "not published ($r): $(cat "$TMP/api.log")"
done
# Another Semgrep than the base's, or a nightly: every file is read.
sed '1s/.*/# semgrep 0.0.1 p\/default/' "$TMP/base-semgrep.sha256" > "$TMP/x" && mv "$TMP/x" "$TMP/base-semgrep.sha256"
gen_tree 2; : > "$TMP/semgrep-read.log"
scan BUILD_SHA="${SHA[scanclean]}" BUILD_BASE="$BASE_SHA" "$(read_path)" -- run 2>"$TMP/err" || fail "the land failed: $(cat "$OUT/security/verdict")"
grep -qxF "generated: a/same.go b/changed.go" "$TMP/semgrep-read.log" || fail "another version's read was taken: $(cat "$TMP/semgrep-read.log")"
! jq -e 'any(.id == "rule.from.base")' "$OUT/security/findings.json" >/dev/null || fail "another version's findings were taken"
cp "$OUT/security/semgrep-generated.sha256" "$TMP/base-semgrep.sha256"
gen_tree 2; : > "$TMP/semgrep-read.log"
if scan BUILD_SHA="${SHA[scanclean]}" BUILD_BASE="$BASE_SHA" "${NIGHTLY[@]}" "PATH=$W:${NIGHTLY[1]#PATH=}" -- run 2>"$TMP/err"; then :; fi
grep -qxF "generated: a/same.go b/changed.go" "$TMP/semgrep-read.log" || fail "the nightly took the base's read: $(cat "$TMP/semgrep-read.log")"
rm -f "$TMP/base-semgrep.sha256" "$TMP/base-findings.json"
pass

NAME="security: a recorded baseline: its findings, by tool, rule and file up to its count, are baselined, not new, wherever their lines move"
scan BUILD_SHA="${SHA[scanbase]}" -- run 2>"$TMP/err" || fail "MEDIUM findings failed the build: $(cat "$OUT/security/verdict")"
g306() { jq -c '[.[] | select(.tool == "gosec" and .id == "G306") | {where, new, baselined}]' "$OUT/security/findings.json"; }
[[ "$(g306)" == '[{"where":"main.go:6","new":true,"baselined":false},{"where":"main.go:7","new":true,"baselined":false}]' ]] || fail "$(g306)"
"$ROOT/looper-scan" baseline "$OUT/security/findings.json" > "$TMP/baseline.json" 2>"$TMP/err" || fail "baseline: $(cat "$TMP/err")"
if ((REAL_SCAN)); then
  # The real scanners find more: the planted entry among them, written as the README shows it (looper#154).
  grep -qE '^  \{"count":2,"file":"main.go","id":"G306","tool":"gosec"\},?$' "$TMP/baseline.json" || fail "baseline: $(cat "$TMP/baseline.json")"
else
  [[ "$(cat "$TMP/baseline.json")" == "$G306_BASELINE" ]] || fail "baseline: $(cat "$TMP/baseline.json")"
fi
cp "$OUT/security/findings.json" "$TMP/previous.json"
scan BUILD_SHA="${SHA[scanbased]}" -- run 2>"$TMP/err" || fail "the baselined commit failed: $(cat "$OUT/security/verdict")"
rm "$TMP/previous.json"
[[ "$(g306)" == '[{"where":"main.go:8","new":false,"baselined":true},{"where":"main.go:9","new":false,"baselined":true},{"where":"main.go:10","new":true,"baselined":false}]' ]] ||
  fail "$(g306)"
grep -q ', 2 baselined (security-baseline.json), ' "$OUT/security/summary.md" || fail "$(cat "$OUT/security/summary.md")"
sed -n '/^### New since the last nightly/,/^$/p' "$OUT/security/summary.md" | grep -q '^- MEDIUM gosec G306: main.go:10$' ||
  fail "$(cat "$OUT/security/summary.md")"
[[ "$(jq -c '[.runs[] | select(.tool.driver.name == "gosec") | .results[] | select(.ruleId == "G306") | [.level, .properties.baselined]]' "$OUT/security/findings.sarif")" == \
   '[["note",true],["note",true],["warning",false]]' ]] || fail "SARIF: $(jq -c . "$OUT/security/findings.sarif")"
pass

NAME="security: a baseline of 20000 entries is read: its findings are baselined (looper#201)"
scan BUILD_SHA="${SHA[scanbigbase]}" -- run 2>"$TMP/err" || fail "$(cat "$OUT/security/verdict"): $(tail -3 "$TMP/err")"
[[ "$(jq -c '[.[] | select(.tool == "gosec" and .id == "G306") | .baselined]' "$OUT/security/findings.json")" == '[true,true,false]' ]] ||
  fail "$(jq -c . "$OUT/security/findings.json")"
pass

NAME="security: a baseline never takes a HIGH finding nor one the policy fails, and a baseline without counts fails the run"
if scan BUILD_SHA="${SHA[scanvulnbase]}" -- run 2>"$TMP/err"; then fail "a baseline accepted a HIGH finding"; fi
blocking | grep -q '^osv-scanner GO-2021-0113 golang.org/x/text@0.3.0 (go.mod)$' || fail "$(blocking)"
jq -e 'all(.[]; .baselined == false or (.severity | IN("MEDIUM", "LOW", "UNKNOWN")))' "$OUT/security/findings.json" >/dev/null ||
  fail "$(cat "$OUT/security/findings.json")"
if ((!REAL_SCAN)); then
  jq -e '.[] | select(.id == "GO-2026-5970") | .baselined and (.new | not)' "$OUT/security/findings.json" >/dev/null || fail "$(cat "$OUT/security/findings.json")"
  "$ROOT/looper-scan" baseline "$TMP/vuln-findings.json" > "$TMP/baseline.json" 2>"$TMP/err" || fail "baseline: $(cat "$TMP/err")"
  [[ "$(cat "$TMP/baseline.json")" == '[
  {"count":1,"file":"golang.org/x/text@0.3.0 (go.mod)","id":"GO-2026-5970","tool":"osv-scanner"}
]' ]] || fail "the baseline of the planted pin: $(cat "$TMP/baseline.json")"
fi
jq -n '[{tool: "gitleaks", kind: "secret", id: "k", severity: "CRITICAL", where: "a:1", blocking: true, excepted: null}]' > "$TMP/secret.json"
[[ "$("$ROOT/looper-scan" baseline "$TMP/secret.json")" == $'[\n]' ]] || fail "a secret was baselined"
# gosec reports a finding over several lines with a range (looper#156): its file is without it too.
jq -n '[{tool: "gosec", kind: "sast", id: "G104", severity: "LOW", where: "pkg/b.go:669-684", blocking: false, excepted: null},
        {tool: "gosec", kind: "sast", id: "G104", severity: "LOW", where: "pkg/b.go:12", blocking: false, excepted: null}]' > "$TMP/range.json"
[[ "$("$ROOT/looper-scan" baseline "$TMP/range.json")" == '[
  {"count":2,"file":"pkg/b.go","id":"G104","tool":"gosec"}
]' ]] || fail "the baseline of a range: $("$ROOT/looper-scan" baseline "$TMP/range.json")"
if scan BUILD_SHA="${SHA[scanbadbase]}" -- run 2>"$TMP/err"; then fail "a baseline without counts passed"; fi
scan_verdict_is "fail: security-baseline.json: not a list of {tool, id, file, count}"
pass

NAME="security: the report publishes the run's findings as the repository's latest, with the job token"
v="$OUT"
scan BUILD_SHA="${SHA[scanvuln]}" BUILD_OUT="$v" -- report 2>"$TMP/err" > "$TMP/report.out" || fail "report failed: $(cat "$TMP/err")"
grep -qxF "package-put JOB-TOKEN: glcbt-stub security-demo/latest/findings.json $(sha256sum < "$v/security/findings.json" | cut -c1-12)" "$TMP/api.log" ||
  fail "$(cat "$TMP/api.log")"
grep -q "^package-put JOB-TOKEN: glcbt-stub security-demo/latest/summary.md " "$TMP/api.log" || fail "$(cat "$TMP/api.log")"
# And as its commit's (looper#180): what a land built on that commit compares with.
grep -qxF "package-put JOB-TOKEN: glcbt-stub security-demo/${SHA[scanvuln]}/findings.json $(sha256sum < "$v/security/findings.json" | cut -c1-12)" "$TMP/api.log" ||
  fail "not published as its commit's: $(cat "$TMP/api.log")"
grep -q '^## Security checks: demo ' "$TMP/report.out" || fail "the summary is not in the job's log"
pass

# looper#309: the same content was scanned at its merge request's gate, again
# on main and again by the nightly (197 security jobs for 35 merges). A
# build's scan is stored by what was scanned (the tree, the gates' built/ and
# generated/, the tools and rules, looper-scan itself) and a build of the same
# key within BUILD_SCAN_REUSE_HOURS reuses it; the policy always runs again.
reused() { grep -q 'security: reused the result of ' "$TMP/err"; }
scanned_because() { # why
  ! reused && grep -qF "security: scanned, not reused: $1" "$TMP/err" || fail "not scanned because '$1': $(grep 'security' "$TMP/err" | tail -5)"
}
scan_ran() { grep -q '] semgrep: source: done in ' "$TMP/err"; }
NAME="security: a build of a tree scanned by the same tools reuses its scan, the policy run again; the nightly and a release always scan (looper#309)"
rm -rf "$TMP/scans"; mkdir -p "$TMP/scans"
J1=https://gitlab.com/tacplus-dev/build/-/jobs/31
if scan BUILD_SHA="${SHA[scanvuln]}" CI_JOB_URL="$J1" -- run 2>"$TMP/err"; then fail "passed"; fi
scanned_because "no stored scan of this tree and these tools"
scan_ran || fail "the scanners did not run"
SCAN_V="$(jq -r .version "$OUT/security/scan/key.json")"
[[ "$SCAN_V" =~ ^scan-[0-9a-f]{64}$ ]] || fail "key: $(cat "$OUT/security/scan/key.json")"
jq -e --arg t "$(git -C "$work" rev-parse "${SHA[scanvuln]}^{tree}")" '.key.tree == $t and .key.built == "none" and .key.generated == "none" and .key.kind == "build"
  and (.key.tools | has("gosec")) and .key.semgrep_config == "p/default" and (.key.looper_scan | test("^[0-9a-f]{64}$")) and .job == "'"$J1"'"' \
  "$OUT/security/scan/key.json" >/dev/null || fail "key: $(cat "$OUT/security/scan/key.json")"
cp "$OUT/security/verdict" "$TMP/first-verdict"; jq -S . "$OUT/security/findings.json" > "$TMP/first-findings.json"
v="$OUT"
scan BUILD_SHA="${SHA[scanvuln]}" BUILD_OUT="$v" -- report 2>"$TMP/err" >/dev/null || fail "report failed: $(cat "$TMP/err")"
for f in scan.tgz key.json; do
  grep -q "^package-put JOB-TOKEN: glcbt-stub security-demo/$SCAN_V/$f " "$TMP/api.log" || fail "$f not stored: $(cat "$TMP/api.log")"
done
# The same commit again: its scan reused, the same verdict and findings, the scanners not run, nothing stored again.
if scan BUILD_SHA="${SHA[scanvuln]}" -- run 2>"$TMP/err"; then fail "a reused scan passed"; fi
reused || fail "not reused: $(grep security "$TMP/err" | tail -5)"
grep -q "security: reused the result of $J1 " "$TMP/err" || fail "the log does not name whose: $(grep reused "$TMP/err")"
! scan_ran || fail "the scanners ran"
cmp -s "$OUT/security/verdict" "$TMP/first-verdict" || fail "verdict: $(cat "$OUT/security/verdict") vs $(cat "$TMP/first-verdict")"
cmp -s <(jq -S . "$OUT/security/findings.json") "$TMP/first-findings.json" || fail "findings: $(diff "$TMP/first-findings.json" <(jq -S . "$OUT/security/findings.json"))"
grep -q "^Reused (looper#309): the scan of $J1, " "$OUT/security/summary.md" || fail "summary: $(head -8 "$OUT/security/summary.md")"
for f in sbom.cdx.json sbom.spdx.json durations.json databases.json tools.json findings.sarif; do [[ -s "$OUT/security/$f" ]] || fail "no $f"; done
ls "$OUT/security/raw" | grep -q '^osv-scanner-source.json$' || fail "no raw report: $(ls "$OUT/security/raw")"
[[ ! -e "$OUT/security/scan" ]] || fail "a reused scan is stored again (its age would restart)"
# A merge commit whose tree is the merge request's head's: reused.
same="$(git -C "$work" commit-tree "${SHA[scanvuln]}^{tree}" -p "${SHA[scanvuln]}" -m "a merge, its tree the head's")"
git -C "$work" push -q "$SRV/repos/github.com/tacplus-dev/demo.git" "$same:refs/heads/scansametree"
if scan BUILD_SHA="$same" -- run 2>"$TMP/err"; then fail "passed"; fi
reused || fail "a commit of the same tree was not reused: $(grep security "$TMP/err" | tail -5)"
# The policy runs again: a land on a base with the same findings passes, them standing.
cp "$TMP/vuln-findings.json" "$TMP/base-findings.json"
scan BUILD_SHA="$same" BUILD_BASE="$BASE_SHA" -- run 2>"$TMP/err" || fail "the land failed on its base's findings: $(cat "$OUT/security/verdict")"
reused || fail "not reused"
jq -e '[.[] | select(.blocking)] | length >= 2 and all(.standing)' "$OUT/security/findings.json" >/dev/null || fail "standing: $(standing)"
rm -f "$TMP/base-findings.json"
# The nightly and a release always scan, and never ask for a stored scan.
if scan BUILD_SHA="${SHA[scanvuln]}" "${NIGHTLY[@]}" -- run 2>"$TMP/err"; then fail "passed"; fi
! reused && scan_ran || fail "the nightly did not scan"
grep -q 'always scanned' "$TMP/err" || fail "$(grep security "$TMP/err" | tail -5)"
! grep -q 'security-demo/scan-' "$TMP/api.log" || fail "the nightly asked for a stored scan: $(cat "$TMP/api.log")"
[[ ! -e "$OUT/security/scan" ]] || fail "the nightly's scan is stored as a build's"
if scan BUILD_SHA="${SHA[scanvuln]}" "${NIGHTLY[@]}" BUILD_SCAN_KIND=release -- run 2>"$TMP/err"; then fail "passed"; fi
! reused && ! grep -q 'security-demo/scan-' "$TMP/api.log" || fail "a release reused a build's scan"
pass

NAME="security: any difference scans: the tree, the gates' output, a tool, the rules; a stale, missing, unreadable or mismatched stored scan too (looper#309)"
K="$TMP/scans/security-demo/$SCAN_V"; cp "$K/key.json" "$TMP/key.good"; cp "$K/scan.tgz" "$TMP/scan.good"
again() { # why [VAR=value...]: scanvuln scanned, not reused, because why
  local why="$1"; shift
  if scan BUILD_SHA="${SHA[scanvuln]}" "$@" -- run 2>"$TMP/err"; then fail "passed"; fi
  scanned_because "$why"; scan_ran || fail "the scanners did not run"
}
scan BUILD_SHA="${SHA[scanclean]}" -- run 2>"$TMP/err" || fail "the clean commit failed"
scanned_because "no stored scan of this tree and these tools"
mkdir -p "$TMP/out-$((n + 1))/built"; printf 'more\n' > "$TMP/out-$((n + 1))/built/extra.txt"
again "no stored scan of this tree and these tools"
mkdir -p "$TMP/out-$((n + 1))/generated/model"; printf 'package model\n' > "$TMP/out-$((n + 1))/generated/model/model.go"
again "no stored scan of this tree and these tools"
W="$TMP/gosec-next"; mkdir -p "$W"
printf '#!/usr/bin/env bash\n[[ "$1" != -version ]] || { echo "Version: 2.31.0"; exit; }\nPATH="${PATH#*:}" exec gosec "$@"\n' > "$W/gosec"; chmod +x "$W/gosec"
again "no stored scan of this tree and these tools" PATH="$W:$TMP/bin:$( ((REAL_SCAN)) || echo "$SB:")$PATH"
again "no stored scan of this tree and these tools" BUILD_SEMGREP_CONFIG=p/ci
# Stale: older than BUILD_SCAN_REUSE_HOURS (24 by default); 0, never reused.
jq --arg t "$(date -u -d '-25 hours' +%Y-%m-%dT%H:%M:%SZ)" '.scanned_at = $t' "$TMP/key.good" > "$K/key.json"
again "it is 25h old, past BUILD_SCAN_REUSE_HOURS (24)"
scan BUILD_SHA="${SHA[scanvuln]}" BUILD_SCAN_REUSE_HOURS=48 -- run 2>"$TMP/err" || true
reused || fail "within BUILD_SCAN_REUSE_HOURS=48, not reused: $(grep security "$TMP/err" | tail -5)"
cp "$TMP/key.good" "$K/key.json"
again "BUILD_SCAN_REUSE_HOURS is 0" BUILD_SCAN_REUSE_HOURS=0
! grep -q 'security-demo/scan-' "$TMP/api.log" || fail "asked for a stored scan with BUILD_SCAN_REUSE_HOURS=0"
if scan BUILD_SHA="${SHA[scanvuln]}" BUILD_SCAN_REUSE_HOURS=a -- run 2>"$TMP/err"; then fail "passed"; fi
scan_verdict_is "fail: BUILD_SCAN_REUSE_HOURS 'a' is not a number of hours"
# Mismatched, unreadable, missing.
jq '.key.tree = "0000000000000000000000000000000000000000"' "$TMP/key.good" > "$K/key.json"
again "its stored key cannot be read or is not this scan's"
echo 'not json' > "$K/key.json"
again "its stored key cannot be read or is not this scan's"
cp "$TMP/key.good" "$K/key.json"; head -c 100 "$TMP/scan.good" > "$K/scan.tgz"
again "its scan.tgz is not a whole scan"
tar -czf "$K/scan.tgz" -C "$TMP" key.good
again "its scan.tgz is not a whole scan"
rm "$K/scan.tgz"
again "its scan.tgz cannot be read"
rm -rf "$K"
again "no stored scan of this tree and these tools"
# Whole again, reused again.
mkdir -p "$K"; cp "$TMP/key.good" "$K/key.json"; cp "$TMP/scan.good" "$K/scan.tgz"
if scan BUILD_SHA="${SHA[scanvuln]}" -- run 2>"$TMP/err"; then fail "passed"; fi
reused || fail "not reused: $(grep security "$TMP/err" | tail -5)"
rm -rf "$TMP/scans"
pass

# looper#210: a security job killed, OOM-killed, timed out, never scheduled or
# its runner lost leaves no findings, and its report published nothing: the
# latest stayed the last run's, which the nightly scan read as that night's.
NAME="security: a security job that left no findings: its report publishes a summary saying so as the latest, keeps the last findings, and fails"
v="$TMP/no-findings"; rm -rf "$v"; mkdir -p "$v"
printf '%s\n' "## Security checks: demo ${SHA[scanclean]} (build)" "" "Pipeline https://gitlab.com/tacplus-dev/build/-/pipelines/7, started 2026-11-20T04:01:00Z." "" "0 finding(s)." \
  > "$TMP/latest-summary.md"
none() { # [VAR=value...]: the report of a run with no findings, its summary in $TMP/report.out
  if scan BUILD_SHA="${SHA[scanvuln]}" BUILD_SCAN_KIND=nightly BUILD_OUT="$v" CI_JOB_URL=https://gitlab.com/tacplus-dev/build/-/jobs/9 "$@" -- report \
       2>"$TMP/err" > "$TMP/report.out"; then fail "no findings, and the report passed"; fi
  grep -qxF "package-put JOB-TOKEN: glcbt-stub security-demo/latest/summary.md $(sha256sum < "$TMP/report.out" | cut -c1-12)" "$TMP/api.log" ||
    fail "its summary was not published as the latest: $(cat "$TMP/api.log")"
  [[ "$(grep -c '^package-put' "$TMP/api.log")" == 1 ]] || fail "published more than the summary: $(cat "$TMP/api.log")"
}
none
s="$(cat "$TMP/report.out")"
[[ "$(sed -n 1p <<<"$s")" == "## Security checks: demo ${SHA[scanvuln]} (nightly): no report" ]] || fail "header: $s"
sed -n 3p <<<"$s" | grep -qE '^Pipeline https://gitlab\.com/tacplus-dev/build/-/pipelines/1, job https://gitlab\.com/tacplus-dev/build/-/jobs/9, reported [0-9T:-]{19}Z\.$' ||
  fail "its run: $s"
sed -n '/^### Problems (each fails the run)$/,/^$/p' <<<"$s" | grep -qF -- "- security-demo left no findings: no security/ artifact: it was killed, OOM-killed or timed out, its pod never scheduled, or its runner lost (its log in the pipeline says which)" ||
  fail "why: $s"
grep -qxF "Last report, whose findings security-demo/latest/findings.json still holds: demo ${SHA[scanclean]} (build); Pipeline https://gitlab.com/tacplus-dev/build/-/pipelines/7, started 2026-11-20T04:01:00Z." <<<"$s" ||
  fail "the last report: $s"
grep -qF "the security job left no findings: published security-demo/latest/summary.md saying so" "$TMP/err" || fail "$(cat "$TMP/err")"
# A verdict without findings (a step before the scanners failed): its why. The
# last report, a summary of no report itself: its last report, carried on.
mkdir -p "$v/security"; echo "fail: no read-only GitHub token (the tacplus-reader app)" > "$v/security/verdict"
cp "$TMP/report.out" "$TMP/latest-summary.md"
none
s="$(cat "$TMP/report.out")"
grep -qF -- "- security-demo left no findings: its verdict: fail: no read-only GitHub token (the tacplus-reader app)" <<<"$s" || fail "why: $s"
grep -qxF "Last report, whose findings security-demo/latest/findings.json still holds: demo ${SHA[scanclean]} (build); Pipeline https://gitlab.com/tacplus-dev/build/-/pipelines/7, started 2026-11-20T04:01:00Z." <<<"$s" ||
  fail "the last report, carried on: $s"
# A last report of before looper#210, which names no run; and none at all.
printf '%s\n' "## Security checks: demo ${SHA[scanclean]} (nightly)" "" "0 finding(s)." > "$TMP/latest-summary.md"
none
grep -qxF "Last report, whose findings security-demo/latest/findings.json still holds: demo ${SHA[scanclean]} (nightly); its summary names no run (before looper#210)." "$TMP/report.out" ||
  fail "an older last report: $(cat "$TMP/report.out")"
rm -f "$TMP/latest-summary.md"
none
grep -qxF "Last report: none (security-demo/latest had no summary)." "$TMP/report.out" || fail "no last report: $(cat "$TMP/report.out")"
rm -rf "$v"
pass

# looper#211: new was measured against the latest, which a land's build or a
# --build publishes too, so a finding one of them saw first was never new to
# the nightly, never on its summary, never filed. A nightly compares with the
# last nightly's findings, which only a nightly's report publishes.
NAME="security: a finding first seen by a land's build is new to the next nightly, which compares with the last nightly's, not the latest"
# The last nightly found nothing; a land's build of the vulnerable commit, on
# a base that has its findings (standing), passes and is published, but not as the nightly's.
echo '[]' > "$TMP/previous.json"; cp "$TMP/vuln-findings.json" "$TMP/base-findings.json"
scan BUILD_SHA="${SHA[scanvuln]}" BUILD_BASE="$BASE_SHA" -- run 2>"$TMP/err" || fail "the land failed: $(cat "$OUT/security/verdict")"
v="$OUT"
scan BUILD_SHA="${SHA[scanvuln]}" BUILD_OUT="$v" -- report 2>"$TMP/err" >/dev/null || fail "report failed: $(cat "$TMP/err")"
grep -q "^package-put JOB-TOKEN: glcbt-stub security-demo/latest/findings.json " "$TMP/api.log" || fail "$(cat "$TMP/api.log")"
! grep -q "security-demo/nightly/" "$TMP/api.log" || fail "a land's build published as the last nightly's: $(cat "$TMP/api.log")"
cp "$v/security/findings.json" "$TMP/latest.json"
# The next nightly: new, though the latest has it.
if scan BUILD_SHA="${SHA[scanvuln]}" "${NIGHTLY[@]}" -- run 2>"$TMP/err"; then fail "passed"; fi
! grep -q "security-demo/latest/" "$TMP/api.log" || fail "compared with the latest: $(cat "$TMP/api.log")"
jq -e '[.[] | select(.id == "GO-2021-0113")] | length > 0 and all(.new)' "$OUT/security/findings.json" >/dev/null ||
  fail "not new: $(jq -c '[.[] | select(.id == "GO-2021-0113")]' "$OUT/security/findings.json")"
sed -n '/^### New since the last nightly/,/^$/p' "$OUT/security/summary.md" | grep -q '^- HIGH [a-z-]* GO-2021-0113: ' ||
  fail "$(cat "$OUT/security/summary.md")"
# Its report publishes it as the last nightly's too, what the next one compares with.
v="$OUT"
scan BUILD_SHA="${SHA[scanvuln]}" BUILD_SCAN_KIND=nightly BUILD_OUT="$v" -- report 2>"$TMP/err" >/dev/null || fail "report failed: $(cat "$TMP/err")"
grep -qxF "package-put JOB-TOKEN: glcbt-stub security-demo/nightly/findings.json $(sha256sum < "$v/security/findings.json" | cut -c1-12)" "$TMP/api.log" ||
  fail "not published as the last nightly's: $(cat "$TMP/api.log")"
grep -q "^package-put JOB-TOKEN: glcbt-stub security-demo/latest/findings.json " "$TMP/api.log" || fail "$(cat "$TMP/api.log")"
cp "$v/security/findings.json" "$TMP/previous.json"
# The nightly after it: no longer new, still on the summary, standing.
if scan BUILD_SHA="${SHA[scanvuln]}" "${NIGHTLY[@]}" -- run 2>"$TMP/err"; then fail "passed"; fi
jq -e '[.[] | select(.id == "GO-2021-0113")] | length > 0 and all(.new | not)' "$OUT/security/findings.json" >/dev/null ||
  fail "new again: $(jq -c '[.[] | select(.id == "GO-2021-0113")]' "$OUT/security/findings.json")"
! grep -q '^### New since the last nightly' "$OUT/security/summary.md" || fail "$(cat "$OUT/security/summary.md")"
sed -n '/^### Standing HIGH\/CRITICAL, not baselined, not excepted/,/^$/p' "$OUT/security/summary.md" | grep -q '^- HIGH [a-z-]* GO-2021-0113: ' ||
  fail "$(cat "$OUT/security/summary.md")"
rm -f "$TMP/previous.json" "$TMP/latest.json" "$TMP/base-findings.json"
pass

NAME="security: a scanner the image lacks fails the run"
if ((REAL_SCAN)); then
  echo "skip $NAME: the real scanners are here"
else
  mkdir -p "$TMP/scanbin-less"; cp "$SB"/* "$TMP/scanbin-less/"; rm "$TMP/scanbin-less/gosec"
  if CMD="$ROOT/looper-scan" build PATH="$TMP/bin:$TMP/scanbin-less:$PATH" "${SCAN_API[@]}" BUILD_SHA="${SHA[scanclean]}" -- run 2>"$TMP/err"; then
    fail "passed without gosec"
  fi
  scan_verdict_is "fail: gosec: not in this image"
  pass
fi

# The release jars (looper#147), in every kind, with the stub trivy (the real
# one's Java database is a download of its own) and CodeQL (the nightly's).
JAR_PATH=(PATH="$TMP/bin:$TMP/scanbin-jars:$( ((REAL_SCAN)) || echo "$SB:")$PATH")
mkdir -p "$TMP/scanbin-jars"; cp "$SB/trivy" "$SB/codeql" "$TMP/scanbin-jars/"
NAME="security: every kind, a build too, scans the release jars the gates kept: a shaded dependency's fixed HIGH fails it"
for kind in build nightly release; do
  shaded_jar "$TMP/out-$((n + 1))/built/target/demo-1.0.jar" com.example:demo:1.0 com.fasterxml.jackson.core:jackson-databind:2.9.8
  shaded_jar "$TMP/out-$((n + 1))/built/svc/build/libs/svc-1.0.jar" com.example:svc:1.0
  : > "$TMP/trivy.log"
  e=(); [[ "$kind" == release ]] && e=(BUILD_TAG=v1.2.3)
  if scan "${JAR_PATH[@]}" "${e[@]}" BUILD_SHA="${SHA[scanclean]}" BUILD_SCAN_KIND="$kind" -- run 2>"$TMP/err"; then fail "$kind passed"; fi
  scan_verdict_is "fail: 1 security finding(s) the policy fails: $JAR_CVE"
  [[ "$(blocking)" == "trivy $JAR_CVE com.fasterxml.jackson.core:jackson-databind@2.9.8 (target/demo-1.0.jar)" ]] || fail "$kind: $(blocking)"
  grep -q "^trivy rootfs .*--scanners vuln .*(svc/build/libs/svc-1.0.jar target/demo-1.0.jar)$" "$TMP/trivy.log" ||
    fail "$kind: not the jars alone: $(cat "$TMP/trivy.log")"
  jq -e '.trivy.updated_at' "$OUT/security/databases.json" >/dev/null || fail "$kind: no Trivy database time"
done
pass

NAME="security: an exception in security-exceptions.yaml accepts a jar's finding"
shaded_jar "$TMP/out-$((n + 1))/built/target/demo-1.0.jar" com.example:demo:1.0 com.fasterxml.jackson.core:jackson-databind:2.9.8
scan "${JAR_PATH[@]}" BUILD_SHA="${SHA[scanjarexc]}" -- run 2>"$TMP/err" || fail "the excepted jar failed: $(cat "$OUT/security/verdict")"
scan_verdict_is pass
[[ "$(jq -r '[.[] | select(.excepted) | .tool + ":" + .excepted] | join(" ")' "$OUT/security/findings.json")" == "trivy:$JAR_CVE" ]] ||
  fail "$(cat "$OUT/security/findings.json")"
pass

NAME="security: no release jar, no jar scan"
: > "$TMP/trivy.log"
scan "${JAR_PATH[@]}" BUILD_SHA="${SHA[scanclean]}" -- run 2>"$TMP/err" || fail "failed: $(cat "$OUT/security/verdict")"
[[ ! -s "$TMP/trivy.log" ]] || fail "trivy ran: $(cat "$TMP/trivy.log")"
pass

NAME="security: a nightly and a release fail on a standing finding, and a land with no base's findings on every one"
cp "$TMP/vuln-findings.json" "$TMP/base-findings.json"
for kind in nightly release; do
  e=(BUILD_SCAN_KIND="$kind"); [[ "$kind" == release ]] && e+=(BUILD_TAG=v1.2.3)
  if scan "${JAR_PATH[@]}" BUILD_SHA="${SHA[scanvuln]}" BUILD_BASE="$BASE_SHA" "${e[@]}" -- run 2>"$TMP/err"; then fail "$kind passed on a standing finding"; fi
  scan_verdict_is "fail: "
  grep -q "security finding(s) the policy fails: " "$OUT/security/verdict" || fail "$kind: $(cat "$OUT/security/verdict")"
  jq -e 'all(.[]; .standing == false)' "$OUT/security/findings.json" >/dev/null || fail "$kind: $(standing)"
  ! grep -q "security-demo/$BASE_SHA/" "$TMP/api.log" || fail "$kind asked for the base's findings: $(cat "$TMP/api.log")"
done
rm "$TMP/base-findings.json"
if scan BUILD_SHA="${SHA[scanvuln]}" BUILD_BASE="$BASE_SHA" -- run 2>"$TMP/err"; then fail "passed without the base's findings"; fi
grep -q "security finding(s) the policy fails: " "$OUT/security/verdict" || fail "$(cat "$OUT/security/verdict")"
grep -q "No findings of the base ${BASE_SHA:0:12}" "$OUT/security/summary.md" || fail "$(cat "$OUT/security/summary.md")"
pass

# looper-scan image (looper#167): the Go binaries of an image's /usr/local/bin,
# read by govulncheck -mode=binary, always with stubs (no image here): go
# (version, tool nm) and govulncheck read what a fake binary says it is: its Go,
# no symbol table, the vulnerable functions it calls (govulncheck reports them
# in the same shape whether a binary is stripped or not).
IB="$TMP/scanbin-image"; mkdir -p "$IB"
cat > "$IB/go" <<'EOF'
#!/usr/bin/env bash
f="${@: -1}"
case "$1 $2" in
  "version -m") echo "$f: go1.27.4"; echo "	mod	golang.org/x/vuln	v1.9.0	h1:stub" ;;
  "version "*) v="$(sed -n 's/^go: //p' "$f" 2>/dev/null)"
    if [[ -n "$v" ]]; then echo "$f: $v"; else echo "$f: could not read Go build info from $f: not a Go executable" >&2; fi ;;
  "tool nm") grep -q '^stripped$' "$f" && { echo "reading $f: no symbols" >&2; exit 1; }; echo " 1000 T main.main" ;;
  *) echo "go stub: $*" >&2; exit 1 ;;
esac
EOF
cat > "$IB/govulncheck" <<'EOF'
#!/usr/bin/env bash
[[ "$1 $2 $3" == "-mode=binary -format json" ]] || { echo "govulncheck stub: $*" >&2; exit 2; }
f="$4"; echo "$f" >> "$TMP_IMAGE_LOG"
grep -q '^unreadable$' "$f" && { echo "govulncheck: fetching vulnerabilities: vuln.go.dev: no route to host" >&2; exit 1; }
echo '{"config":{"protocol_version":"v1.0.0","scanner_name":"govulncheck","scanner_version":"v1.9.0","db":"https://vuln.go.dev","db_last_modified":"2026-11-11T02:51:11Z","scan_mode":"binary"}}'
sed -n 's/^vuln: //p' "$f" | while read -r id fixed module version package function; do
  jq -cn --arg id "$id" '{osv: {id: $id, aliases: [], summary: ("the planted " + $id)}}'
  jq -cn --arg id "$id" --arg fixed "$fixed" --arg m "$module" --arg v "$version" --arg p "$package" --arg fn "$function" \
    '{finding: {osv: $id, fixed_version: (if $fixed == "-" then null else $fixed end), trace: [{module: $m, version: $v, package: $p, function: $fn}]}}'
  jq -cn --arg id "$id" --arg m "$module" --arg v "$version" '{finding: {osv: $id, trace: [{module: $m, version: $v}]}}'
done
EOF
chmod +x "$IB/"*
IMG="$TMP/image-root"; mkdir -p "$IMG/usr/local/bin/sub" "$IMG/usr/local/share/looper"
printf 'go: go1.26.10\nvuln: GO-2026-6859 v1.26.11 stdlib go1.26.10 net/http MaxBytesReader\n' > "$IMG/usr/local/bin/docker"
printf 'go: go1.27.4\n' > "$IMG/usr/local/bin/gh"
printf 'go: go1.27.4\nvuln: GO-2021-0113 v0.3.7 golang.org/x/text v0.3.0 golang.org/x/text/language Parse\n' > "$IMG/usr/local/bin/ours"
printf 'go: go1.27.4\nstripped\nvuln: GO-2026-6905 - github.com/blakesmith/ar v0.0.0-20190502131153-809d4375e1fb github.com/blakesmith/ar Next\n' > "$IMG/usr/local/bin/sub/plain"
printf '#!/bin/sh\necho a script\n' > "$IMG/usr/local/bin/tool.sh"
printf '\177ELF, Rust\n' > "$IMG/usr/local/bin/just"
ln -s tool.sh "$IMG/usr/local/bin/link"
# The base image's record: docker and gh as it had them, and a binary of the
# same name the image replaced (ours: its sha256 is not the base image's).
{ echo "# ghcr.io/tacplus-dev/tacplus/build:2.6"
  (cd "$IMG" && sha256sum usr/local/bin/docker usr/local/bin/gh usr/local/bin/just | sed 's:  usr/:  /usr/:')
  echo "$(printf 'base' | sha256sum | cut -d' ' -f1)  /usr/local/bin/ours"; } > "$IMG/usr/local/share/looper/base-image.sha256"
image_scan() { # dir [VAR=value...]
  local d="$1"; shift
  n=$((n + 1)); OUT="$TMP/out-$n"; : > "$TMP/image.log"
  env -i PATH="$IB:$TMP/bin:$SB:$PATH" HOME="$TMP/home" TMPDIR="$TMP" TMP_IMAGE_LOG="$TMP/image.log" \
    BUILD_REPO=looper BUILD_SHA="${SHA[scanclean]}" BUILD_OUT="$OUT" "$@" "$ROOT/looper-scan" image "$IMG" "$d"
}
EXC_IMG="$TMP/image-exc"; mkdir -p "$EXC_IMG"

NAME="security: image: every Go binary of /usr/local/bin under the policy: a fixed version fails, the base image's is tacplus-dev/tacplus's, a stripped one is said"
if image_scan "$EXC_IMG" 2>"$TMP/err"; then fail "passed: $(cat "$TMP/err")"; fi
scan_verdict_is "fail: 2 security finding(s) the policy fails: GO-2021-0113, GO-2026-6859"
[[ "$(blocking)" == "govulncheck GO-2021-0113 golang.org/x/text@v0.3.0 (/usr/local/bin/ours, called: golang.org/x/text/language.Parse)
govulncheck GO-2026-6859 stdlib@go1.26.10 (/usr/local/bin/docker, the base image's: tacplus-dev/tacplus, called: net/http.MaxBytesReader)" ]] ||
  fail "blocking: $(blocking)"
# A stripped binary's findings are every vulnerable function of a package it links: counted, and said.
jq -e '[.[] | select(.id == "GO-2026-6905")] == [{tool: "govulncheck", kind: "sca", id: "GO-2026-6905", aliases: [], severity: "HIGH", fix: false,
  where: "github.com/blakesmith/ar@v0.0.0-20190502131153-809d4375e1fb (/usr/local/bin/sub/plain, read stripped, called: github.com/blakesmith/ar.Next)",
  title: "the planted GO-2026-6905", excepted: null, test: false, scope: "shipped", blocking: false, new: true, baselined: false, standing: false, owner: "looper"}]' "$OUT/security/findings.json" >/dev/null ||
  fail "$(cat "$OUT/security/findings.json")"
# Whose each one is (looper#342): the base image's binary its repository's, the image's own the repository's.
[[ "$(jq -r '[.[] | (if (.where | test(", the base image.s: ")) then "base " else "own " end) + .owner] | unique | join(" ")' "$OUT/security/findings.json")" == "base tacplus own looper" ]] ||
  fail "owners: $(jq -c 'map({where, owner})' "$OUT/security/findings.json")"
[[ "$(sort "$TMP/image.log")" == "$(printf '%s\n' "$IMG/usr/local/bin/docker" "$IMG/usr/local/bin/gh" "$IMG/usr/local/bin/ours" "$IMG/usr/local/bin/sub/plain")" ]] ||
  fail "govulncheck read: $(cat "$TMP/image.log")"
s="$OUT/security/summary.md"
grep -qxF "## Security checks: looper ${SHA[scanclean]} (image)" "$s" || fail "$(cat "$s")"
sed -n "/^### The image's binaries/,/^\$/p" "$s" > "$TMP/bins"
[[ "$(cat "$TMP/bins")" == "### The image's binaries (govulncheck -mode=binary on every Go binary under $IMG/usr/local/bin)
- /usr/local/bin/docker: go1.26.10, the base image's: tacplus-dev/tacplus (ghcr.io/tacplus-dev/tacplus/build:2.6)
- /usr/local/bin/gh: go1.27.4, the base image's: tacplus-dev/tacplus (ghcr.io/tacplus-dev/tacplus/build:2.6)
- /usr/local/bin/ours: go1.27.4
- /usr/local/bin/sub/plain: go1.27.4, read stripped" ]] || fail "$(cat "$s")"
grep -qxF -e "- govulncheck: /usr/local/bin/sub/plain: read stripped (no symbol table): every vulnerable function of a package it links counts as called" "$s" ||
  fail "$(cat "$s")"
grep -qxF -e "- govulncheck: not Go, not read: /usr/local/bin/just, /usr/local/bin/tool.sh" "$s" || fail "$(cat "$s")"
ls "$OUT/security/raw" | grep -q '^govulncheck-binary-' || fail "no raw report: $(ls "$OUT/security/raw")"
jq -e 'keys == ["govulncheck"] and .govulncheck.db_last_modified' "$OUT/security/databases.json" >/dev/null ||
  fail "databases: $(cat "$OUT/security/databases.json")"
pass

NAME="security: image: security-exceptions.yaml accepts a binary's finding, and an expired one fails"
printf 'exceptions:\n  - id: %s\n    reason: "the planted %s"\n    decided_by: jodydadescott\n    expires: %s\n' \
  GO-2021-0113 GO-2021-0113 2099-12-31 GO-2026-6859 GO-2026-6859 2099-12-31 > "$EXC_IMG/security-exceptions.yaml"
image_scan "$EXC_IMG" 2>"$TMP/err" || fail "the accepted findings failed: $(cat "$OUT/security/verdict")"
scan_verdict_is pass
[[ "$(jq -r '[.[] | select(.excepted) | .excepted] | join(" ")' "$OUT/security/findings.json")" == "GO-2021-0113 GO-2026-6859" ]] ||
  fail "$(cat "$OUT/security/findings.json")"
sed -i 's/2099-12-31/2020-01-31/' "$EXC_IMG/security-exceptions.yaml"
if image_scan "$EXC_IMG" 2>"$TMP/err"; then fail "an expired exception passed"; fi
scan_verdict_is "fail: exception GO-2021-0113 expired on 2020-01-31"
pass

NAME="security: image: a binary govulncheck cannot read fails the run; without the base image's record, every binary is the image's own"
rm "$EXC_IMG/security-exceptions.yaml"; mv "$IMG/usr/local/bin/ours" "$TMP/ours"
mv "$IMG/usr/local/share/looper/base-image.sha256" "$TMP/base-image.sha256"
if image_scan "$EXC_IMG" 2>"$TMP/err"; then fail "passed"; fi
blocking | grep -qxF "govulncheck GO-2026-6859 stdlib@go1.26.10 (/usr/local/bin/docker, called: net/http.MaxBytesReader)" || fail "$(blocking)"
grep -qxF -e "- no record of the base image's binaries (/usr/local/share/looper/base-image.sha256): every binary is counted as the image's own" \
  "$OUT/security/summary.md" || fail "$(cat "$OUT/security/summary.md")"
printf 'go: go1.27.4\nunreadable\n' > "$IMG/usr/local/bin/ours"
if image_scan "$EXC_IMG" 2>"$TMP/err"; then fail "passed"; fi
scan_verdict_is "fail: govulncheck: /usr/local/bin/ours: govulncheck: fetching vulnerabilities: vuln.go.dev: no route to host"
mv "$TMP/ours" "$IMG/usr/local/bin/ours"; mv "$TMP/base-image.sha256" "$IMG/usr/local/share/looper/base-image.sha256"
if image_scan "$TMP/nonexistent" 2>"$TMP/err"; then fail "no exceptions directory passed"; fi
grep -q '^usage: ' "$TMP/err" || fail "$(cat "$TMP/err")"
pass

NAME="security: a nightly adds CodeQL and Trivy (Kubernetes manifests): a privileged pod fails it, not a build"
mkdir -p "$TMP/scanbin-nightly"; cp "$SB/codeql" "$SB/trivy" "$TMP/scanbin-nightly/"
SCAN_API+=(PATH="$TMP/bin:$TMP/scanbin-nightly:$( ((REAL_SCAN)) || echo "$SB:")$PATH")
if scan BUILD_SHA="${SHA[scanpod]}" BUILD_SCAN_KIND=nightly -- run 2>"$TMP/err"; then fail "passed"; fi
blocking | grep -qxF 'trivy KSV-0017 k8s/pod.yaml' || fail "$(blocking)"
grep -q "^codeql database create .* --language=go --build-mode=autobuild " "$TMP/codeql.log" || fail "no CodeQL: $(cat "$TMP/codeql.log")"
jq -e '.[] | select(.tool == "codeql") | .id == "go/log-injection" and .severity == "LOW" and .where == "main.go:5"' \
  "$OUT/security/findings.json" >/dev/null || fail "$(cat "$OUT/security/findings.json")"
jq -e '.trivy.updated_at' "$OUT/security/databases.json" >/dev/null || fail "no Trivy database time"
scan BUILD_SHA="${SHA[scanpod]}" -- run 2>"$TMP/err" || fail "a build ran Trivy: $(cat "$OUT/security/verdict")"
touch "$TMP/private"
if scan BUILD_SHA="${SHA[scanpod]}" BUILD_SCAN_KIND=nightly -- run 2>"$TMP/err"; then fail "passed"; fi
rm "$TMP/private"
[[ ! -s "$TMP/codeql.log" ]] || fail "CodeQL ran on a private repository"
grep -q "^- codeql: not run: demo is not known to be public" "$OUT/security/summary.md" || fail "$(cat "$OUT/security/summary.md")"
unset 'SCAN_API[-1]'
pass

# tacplus-dev/tacplus#1238: Trivy resolves a pom's dependencies from the local
# Maven repository, else from Maven Central, which refused it (429) on
# tacplus's tree: Trivy exited 1 ("populate the local Maven cache"). The stub
# Trivy fails so on any dependency not in $HOME/.m2/repository; the stub
# Maven's go-offline fetches a reactor's (the pom given and its modules'), a
# sibling from the reactor alone, as Maven does.
NAME="security: Maven fetches the dependencies of each reactor (at its root) before Trivy reads the poms; when it cannot, Trivy's error stands (tacplus-dev/tacplus#1238)"
MB="$TMP/scanbin-maven"; mkdir -p "$MB"; cp "$SB/codeql" "$SB/osv-scanner" "$MB/"
cat > "$MB/trivy" <<EOF
#!/usr/bin/env bash
if [[ "\$1" == fs ]]; then
  while read -r p; do
    while read -r g a v; do
      [[ "\$g" != com.example.demo && ! -f "\$HOME/.m2/repository/\${g//.//}/\$a/\$v/\$a-\$v.pom" ]] || continue
      echo "FATAL Error remote Maven repository returned 429 Too Many Requests for https://repo.maven.apache.org/maven2/\${g//.//}/\$a/\$v/\$a-\$v.pom." >&2
      echo "To avoid this, populate the local Maven cache before scanning (e.g. run \\\`mvn dependency:resolve\\\`, or \\\`mvn install\\\` for a multi-module project, and cache ~/.m2 in CI)." >&2
      exit 1
    done < <(sed -n 's:.*<dependency><groupId>\([^<]*\)</groupId><artifactId>\([^<]*\)</artifactId><version>\([^<]*\)</version>.*:\1 \2 \3:p' "\$p")
  done < <(find "\${@: -1}" -name .git -prune -o -name pom.xml -type f -print)
fi
exec "$SB/trivy" "\$@"
EOF
cat > "$MB/mvn" <<EOF
#!/usr/bin/env bash
repo="" pom="" a=("\$@")
for ((i = 0; i < \${#a[@]}; i++)); do
  case "\${a[i]}" in -Dmaven.repo.local=*) repo="\${a[i]#*=}" ;; -f) pom="\${a[i+1]}" ;; esac
done
echo "mvn \${pom#*/src/} \${repo#"\$HOME/"} \${@: -1}" >> "$TMP/mvn.log"
[[ -z "\${MVN_FAIL:-}" ]] || { echo "[ERROR] Failed to execute goal on project root: Could not transfer artifact org.example:lib-a:pom:1.0 from/to central: status code: 429"; exit 1; }
reactor=("\$pom"); arts=()
for ((i = 0; i < \${#reactor[@]}; i++)); do
  d="\$(dirname "\${reactor[i]}")"; arts+=("\$(sed -n 's:.*<artifactId>\([^<]*\)</artifactId><version>.*:\1:p' "\${reactor[i]}" | head -1)")
  for m in \$(grep -o '<module>[^<]*</module>' "\${reactor[i]}" | sed 's:</*module>::g'); do reactor+=("\$d/\$m/pom.xml"); done
done
for p in "\${reactor[@]}"; do
  while read -r g a v; do
    if [[ "\$g" == com.example.demo ]]; then
      [[ " \${arts[*]} " == *" \$a "* ]] || { echo "[ERROR] Failed to execute goal: \$g:\$a:jar:\$v was not found in https://repo.maven.apache.org/maven2"; exit 1; }
      continue
    fi
    mkdir -p "\$repo/\${g//.//}/\$a/\$v"; echo '<project/>' > "\$repo/\${g//.//}/\$a/\$v/\$a-\$v.pom"
  done < <(sed -n 's:.*<dependency><groupId>\([^<]*\)</groupId><artifactId>\([^<]*\)</artifactId><version>\([^<]*\)</version>.*:\1 \2 \3:p' "\$p")
done
EOF
chmod +x "$MB/"*
SCAN_API+=(PATH="$TMP/bin:$MB:$( ((REAL_SCAN)) || echo "$SB:")$PATH")
rm -rf "$TMP/home/.m2"; : > "$TMP/mvn.log"
scan BUILD_SHA="${SHA[scanmaven]}" BUILD_SCAN_KIND=nightly -- run 2>"$TMP/err" ||
  fail "the poms' scan failed: $(cat "$OUT/security/verdict") $(grep -i 'trivy\|maven' "$OUT/security/summary.md")"
[[ "$(cat "$TMP/mvn.log")" == "mvn pom.xml .m2/repository org.apache.maven.plugins:maven-dependency-plugin:3.11.0:go-offline
mvn tools/testdata/pom.xml .m2/repository org.apache.maven.plugins:maven-dependency-plugin:3.11.0:go-offline" ]] ||
  fail "not each reactor's root, into the repository Trivy reads: $(cat "$TMP/mvn.log")"
[[ -f "$TMP/home/.m2/repository/org/example/lib-b/2.0/lib-b-2.0.pom" ]] || fail "a module's dependency not fetched: $(find "$TMP/home/.m2")"
! grep -qi 'maven' "$OUT/security/summary.md" || fail "$(grep -i maven "$OUT/security/summary.md")"
# Maven refused too: a note for the reactor, and Trivy's own error fails the run, never skipped.
rm -rf "$TMP/home/.m2"; : > "$TMP/mvn.log"
if scan BUILD_SHA="${SHA[scanmaven]}" BUILD_SCAN_KIND=nightly MVN_FAIL=1 -- run 2>"$TMP/err"; then fail "an incomplete Trivy scan passed"; fi
grep -qF -- "- trivy: pom.xml: Maven did not fetch all its dependencies before it ([ERROR] Failed to execute goal on project root: Could not transfer artifact org.example:lib-a:pom:1.0 from/to central: status code: 429)" \
  "$OUT/security/summary.md" || fail "no note: $(cat "$OUT/security/summary.md")"
grep -qF "trivy: exited 1: To avoid this, populate the local Maven cache before scanning" "$OUT/security/summary.md" ||
  fail "Trivy's error is not the run's: $(cat "$OUT/security/verdict" "$OUT/security/summary.md")"
rm -rf "$TMP/home/.m2"
unset 'SCAN_API[-1]'
pass

# looper#190 (tacplus-dev/cluster#33, "scan what ships"): upstream's chart
# templates, rendered with upstream's defaults, are not what the cluster
# deploys; its render is, and that is still config-scanned.
NAME="security: security-scan.yaml's config_skip leaves vendored paths out of Trivy's config scan, listed in the summary; the rest is still scanned"
mkdir -p "$TMP/scanbin-nightly"; cp "$SB/codeql" "$SB/trivy" "$TMP/scanbin-nightly/"
SCAN_API+=(PATH="$TMP/bin:$TMP/scanbin-nightly:$( ((REAL_SCAN)) || echo "$SB:")$PATH")
scan BUILD_SHA="${SHA[scanvendored]}" BUILD_SCAN_KIND=nightly -- run 2>"$TMP/err" ||
  fail "the vendored templates failed it: $(blocking) $(cat "$OUT/security/verdict")"
[[ "$(jq -r '[.[] | .id + " " + .where] | join(",")' "$OUT/security/config-skipped.json")" == \
   "KSV-0014 deploymentproxy/release/templates/deployment.yaml,KSV-0014 gitlab-runner/release/templates/deployment.yaml" ]] ||
  fail "not kept aside: $(cat "$OUT/security/config-skipped.json" 2>&1)"
! jq -e 'any(.kind == "config")' "$OUT/security/findings.json" >/dev/null || fail "counted: $(cat "$OUT/security/findings.json")"
# The vulnerability scan of those paths stays.
jq -e 'any(.id == "CVE-2026-50001" and (.where | endswith("(gitlab-runner/release/Chart.lock)")))' "$OUT/security/findings.json" >/dev/null ||
  fail "their dependencies not checked: $(cat "$OUT/security/findings.json")"
grep -qF "### Left out of Trivy's config scan (security-scan.yaml's config_skip; looper#190)" "$OUT/security/summary.md" &&
  grep -qxF -- "- deploymentproxy/release/: 1 (KSV-0014)" "$OUT/security/summary.md" &&
  grep -qxF -- "- gitlab-runner/release/: 1 (KSV-0014)" "$OUT/security/summary.md" || fail "not listed: $(cat "$OUT/security/summary.md")"
# A path it does not name is scanned: the render with a writable root fails, as does a sibling of a named path.
if scan BUILD_SHA="${SHA[scanvendoredrender]}" BUILD_SCAN_KIND=nightly -- run 2>"$TMP/err"; then fail "a writable render passed"; fi
[[ "$(blocking)" == "trivy KSV-0014 tests/fixtures/render/out/20-ci.yaml" ]] || fail "$(blocking)"
if scan BUILD_SHA="${SHA[scanvendorednear]}" BUILD_SCAN_KIND=nightly -- run 2>"$TMP/err"; then fail "a sibling of a named path passed"; fi
[[ "$(blocking)" == "trivy KSV-0014 gitlab-runner/release-notes/deployment.yaml" ]] || fail "$(blocking)"
# A path outside the tree fails the run; one that names nothing in it is a warning.
if scan BUILD_SHA="${SHA[scanskipbad]}" BUILD_SCAN_KIND=nightly -- run 2>"$TMP/err"; then fail "a path outside the tree passed"; fi
scan_verdict_is "fail: security-scan.yaml: line 2: config_skip: ../outside/ is not a directory of the tree"
scan BUILD_SHA="${SHA[scanskipmissing]}" BUILD_SCAN_KIND=nightly -- run 2>"$TMP/err" || fail "a stale path failed: $(cat "$OUT/security/verdict")"
grep -qxF -- "- security-scan.yaml: config_skip: charts/gone/ is no directory of the tree (nothing to leave out)" "$OUT/security/summary.md" ||
  fail "no warning: $(cat "$OUT/security/summary.md")"
unset 'SCAN_API[-1]'
pass

# looper#189: CodeQL's default --ram is a fraction of what it reads, and the
# nightly's Java and Rust analyses ran out of its heap in a job with room.
NAME="security: CodeQL's --ram and --threads are the job's (its cgroup's limits, a reserve left), or BUILD_CODEQL_RAM and BUILD_CODEQL_THREADS; its peak is in the summary"
mkdir -p "$TMP/scanbin-nightly" "$TMP/cgroup"; cp "$SB/codeql" "$SB/trivy" "$TMP/scanbin-nightly/"
SCAN_API+=(PATH="$TMP/bin:$TMP/scanbin-nightly:$( ((REAL_SCAN)) || echo "$SB:")$PATH" BUILD_SCAN_CGROUP="$TMP/cgroup")
echo $((5000 * 1048576)) > "$TMP/cgroup/memory.max"; echo "250000 100000" > "$TMP/cgroup/cpu.max"
echo $((1500 * 1048576)) > "$TMP/cgroup/memory.current"; printf 'anon 1\ninactive_file %d\n' $((300 * 1048576)) > "$TMP/cgroup/memory.stat"
mem=$(( $(awk '$1 == "MemTotal:" { print int($2 / 1024) }' /proc/meminfo) )); ((mem < 5000)) || mem=5000
ram=$((mem - (mem / 4 > 2048 ? mem / 4 : 2048))); ((ram > 1024)) || ram=1024
cpus="$(nproc)"; ((cpus < 2)) || cpus=2
if scan BUILD_SHA="${SHA[scanpod]}" BUILD_SCAN_KIND=nightly -- run 2>"$TMP/err"; then fail "passed"; fi
grep -q "^codeql database create .* --ram=$ram --threads=$cpus\$" "$TMP/codeql.log" || fail "create not sized to the job ($ram MB, $cpus CPUs): $(cat "$TMP/codeql.log")"
grep -q "^codeql database analyze .* --ram=$ram --off-heap-ram=$((ram * 2 / 9)) --threads=$cpus\$" "$TMP/codeql.log" ||
  fail "analyze not sized to the job ($ram MB, $((ram * 2 / 9)) off heap, $cpus CPUs): $(cat "$TMP/codeql.log")"
grep -qxF -e "- codeql: source: go: 1200 MB at its peak of the job's $mem MB (--ram $ram, --threads $cpus)" "$OUT/security/summary.md" ||
  fail "no peak: $(cat "$OUT/security/summary.md")"
if scan BUILD_SHA="${SHA[scanpod]}" BUILD_SCAN_KIND=nightly BUILD_CODEQL_RAM=9000 BUILD_CODEQL_THREADS=3 -- run 2>"$TMP/err"; then fail "passed"; fi
grep -q "^codeql database analyze .* --ram=9000 --off-heap-ram=2000 --threads=3\$" "$TMP/codeql.log" || fail "not the --ram and --threads asked for: $(cat "$TMP/codeql.log")"
if scan BUILD_SHA="${SHA[scanpod]}" BUILD_SCAN_KIND=nightly BUILD_CODEQL_RAM=9g -- run 2>"$TMP/err"; then fail "passed"; fi
grep -qxF -e "- codeql: BUILD_CODEQL_RAM '9g' is not a size in MB" "$OUT/security/summary.md" || fail "$(cat "$OUT/security/summary.md")"
[[ ! -s "$TMP/codeql.log" ]] || fail "CodeQL ran: $(cat "$TMP/codeql.log")"
unset 'SCAN_API[-1]' 'SCAN_API[-1]'
pass

# CodeQL's findings (the stub's SARIF), CRITICAL, at each path:line given.
codeql_finds() { # path:line...
  printf '%s\n' "$@" | jq -Rn '{version: "2.1.0", runs: [{tool: {driver: {name: "CodeQL",
      rules: [{id: "rust/hard-coded-cryptographic-value", properties: {"security-severity": "9.8"}}]}},
    results: [inputs | capture("^(?<u>.*):(?<l>[0-9]+)$") | {ruleId: "rust/hard-coded-cryptographic-value", level: "error",
      message: {text: "a hard-coded value"}, locations: [{physicalLocation: {artifactLocation: {uri: .u}, region: {startLine: (.l | tonumber)}}}]}]}]}' \
    > "$TMP/codeql.sarif"
}
NAME="security: a SAST finding in test code is listed (test: true), never failing the policy; one in any other file fails it, and a secret in a test still does"
mkdir -p "$TMP/scanbin-nightly"; cp "$SB/codeql" "$SB/trivy" "$TMP/scanbin-nightly/"
SCAN_API+=(PATH="$TMP/bin:$TMP/scanbin-nightly:$( ((REAL_SCAN)) || echo "$SB:")$PATH")
marked() { git -C "$work" show "${SHA[scantest]}:src/auth.rs" | grep -n "// $1\$" | cut -d: -f1 | sed 's:^:src/auth.rs\::'; }
mapfile -t IN_TESTS < <(marked test; printf '%s\n' tests/it.rs:3 crates/x/tests/common/mod.rs:1 main_test.go:5 pkg/a/b_test.go:9 \
  webapp-login/test/page.test.ts:31 web/test/helper.js:1 web/src/x.test.tsx:2 web/src/util.test.mjs:1 svc/src/test/java/demo/MainTest.java:4 \
  src/e2e.rs:1 src/e2e_dir/mod.rs:1 src/e2e_dir/helper.rs:1 src/fixtures/e2e_path.rs:1 src/x/y.rs:1 src/nested/t.rs:1 svc/app/e2e.rs:1)
mapfile -t NOT_TESTS < <(marked production; printf '%s\n' src/tests.rs:1 src/latest/x.rs:1 attests/a.rs:1 src/test/x.rs:1 main.go:5 test/main.go:1 \
  pkg/footest.go:1 web/src/test.ts:1 web/latest/page.ts:1 web/src/testing.ts:2 svc/src/main/java/test/Main.java:1 svc/src/testing/java/X.java:1 tests/run.sh:1 \
  src/main.rs:1 src/plain.rs:1 src/nested.rs:1 src/nested/util.rs:1 src/t.rs:1 src/commented.rs:1 src/stringed.rs:1 svc/app/start.rs:1)
((${#IN_TESTS[@]} == 18 && ${#NOT_TESTS[@]} == 26)) || fail "the fixture's marks: ${IN_TESTS[*]} / ${NOT_TESTS[*]}"
codeql_finds "${IN_TESTS[@]}" "${NOT_TESTS[@]}"
if scan BUILD_SHA="${SHA[scantest]}" BUILD_SCAN_KIND=nightly -- run 2>"$TMP/err"; then fail "the findings outside test code passed"; fi
codeql_where() { jq -r --argjson t "$1" '[.[] | select(.tool == "codeql" and .test == $t) | .where] | sort | join(" ")' "$OUT/security/findings.json"; }
[[ "$(codeql_where false)" == "$(printf '%s\n' "${NOT_TESTS[@]}" | LC_ALL=C sort | paste -sd' ')" ]] || fail "not test code: $(codeql_where false)"
[[ "$(codeql_where true)" == "$(printf '%s\n' "${IN_TESTS[@]}" | LC_ALL=C sort | paste -sd' ')" ]] || fail "test code: $(codeql_where true)"
[[ "$(blocking | grep '^codeql ' | cut -d' ' -f3 | LC_ALL=C sort | paste -sd' ')" == "$(codeql_where false)" ]] || fail "blocking: $(blocking)"
jq -e '[.[] | select(.test)] | length == 18 and all(.severity == "CRITICAL" and .kind == "sast" and (.blocking | not))' "$OUT/security/findings.json" >/dev/null ||
  fail "$(cat "$OUT/security/findings.json")"
jq -e 'all(.test | type == "boolean")' "$OUT/security/findings.json" >/dev/null || fail "a finding without test: $(cat "$OUT/security/findings.json")"
s="$OUT/security/summary.md"
grep -q ', 18 SAST in test code (listed, never failing), 0 in CI tooling (reported, never failing)[.]$' "$s" || fail "$(cat "$s")"
grep -qxF '### In test code (SAST: listed, never failing the policy; looper#179)' "$s" || fail "$(cat "$s")"
grep -qxF -e '- CRITICAL codeql rust/hard-coded-cryptographic-value: webapp-login/test/page.test.ts:31: a hard-coded value' "$s" || fail "$(cat "$s")"
[[ "$(jq -r '[.runs[] | select(.tool.driver.name == "codeql") | .results[] | select(.properties.test) | .level] | unique | join(" ")' "$OUT/security/findings.sarif")" == note ]] ||
  fail "SARIF: $(cat "$OUT/security/findings.sarif")"
# Test code's findings alone pass; a secret in a test fails.
codeql_finds "${IN_TESTS[@]}"
scan BUILD_SHA="${SHA[scantest]}" BUILD_SCAN_KIND=nightly -- run 2>"$TMP/err" || fail "test code failed it: $(cat "$OUT/security/verdict")"
scan_verdict_is pass
mkdir -p "$TMP/out-$((n + 1))/built/tests"; printf 'key = "%s"\n' "$AKIA" > "$TMP/out-$((n + 1))/built/tests/keys.txt"
if scan BUILD_SHA="${SHA[scantest]}" BUILD_SCAN_KIND=nightly -- run 2>"$TMP/err"; then fail "a secret in tests/ passed"; fi
[[ "$(blocking)" == "gitleaks tests/keys.txt:aws-access-token:1 tests/keys.txt:1" ]] || fail "blocking: $(blocking)"
rm -f "$TMP/codeql.sarif"
unset 'SCAN_API[-1]'
pass

NAME="security: a write credential is refused"
if scan BUILD_SHA="${SHA[scanclean]}" GH_TOKEN=ghp_x -- run 2>"$TMP/err"; then fail "ran with GH_TOKEN"; fi
scan_verdict_is "fail: this job holds a write credential (GH_TOKEN)"
pass

# --- branch releases (looper#252) ----------------------------------------------------
# main's release builds main-green's commit (the rolling check's, looper#249),
# a release/X.Y branch's its head; publish names it <branch>-<commit>, by
# digest; release-report moves the release's record forward only, or records
# a red one, and sets the release's own commit status.
# Its publish is the release registry's, as the release account (looper#265,
# tacplus-dev/cloud#115): the values ci/build.gitlab-ci.yml gives the plan.
RPROV=projects/79638967213/locations/global/workloadIdentityPools/gitlab-com/providers/tacplus-dev-build-release
RSA=release-publish@tacplus-ci.iam.gserviceaccount.com
RR=(BUILD_RELEASE_REGISTRY=us-central1-docker.pkg.dev/tacplus-ci/releases GCP_RELEASE_WIF_PROVIDER="$RPROV" GCP_RELEASE_PUBLISH_SA="$RSA")
RB=(BUILD_RELEASE=main CI_COMMIT_BRANCH=main CI_COMMIT_REF_NAME=main CI_COMMIT_REF_PROTECTED=true
    CI_API_V4_URL=https://gitlab.example/api/v4 CI_PROJECT_ID=42 "${RR[@]}")
main_head="$(git -C "$work" rev-parse main)"

NAME="plan: a release of main builds main-green's commit, never main's head: its full gates, checks, verification, publish and release-report (looper#252)"
build "${RB[@]}" BUILD_SHA= -- plan 2>"$TMP/err" || fail "plan failed: $(cat "$OUT/build-verdict" "$TMP/err" 2>/dev/null)"
y="$OUT/build-gates.yml"
[[ "${SHA[release]}" != "$main_head" ]] || fail "the fixture's main-green is main's head"
[[ "$(cat "$OUT/build-sha")" == "${SHA[release]}" ]] || fail "build-sha $(cat "$OUT/build-sha")"
[[ "$(grep -c "^    BUILD_SHA: \"${SHA[release]}\"\$" "$y")" == "$(grep -c '^    BUILD_SHA: ' "$y")" ]] || fail "a job builds another commit: $(grep BUILD_SHA "$y")"
! grep -q "$main_head" "$y" || fail "main's head is in the release"
jobs="$(grep -oE '^[a-z][A-Za-z0-9_-]*:' "$y" | grep -vx 'default:' | paste -sd' ' -)"
[[ "$jobs" == "gates: security-demo: scan-status: verify-demo: verify-report: publish-demo: sbom-demo: release-report:" ]] || fail "jobs: $jobs"
[[ "$(grep -c '^    BUILD_RELEASE: "main"$' "$y")" == 7 ]] || fail "not every job is the release's: $(grep -n BUILD_RELEASE "$y")"
grep -qxF '    BUILD_GATES: ""' <(sed -n '/^gates:$/,/^security-demo:$/p' "$y") || fail "not its full gates"
grep -qxF '    BUILD_WAIT: ""' "$y" || fail "a release has a wait: $(grep BUILD_WAIT "$y")"
grep -qxF '    BUILD_SCAN_KIND: "release"' "$y" || fail "not a release's security checks: $(grep BUILD_SCAN_KIND "$y")"
sed -n '/^release-report:$/,/^[^ ]/p' "$y" > "$TMP/rr.yml"
for l in '  stage: .post' '  when: always' '  resource_group: release-demo-main' '  dependencies: ["verify-demo", "sbom-demo"]' \
         '    BUILD_PUBLISH_TAGS: "arm64, build"' \
         "    BUILD_SHA: \"${SHA[release]}\"" '    BUILD_RELEASE: "main"' '    BUILD_STATUS_URL: "https://gitlab.com/tacplus-dev/build/-/pipelines/1"' \
         '    - looper-build release-report' '    paths: [release/]' \
         "    BUILD_TACPLUS_COMMIT: \"$TPC\"" "    BUILD_PIN_IMAGE: \"us-docker.pkg.dev/tags-example/tacplus/build:2.6.1@$DIGEST_A\"" \
         '  environment:' '    name: seatrials-trigger' '    action: access'; do
  grep -qxF -- "$l" "$TMP/rr.yml" || fail "release-report lacks '$l': $(cat "$TMP/rr.yml")"
done
# A branch release's SBOM job runs after a failed publish too, carrying its verdict on to release-report (looper#319).
sed -n '/^sbom-demo:$/,/^[^ ]/p' "$y" | grep -qxF '  when: always' || fail "a branch release's sbom job does not always run: $(sed -n '/^sbom-demo:$/,/^[^ ]/p' "$y")"
# The environment is release-report's alone: no other job reaches the trigger token (looper#262).
[[ "$(grep -cx '    name: seatrials-trigger' "$y")" == 1 ]] || fail "another job has the trigger's environment: $(grep -n -B8 seatrials-trigger "$y")"
grep -qxF 'token {"permissions":{"contents":"read","metadata":"read"},"repositories":["tacplus"]}' "$TMP/api.log" ||
  fail "the tacplus tag was not read with a token of its own: $(grep '^token' "$TMP/api.log")"
grep -q "built with tacplus 2.6.1, ${TPC:0:12}" "$TMP/err" || fail "the plan does not say which tacplus: $(cat "$TMP/err")"
grep -q "a release of main, as main-${SHA[release]:0:12}" "$TMP/err" || fail "the plan does not say what it releases: $(cat "$TMP/err")"
"$ROOT/looper-ci-lint" "$y" > "$TMP/lint" 2>&1 || fail "not valid GitLab CI: $(cat "$TMP/lint")"
pass

NAME="plan: a branch release publishes to the release registry as the release account; a tag's is unchanged (looper#265)"
build "${RB[@]}" GCP_WIF_PROVIDER=projects/1/locations/global/workloadIdentityPools/p/providers/g BUILD_SHA= -- plan 2>"$TMP/err" ||
  fail "plan failed: $(cat "$OUT/build-verdict" "$TMP/err" 2>/dev/null)"
sed -n '/^publish-demo:$/,/^  script:$/p' "$OUT/build-gates.yml" > "$TMP/publish.yml"
for l in '  environment:' '    name: registry' "      aud: https://iam.googleapis.com/$RPROV" \
         '    BUILD_REGISTRY: "us-central1-docker.pkg.dev/tacplus-ci/releases"' "    GCP_RELEASE_WIF_PROVIDER: \"$RPROV\"" "    GCP_RELEASE_PUBLISH_SA: \"$RSA\""; do
  grep -qxF -- "$l" "$TMP/publish.yml" || fail "the publish job lacks '$l': $(cat "$TMP/publish.yml")"
done
! grep -q 'GCP_WIF_PROVIDER\|tags-example\|GCP_PUBLISH_SA' "$TMP/publish.yml" || fail "a branch release's publish names the tags' registry or provider: $(cat "$TMP/publish.yml")"
"$ROOT/looper-ci-lint" "$OUT/build-gates.yml" > "$TMP/lint" 2>&1 || fail "not valid GitLab CI: $(cat "$TMP/lint")"
build BUILD_SHA="${SHA[release]}" BUILD_TAG=v1.2.3 CI_COMMIT_TAG=demo/v1.2.3 "${RR[@]}" -- plan 2>"$TMP/err" ||
  fail "plan failed: $(cat "$OUT/build-verdict" "$TMP/err" 2>/dev/null)"
sed -n '/^publish-demo:$/,/^  script:$/p' "$OUT/build-gates.yml" > "$TMP/publish.yml"
for l in '      aud: https://iam.googleapis.com/$GCP_WIF_PROVIDER' '    BUILD_REGISTRY: "us-docker.pkg.dev/tags-example/tacplus"'; do
  grep -qxF -- "$l" "$TMP/publish.yml" || fail "a tag's publish lacks '$l': $(cat "$TMP/publish.yml")"
done
! grep -q 'GCP_RELEASE_\|tacplus-ci' "$TMP/publish.yml" || fail "a tag's publish is the release registry's: $(cat "$TMP/publish.yml")"
pass

NAME="plan, publish: a tag's release with no BUILD_REGISTRY is refused: there is no default registry (looper#265)"
if build BUILD_SHA="${SHA[release]}" BUILD_TAG=v1.2.3 CI_COMMIT_TAG=demo/v1.2.3 BUILD_REGISTRY= -- plan 2>"$TMP/err"; then fail "planned a tag with no registry"; fi
verdict_is "fail: a release of demo v1.2.3 publishes to BUILD_REGISTRY, which this pipeline does not set"
[[ ! -e "$OUT/build-gates.yml" ]] || fail "wrote a tag's release with no registry"
if build BUILD_SHA="${SHA[release]}" BUILD_TAG=v1.2.3 CI_COMMIT_TAG=demo/v1.2.3 BUILD_REGISTRY= "${BK[@]}" -- publish --dry-run 2>"$TMP/err"; then
  fail "published a tag with no registry"
fi
verdict_is "fail: a release of demo v1.2.3 publishes to BUILD_REGISTRY, which this pipeline does not set"
! grep -q 'jody1-328023' "$ROOT/looper-build" || fail "looper-build names jody1-328023 (tacplus-dev/cloud#15): $(grep -n jody1-328023 "$ROOT/looper-build")"
pass

NAME="plan: a branch release with no release registry, or a malformed one, is refused, never published to the tags' (looper#265)"
for v in BUILD_RELEASE_REGISTRY GCP_RELEASE_WIF_PROVIDER GCP_RELEASE_PUBLISH_SA; do
  if build "${RB[@]}" "$v=" BUILD_SHA= -- plan 2>"$TMP/err"; then fail "planned a release with no $v"; fi
  verdict_is "fail: a release of main publishes to the release registry (tacplus-dev/cloud#115), and this pipeline does not set $v"
  [[ ! -e "$OUT/build-gates.yml" ]] || fail "wrote a release with no $v"
  [[ "$(cat "$OUT/build-sha")" == "${SHA[release]}" ]] || fail "no commit for release-report's red record"
  if build "${RB[@]}" "$v=" BUILD_REPO= BUILD_SHA= -- plan 2>"$TMP/err"; then fail "fanned out a release with no $v"; fi
  verdict_is "fail: a release of main publishes to the release registry (tacplus-dev/cloud#115), and this pipeline does not set $v"
done
for e in 'BUILD_RELEASE_REGISTRY=us-central1-docker.pkg.dev/tacplus-ci/releases"x' GCP_RELEASE_WIF_PROVIDER=tacplus-dev-build-release \
         'GCP_RELEASE_PUBLISH_SA=release-publish@tacplus-ci'; do
  if build "${RB[@]}" "$e" BUILD_SHA= -- plan 2>"$TMP/err"; then fail "planned a release with $e"; fi
  verdict_is "fail: ${e%%=*} '${e#*=}' is not"
done
pass

NAME="plan: a release branch builds its head; a branch it does not have, or a main with no main-green yet, is no release"
build "${RB[@]}" BUILD_RELEASE=release/1.2 BUILD_SHA= -- plan 2>"$TMP/err" || fail "plan failed: $(cat "$OUT/build-verdict" "$TMP/err" 2>/dev/null)"
[[ "$(cat "$OUT/build-sha")" == "${SHA[relnext]}" ]] || fail "build-sha $(cat "$OUT/build-sha"), not release/1.2's head"
grep -qxF '  resource_group: release-demo-release-1.2' "$OUT/build-gates.yml" || fail "$(grep resource_group "$OUT/build-gates.yml")"
grep -qxF '    BUILD_RELEASE: "release/1.2"' "$OUT/build-gates.yml" || fail "$(grep BUILD_RELEASE "$OUT/build-gates.yml")"
grep -qxF "    BUILD_TACPLUS_COMMIT: \"$TPC\"" "$OUT/build-gates.yml" || fail "a release branch's record names no tacplus: $(grep BUILD_TACPLUS "$OUT/build-gates.yml")"
! grep -qx '  environment:\|    name: seatrials-trigger' <(sed -n '/^release-report:$/,$p' "$OUT/build-gates.yml") || fail "a release branch's report reaches the trigger"
if build "${RB[@]}" BUILD_RELEASE=release/9.9 BUILD_SHA= -- plan 2>"$TMP/err"; then fail "planned a branch that is not there"; fi
verdict_is "fail: tacplus-dev/demo has no release/9.9: nothing to release"
if build "${RB[@]}" BUILD_REPO=late BUILD_SHA= -- plan 2>"$TMP/err"; then fail "planned a main with no main-green"; fi
verdict_is "fail: tacplus-dev/late has no main-green (the commit of main the rolling check found green, looper#249): nothing to release"
[[ ! -e "$OUT/build-gates.yml" && ! -e "$OUT/build-sha" ]] || fail "wrote a release of nothing"
pass

# A branch release no longer wanted builds nothing (looper#377): release-branches
# makes a fan-out every 3 hours, they queue behind each other on their slots, and
# each runs the build file it was made with: pipeline 3131158752, made on
# 2026-11-30, set its old image's bare "the build failed" on tacplus release/2.7
# on 2026-12-02, hours after the build project's copy had moved on.
NAME="plan: a branch release started BUILD_RELEASE_STALE after its pipeline was made, or whose commit a later build recorded, builds nothing and sets no status (looper#377)"
superseded_is() { # what the log says...
  local jobs l; jobs="$(grep -oE '^[A-Za-z][^:]*:' "$OUT/build-gates.yml" | paste -sd' ' -)"
  [[ "$jobs" == "default: superseded:" ]] || fail "a release no longer wanted still builds: $jobs"
  ! grep -q 'resource_group' "$OUT/build-gates.yml" || fail "superseded holds a slot: $(cat "$OUT/build-gates.yml")"
  for l in "$@"; do grep -qF -- "$l" "$TMP/err" || fail "not said '$l': $(cat "$TMP/err")"; done
  [[ ! -e "$OUT/build-verdict" && ! -e "$OUT/build-sha" ]] || fail "a superseded release left a verdict or a commit for release-report: $(cat "$OUT/build-verdict" "$OUT/build-sha" 2>&1)"
  ! grep -q '"statuses"' "$TMP/api.log" || fail "a superseded release asked for a status token: $(grep '^token' "$TMP/api.log")"
  "$ROOT/looper-ci-lint" "$OUT/build-gates.yml" > "$TMP/lint" 2>&1 || fail "not valid GitLab CI: $(cat "$TMP/lint")"
}
builds_is() { grep -q '^release-report:$' "$OUT/build-gates.yml" || fail "$1: $(grep -oE '^[a-z][^:]*:' "$OUT/build-gates.yml" | paste -sd' ' -) $(cat "$TMP/err")"; }
RL=("${RB[@]}" BUILD_RELEASE=release/1.2 BUILD_SHA=); rd="$TMP/pkg/release-demo/release-1.2"
rm -rf "$TMP/pkg"
build "${RL[@]}" CI_PIPELINE_CREATED_AT="$(ago 90000)" -- plan 2>"$TMP/err" || fail "plan failed: $(cat "$OUT/build-verdict" "$TMP/err" 2>/dev/null)"
superseded_is "release: demo release/1.2's pipeline was made 25h" "ago: superseded by a newer release of its branches (BUILD_RELEASE_STALE 24h): nothing built"
! grep -q '^token ' "$TMP/api.log" || fail "a stale release asked for a token: $(cat "$TMP/api.log")"
build "${RL[@]}" BUILD_RELEASE_STALE=3600 CI_PIPELINE_CREATED_AT="$(ago 7200)" -- plan 2>"$TMP/err" || fail "$(cat "$TMP/err")"
superseded_is "(BUILD_RELEASE_STALE 1h)"
for s in 0 x; do
  if build "${RL[@]}" BUILD_RELEASE_STALE="$s" CI_PIPELINE_CREATED_AT="$(ago 60)" -- plan 2>"$TMP/err"; then fail "planned with BUILD_RELEASE_STALE $s"; fi
  verdict_is "fail: BUILD_RELEASE_STALE '$s' is not a number of seconds"
done
build "${RL[@]}" CI_PIPELINE_CREATED_AT="$(ago 600)" -- plan 2>"$TMP/err" || fail "$(cat "$TMP/err")"; builds_is "a fresh release does not build"
build "${RL[@]}" CI_PIPELINE_CREATED_AT=yesterday-ish -- plan 2>"$TMP/err" || fail "$(cat "$TMP/err")"; builds_is "an unreadable creation time does not build"
grep -qF "the pipeline's creation time 'yesterday-ish' cannot be read: it builds" "$TMP/err" || fail "$(cat "$TMP/err")"
# Its commit red since the pipeline was made: another fan-out built it already.
mkdir -p "$rd"
printf 'repo demo\nbranch release/1.2\ncommit %s\nwhy publish: x\nrun https://gitlab.com/tacplus-dev/build/-/pipelines/9\nat %s\n' "${SHA[relnext]}" "$(ago 300)" > "$rd/red"
build "${RL[@]}" CI_PIPELINE_CREATED_AT="$(ago 3600)" -- plan 2>"$TMP/err" || fail "$(cat "$TMP/err")"
superseded_is "release: demo release/1.2 at ${SHA[relnext]:0:12}: its red record was written at $(sed -n 's/^at //p' "$rd/red") by https://gitlab.com/tacplus-dev/build/-/pipelines/9, after this pipeline was made: built already, nothing built"
grep -qxF "package-get JOB-TOKEN: glcbt-stub release-demo/release-1.2/red" "$TMP/api.log" || fail "the red record was not read: $(cat "$TMP/api.log")"
# Red before the pipeline was made, red at another commit, or no creation time: built.
build "${RL[@]}" CI_PIPELINE_CREATED_AT="$(ago 200)" -- plan 2>"$TMP/err" || fail "$(cat "$TMP/err")"; builds_is "a commit red before the pipeline was made is not built again"
build "${RL[@]}" -- plan 2>"$TMP/err" || fail "$(cat "$TMP/err")"; builds_is "a run with no creation time does not build"
sed -i "s/^commit .*/commit ${SHA[release]}/" "$rd/red"
build "${RL[@]}" CI_PIPELINE_CREATED_AT="$(ago 3600)" -- plan 2>"$TMP/err" || fail "$(cat "$TMP/err")"; builds_is "another commit's red record supersedes the head's"
# Its commit released since: likewise.
printf 'repo demo\nbranch release/1.2\ncommit %s\nrun https://gitlab.com/tacplus-dev/build/-/pipelines/8\nat %s\n' "${SHA[relnext]}" "$(ago 300)" > "$rd/record"
build "${RL[@]}" CI_PIPELINE_CREATED_AT="$(ago 3600)" -- plan 2>"$TMP/err" || fail "$(cat "$TMP/err")"
superseded_is "release: demo release/1.2 at ${SHA[relnext]:0:12}: its record was written at"
# Never a tag's release, a report's or a land's build.
build BUILD_SHA="${SHA[release]}" BUILD_TAG=v1.2.3 CI_COMMIT_TAG=demo/v1.2.3 "${RR[@]}" CI_PIPELINE_CREATED_AT="$(ago 90000)" -- plan 2>"$TMP/err" || fail "$(cat "$TMP/err")"
! grep -q '^superseded:$' "$OUT/build-gates.yml" || fail "a tag's release was superseded"
rm -rf "$TMP/pkg"
pass

NAME="plan: a release names the tacplus it is built with (looper#262): the pin's release tag's commit; none it can read is red, a build.lock repository none"
git -C "$SRV/repos/github.com/tacplus-dev/tacplus.git" tag -d v2.6.1 >/dev/null
if build "${RB[@]}" BUILD_SHA= -- plan 2>"$TMP/err"; then fail "planned a release whose tacplus cannot be told"; fi
git -C "$SRV/repos/github.com/tacplus-dev/tacplus.git" fetch -q "$tp" refs/tags/v2.6.1:refs/tags/v2.6.1
verdict_is "fail: the tacplus demo is built with cannot be told: tacplus-dev/tacplus has no tag v2.6.1 (or it cannot be read)"
[[ "$(cat "$OUT/build-sha")" == "${SHA[release]}" ]] || fail "no commit for the red record: $(cat "$OUT/build-sha" 2>&1)"
build "${RB[@]}" BUILD_REPO=nolock BUILD_SHA= -- plan 2>"$TMP/err" || fail "plan failed: $(cat "$OUT/build-verdict" "$TMP/err" 2>/dev/null)"
grep -qxF '    BUILD_TACPLUS_COMMIT: "none"' "$OUT/build-gates.yml" || fail "$(grep BUILD_TACPLUS "$OUT/build-gates.yml")"
grep -qxF "    BUILD_PIN_IMAGE: \"ghcr.io/tacplus-dev/looper:main@$DIGEST_A\"" "$OUT/build-gates.yml" || fail "$(grep BUILD_PIN "$OUT/build-gates.yml")"
! grep -q '"repositories":\["tacplus"\]' "$TMP/api.log" || fail "a build.lock repository read tacplus: $(grep '^token' "$TMP/api.log")"
pass

NAME="plan: a release builds no commit asked for, its full gates with no wait, and is no tag's, nightly, verify run or report's build"
if build "${RB[@]}" BUILD_SHA="${SHA[pass]}" -- plan 2>"$TMP/err"; then fail "planned a commit asked for"; fi
verdict_is "fail: a release of main builds the commit the plan resolves (main: main-green's), not BUILD_SHA ${SHA[pass]}"
for e in BUILD_TAG=v1.2.3 BUILD_NIGHTLY=true BUILD_VERIFY=true BUILD_REPORT=true; do
  if build "${RB[@]}" BUILD_SHA= "$e" -- plan 2>"$TMP/err"; then fail "planned with $e"; fi
  verdict_is "fail: a release of main is not a tag's release, a nightly, a verify run or a report's build"
done
for e in BUILD_GATES=docs BUILD_BASE="${SHA[pass]}" BUILD_WAIT=60; do
  if build "${RB[@]}" BUILD_SHA= "$e" -- plan 2>"$TMP/err"; then fail "planned with $e"; fi
  verdict_is "fail: a release of main runs its full gates with no base and no wait"
done
if build "${RB[@]}" BUILD_SHA= BUILD_RELEASE=feature/x -- plan 2>"$TMP/err"; then fail "planned a release of feature/x"; fi
verdict_is "fail: BUILD_RELEASE 'feature/x' is not a release branch"
pass

NAME="plan: main's nightly release fans out to every pinned repository's main with something new; no main-green, or one released already, is none"
fanout_fixture; rm -rf "$TMP/pkg"
RF=(BUILD_REPO= BUILD_SHA= BUILD_RELEASE=main CI_JOB_IMAGE="ghcr.io/tacplus-dev/looper@$DIGEST_A" CI_API_V4_URL=https://gitlab.example/api/v4 CI_PROJECT_ID=42 "${RR[@]}")
build "${RF[@]}" -- plan 2>"$TMP/err" || fail "fan-out plan failed: $(cat "$OUT/build-verdict" "$TMP/err" 2>/dev/null)"
y="$OUT/build-gates.yml"
jobs="$(grep -oE '^[A-Za-z][^:]*:' "$y" | paste -sd' ' -)"
[[ "$jobs" == "default: stages: release-plan-demo-main: release-demo-main:" ]] || fail "not one child per main with a main-green: $jobs"
sed -n '/^release-plan-demo-main:$/,/^[^ ]/p' "$y" | sed '$d' > "$TMP/rplan.yml"
for l in '  stage: plan' "  image: \"ghcr.io/tacplus-dev/looper@$DIGEST_A\"" '  tags: [arm64, build]' '  resource_group: release-slot-0' \
         '    BUILD_REPO: "demo"' '    BUILD_SHA: ""' '    BUILD_RELEASE: "main"' \
         '    BUILD_RELEASE_REGISTRY: "us-central1-docker.pkg.dev/tacplus-ci/releases"' "    GCP_RELEASE_WIF_PROVIDER: \"$RPROV\"" "    GCP_RELEASE_PUBLISH_SA: \"$RSA\"" \
         '    - looper-build plan || { looper-build release-report || true; exit 1; }' '    paths: [build-gates.yml, build-verdict, build-sha]'; do
  grep -qxF -- "$l" "$TMP/rplan.yml" || fail "release-plan-demo-main lacks '$l': $(cat "$TMP/rplan.yml")"
done
sed -n '/^release-demo-main:$/,/^[^ ]/p' "$y" > "$TMP/rchild.yml"
for l in '  stage: release' '  needs: [release-plan-demo-main]' '  resource_group: release-slot-0' '        job: release-plan-demo-main' '    strategy: depend'; do
  grep -qxF -- "$l" "$TMP/rchild.yml" || fail "release-demo-main lacks '$l': $(cat "$TMP/rchild.yml")"
done
grep -qF "skipped: late main (no main-green), other main (no main-green)" "$TMP/err" || fail "the skipped are not said: $(cat "$TMP/err")"
"$ROOT/looper-ci-lint" "$y" > "$TMP/lint" 2>&1 || fail "not valid GitLab CI: $(cat "$TMP/lint")"
# demo's plan job, as its child runs it, is the release of demo's main.
v=(); while read -r l; do v+=("$l"); done < <(sed -n 's/^    \(BUILD_[A-Z_]*\|GCP_RELEASE_[A-Z_]*\): "\(.*\)"$/\1=\2/p' "$TMP/rplan.yml")
build "${RB[@]}" BUILD_RELEASE_REGISTRY= GCP_RELEASE_WIF_PROVIDER= GCP_RELEASE_PUBLISH_SA= "${v[@]}" -- plan 2>"$TMP/err" || fail "demo's release plan failed: $(cat "$TMP/err")"
[[ "$(cat "$OUT/build-sha")" == "${SHA[release]}" ]] || fail "demo's child does not release main-green"
# Released already: nothing new, a pipeline of one job that says so.
mkdir -p "$TMP/pkg/release-demo/main"; printf 'repo demo\nbranch main\ncommit %s\n' "${SHA[release]}" > "$TMP/pkg/release-demo/main/record"
build "${RF[@]}" -- plan 2>"$TMP/err" || fail "fan-out plan failed: $(cat "$TMP/err")"
jobs="$(grep -oE '^[A-Za-z][^:]*:' "$OUT/build-gates.yml" | paste -sd' ' -)"
[[ "$jobs" == "default: stages: nothing-new:" ]] || fail "released already, and built again: $jobs"
grep -qF "demo main (nothing new: ${SHA[release]:0:7} is its release)" "$TMP/err" || fail "$(cat "$TMP/err")"
grep -qxF "package-get JOB-TOKEN: glcbt-stub release-demo/main/record" "$TMP/api.log" || fail "the record was not read: $(cat "$TMP/api.log")"
"$ROOT/looper-ci-lint" "$OUT/build-gates.yml" > "$TMP/lint" 2>&1 || fail "not valid GitLab CI: $(cat "$TMP/lint")"
pass

# A release never waits behind a nightly, nor a nightly behind a release
# (looper#281: 2026-11-28 the first branch release's 17 jobs waited four hours
# on nightly-slot-0 behind a day-old nightly whose runner did not exist yet).
NAME="fan-out: no release job and no nightly job name the same resource group; a release's are its BUILD_RELEASE_SLOTS (looper#281)"
fanout_fixture; rm -rf "$TMP/pkg"
build "${FANOUT[@]}" BUILD_NIGHTLY_SLOTS=3 -- plan 2>"$TMP/err" || fail "fan-out plan failed: $(cat "$OUT/build-verdict" "$TMP/err" 2>/dev/null)"
sed -n 's/^  resource_group: //p' "$OUT/build-gates.yml" | LC_ALL=C sort -u > "$TMP/nightly-groups"
[[ "$(paste -sd' ' "$TMP/nightly-groups")" == "nightly-slot-0 nightly-slot-1 nightly-slot-2" ]] || fail "the nightly's groups: $(cat "$TMP/nightly-groups")"
for s in 1 3; do
  build "${RF[@]}" BUILD_NIGHTLY_SLOTS=3 BUILD_RELEASE_SLOTS="$s" -- plan 2>"$TMP/err" || fail "release fan-out failed: $(cat "$OUT/build-verdict" "$TMP/err" 2>/dev/null)"
  "$ROOT/looper-ci-lint" "$OUT/build-gates.yml" > "$TMP/lint" 2>&1 || fail "not valid GitLab CI: $(cat "$TMP/lint")"
  grep -q "plan: the release of 1 branches .* $s at a time" "$TMP/err" || fail "the plan does not say its slots: $(cat "$TMP/err")"
  sed -n 's/^  resource_group: //p' "$OUT/build-gates.yml" | LC_ALL=C sort -u > "$TMP/release-groups"
  [[ "$(paste -sd' ' "$TMP/release-groups")" == "release-slot-0" ]] || fail "the release's groups: $(cat "$TMP/release-groups")"
  [[ -z "$(LC_ALL=C comm -12 "$TMP/nightly-groups" "$TMP/release-groups")" ]] ||
    fail "a release and a nightly share a resource group: $(LC_ALL=C comm -12 "$TMP/nightly-groups" "$TMP/release-groups")"
done
build "${RB[@]}" BUILD_SHA= BUILD_RELEASE=branches BUILD_RELEASE_SLOTS=2 -- plan 2>"$TMP/err" || fail "release fan-out failed: $(cat "$OUT/build-verdict" "$TMP/err" 2>/dev/null)"
! grep -q '^  resource_group: nightly-' "$OUT/build-gates.yml" || fail "a release in a nightly's slot: $(grep -n resource_group "$OUT/build-gates.yml")"
for s in 0 x -1 101; do
  if build "${RF[@]}" BUILD_RELEASE_SLOTS="$s" -- plan 2>"$TMP/err"; then fail "released $s at a time"; fi
  verdict_is "fail: BUILD_RELEASE_SLOTS '$s' is not a number of branches at a time (1 to 100)"
done
[[ "$(civar BUILD_RELEASE_SLOTS)" =~ ^[1-9][0-9]*$ ]] || fail "ci/build.gitlab-ci.yml's BUILD_RELEASE_SLOTS '$(civar BUILD_RELEASE_SLOTS)'"
rm -rf "$TMP/pins" "$TMP/installation-"*
pass

# A line is released by its own pin, not its repository's main's (looper#282:
# tacplus release/2.0 to 2.5, cut before the pin rule, red 'no pin' on every
# schedule): release/1.1's head pins nothing, so it starts no job, said so.
NAME="plan: release branches, each release/X.Y whose head is not its record's; an unpinned line beside it is skipped, no job (looper#282)"
rm -rf "$TMP/pkg"
build "${RB[@]}" BUILD_SHA= BUILD_RELEASE=branches -- plan 2>"$TMP/err" || fail "plan failed: $(cat "$OUT/build-verdict" "$TMP/err" 2>/dev/null)"
jobs="$(grep -oE '^[A-Za-z][^:]*:' "$OUT/build-gates.yml" | paste -sd' ' -)"
[[ "$jobs" == "default: stages: release-plan-demo-release-1.2: release-demo-release-1.2:" ]] || fail "jobs: $jobs"
grep -qxF '    BUILD_RELEASE: "release/1.2"' "$OUT/build-gates.yml" || fail "$(grep BUILD_RELEASE "$OUT/build-gates.yml")"
! grep -q 'release/1.1' "$OUT/build-gates.yml" || fail "an unpinned line is released: $(grep -n 'release/1.1' "$OUT/build-gates.yml")"
grep -qF "release: demo release/1.1: unpinned, skipped (no build.lock nor tacplus.lock at ${SHA[nopin]:0:7}:" "$TMP/err" || fail "the unpinned line is not said: $(cat "$TMP/err")"
grep -qF "plan: the release of 1 branches of tacplus-dev" "$TMP/err" && grep -qF "; unpinned, skipped: demo release/1.1" "$TMP/err" || fail "the plan's line: $(grep 'plan: the release' "$TMP/err")"
grep -qxF "contents Bearer $READ_TOKEN demo build.lock ${SHA[relnext]}" "$TMP/api.log" || grep -qxF "contents Bearer $READ_TOKEN demo tacplus.lock ${SHA[relnext]}" "$TMP/api.log" ||
  fail "the line's pin is not read at its head: $(grep '^contents' "$TMP/api.log")"
"$ROOT/looper-ci-lint" "$OUT/build-gates.yml" > "$TMP/lint" 2>&1 || fail "not valid GitLab CI: $(cat "$TMP/lint")"
mkdir -p "$TMP/pkg/release-demo/release-1.2"; printf 'commit %s\n' "${SHA[relnext]}" > "$TMP/pkg/release-demo/release-1.2/record"
build "${RB[@]}" BUILD_SHA= BUILD_RELEASE=branches -- plan 2>"$TMP/err" || fail "plan failed: $(cat "$TMP/err")"
grep -q '^nothing-new:$' "$OUT/build-gates.yml" || fail "a branch with nothing new is built: $(grep -oE '^[a-z][^:]*:' "$OUT/build-gates.yml")"
rm -rf "$TMP/pkg"
pass

# A line retired before its year (looper#292: operator's release/0.1, red on
# every head move against today's registry) is skipped by main's
# release-lines.yaml, said so; a missing file retires nothing; a malformed or
# unreadable one fails the plan, never read as none.
NAME="plan: release branches, a line main's release-lines.yaml retires is skipped beside one built; a malformed one fails the plan (looper#292)"
rm -rf "$TMP/pkg" "$TMP/release-lines"; mkdir -p "$TMP/release-lines"
cat > "$TMP/release-lines/demo" <<'YAML'
# Lines retired before their year.
retired:
  release/1.1: "2026-11-29, Jody: v1.2.0 carries all of it (tacplus-dev/demo#9)"
YAML
build "${RB[@]}" BUILD_SHA= BUILD_RELEASE=branches -- plan 2>"$TMP/err" || fail "plan failed: $(cat "$OUT/build-verdict" "$TMP/err" 2>/dev/null)"
jobs="$(grep -oE '^[A-Za-z][^:]*:' "$OUT/build-gates.yml" | paste -sd' ' -)"
[[ "$jobs" == "default: stages: release-plan-demo-release-1.2: release-demo-release-1.2:" ]] || fail "jobs: $jobs"
grep -qF "release: demo release/1.1: retired, skipped (main's release-lines.yaml: 2026-11-29, Jody: v1.2.0 carries all of it (tacplus-dev/demo#9))" "$TMP/err" ||
  fail "the retired line is not said: $(cat "$TMP/err")"
! grep -qF "release/1.1: unpinned" "$TMP/err" || fail "a retired line is read for its pin: $(grep release/1.1 "$TMP/err")"
grep -qF "; retired, skipped: demo release/1.1" "$TMP/err" || fail "the plan's line: $(grep 'plan: the release' "$TMP/err")"
grep -qxF "release-lines Bearer $READ_TOKEN demo" "$TMP/api.log" || fail "main's release-lines.yaml is not read: $(cat "$TMP/api.log")"
! grep -qF "contents Bearer $READ_TOKEN demo build.lock ${SHA[nopin]}" "$TMP/api.log" || fail "a retired line's pin is read: $(grep '^contents' "$TMP/api.log")"
"$ROOT/looper-ci-lint" "$OUT/build-gates.yml" > "$TMP/lint" 2>&1 || fail "not valid GitLab CI: $(cat "$TMP/lint")"
# None: no line is retired.
printf 'retired: {}\n' > "$TMP/release-lines/demo"
build "${RB[@]}" BUILD_SHA= BUILD_RELEASE=branches -- plan 2>"$TMP/err" || fail "plan failed: $(cat "$TMP/err")"
grep -qF "release: demo release/1.1: unpinned, skipped" "$TMP/err" || fail "an empty retired: retired a line: $(cat "$TMP/err")"
# Malformed, each: the plan fails, naming it.
for bad in 'retired: release/1.1' $'retired:\n  release/1.1:' $'retired:\n  main: "no"' $'retired:\n  release/1.1: "a"\n  release/1.1: "b"' \
           $'lines:\n  release/1.1: "a"' $'  release/1.1: "a"' $'retired:\n  - release/1.1' $'retired:\n  release/1.1: "a\n'; do
  printf '%s\n' "$bad" > "$TMP/release-lines/demo"
  if build "${RB[@]}" BUILD_SHA= BUILD_RELEASE=branches -- plan 2>"$TMP/err"; then fail "planned with a malformed release-lines.yaml: $bad"; fi
  verdict_is "fail: tacplus-dev/demo's release-lines.yaml on main is malformed"
done
# Unreadable: the plan fails rather than release a line it may retire.
rm -f "$TMP/release-lines/demo"; echo 500 > "$TMP/release-lines/demo.code"
if build "${RB[@]}" BUILD_SHA= BUILD_RELEASE=branches -- plan 2>"$TMP/err"; then fail "planned with release-lines.yaml unreadable"; fi
verdict_is "fail: cannot read tacplus-dev/demo's release-lines.yaml on main: GitHub answered 500"
rm -rf "$TMP/release-lines" "$TMP/pkg"
pass

NAME="ci/build.gitlab-ci.yml: a branch release's registry, provider and account are tacplus-dev/cloud's releases, in us-central1 (looper#265, tacplus-dev/cloud#120)"
[[ "$(civar BUILD_RELEASE_REGISTRY)" == us-central1-docker.pkg.dev/tacplus-ci/releases ]] || fail "BUILD_RELEASE_REGISTRY '$(civar BUILD_RELEASE_REGISTRY)'"
[[ "$(civar GCP_RELEASE_WIF_PROVIDER)" == "$RPROV" ]] || fail "GCP_RELEASE_WIF_PROVIDER '$(civar GCP_RELEASE_WIF_PROVIDER)'"
[[ "$(civar GCP_RELEASE_PUBLISH_SA)" == "$RSA" ]] || fail "GCP_RELEASE_PUBLISH_SA '$(civar GCP_RELEASE_PUBLISH_SA)'"
pass

NAME="ci/build.gitlab-ci.yml: a release's parent is plan and the trigger; a failed plan records the red release; no pending before its commit (looper#252)"
c="$ROOT/ci/build.gitlab-ci.yml"
for cv in true ""; do
  [[ "$(parent_jobs "${BUILD_IN[@]}" BUILD_SHA= BUILD_RELEASE=main BUILD_CHILD_VERDICT="$cv" | paste -sd' ')" == "plan gates" ]] ||
    fail "a release's parent jobs (BUILD_CHILD_VERDICT '$cv'): '$(parent_jobs "${BUILD_IN[@]}" BUILD_SHA= BUILD_RELEASE=main BUILD_CHILD_VERDICT="$cv" | paste -sd' ')'"
done
if plan_job BUILD_RELEASE=main PLAN_FAILS=1; then fail "a failed release plan passed its job"; fi
[[ "$(paste -sd'|' "$TMP/plan-calls")" == "status pending|plan|release-report" ]] || fail "calls: $(cat "$TMP/plan-calls")"
build "${RB[@]}" BUILD_SHA= -- status pending 2>"$TMP/err" || fail "a release's pending failed its job: $(cat "$TMP/err")"
! grep -q '^status \|^token ' "$TMP/api.log" || fail "a release with no commit yet set a status: $(cat "$TMP/api.log")"
pass

NAME="publish: a branch release is its image <branch>-<commit> by digest in the release registry, as the release account, from the build project's protected main alone"
# As the plan writes its job (looper#265), with the project's provider and account, the tags', in its environment too.
RBP=(BUILD_RELEASE=main CI_COMMIT_BRANCH=main CI_COMMIT_REF_NAME=main CI_COMMIT_REF_PROTECTED=true CI_API_V4_URL=https://gitlab.example/api/v4 CI_PROJECT_ID=42
     BUILD_SHA="${SHA[release]}" BUILD_REGISTRY=us-central1-docker.pkg.dev/tacplus-ci/releases GCP_RELEASE_WIF_PROVIDER="$RPROV" GCP_RELEASE_PUBLISH_SA="$RSA"
     GCP_ID_TOKEN=eyJ.stub.id GCP_WIF_PROVIDER=projects/1/locations/global/workloadIdentityPools/p/providers/g GCP_PUBLISH_SA=tags@tags-example.iam.gserviceaccount.com)
build "${RBP[@]}" "${BK[@]}" -- publish 2>"$TMP/err" || fail "publish failed: $(cat "$OUT/build-verdict" "$TMP/err" 2>/dev/null)"
RIMG="us-central1-docker.pkg.dev/tacplus-ci/releases/demo:main-${SHA[release]:0:12}@$(cat "$TMP/digest")"
[[ "$(cat "$OUT/image")" == "$RIMG" ]] || fail "image $(cat "$OUT/image")"
[[ "$(cat "$OUT/verdicts/publish" 2>&1)" == pass ]] || fail "publish's verdict: $(cat "$OUT/verdicts/publish" 2>&1)"
grep -q "^gcloud iam workload-identity-pools create-cred-config $RPROV --service-account=$RSA " "$TMP/gcloud.log" ||
  fail "not federated as the release account: $(cat "$TMP/gcloud.log")"
! grep -q 'providers/g\|tags-example' "$TMP/gcloud.log" || fail "federated through the tags' provider: $(cat "$TMP/gcloud.log")"
grep -qxF "manifest Bearer ya29.stub releases" "$TMP/api.log" || fail "the release registry was not asked: $(cat "$TMP/api.log")"
grep -qxF "auth us-central1-docker.pkg.dev oauth2accesstoken:ya29.stub" "$TMP/buildctl.log" || fail "not pushed with the federated token for the release registry's host: $(grep ^auth "$TMP/buildctl.log")"
grep -q -- "--output type=image,name=us-central1-docker.pkg.dev/tacplus-ci/releases/demo:main-${SHA[release]:0:12},push=true" "$TMP/buildctl.log" ||
  fail "not pushed to the release registry: $(cat "$TMP/buildctl.log")"
for v in GCP_RELEASE_WIF_PROVIDER GCP_RELEASE_PUBLISH_SA; do
  if build "${RBP[@]}" "${BK[@]}" "$v=" -- publish 2>"$TMP/err"; then fail "published with no $v"; fi
  verdict_is "fail: a release of main publishes as the release account (tacplus-dev/cloud#115): its job has no $v"
  cmp -s "$OUT/build-verdict" "$OUT/verdicts/publish" || fail "publish's failure is not kept for release-report: $(cat "$OUT/verdicts/publish" 2>&1)"
  [[ ! -s "$TMP/gcloud.log" ]] || fail "federated with no $v: $(cat "$TMP/gcloud.log")"
done
grep -q -- " --opt build-arg:VERSION=main-${SHA[release]:0:12}" "$TMP/buildctl.log" || fail "VERSION: $(cat "$TMP/buildctl.log")"
grep -q -- " --opt build-arg:REVISION=${SHA[release]}" "$TMP/buildctl.log" || fail "REVISION: $(cat "$TMP/buildctl.log")"
for e in CI_COMMIT_REF_PROTECTED=false "CI_COMMIT_REF_NAME=demo/v1.2.3 CI_COMMIT_TAG=demo/v1.2.3" CI_COMMIT_REF_NAME=feature; do
  # shellcheck disable=SC2086
  if build "${RBP[@]}" "${BK[@]}" $e -- publish 2>"$TMP/err"; then fail "published with $e"; fi
  verdict_is "fail: a release of demo main runs on the build project's protected main"
done
pass

NAME="publish: a branch release of a repository with no Dockerfile publishes no image, green, said so, and no SBOM; a tag's release of one is red (looper#302)"
# ${SHA[pass]} has no Dockerfile (tacplus, the compiler, has none); ${SHA[release]}'s, above, publishes as it did.
build "${RBP[@]}" "${BK[@]}" BUILD_SHA="${SHA[pass]}" -- publish 2>"$TMP/err" || fail "publish failed: $(cat "$OUT/build-verdict" "$TMP/err" 2>/dev/null)"
[[ "$(cat "$OUT/image")" == "none: no Dockerfile" && ! -e "$OUT/image.tar" ]] || fail "image '$(cat "$OUT/image")': $(ls "$OUT")"
grep -qF "publish: demo has no Dockerfile at ${SHA[pass]}: no image to publish" "$TMP/err" || fail "publish does not say so: $(cat "$TMP/err")"
! grep -q "^buildctl .* build " "$TMP/buildctl.log" && [[ ! -s "$TMP/gcloud.log" ]] || fail "built or federated: $(cat "$TMP/buildctl.log" "$TMP/gcloud.log")"
NP="$OUT"   # the publish job's artifacts, as the sbom job gets them
build BUILD_RELEASE=main BUILD_SHA="${SHA[pass]}" CI_API_V4_URL=https://gitlab.example/api/v4 CI_PROJECT_ID=42 BUILD_OUT="$NP" -- sbom 2>"$TMP/err" ||
  fail "sbom failed: $(cat "$TMP/err")"
grep -q "sbom: publish published no image" "$TMP/err" || fail "sbom does not say so: $(cat "$TMP/err")"
[[ ! -s "$TMP/syft.log" ]] && ! grep -q '^package-put' "$TMP/api.log" || fail "an SBOM of no image: $(cat "$TMP/syft.log" "$TMP/api.log")"
[[ "$(cat "$NP/image")" == "none: no Dockerfile" ]] || fail "the sbom job's image artifact: $(cat "$NP/image")"
[[ "$(cat "$NP/verdicts/sbom" 2>&1)" == pass ]] || fail "the sbom job's verdict: $(cat "$NP/verdicts/sbom" 2>&1)"
# After a publish that left no image (failed, or never ran), the SBOM job says so and fails, with no verdict of its own (looper#319).
NI="$TMP/sbom-no-image"; rm -rf "$NI"; mkdir -p "$NI/verdicts"; echo "fail: the image of demo did not build" > "$NI/verdicts/publish"
if build BUILD_RELEASE=main BUILD_SHA="${SHA[pass]}" BUILD_OUT="$NI" -- sbom 2>"$TMP/err"; then fail "an SBOM after a failed publish passed"; fi
grep -q "sbom: publish left no image" "$TMP/err" || fail "sbom does not say so: $(cat "$TMP/err")"
[[ ! -e "$NI/verdicts/sbom" && "$(cat "$NI/verdicts/publish")" == "fail: the image of demo did not build" ]] || fail "$(ls "$NI/verdicts")"
# A tag's release is its image: none is red, as before; its SBOM too.
bare="$SRV/repos/github.com/tacplus-dev/demo.git"; git -C "$bare" tag -a v0.9.0 -m v0.9.0 "${SHA[pass]}"
if build BUILD_SHA="${SHA[pass]}" BUILD_TAG=v0.9.0 CI_COMMIT_TAG=demo/v0.9.0 CI_COMMIT_REF_NAME=demo/v0.9.0 "${BK[@]}" -- publish 2>"$TMP/err"; then
  fail "a tag's release published no image, green"
fi
verdict_is "fail: demo has no Dockerfile at ${SHA[pass]}: nothing to publish"
git -C "$bare" tag -d v0.9.0 >/dev/null
if build BUILD_SHA="${SHA[pass]}" BUILD_TAG=v0.9.0 BUILD_OUT="$NP" -- sbom 2>"$TMP/err"; then fail "a tag's SBOM of no image passed"; fi
OUT="$NP" verdict_is "fail: no image.tar"
pass

# release-report's inputs from its plan (looper#262): the tacplus a release is built with.
# The sbom job's artifacts as release-report gets them: the image, and the SBOM's pass (looper#319).
sbom_passed() { mkdir -p "$1/verdicts"; echo "$2" > "$1/image"; echo pass > "$1/verdicts/sbom"; } # dir image
PIN="us-docker.pkg.dev/tags-example/tacplus/build:2.6.1@$DIGEST_A"
RT=("${RB[@]}" BUILD_TACPLUS_COMMIT="$TPC" BUILD_PIN_IMAGE="$PIN")

NAME="release-report: green, the record moves to the commit, and the release's own status is green (looper#252)"
rm -rf "$TMP/pkg" "$TMP/put"; A="$TMP/rr-a"; sbom_passed "$A" "$RIMG"
build "${RT[@]}" BUILD_SHA="${SHA[release]}" BUILD_OUT="$A" -- release-report 2>"$TMP/err" || fail "release-report failed: $(cat "$TMP/err")"
r="$TMP/put/release-demo/main/record"
[[ -f "$r" ]] || fail "no record published: $(cat "$TMP/api.log")"
for l in "repo demo" "branch main" "commit ${SHA[release]}" "image $RIMG" "run https://gitlab.com/tacplus-dev/build/-/pipelines/1"; do
  grep -qxF "$l" "$r" || fail "the record lacks '$l': $(cat "$r")"
done
# The tacplus it was built with (looper#262, D4), after image.
[[ "$(sed -n '4,5p' "$r" | paste -sd'|' -)" == "image $RIMG|tacplus $TPC $PIN" ]] || fail "not the tacplus line after image: $(cat "$r")"
[[ ! -e "$TMP/put/release-demo/main/red" ]] || fail "a red record of a green release"
grep -q "^status Bearer $READ_TOKEN ${SHA[release]} {\"state\":\"success\",\"context\":\"tacplus-dev/release/main\",\"description\":\"released: demo:main-${SHA[release]:0:12}@sha256:" "$TMP/api.log" ||
  fail "not the release's green status: $(grep '^status' "$TMP/api.log")"
grep -qxF 'token {"permissions":{"statuses":"write","contents":"read","metadata":"read"},"repositories":["demo"]}' "$TMP/api.log" ||
  fail "the token is not the repository's statuses and read: $(grep '^token' "$TMP/api.log")"
cmp -s "$r" "$A/release/record" || fail "the record is not the job's artifact"
pass

NAME="release-report: a branch release with no image (no Dockerfile) is green: its record moves, with no image line, and its status says so (looper#302)"
rm -rf "$TMP/pkg" "$TMP/put"; H="$TMP/rr-h"; sbom_passed "$H" "none: no Dockerfile"
build "${RT[@]}" BUILD_SHA="${SHA[pass]}" BUILD_OUT="$H" -- release-report 2>"$TMP/err" || fail "release-report failed: $(cat "$TMP/err")"
r="$TMP/put/release-demo/main/record"
[[ "$(cut -d' ' -f1 "$r" 2>/dev/null | paste -sd' ')" == "repo branch commit tacplus run at" ]] || fail "not a record with no image: $(cat "$r" 2>&1)"
grep -qxF "commit ${SHA[pass]}" "$r" && grep -qxF "tacplus $TPC $PIN" "$r" || fail "$(cat "$r")"
[[ ! -e "$TMP/put/release-demo/main/red" ]] || fail "a red record of a green release"
grep -qF "\"state\":\"success\",\"context\":\"tacplus-dev/release/main\",\"description\":\"released: demo:main-${SHA[pass]:0:12}, no image (no Dockerfile)\"" "$TMP/api.log" ||
  fail "not the release's green status saying no image: $(grep '^status' "$TMP/api.log")"
grep -qF "released demo main: no image (no Dockerfile at ${SHA[pass]})" "$TMP/err" || fail "$(cat "$TMP/err")"
# Its tacplus that cannot be told is red, as an image's is.
rm -rf "$TMP/put"
if build "${RB[@]}" BUILD_SHA="${SHA[pass]}" BUILD_OUT="$H" -- release-report 2>"$TMP/err"; then fail "released with no tacplus"; fi
[[ ! -e "$TMP/put/release-demo/main/record" ]] && grep -q "^why the tacplus demo is built with cannot be told" "$TMP/put/release-demo/main/red" ||
  fail "$(cat "$TMP/put/release-demo/main/red" 2>&1)"
rm -rf "$TMP/pkg" "$TMP/put"
pass

NAME="release-report: an older build never takes a newer release's place; a newer one does"
mkdir -p "$TMP/pkg/release-demo/main"; printf 'repo demo\nbranch main\ncommit %s\n' "${SHA[relnext]}" > "$TMP/pkg/release-demo/main/record"
rm -rf "$TMP/put"
build "${RT[@]}" BUILD_SHA="${SHA[release]}" BUILD_OUT="$A" -- release-report 2>"$TMP/err" || fail "an older green build failed: $(cat "$TMP/err")"
[[ ! -e "$TMP/put/release-demo/main/record" ]] || fail "the record moved back to an older commit: $(cat "$TMP/put/release-demo/main/record")"
grep -qF "\"state\":\"success\",\"context\":\"tacplus-dev/release/main\",\"description\":\"green, not released: the release of main is ${SHA[relnext]:0:12}, newer\"" "$TMP/api.log" ||
  fail "the status does not say it is not released: $(grep '^status' "$TMP/api.log")"
printf 'repo demo\nbranch main\ncommit %s\n' "${SHA[release]}" > "$TMP/pkg/release-demo/main/record"
B="$TMP/rr-b"; sbom_passed "$B" "us-central1-docker.pkg.dev/tacplus-ci/releases/demo:main-${SHA[relnext]:0:12}@$(cat "$TMP/digest")"
build "${RT[@]}" BUILD_SHA="${SHA[relnext]}" BUILD_OUT="$B" -- release-report 2>"$TMP/err" || fail "a newer green build failed: $(cat "$TMP/err")"
grep -qxF "commit ${SHA[relnext]}" "$TMP/put/release-demo/main/record" || fail "the record did not move forward: $(cat "$TMP/put/release-demo/main/record" 2>&1)"
# One it cannot tell (the recorded commit is not there): the record stays.
printf 'commit %s\n' "$(printf '1%.0s' {1..40})" > "$TMP/pkg/release-demo/main/record"; rm -rf "$TMP/put"
build "${RT[@]}" BUILD_SHA="${SHA[relnext]}" BUILD_OUT="$B" -- release-report 2>"$TMP/err" || fail "release-report failed: $(cat "$TMP/err")"
[[ ! -e "$TMP/put/release-demo/main/record" ]] || fail "moved past a commit it could not read"
rm -rf "$TMP/pkg"
pass

NAME="release-report: red, nothing released: a red record for the nightly scan and the release's status red with its reason; a failed plan's too"
rm -rf "$TMP/put"; C="$TMP/rr-c"; mkdir -p "$C"; echo "fail: just gates exited 3: a gate fails" > "$C/build-verdict"
if build "${RT[@]}" BUILD_SHA="${SHA[release]}" BUILD_OUT="$C" -- release-report 2>"$TMP/err"; then fail "a red release passed"; fi
red="$TMP/put/release-demo/main/red"
for l in "repo demo" "branch main" "commit ${SHA[release]}" "why just gates exited 3: a gate fails" "run https://gitlab.com/tacplus-dev/build/-/pipelines/1"; do
  grep -qxF "$l" "$red" || fail "the red record lacks '$l': $(cat "$red" 2>&1)"
done
[[ ! -e "$TMP/put/release-demo/main/record" ]] || fail "a red release moved the record"
grep -qF "\"state\":\"failure\",\"context\":\"tacplus-dev/release/main\",\"description\":\"release: just gates exited 3: a gate fails\"" "$TMP/api.log" ||
  fail "not the release's red status: $(grep '^status' "$TMP/api.log")"
# No verdict of its own and none of its jobs': publish left none, which the status names (looper#319).
rm -rf "$TMP/put"; D="$TMP/rr-d"; mkdir -p "$D"
if build "${RT[@]}" BUILD_SHA="${SHA[release]}" BUILD_OUT="$D" -- release-report 2>"$TMP/err"; then fail "a red release passed"; fi
grep -q "^why publish left no verdict" "$TMP/put/release-demo/main/red" || fail "$(cat "$TMP/put/release-demo/main/red" 2>&1)"
# The reason the security job set on this pipeline's commit status is read first.
grep -q '^statuses ' "$TMP/api.log" || fail "the status set already was not read: $(cat "$TMP/api.log")"
# A failed plan's: its commit from build-sha.
rm -rf "$TMP/put"; E="$TMP/rr-e"; mkdir -p "$E"; echo "${SHA[release]}" > "$E/build-sha"; echo "fail: no pin: demo has no tacplus.lock" > "$E/build-verdict"
if build "${RT[@]}" BUILD_SHA= BUILD_OUT="$E" -- release-report 2>"$TMP/err"; then fail "a failed plan's release passed"; fi
grep -qxF "commit ${SHA[release]}" "$TMP/put/release-demo/main/red" && grep -qxF "why no pin: demo has no tacplus.lock" "$TMP/put/release-demo/main/red" ||
  fail "$(cat "$TMP/put/release-demo/main/red" 2>&1)"
# No commit resolved (no main-green yet): nothing to record, no status.
rm -rf "$TMP/put"; F="$TMP/rr-f"; mkdir -p "$F"; echo "fail: tacplus-dev/demo has no main-green" > "$F/build-verdict"
build "${RT[@]}" BUILD_SHA= BUILD_OUT="$F" -- release-report 2>"$TMP/err" || fail "no release failed its job: $(cat "$TMP/err")"
[[ ! -e "$TMP/put" ]] && ! grep -q '^status ' "$TMP/api.log" || fail "recorded a release of nothing: $(cat "$TMP/api.log")"
pass

NAME="release-report: red, the status and the red record name the job that failed and its reason, or the job that left none (looper#319)"
# rr_red <dir> <expected why>: red, nothing released, its red record's why and its status "release: <why>".
rr_red() {
  rm -rf "$TMP/put"
  if build "${RT[@]}" BUILD_SHA="${SHA[release]}" BUILD_PUBLISH_TAGS="arm64, build-docker" BUILD_OUT="$1" -- release-report 2>"$TMP/err"; then fail "a red release passed"; fi
  [[ ! -e "$TMP/put/release-demo/main/record" ]] || fail "a red release moved the record: $(cat "$TMP/put/release-demo/main/record")"
  grep -qxF "why $2" "$TMP/put/release-demo/main/red" || fail "the red record's why is not '$2': $(cat "$TMP/put/release-demo/main/red" 2>&1)"
  grep -qF "\"state\":\"failure\",\"context\":\"tacplus-dev/release/main\",\"description\":\"$(printf 'release: %s' "$2" | cut -c1-140)\"" "$TMP/api.log" ||
    fail "the status does not say 'release: $2': $(grep '^status' "$TMP/api.log")"
}
V="$TMP/rr-v"; mkdir -p "$V/verdicts"; echo "fail: just verify exited 2 (verify/verify.log)" > "$V/verdicts/verify"
rr_red "$V" "verify: just verify exited 2 (verify/verify.log)"
P="$TMP/rr-p"; mkdir -p "$P/verdicts"; echo pass > "$P/verdicts/verify"
echo "fail: the Dockerfile COPYs server/target/demo.jar, which demo does not track at ${SHA[release]} and its gates did not build" > "$P/verdicts/publish"
rr_red "$P" "publish: the Dockerfile COPYs server/target/demo.jar, which demo does not track at ${SHA[release]} and its gates did not build"
# publish never ran (no runner takes its tags: 2026-11-30, every release) or never finished: no verdict, no image.
N="$TMP/rr-n"; mkdir -p "$N/verdicts"; echo pass > "$N/verdicts/verify"
rr_red "$N" "publish left no verdict: it never ran (a job before it failed, or no runner takes arm64, build-docker) or never finished"
# The SBOM failed after publish: its image is in the artifacts, and still nothing is released.
S="$TMP/rr-s"; sbom_passed "$S" "$RIMG"; echo pass > "$S/verdicts/publish"; echo "fail: the SBOM of demo main could not be made" > "$S/verdicts/sbom"
rr_red "$S" "sbom: the SBOM of demo main could not be made"
rm "$S/verdicts/sbom"
rr_red "$S" "sbom left no verdict: it never ran or never finished"
# The gates' or security checks' reason this pipeline set first stays, the red record's why too, and is not set again.
jq -n '[{state: "failure", context: "tacplus-dev/release/main", description: "security: 2 blocking findings", target_url: "https://gitlab.com/tacplus-dev/build/-/pipelines/1"}]' > "$TMP/statuses"
rm -rf "$TMP/put"
if build "${RT[@]}" BUILD_SHA="${SHA[release]}" BUILD_OUT="$N" -- release-report 2>"$TMP/err"; then fail "a red release passed"; fi
grep -qxF "why security: 2 blocking findings" "$TMP/put/release-demo/main/red" || fail "$(cat "$TMP/put/release-demo/main/red" 2>&1)"
! grep -q '^status ' "$TMP/api.log" || fail "the status was set again: $(grep '^status' "$TMP/api.log")"
rm "$TMP/statuses"
pass

NAME="release-report: a build.lock repository's record names no tacplus; a tacplus line that cannot be told is red, nothing released (looper#262)"
rm -rf "$TMP/pkg" "$TMP/put"
build "${RB[@]}" BUILD_SHA="${SHA[release]}" BUILD_TACPLUS_COMMIT=none BUILD_PIN_IMAGE="ghcr.io/tacplus-dev/looper:main@$DIGEST_A" BUILD_OUT="$A" \
  -- release-report 2>"$TMP/err" || fail "release-report failed: $(cat "$TMP/err")"
grep -qxF "image $RIMG" "$TMP/put/release-demo/main/record" && ! grep -q '^tacplus ' "$TMP/put/release-demo/main/record" ||
  fail "$(cat "$TMP/put/release-demo/main/record" 2>&1)"
for e in "BUILD_TACPLUS_COMMIT= BUILD_PIN_IMAGE=$PIN" "BUILD_TACPLUS_COMMIT=v2.6.1 BUILD_PIN_IMAGE=$PIN" \
         "BUILD_TACPLUS_COMMIT=$TPC BUILD_PIN_IMAGE=us-docker.pkg.dev/tags-example/tacplus/build:2.6.1"; do
  rm -rf "$TMP/put"
  # shellcheck disable=SC2086
  if build "${RB[@]}" BUILD_SHA="${SHA[release]}" $e BUILD_OUT="$A" -- release-report 2>"$TMP/err"; then fail "released with $e"; fi
  [[ ! -e "$TMP/put/release-demo/main/record" ]] || fail "a record with $e: $(cat "$TMP/put/release-demo/main/record")"
  grep -q "^why the tacplus demo is built with cannot be told" "$TMP/put/release-demo/main/red" || fail "$e: $(cat "$TMP/put/release-demo/main/red" 2>&1)"
  grep -qF '"state":"failure","context":"tacplus-dev/release/main","description":"release: the tacplus demo is built with cannot be told' "$TMP/api.log" ||
    fail "$e: not the release's red status: $(grep '^status' "$TMP/api.log")"
done
pass

NAME="release-report: a main release that moved its record starts fleet-seatrials' pipeline once, ref main, no variables (looper#262)"
rm -rf "$TMP/pkg" "$TMP/put" "$TMP/trigger-refused"
build "${RT[@]}" BUILD_SHA="${SHA[release]}" BUILD_SEATRIALS_TRIGGER_TOKEN=glptt-stub BUILD_OUT="$A" -- release-report 2>"$TMP/err" ||
  fail "release-report failed: $(cat "$TMP/err")"
[[ "$(grep '^trigger ' "$TMP/api.log")" == "trigger token=glptt-stub ref=main" ]] || fail "not one trigger of main: $(grep '^trigger' "$TMP/api.log")"
grep -qF "seatrials: pipeline https://gitlab.com/tacplus-dev/fleet-seatrials/-/pipelines/7 started" "$TMP/err" || fail "$(cat "$TMP/err")"
! grep -q glptt-stub "$TMP/err" "$A/release/record" || fail "the trigger token is in the log or the record"
# Refused: logged, and the release still passes.
touch "$TMP/trigger-refused"; rm -rf "$TMP/pkg" "$TMP/put"
build "${RT[@]}" BUILD_SHA="${SHA[release]}" BUILD_SEATRIALS_TRIGGER_TOKEN=glptt-stub BUILD_OUT="$A" -- release-report 2>"$TMP/err" ||
  fail "a refused trigger failed the release: $(cat "$TMP/err")"
grep -q "seatrials not started: .*it rolls at its daily schedule" "$TMP/err" || fail "the refusal is not logged: $(cat "$TMP/err")"
[[ -f "$TMP/put/release-demo/main/record" ]] || fail "no record"
rm -f "$TMP/trigger-refused"
# No token: nothing, said so.
rm -rf "$TMP/pkg" "$TMP/put"
build "${RT[@]}" BUILD_SHA="${SHA[release]}" BUILD_OUT="$A" -- release-report 2>"$TMP/err" || fail "release-report failed: $(cat "$TMP/err")"
! grep -q '^trigger ' "$TMP/api.log" && grep -q "seatrials not started: no trigger token" "$TMP/err" || fail "$(cat "$TMP/err")"
pass

NAME="release-report: green not released, red, and a release branch's release start no seatrials pipeline (looper#262)"
T=(BUILD_SEATRIALS_TRIGGER_TOKEN=glptt-stub)
mkdir -p "$TMP/pkg/release-demo/main"; printf 'commit %s\n' "${SHA[relnext]}" > "$TMP/pkg/release-demo/main/record"; rm -rf "$TMP/put"
build "${RT[@]}" "${T[@]}" BUILD_SHA="${SHA[release]}" BUILD_OUT="$A" -- release-report 2>"$TMP/err" || fail "$(cat "$TMP/err")"
! grep -q '^trigger ' "$TMP/api.log" || fail "an older build not released started seatrials"
rm -rf "$TMP/pkg" "$TMP/put"
if build "${RT[@]}" "${T[@]}" BUILD_SHA="${SHA[release]}" BUILD_OUT="$C" -- release-report 2>"$TMP/err"; then fail "a red release passed"; fi
! grep -q '^trigger ' "$TMP/api.log" || fail "a red release started seatrials"
G="$TMP/rr-g"; sbom_passed "$G" "us-central1-docker.pkg.dev/tacplus-ci/releases/demo:release-1.2-${SHA[relnext]:0:12}@$(cat "$TMP/digest")"
build "${RT[@]}" "${T[@]}" BUILD_RELEASE=release/1.2 BUILD_SHA="${SHA[relnext]}" BUILD_OUT="$G" -- release-report 2>"$TMP/err" || fail "$(cat "$TMP/err")"
grep -qxF "tacplus $TPC $PIN" "$TMP/put/release-demo/release-1.2/record" || fail "a release branch's record names no tacplus: $(cat "$TMP/put/release-demo/release-1.2/record" 2>&1)"
! grep -q '^trigger ' "$TMP/api.log" || fail "a release branch's release started seatrials"
rm -rf "$TMP/pkg" "$TMP/put"
pass

# --- the real thing ---------------------------------------------------------------
# With a docker that runs buildx (a runner, this repository's image), the same
# commit, checked out afresh twice (other file times), gives the same digest.
NAME="publish --dry-run, real buildx: the same commit twice gives the same digest"
real_docker="$(command -v docker || true)"
if [[ -n "$real_docker" ]] && docker buildx version >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
  mkdir -p "$TMP/bin-real"; ln -s "$TMP/bin/curl" "$TMP/bin-real/curl"
  command -v syft >/dev/null || ln -s "$TMP/bin/syft" "$TMP/bin-real/syft"   # the SBOM, real where syft is
  # The docker this test found, its DOCKER_HOST too (a local build's own dockerd, looper#267): build's env -i drops it.
  dh=(${DOCKER_HOST:+DOCKER_HOST="$DOCKER_HOST"})
  digests=(); unable=
  for _ in 1 2; do
    if ! build PATH="$TMP/bin-real:$PATH" "${dh[@]}" BUILD_SHA="${SHA[release]}" BUILD_TAG=v1.2.3 CI_COMMIT_TAG=demo/v1.2.3 \
      BUILD_PLATFORMS=linux/arm64,linux/amd64 -- publish --dry-run 2>"$TMP/err"; then
      # A docker whose builder cannot build both platforms, emulation and all (an arm64 VM's dockerd, looper#279), holds nothing here.
      unable="$(cat "$OUT/build-verdict" 2>/dev/null)"
      [[ "$unable" == "fail: the builder cannot build "* ]] && break
      fail "the real dry run failed: $(tail -5 "$TMP/err")"
    fi
    digests+=("$(cat "$OUT/image")")
    PUB="$OUT"   # the publish job's artifacts, as the sbom job gets them: build gives the sbom job an OUT of its own
    build PATH="$TMP/bin-real:$PATH" "${dh[@]}" BUILD_SHA="${SHA[release]}" BUILD_TAG=v1.2.3 BUILD_OUT="$PUB" BUILD_SBOM_UPLOAD=0 \
      -- sbom 2>"$TMP/err" || fail "the real SBOM failed: $(cat "$TMP/err")"
    [[ -s "$PUB/sbom.cdx.json" && -s "$PUB/sbom.spdx.json" ]] || fail "no SBOM of the image: $(ls "$PUB")"
  done
  if [[ -n "$unable" ]]; then echo "skip $NAME: ${unable#fail: }"
  else
    [[ "${digests[0]}" == "${digests[1]}" && "${digests[0]}" == *@sha256:* ]] || fail "${digests[*]}"
    echo "ok $NAME: ${digests[0]##*@}"
  fi
else
  echo "skip $NAME: no docker with buildx here"
fi

# In a build image with rootless BuildKit (tacplus-dev/tacplus#315), in a container
# that allows it a user namespace (the in-cluster build runner's pods, looper#73),
# the image builds with no host Docker: the same commit twice, the same digest.
NAME="publish --dry-run, real rootless BuildKit, no Docker: the same commit twice gives the same digest"
if command -v tacplus-image-build >/dev/null && command -v buildctl >/dev/null && tacplus-image-build start >/dev/null 2>&1; then
  mkdir -p "$TMP/bin-bk"; ln -sf "$TMP/bin/curl" "$TMP/bin-bk/curl"
  printf '#!/bin/sh\necho "docker: no host Docker here" >&2; exit 1\n' > "$TMP/bin-bk/docker"; chmod +x "$TMP/bin-bk/docker"
  digests=()
  for _ in 1 2; do
    build PATH="$TMP/bin-bk:$PATH" BUILD_SHA="${SHA[release]}" BUILD_TAG=v1.2.3 CI_COMMIT_TAG=demo/v1.2.3 \
      BUILD_PLATFORMS=linux/arm64,linux/amd64 -- publish --dry-run 2>"$TMP/err" || fail "the rootless dry run failed"
    digests+=("$(cat "$OUT/image")")
  done
  [[ "${digests[0]}" == "${digests[1]}" && "${digests[0]}" == *@sha256:* ]] || fail "${digests[*]}"
  grep -q "publish: rootless BuildKit" "$TMP/err" || fail "not rootless BuildKit: $(cat "$TMP/err")"
  echo "ok $NAME: ${digests[0]##*@}"
else
  echo "skip $NAME: no rootless BuildKit that starts here (tacplus-image-build)"
fi

echo "looper-build: all passed"
