# Roadmap: looper

Owned by Jody; changed only by an agent at Jody's request. Loopers propose in PROPOSALS.md.

## Now
The tacplus-dev loopers run as GitLab pipelines (gitlab.com/tacplus-dev/looper), with nothing on the Mac: a scheduled kicker (schedule 4520605) plans a **report job per ready issue**, up to each repository's cap (caps.yaml), and a **manager per repository** that alone merges to main (#70). Builds and gates run as build jobs where a repository is pinned (#71). Then there are the nightly scans, the roadmap suggestions and the recap. Jobs run on the interim runner VMs until the in-cluster runner takes over (#84). The image is `ghcr.io/tacplus-dev/looper:main`, built from the pinned tacplus build image. Unreleased (no tags).

Done (moved from Next on 2026-11-05):
- Per-repository runner tags: tacplus jobs on the 16-CPU pool (runner 58307468), others unchanged (#55). Agent, at Jody's request, 2026-11-02.
- Standing rule: trace propagation implemented and tested in every service's handlers, verified by loopers and the nightly scan (#51) (Jody, 2026-11-01)
- Nightly suggestions: the roadmap scan writes evidenced platform suggestions for Jody's daily review; rejected kept with reasoning (#50) (Jody, 2026-11-01)
- Deterministic security checks in the build pipeline: SCA and SAST on source and generated code, SBOM per release, fail on HIGH/CRITICAL with expiring exceptions (#49) (Jody, 2026-11-01)
- Parent looper runs child loopers in parallel; the parent decides concurrency (#32) **Retired:** #70 replaced the parent and children with a job per issue and a manager per repository.
- Priority labels order the ready queue (#31)
- The kicker runs as a scheduled GitLab pipeline; nothing on the Mac (#24)
- Prompt provenance: issue and PR text in per-run nonce blocks; only members' text directs a run (#40) (Jody, 2026-10-31)
- Loopers keep STATE/HISTORY/PROPOSALS, never ROADMAP; CI check for the four files in every repo (#13)
- Org secret TACPLUS_REGISTRY_TOKEN for release CI (#12) (needs Jody's decision)
- The nightly recap: deterministic performance data (queue, prepare and run times, slot use, holds, lands, runner pools) in the suggestion pass; recurring bottlenecks become actionable Performance, Operability or Cost suggestions, transient ones a one-line note; a recap file for Jody's daily report (#57). Agent, at Jody's request, 2026-11-02.
- Retire looper-port, the SeaBeam port scan: SeaBeam is retired on cutover, not ported (#60). Agent, at Jody's request, 2026-11-03.
- Each child's model as its own unprivileged user: no signalling or /proc reads across runs, docker only through the looper-docker broker (#68). Agent, at Jody's request, 2026-11-03 (suggestion accepted).
- One job per issue (direct reports) and a manager per repo that alone merges to main (#70); agents never build, build requests run as build jobs (#71); the recap reports managers, caps and capacity (#72). Agent, at Jody's request, 2026-11-03 (`tacplus-dev/roadmap:decisions/looper-job-per-issue-2026-11-03.md`).
- Enforce 'only the manager writes main': a ruleset on main in the public repositories, a manager App as the only writer, reports on a token that cannot bypass it, Jody's PAT out of every job (#83). Agent, at Jody's request, 2026-11-04 (`tacplus-dev/roadmap:suggestions/2026-11-04-only-the-manager-can-write-main.md`).
- Recap: read tacplus-dev/build's jobs; drop the Cloud Build source (#85). Agent, at Jody's request, 2026-11-04 (`tacplus-dev/roadmap:suggestions/2026-11-04-let-the-recap-see-the-build-pipeline.md`).

## Next
- Issue, comment and pull-request text a run reads itself comes in the run's provenance nonce blocks: `repo-looper --issue-text` and `--pr-text`, every later read through them (#219). Hub, on Jody's standing authority, 2026-11-22 (`tacplus-dev/roadmap:suggestions/2026-11-22-issue-comment-and-pull-request-text-a-run-reads-itself-carries-the-run-s-provenance-nonce-too-and-interaction-limits-on-the-repositories-whose-loopers-push-are-put-to-jody.md`).
- The nightly security jobs on the nightly runner entry (`arm64, build-nightly`, tacplus-dev/cluster#46); the recap names every repository whose nightly published no report (#220). Hub, on Jody's standing authority, 2026-11-22 (`tacplus-dev/roadmap:suggestions/2026-11-22-the-nightly-security-floor-runs-where-a-node-is-free-its-security-jobs-on-a-nightly-runner-entry-of-the-normal-pool-and-a-nightly-that-publishes-nothing-is-red-not-last-night-s-report-read-as-tonight-s.md`).
- repo-looper files the other-repository half of an approved issue approved, with a `Parent:` line naming it (#218). Hub, on Jody's standing authority, 2026-11-22 (`tacplus-dev/roadmap:suggestions/2026-11-22-an-issue-an-accepted-suggestion-names-in-another-repository-is-approved-with-it-tacplus-892-cluster-41-and-cluster-42-wait-unapproved.md`).
- The nightly scan files every blocking or HIGH/CRITICAL finding no open issue names, new measured against the last nightly of main, not any land's run (#211). Hub, on Jody's standing authority, 2026-11-21 (`tacplus-dev/roadmap:suggestions/2026-11-21-the-nightly-scan-files-every-blocking-or-high-finding-no-open-issue-names-not-only-the-ones-new-since-the-previous-run-which-a-land-s-build-can-make-old.md`).
- A pinned build image follows its line's newest patch by a nightly relock the manager lands on the full gates; a pin behind its line is a bug the scan files (#212). Hub, on Jody's standing authority, 2026-11-21 (`tacplus-dev/roadmap:suggestions/2026-11-21-a-pinned-build-image-follows-its-line-s-newest-patch-by-a-relock-the-loopers-land-and-a-pin-behind-its-line-is-a-bug-the-scan-files.md`).
- A backed-off issue wakes on a push to main only when it changes a file outside HISTORY.md, STATE.md and PROPOSALS.md, or one its Backed-off line names (#213). Hub, on Jody's standing authority, 2026-11-21 (`tacplus-dev/roadmap:suggestions/2026-11-21-a-backed-off-issue-is-not-woken-by-a-push-to-main-that-changes-nothing-it-waits-on-every-history-md-push-restarted-looper-189-and-cloud-85-all-night.md`).
- A red merge-train batch judged in one round, a build per land at once, not a bisection (#205); fewer full builds per report, the build runner's concurrent from the spot pool's room (#204). Hub, at Jody's request (accepted suggestions), 2026-11-20.
- Gates scaled to the diff: a per-repo gate map picks what a land runs; unmapped paths, gate-map changes, nightly and releases run everything (#48) (Jody, 2026-11-01)
- GitLab forge backend; a SeaBeam instance (kicker, runner, credentials) in the seabeam group (#29)
- Retire GitHub Actions in every repo; a gate refuses any workflow file (#18, after #17)
- Build pipeline: (repo, commit) → pinned build image, no agent, read-only source → pass/fail + image (#17)
- Build pipeline: a manual macOS smoke job on the Mac runner (tag `macos`, Tart VM), the first piece of tacplus#195's macOS builds (#36) (Jody, 2026-10-30)
- Looper image separate from the build image; branch → start a build → land on main only on a passing build (#15, after #17)
- runner-image build in projects with no default network (RUNNER_IMAGE_SUBNET, --no-address), a pinned Docker, the published image's name printed for pinning (#67; for tacplus-dev/cloud#4). Agent, hub's call under Jody's deterministic-deployments rule, 2026-11-03.
- Formal verification in the build pipeline: nightly when changed and on every release tag, a bug on failure, and child sizing by gate set (#74). Hub, splitting tacplus-dev/tacplus#275 (approved), 2026-11-04.
- Looper jobs on the in-cluster runner: normal-pool tags, builds on spot with retry:, requests per job type, no Docker in any pod (#84). Agent, at Jody's request, 2026-11-04 (`tacplus-dev/roadmap:decisions/only-vms-are-k8s-nodes-2026-11-04.md`).
- The manager lands in batches (merge train): one build per batch on a staging candidate, main fast-forwarded on green, bisect and send back on red (#86). Agent, at Jody's request, 2026-11-04 (`tacplus-dev/roadmap:decisions/merge-train-2026-11-04.md`).
- Security: split the manager, so the job that runs a batch's gates never holds the tacplus-manager token (#90). Agent, at Jody's request, 2026-11-05 (suggestion accepted).
- Per-repository job tags for reports only: tacplus's manager and scan off its reports' pool (#91). Agent, at Jody's request, 2026-11-05 (suggestion accepted).
- The recap's cap advice counts running reports only (#92). Agent, at Jody's request, 2026-11-05 (suggestion accepted).
- Retire looper-docker, its broker and the host socket's path once every repository is pinned (#73). Agent, at Jody's request, 2026-11-06.
- No per-repository caps: a report for every ready issue, loopers never blocked (#107). Agent, at Jody's request, 2026-11-07 (`tacplus-dev/roadmap:decisions/only-vms-are-k8s-nodes-2026-11-04.md`).
- Security floor: services' SAST skips the tacplus-generated tree; tacplus scans its generated output once (#108). Agent, at Jody's request, 2026-11-07.

- Remove the per-repository identity pilot's code (#111). Agent, at Jody's request, 2026-11-08.
- The manager takes queued lands by priority, then oldest (#121). Agent, at Jody's request, 2026-11-10.
- The nightly scan files one issue per cause, blocked from the start when the fix is upstream (#129). Agent, at Jody's request, 2026-11-11.
- A build nobody waits for any more does not run its gates (#130). Agent, at Jody's request, 2026-11-11.
- A land whose only conflict is STATE.md lands its code and sends back only its STATE.md commit (#131). Agent, at Jody's request, 2026-11-11.
- Each repository's nightly scan checks STATE.md's Blocked on against the issues' states (#132). Agent, at Jody's request, 2026-11-11.
- A build runs once per repository, commit and gate set: a green or in-flight build is reused, and a land whose tree a green build already checked merges on that verdict (#134). Agent, at Jody's request, 2026-11-12.
- The model is chosen per run: Fable 5.1 for `priority:high` issues and the managers' model steps, Opus 5.5 otherwise; `LOOPER_MODEL` overrides (#136). Agent, at Jody's request, 2026-11-12.
- looper-scan: a recorded security baseline per repository (`security-baseline.json`); findings matching it are baselined, not filed as new; HIGH and CRITICAL stay one issue each (#146). Agent, at Jody's request, 2026-11-13.
- The model is its own label: `priority:high` only orders the queue, `model:high` (set by a member) selects Fable; repository scans on the default, the roadmap's suggestion pass and recap on Fable; the recap reports use per model (#162). Agent, at Jody's request, 2026-11-15 (Fable credits spent in under a day).
- Build pipeline: one nightly fans out a build per pinned repository, under GitLab's 10-schedule limit (#164; for tacplus-dev/cloud#65). Hub, 2026-11-16.
- Security: the build scans the Go binaries inside the looper image (`govulncheck -mode=binary`), not only the tree (#167; the gap behind #64, #88, #101, #124, #159, #166). Hub, 2026-11-16 (security first).
- looper-scan: SAST findings in test code are listed, never blocking (#179). Jody, 2026-11-17 (suggestion accepted).
- Security floor: a land fails only on blocking findings its change adds; main's standing ones stay the nightly's, releases still fail on them (#180). Jody, 2026-11-17 (suggestion accepted).
- security-exceptions.yaml: an optional where scopes an exception to a path, so an exception never accepts its rule everywhere (#182; the 2026-11-13 suggestion). Hub, under Jody's 2026-11-17 decisions.
- **The agentic development flow** replaces the merge train: a VM's report builds for itself and opens a merge request with its evidence on main-green (#250); a small fixed merger per project merges clean MRs unbuilt, inside a bound, and sends conflicts back (#251); a rolling check of main with main-green and a fixed recovery procedure (#249); release builds by branch, publishing exactly the checked commit (#252); builds on a VM bounded (#248). Hub, at Jody's request, 2026-11-25 (`tacplus-dev/roadmap:decisions/agentic-dev-flow-2026-11-25.md`, approved after a panel review).
- Record every miss of a repository's gate map when the full check of main is red (#253; the panel's item 11). Hub, at Jody's request, 2026-11-26 (`tacplus-dev/roadmap:decisions/agentic-dev-flow-2026-11-25.md`; "dont wait on me unless you absolutely have to").
- Release records for seatrials: fleet-seatrials reads them, the record names its tacplus, a green main release triggers seatrials (#262; tacplus-dev/fleet-seatrials#82). Hub, on its recommendation with Jody's standing agreement (tp-act-on-recommendations), 2026-11-26.
- ci/build.gitlab-ci.yml pins a looper image that carries the release builds (#261; tacplus-dev/cloud#112). Hub, on its recommendation with Jody's standing agreement (tp-act-on-recommendations), 2026-11-26.
- A follow-up issue the looper files as the stated half of an approved, roadmapped parent inherits the parent's approval and ROADMAP link (#264). Hub, on its recommendation with Jody's standing agreement (tp-act-on-recommendations), 2026-11-26.
- Branch releases publish to the release registry in tacplus-ci as the release account (#265; tacplus-dev/cloud#115). Hub, on its recommendation with Jody's standing agreement (tp-act-on-recommendations), 2026-11-26.
- Looper VMs take a 1 h kernel token by their GCE identity and reach the model through llmproxy; the static looper-model-token goes (#283; tacplus-dev/kernel#80; tacplus-dev/roadmap:decisions/offcluster-tokens-2026-11-28.md; Jody 2026-11-28)
- Scan each commit's content once: main reuses its merge request's security result, the nightly always scans (#309; tacplus-dev/cloud#134). Jody, 2026-11-30: "yes to both" (the hub's run-count cuts).
- Retire the managers first and alone, then the merge train and the GitLab land builds (#273; step 6 of tacplus-dev/roadmap decisions/agentic-dev-flow-2026-11-25.md). Jody, 2026-11-30: "yes to both" (the hub's run-count cuts; the merger is verified live).
- looper-vm fetches crates through LOOPER_CRATES_MIRROR, the crates.io proxy, falling back to crates.io (#310; tacplus-dev/cloud#136). Jody, 2026-11-30: "We use Google's native stuff for everything except for Rust. And for Rust, we just run our own."
- Release cycle: parallel work, Blocked-by only for 'cannot be written without', security blocks only a change's own findings until the release ([#342](https://github.com/tacplus-dev/looper/issues/342)). Jody, 2026-12-01 (roadmap decisions/release-cycle-2026-12-01.md).
- Relock tacplus main pins automatically: one mechanical commit per repository, no issue; a red relock reported against tacplus with its commit range ([#344](https://github.com/tacplus-dev/looper/issues/344)). Part of tacplus-dev/tacplus#1154 (the release cycle: pin a main build and relock automatically; Jody, 2026-12-01); hub, 2026-12-01.
- Inherited (looper#264): looper-vm hub: the hub's entrypoint in the looper image, for the project machine (tacplus-dev/cloud#157) (#376), the other half of tacplus-dev/cloud#157, which a ROADMAP.md links and Jody approved; its approval came with it. The looper, 2026-12-02.

## Later
- A protected release line with review, instead of pushing to main (README)
- Doppelganger decides resource requests (more loopers, new repositories) instead of fixed rules (README)
- A project looper that works from roadmap epics and files issues to repo loopers (tacplus-dev/roadmap:items/looper-hierarchy.md)

## Not doing
- The per-repository identity pilot (#28): superseded by the GitHub App cutover (#83), and its code is removed (#111). (Jody, 2026-11-06.)
- Cloning or building on the Mac: all looper work runs as GitLab pipeline jobs (Jody, 2026-10-26, README)
- Porting anything else from SeaBeam: since 2026-10-27 only stratum still comes over; every other unmapped source is retired, never ported or reported (#5, #6)
