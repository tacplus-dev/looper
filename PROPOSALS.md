# Proposals: looper

Written by loopers. Each proposal: what, why, links. Jody promotes accepted ones into ROADMAP.md (via an agent);
the looper then marks it `promoted` or `declined` here with the date.

## Open
- **A `Depends-on:` the looper reads, not only writes** (2026-12-01, #342; tacplus-dev/roadmap
  decisions/release-cycle-2026-12-01.md): #342 makes another component's open problem a `Depends-on:` note that holds
  nothing, and takes a `Blocked-by:` of a backport, a release or tag, a relock, a floor move or another repository's
  security fix as one (`never_block`, by the forge's base branch, title and `security` label). The title rules are a
  floor under the prompt's rule 9, not a classifier: an issue titled otherwise still holds. Next: (1) the recap
  counts the notes beside the blocks per repository, so the hub's daily flow report sees which components others
  wait on; (2) the kicker's looper#276 path (a `Blocked-by:` pull request closed without merging makes its issue
  `needs-decision`) is reconsidered under rule 3: a closed-unmerged pull request is never a block, so its line could be
  taken out and the issue started, with a comment, rather than held for a member; (3) once the hub has stripped the
  old lines, a weekly sweep lists any new `Blocked-by:` that `never_block` would have taken, to tighten its rules;
  (4) the children parked `needs-decision` before #342's inheritance rule (tacplus#1061, kernel#93, stratum#62,
  tenantecho#19, coop#25, cloud#148) stay parked until someone removes the label: the looper could take it off
  a looper-filed child whose parent is approved, once, so the next run inherits.
  Why: the decision's "Done when" is no new block of those kinds for a day; these keep it so without a person.
- **The project looper's models kept off the machine's identity** (2026-12-02, #373; tacplus-dev/cloud#157):
  `looper-vm project` keeps the merger's token from its models (root's alone, its pushes behind a build), but any
  process on the project machine can ask the metadata server for the VM account's token and sign with the merger's
  KMS key itself. The decision lifts that rule for this machine on purpose, until the gate returns. Next: block
  169.254.169.254 for the `looper-project` and `looper-project-child` uids (an nftables rule on their uid, in the
  machine's cloud-init), and the dedicated identity when the gate returns for the release. Why: it makes "only the
  parent commits, and only what it built" a property of the machine, not only of the users.
- **The project looper's children through the Agent tool, separated too** (2026-12-02, #373): a child started with
  `looper-vm project child` is its own user, but the parent model can also start sub-agents with its own Task/Agent
  tool, which run as the parent and could reach its land. The goal file says children come through `project child`.
  Next: if the parent's logs show sub-agents changing code, take Task and Agent out of the parent's allowed tools.
  Why: "children propose, the parent commits" should not rest on the prompt.
- **A change to `ci/build.gitlab-ci.yml` files its copy's bump in cloud** (2026-12-02, #363; tacplus-dev/cloud#151):
  tacplus-dev/build runs cloud's copy of the file at `build_ci_commit` (cloud's `stacks/gitlab/main.tf`,
  `ci/build-ci.sh`). Nothing here notices when that copy falls behind `ci/`. #293's retired-line skip was in `ci/`'s
  image from #334 (`3056112`, 2026-12-01), but the copy stayed at `3515cbe`. The branch release went on building
  operator's retired `release/0.1`, red three more times (operator#72), until #363 traced it to the copy. Next: a
  land that changes `ci/build.gitlab-ci.yml` opens (or updates) the cloud issue to move `build_ci_commit` to its
  commit, as `looper:hub-copy` does for `ci/tacplus-dev.gitlab-ci.yml` (`HUB_COPIES`). Or the recap compares the
  copy's `default.image` with `ci/`'s, as it already compares `:main`'s digest with the pin. Why: every fix that
  lives in the build's image or its CI file is dead until the copy moves, and the issue it fixes is closed as done
  meanwhile.
- **`--land` refuses a fix to text that main-green does not have yet** (2026-12-01, #319; looper#250): #336 removes
  #334's duplicated PROPOSALS lines, which are on main (3056112) but not on main-green (d80c9ff, its rolling check
  pending since 15:29Z). `--land` rebased the fix onto main-green, where the lines are absent, and turned it into an
  addition of them: built green, conflicting with main, sent back twice. Next: `--land` checks that main-green
  contains the merge-base of the branch with main, and if not exits 3 naming the main commits the change needs,
  instead of building and pushing a change it has rewritten. Why: two of the merger's send-backs and two builds
  were spent on a rebase that could not be right.
- **Go and Maven in a gate's `docker build` and past the token's hour, through the ci caches too** (2026-12-01, #340;
  tacplus-dev/cloud#134): #340 gives a VM's local builds `GOPROXY`, a netrc and a Maven settings.xml for the ci
  project's Artifact Registry caches, with package-reader's hour-long token. A `go` or `mvn` inside a gate's `docker
  build` (the build's own dockerd) sees none of it and still crosses the NAT; the gates could pass them as build
  secrets (`--secret id=netrc`, `id=maven-settings`) the Dockerfiles mount when present. A Maven build longer than the
  hour gets 401s from the mirror (Go falls through `|` to proxy.golang.org): a token minted per gate, or a refresh by
  `looper-vm` into the same file every 45 minutes, would close it. Also: #307's `mirror_login` and #340's `packages`
  each fetch the VM's metadata token; one helper for both once #307 is on main-green. Why: the NAT is the bill's
  largest line (cloud#134).
- **A down check posts its state on main, and the recap reads the orchestrator's lines** (2026-12-01, #331;
  tacplus-dev/roadmap suggestions/2026-12-01-tacplus-s-rolling-check-has-not-run-since-2026-11-29-...): #331 makes
  `looper-check needed`'s line say when the check is down (no state since main-green over one gate's age) or lost
  (pending over `LOOPER_CHECK_LOST`), and the gate's held line say "down, not slow". But both lines reach only the
  orchestrator's Cloud Logging and the merger's log, which no looper and no recap reads. Next: when `needed` says down
  and the start fails, the kick posts `looper/rolling-check` error `check down: <its line>` on main's head (the
  merger's token reads statuses only today: the check's App, or a statuses write for tacplus-merger, is Jody's
  setting). And the merger machine publishes its kick lines as the looper VMs publish run records, so `looper-recap`'s
  `check-lag/<repo>` names the cause. Why: tacplus's check was down two days, seen only by a diagnose job
  (tacplus-dev/cloud#143 is the start itself).
- **A Dockerfile's cargo through the crates.io proxy too** (2026-12-01, #310; tacplus-dev/cloud#136): #310 points a
  VM's local builds at `LOOPER_CRATES_MIRROR` through a `.cargo/config.toml` above the checkout, which a cargo run
  inside a gate's `docker build` (the build's own dockerd: tacplus's image gates) neither sees nor is probed for, so
  its crates still cross the NAT. The gates could pass the replacement as a build secret (`--secret
  id=cargo-config`) that the Dockerfiles mount at `$CARGO_HOME/config.toml` when present; it needs the probe's result
  passed to the gates (an environment variable `looper-vm build` sets on a 200) and each Dockerfile's `RUN cargo`
  changed. Also: a proxy that dies mid-build fails that build (Cargo has no fallback); a retry of the gates once
  without the replacement, on a failure whose log names the proxy's host, would close it.
- **A runner for publish: no branch release can publish until one takes it** (2026-12-01, #319): with
  `BUILD_BUILDER_IMAGE` empty, `publish-<repo>` runs on `BUILD_DOCKER_TAGS`, `arm64, build-docker`, the VM build
  pool's tag alone (cloud#70), and that pool's runner (58928680) was paused by 2026-11-26 and removed with the pool by
  tacplus-dev/cloud#113; none of tacplus-dev/cluster's in-cluster runners holds the tag. So every branch release's
  publish since #252 has pended until GitLab dropped it, and every release was red with `the build failed` (eventbus,
  kernel, llmproxy, operator, stratum, gateway, and tacplus's lines too: their publish, which #302 makes pass with no
  Dockerfile, never starts either). It was inferred, not read: no looper has a token for tacplus-dev/build. #319's
  status says so once `ci/` pins a looper image with it (`release: publish left no verdict: … no runner takes
  arm64, build-docker …`). #172 (2026-12-01) is the fix: `BUILD_BUILDER_IMAGE` is tacplus's build image 20261201-8e908bc by
  digest (tacplus#830's Images run 46617104304), so publish runs with rootless BuildKit on the `build` runner, which
  `build.yaml` already allows, and no job names `build-docker`. `ci/` pins main-57daf1e (2026-12-01, #319), which
  has #319; what is left is the hub's copy of `ci/build.gitlab-ci.yml` into the build project.
- **The branch releases' context/ live** (2026-11-30, #297; 2026-12-01, #315, #319): `ci/` pins main-57daf1e
  (`sha256:09c6dc06…`), which has #287's gates keeping `context/` and publish laying it over the checkout, and #302's
  release of a repository with no root Dockerfile with no image; it takes the hub's copy of `ci/build.gitlab-ci.yml`
  into gitlab.com/tacplus-dev/build (no looper has a token for it), then a release of eventbus release/0.1
  (`server/target/event-bus.jar`, eventbus#42) past publish, kernel#84, llmproxy#85, stratum#56 and gateway#75
  re-released, and tacplus release/2.6 (d295f75) and release/2.7 (b7aa5a77) re-released: `released: tacplus:<version>,
  no image (no Dockerfile)` (tacplus#1049), once publish has a runner (*A runner for publish*), and #319's named
  verdicts. A check in the plan that `default.image`'s looper-build is
  at least the one a release needs (a version the image reports) would make a stale copy fail by name, not as
  `the build failed`.
- **A merge request that changes the `Dockerfile` builds and scans the image before it merges** (2026-12-01, #270):
  #337 moved the base to build:2.7 with its full gates green, but no gate builds the image, so its `looper-scan image`
  step first ran in image.yml on main (run 46726366278). It failed on the new base's buildkitd and buildctl (otel
  v1.46.0, GO-2026-6974/6975, tacplus-dev/tacplus#1109), which left main red until a second merge request fixed it.
  Next: when the diff touches `/Dockerfile`, `--build` and `--land` also build the image (linux/arm64, the scan step
  included) on the VM's builder, or the merger waits for image.yml on the merge request's head. Why: a base bump
  is the change most likely to bring new findings in, and today those findings first show up on main.
- **A release line's merges checked as main's are** (2026-12-01, #317): the merger merges a pull request into
  `release/X.Y` on its own checks, up to date with the line, so what merges is what its checks built; the line's
  head is checked only by the nightly `ci.yml` the recap dispatches (#275). A rolling check per supported line
  (`looper-check` with `--branch release/X.Y`, a `release-green-X.Y` ref, the same bisect and revert) would bound a
  red line to its merges as main's is, and the branch release (#252) build that ref. Needs a decision: the check
  machines' cost for 8 tacplus lines, and whether a red line freezes its merges.
- **The patch cut when a line takes a merge** (2026-12-01, #317): the merger merges backports, but the line's patch
  tag is still the hub's (the recap's `unreleased/` items, #275). A line whose head is green past its newest tag for a
  day could be tagged by the merger's identity (the release workflow does the rest), so a fix reaches users without
  the hub.
- **A run's git identity and refs set up by the VM, not by the run** (2026-11-27, #274): on looper-vm-tacplus-dev-9zc5
  the run user had no git identity (its `~/.gitconfig` without `user.name`, no `GIT_AUTHOR_*` in its environment), so
  `--checkpoint` and `--land` failed until the run set one in its worktree's config; and the clone's `.git/refs/looper`
  was root's, so the checkpoint's `update_ref` of `refs/looper/looper/looper-274` failed (harmless so far). On
  looper-vm-tacplus-dev-3sr1 and the VM of the run after, both were right. `looper-vm` could set the run user's
  identity and chown the clone's refs when it creates the user (#68), and a run could fail at its start, naming
  what is missing, rather than at its first checkpoint. On looper-vm-tacplus-dev-8pc0 (#275, 2026-11-27) both again,
  and worse: loose-object directories of the clone (`.git/objects/10`, `5d`, `65`, `74`) were made by root during
  the run (23:15 and 23:30, after it started at 23:09: something root runs in the clone, the looper's own checkpoint
  or fetch by its timestamps), so `git add` failed with "insufficient permission"; the run renamed them aside and
  copied their objects into directories of its own. Whatever root runs in a run's clone should run as the run's user.
- **An exception that accepts nothing told** (2026-11-27, #271): `security-exceptions.yaml` still accepted
  GO-2026-6278 and GO-2026-6974 in the image's gh two days after 541f9ee built gh with both fixes, and only a
  nightly scan's hand check noticed. The policy reads exceptions in two places, a tree run and the image build's
  `looper-scan image`, each against the exceptions in this repository. Where an entry has a `where`, the run that
  reads that path (here the image's) could list it under the summary's warnings when it matched no finding there:
  "exception GO-2026-6974 (usr/local/bin/gh) accepted nothing: drop it". This is how the summary already warns about an entry
  with no `where`. A stale entry would then be dropped before it could silently accept a regression, as the baseline's
  stale entries would be (the 2026-11-13 proposal above).
- **The looper VMs roll onto main's image by themselves** (2026-11-27, #268; tacplus-dev/cloud#122): a VM runs the
  looper image cloud's `looper_vms` pins by digest, moved by hand, so a fix to `looper-vm` reaches no VM until someone
  bumps it and applies the ci stack: #267's dockerd sidecar merged at 07:15Z and tacplus#947's images build at 07:42Z
  still ran the image of main-7c1dc4d. The image workflow could, after it attests a main image, open a pin change on
  cloud (as `image-failed` opens a bug), or the VM's `looper-vm.sh` could read the newest attested `main-<sha7>` digest
  at each boot (verified with `gh attestation verify`, the merge-train's rule of #115) instead of a pinned one; either
  way a land reaches the VMs in about an image build. Needs a decision: a pin review per roll versus none.
- **What still names jody1-328023** (2026-11-27, #265; tacplus-dev/cloud#15, Jody wants the project deleted once
  nothing uses it): since #265 `looper-build` has no default registry, so a tag's release publishes only where the
  build project's `BUILD_REGISTRY` says (tacplus-dev/tacplus#223's to set, with `GCP_WIF_PROVIDER`). `runner-image`
  still defaults `RUNNER_IMAGE_PROJECT` to jody1-328023 (and its test pins it), and README's Infrastructure and
  runner sections describe jody1-328023's interim runners (#43, closed when those VMs are gone). Retiring
  `runner-image` with #43, and cutting those sections to a line of history, would leave the repository naming the
  project nowhere.
- **Branch releases published to tacplus-ci's release registry** (2026-11-26, #265; tacplus-dev/cloud#115, design B
  approved there): a branch release publishes to `us-docker.pkg.dev/jody1-328023/tacplus`, which grants
  fleet-seatrials#82's `seatrials-deploy@tacplus-dev` nothing and is being emptied (cloud#15). `publish_jobs` would write
  a branch release's publish with the release provider's literal `aud`, `BUILD_REGISTRY` from `BUILD_RELEASE_REGISTRY`,
  and `GCP_RELEASE_WIF_PROVIDER`/`GCP_RELEASE_PUBLISH_SA` under those names (a project variable beats a job's yaml
  variable of the same name); `registry_login` picks the pair by kind, and the plan refuses a branch release that has
  none. The three values sit in `ci/build.gitlab-ci.yml` from cloud's `releases` output. Tag releases stay unchanged
  (every `tacplus.lock` pins that path). The record's `image` moves once, with no format change. Waits on Jody: file or
  project variables, refuse or fall back, the order with #261's re-pin, and whether tags move later.
- **The rolling check goes live** (2026-11-26, #249): `looper-vm check` is in the image; cloud#111's machines run it
  once `reserved_vms` pins an image digest that has it, signing as `tacplus-manager` (the machines' accounts that key's
  signers too, cloud#111; the app given Commit statuses and Pull requests read and write) until Jody makes
  `tacplus-check` (its permissions: README, Only the manager writes main, step 1; its ids `LOOPER_CHECK_APP_ID` and
  `LOOPER_CHECK_INSTALLATION_ID`, a setting). The machine runs only while there is something to check: the
  orchestrator, the merger's always-on machine, starts it on a `looper-check needed` (cloud's side), and it sizes
  itself to 0 when `looper-vm check` exits 0. The order matters: the check first, green once on each repository (so `main-green`
  exists), then the merger (#251), whose gate (`looper-check gate`) reads the state of `LOOPER_CHECK_LOGIN`
  (`tacplus-check[bot]`, #295); the merge train's manager retired the same day. Before `main-green` exists a red main files a
  fix main issue the merger cannot merge (it holds everything with no `main-green`): the first fix lands by the
  manager, as today.
- **The check's machines right-sized from a measured run** (2026-11-26, #249): cloud#111 asked for the CPU, memory and
  disk peaks of a full gate run. The check's logs hold each build's time but not its peaks; `looper-vm build` noting the
  container's peak (docker stats, or its cgroup's `memory.peak`) in the log would give them.
- **The check's groups, per repository** (2026-11-26, #249): `LOOPER_CHECK_GROUPS` (default `full`) is the machine's
  setting. Once tacplus's gates are sharded into sets (tacplus#976, #977), naming them there lets the check run them
  side by side and bisect and verify a revert on the failed group alone (D3), not the whole of `full`. A `check:` list in
  `gates.yaml` would put it in the repository instead.
- **Tune the bound from the data** (2026-11-26, #249): the check's gate closes at 4 unchecked merges or one gate's age
  (`LOOPER_CHECK_MAX_UNCHECKED`, `LOOPER_CHECK_MAX_AGE`). The check's log, its flakes record (`NAME.flakes`) and the
  merger's held answers (its `gate.log`, the pass's lines) belong in the nightly recap, to set both from measurement.
- **A train's land is bisected commit by commit** (2026-11-26, #249): the check bisects main's first-parent commits.
  Under the merger (#251) one merge request is one merge commit; a land of the merge train is its commits
  fast-forwarded, so the culprit and its revert are one commit of a land, not the land. The merger keeping one merge
  commit per merge request is what makes "revert only an isolated merge" whole.
- **An outside red masks a real one** (2026-11-26, #249): while a group is red on `main-green` too (no change caused
  it), a merge that breaks the same group is not told apart and `main-green` moves on. Re-checking the issue's group
  on each new head once the outside cause is fixed, or a baseline of the red tests (not only the group), would find it.
- **The check's logs pruned** (2026-11-26, #249): each build's log stays in `LOOPER_CHECK_DIR/logs`; nothing removes
  them.
- **The VM tags and the split manager with no job left** (2026-11-26, #73): `looper-dispatch plan` still puts a
  repository without build jobs on the VM runners' tags (`arm64, autoscale`) and splits its manager into a verdict and
  a merge job (#90). Since #73 an unpinned repository's report and land stop at once, so only a pinned one without the
  trigger (an instance with no `BUILD_TRIGGER_TOKEN`) still runs there, and tacplus-dev/cloud#113 removes the pools
  those tags name. Planning every looper job on the control runner and dropping `where_it_runs`' VM branch (and the
  split, once no land's gates run in a manager's job) would leave no job waiting for a runner that is gone.
- **A forge with no build path** (2026-11-26, #73; the hub's decision (b)): build jobs are GitHub's only
  (`build_jobs` needs `LOOPER_FORGE=github`), so a SeaBeam (`LOOPER_FORGE=gitlab`) report's model now has no
  container runtime and no build, and its land's gates run in its manager's job, with no `tacplus` there either. A
  GitLab-forge build trigger (tacplus-dev/build reading a GitLab project) is what SeaBeam needs before it unparks.
- **A new repository's pin** (2026-11-26, #73): the hub's rule is that a repository gets its pin when it is made,
  but fleetbox was made on 2026-11-22 with none (fleetbox#9 pins it; its looper held it `needs-decision` as a
  feature no ROADMAP.md links, though it is #73's other half: #263). The nightly scan could file a pin issue, as it
  files a failing ruleset (#233), for any repository with an approved issue and no `build.lock` or `tacplus.lock` on
  main, so the report that would stop on it is never the first to say so.
- **`gates.yaml`'s `memory:` sizes nothing** (2026-11-26, #73): it sized a report's containers through
  `looper-docker` (#74); the map still reads it, and tacplus's and others' maps still set it. A build job could size
  its gates job by it (today `BUILD_GATES_REQUESTS_<repo>`, #202), or the key could go.
- **`tests/looper-docker.test.sh` out of image.yml** (2026-11-26, #73): `.github/workflows/image.yml`'s Test step
  still runs it, and #73 carried no `looper:workflows`, so its land could not change that step. The file stays, now
  a test that looper-docker and its broker stay retired, so the step passes and main's image still publishes. A
  land on an issue with `looper:workflows` could drop it from the step (or run gates.yaml's full there, #58's entry)
  and fold its checks into `tests/repo-looper.test.sh`.
- **What the record's `tacplus` line is checked for, and the builder stage** (2026-11-26, #262; fleet-seatrials#82,
  D4): a release's record names the commit of its pin's tacplus release and the build image (`tacplus <commit>
  <image>`), but services pin released tacplus while `release-tacplus/main/record` is main-green's, so D4's check
  cannot be equality (ancestry, or the same minor line, is fleet-seatrials#82's to choose; the line could carry the
  version too, so a line check needs no GitHub read). And the line names what the gates and generation ran in, not a
  release Dockerfile's builder stage, a pin of its own: a release could be red when the two differ.
- **A red release filed at once, not at the next scan** (2026-11-26, #252): a branch release's red record is filed
  as a bug by the nightly scan, as the build holds no credential that writes an issue; a red build-now trigger or
  release-branch build waits up to a day for its issue. The kicker (`looper-dispatch`, every 3 minutes, with the
  app's token) could read the build project's `release-*` red records and file them as the scan does.
- **The release's ancestry read through GitHub's compare** (2026-11-26, #252): `release-report` fetches both
  commits' histories (`--filter=tree:0`, commits alone) to tell whether the recorded release is older. On tacplus
  that is its whole commit graph each release. `GET /repos/{r}/compare/{old}...{new}`'s `status` (`ahead`,
  `identical`) answers it in one call with the same read-only token.
- **tacplus's build images from main-green** (2026-11-26, #252): tacplus's `images.yml` builds main's base and build
  images (`:latest`) from main as it is when it runs, weekly and on a push. Those are CI images, not a deployment,
  but "publish exactly the checked commit" would build them from `main-green` too once looper#249 makes it.
- **`dependencies:` on a skipped job, read on GitLab** (2026-11-26, #252): `release-report` runs in `.post`
  (`when: always`) with `dependencies: ["sbom-<repo>"]`, so it gets the image only when the SBOM job ran. The tests
  read the pipeline as written; the first red release on tacplus-dev/build shows GitLab running it with that job
  skipped (GitLab refuses a dependency only for expired or erased artifacts; if it refuses this too, the image could
  come from the SBOM job's package instead).
- **Gate map misses from the rolling check, with the repository's audit** (2026-11-26, #253): `looper-gatemiss`
  files a miss from the nightly's full check today (its record's `green` and `reds`; the culprit only when a single
  land is in the red's range). The rolling check (#249, `looper-check`) has the rerun and the bisect the nightly
  lacks: on a red whose culprit its bisect names, it could write the same record (`result fail`, `checked`, `green`
  its main-green, `reds 2` after its rerun, `culprit`, `gate` its red group) and run `looper-gatemiss file`, so a
  red with several lands still finds its miss. It is also where repository code runs: it could run
  `just gate-audit <before> <after>` of the culprit (tacplus's, when the justfile has the recipe) in the build and
  put its output beside the record as `audit`, which the issue quotes; the nightly scan never runs it (its job holds
  the looper's token). And a land is the manager's verdict comment today (its `looper-land` marker): once the merger
  (#251) merges by merge commits, its merges need the same record (a marker on the merge request's issue, or the
  set and why read from the merge commit) for `looper-gatemiss` to count them as lands.
- **A local build bounded, and stopped with its run** (2026-11-26, #248): `looper-vm build` has no time limit, and
  the report's looper starts it detached from its build server, so a build outlives the run that asked for it (a run
  stopped at its time limit, its build cap, or its verdict's wait). With build slots, such a build holds one of the
  VM's `LOOPER_VM_BUILDS` slots until it ends, and a hung one holds it for good: every other report's builds wait
  behind it. `looper-vm build` could run its container under the build's wait (`builds/<id>.wait`, plus a margin)
  and the build server could stop its builds' trees when it is stopped (`docker rm -f` of the container by its
  label).
- **Build slots sized from measurement** (2026-11-26, #248): `LOOPER_VM_BUILDS` defaults to a quarter of the VM's
  CPUs (2 on tacplus's c4a-standard-8), a guess; the decision (point 2) sizes capacity from measurement. The
  parent's per-pass line (`builds: R running, W waiting (the longest for Ns), of S slots`) is that measurement: a
  week of it on tacplus's VM, beside each build's time, says whether 2 or 3 slots finish more builds an hour.
- **The merger live, with the rolling check** (2026-11-26, #251): `looper-merger` asks #249's `looper-check gate`
  before each clean merge and `looper-vm merger --org tacplus-dev` is its machine's process (tacplus-dev/cloud#111),
  so nothing merges until `looper-check` is in the image and `main-green` exists. What is left is outside this
  repository: cloud#111 pins a looper image digest with both `looper-vm merger` and `looper-check` (after #249 lands)
  and lets the merger's account sign with the manager's key until `tacplus-merger` exists (the hub's proposal there;
  or sets `LOOPER_MERGER_KEY`/`LOOPER_MERGER_APP_ID` to the merger's own); and the merge train's manager retires for
  a repository the day its merger goes live (the decision's migration, steps 3 and 4 together), else both merge.
- **The merger's own App** (2026-11-26, #251): once Jody makes `tacplus-merger` (README, The merger: its
  permissions, installed org-wide, a bypass actor of main's ruleset), three settings change: `looper-vm`'s defaults
  `LOOPER_MERGER_KEY=tacplus-merger` and `LOOPER_MERGER_APP_ID`, and `looper-ruleset apply` with
  `LOOPER_MERGER_APP_ID`. Its token asks for pull requests write since #314 (a send-back's comment on a merge request
  needs it; a private repository's merge requests need it read), and is minted without it from an App that lacks it,
  as the manager's does. (`LOOPER_CHECK_LOGIN` is
  `tacplus-check[bot]` already, the check machines' App since 2026-11-29: #295.)
- **The shadow compile's verdict** (2026-11-26, #251; decision D1): `LOOPER_MERGER_SHADOW`'s measurements
  (`shadow.tsv`: exit and seconds per merge commit) are to be read beside the rolling check's verdict on the same
  commits: how often a red compile foretold a red check, and what it cost. Requiring it is Jody's decision on those
  numbers; the command that asks a project's VM for the compile of a commit is still to write (looper-vm build on a
  `compile` gate set of the map, say).
- **The merge request's status build off the build project** (2026-11-26, #250): the status a merge trusts is
  today a build of tacplus-dev/build, which the kicker starts for each open merge request. The design retires the
  GitLab land builds (step 6) and gives the rolling check its own reserved machine (#249): that machine, or another
  that runs no report, could build the merge requests' heads too and set the status with its own identity, so the
  build project is no longer in the merge path.
- **A merge request's status left pending** (2026-11-26, #250): the kicker starts no build while a head has a
  status of its key, and one whose pipeline ended with no verdict (a runner lost, GitLab's refusal of its child)
  stays `pending` on GitHub. It could build again when that pipeline has ended (repo-looper's `build_ended`,
  looper#198), as a report's reuse of a build does.
- **A merge request's red status back to its issue** (2026-11-26, #250): a red `tacplus-dev/build` on an open merge
  request is sent back by nothing: the merger (#251) sends back conflicts alone and waits on any head not green, so
  the issue stays `looper:merge-request`. The kicker, which reads the status each pass, could close the merge
  request with the failure (the send-back the issue's next run reads), or the merger send a red back as a conflict.
- **A claim for every report** (2026-11-26, #250): one run per issue is a forge claim on a looper VM and for a VM
  project's fallback report here (`LOOPER_CLAIM=1`); the in-cluster reports keep their GitLab job checks
  (`busy`, `orphaned`). Claims everywhere would make "One project, one place" below moot and let a report on any
  host take a lapsed run's issue at once.
- **A closed merge-request issue's HISTORY.md line** (2026-11-26, #250): it is still queued on the issue's branch for
  the manager (`queue_history`), which adds it. When the managers are retired (the design's step 6) the merger, or
  the issue's closing run through its own merge request, needs to add it.
- **The merge request's context a credential, not a convention** (2026-11-29, #285): a merge request's build now sets
  `looper/gates` (the build project's `context` input, the kicker's alone), and the build project refuses it with
  `report`, a release, a nightly or a verify run; but the trigger is `BUILD_TRIGGER_TOKEN`, which the in-cluster
  report and manager jobs hold too (no model does), so what keeps their builds off `looper/gates` is that
  `repo-looper` never asks (tests/repo-looper.test.sh holds it), not a credential. A trigger token of the kicker's
  own, the plan accepting `context` only from it (GitLab tells a pipeline's trigger by `CI_PIPELINE_TRIGGERED` alone,
  not which token), or the plan checking the commit is the head of an open `looper/mr-*` pull request into main on
  that merge base (the reader app reads pulls), would make it one; so would the reserved machine of "The merge
  request's status build off the build project" above.
- **The merge request's context live** (2026-11-29, #285): it takes the hub's copy of `ci/build.gitlab-ci.yml` (the
  `context` input) and, in both CI files, a pin of a looper image built from #285's merge: `ci/build.gitlab-ci.yml`'s
  `default.image` (looper-build's `BUILD_CONTEXT`; an older one sets `tacplus-dev/build` all the same) and
  `ci/tacplus-dev.gitlab-ci.yml`'s `looper-kick` (the kicker passing it; an older one builds with no context, which
  the merger does not read). Then `LOOPER_VM_MR` on again. A pull request into a release branch (deploymentproxy#42,
  a backport) is no looper VM's merge request: the kicker starts it no build and the merger takes none (base main
  alone); a backport still needs its own status path.
- **looper-vm's end-to-end run on tacplus** (2026-11-24, #238): the parent, its SIGTERM stop, the resume from the
  forge, the shared cache and the local build are tested here with stubs (no container runtime in a report or a
  build job). The issue's last criterion, a local run with a container runtime building a tacplus issue end to end,
  needs looper#239's image (`looper-vm --self-test` in it) on cloud#108's VM, or any host with Docker: run
  `looper-vm --repo tacplus` there with tacplus's credentials and a ready issue, and record the time to its first
  verdict beside an in-cluster report's.
- **A local build's dockerd, checked on the VM** (2026-11-27, #267): each local build's gates get a dockerd of their
  own (a privileged `docker:dind` sidecar, its socket and data root under the build's directory), tested here with
  a stub docker only. Unchecked until tacplus#947's `images` land runs on `looper-vm-tacplus`: that dockerd starts
  on Container-Optimized OS (AppArmor on the host, its data root overlay2 on the cache disk) and its containers take
  `--security-opt apparmor=unconfined`. `looper-vm --self-test` could start one and say so. The socket's path is
  under `LOOPER_CACHE` (`/cache` on the VM): a cache path past about 60 characters puts it over a unix socket's 108.
  Every build now pays the sidecar's start (seconds); a gate map key saying which sets need one would spare the rest.
- **One project, one place: a VM and the in-cluster reports never both** (2026-11-24, #238): on a VM, a report takes
  an approved issue labelled `looper:in-progress` as one a stopped VM left. That holds once looper#241 starts no
  in-cluster report for a project with a VM; while both run (the pilot "beside the current in-cluster looper"), a
  VM would resume an issue an in-cluster report holds. The VM could read the looper project's GitLab jobs (as
  `orphaned` does in a job) when it holds a token for them, or #241 could stop the in-cluster reports first.
- **The cache's run records pruned** (2026-11-24, #238): each report's run directory (`work/NAME/runs`) and its
  build logs stay on the cache disk; nothing removes them. A pass of the parent (a child, never the loop) could drop
  those older than a week, as the cache is only a cache.
- **A local build's read-only GitHub token** (2026-11-24, #238): a build job's gates get the tacplus-reader app's
  read-only token (private Go modules of the org, a tacplus `depends` on tacplus-dev/registry); `looper-vm build`
  passes none, so a build that needs a private dependency fails locally while its build job passes. The VM's service
  account could mint the same read-only token for each build container.
- **Maven's local repository shared** (2026-11-24, #238): it does not lock across processes by default, so each local
  build has its own (the decision's per-child directory). Maven 3.9's named locks (`aether.syncContext.named.factory`)
  would make one shared `~/.m2/repository` safe.
- **A killed security job's "no report" summary** (2026-11-24, #237): `security-report` is folded into the security
  job (`looper-build scan`), so a security job killed, OOM-killed or past its 3h timeout no longer publishes the "no
  report" summary looper#210 added (a scanner that crashes inside the job still does). An `after_script` running
  `looper-scan report` would bring it back for a kill and a timeout, at no extra job.
- **A release's verdict from its child pipeline** (2026-11-24, #237): with `BUILD_CHILD_VERDICT` an ordinary build is
  4 jobs, but a release keeps `report-pass` and `report-fail` in the parent (its pass waits for publish and the SBOM).
  The SBOM job setting the release's pass, and its failure the publish's, would drop both; releases are rare, so
  it was left.
- **The kicker's view of GitLab's job activity limit** (2026-11-24, #237): repo-looper starts no build within 50 jobs
  of the limit (`LOOPER_BUILD_JOB_ROOM`), but the limit counts every job of the alive pipelines, bridges and finished
  jobs too, which the active-jobs scopes miss; the margin covers them today. A count of the alive pipelines' jobs (per
  pipeline, or GraphQL's `jobs { count }`) would be exact; and the nightly fan-out and the kicker's own pipelines in
  other projects do not count here.
- **A model's leftover processes stopped before the looper reads its files** (2026-11-24, #227): after a scan's
  model, the looper copies the files it takes out of the model's clone (`scan_take`, no symlink followed). A process
  the model left running as `looper-scan` could still change the clone while that copy runs. Stopping every process
  of the model's user once its run ends (it is the scan's alone) would close that window. The model-owned run
  directory's files are #232.
- **A held pre-land gate's build, cancelled or given its own branch** (2026-11-24, #231): the manager now holds a land
  whose pre-land gate is still queued (its `gates` job `waiting_for_resource` behind the report slots) for the next
  batch, at most once. Two loose ends. (1) When the next batch builds that gate again on a new main, the old build
  still holds its place in the report queue and runs to no purpose. Cancelling it (`GITLAB_TOKEN`, `POST
  /pipelines/:id/cancel`) would give its slot back. (2) The held record sits on `looper/pre-land-<repo>-<issue>`,
  the branch the report's own `--land` pre-land gate pushes to and deletes. A report landing again while its land is
  held drops the record, and the next batch builds the gate again. A branch of the manager's own
  (`looper/pre-land-held-…`) would keep the two apart.
- **The nightly maintenance after tacplus's Images, by schedule** (2026-11-23, #226): the scan follows whichever build
  of a line the registry has when it runs. The GitLab schedule that starts the nightly scan is not in this repository,
  and neither is tacplus-dev/tacplus#966's cron for the Images run. Check that the scan's schedule starts after the
  Images run has usually finished (with a margin), or have the Images run trigger the scan. Until then, a rebuild
  published after the scan waits a night.
- **A dated build's line in its tag or a label** (2026-11-23, #226): the line of a `build:<YYYYMMDD>-<commit>` pin
  comes from tacplus's compare API, one call per line for each commit until one holds it. A line in the tag
  (`build:2.6-<YYYYMMDD>-<commit>`) or an `org.opencontainers.image.version` label on the image (it has none today)
  would make it one registry read. That would be for tacplus-dev/tacplus#966 to add.
- **The model's CI tool fixes built before they are queued** (2026-11-23, #226): the scan's model cannot build, so its
  bump of a tool's pin is first verified by the land's batch build, and a red one goes back to the maintenance issue's
  report. A `--build` of the maintenance commit before it is queued (as a report's `--build` does) would keep a bad
  bump out of a batch.

- **CI tooling a repository names itself** (2026-11-23, #225): looper-scan's `tooling` scope is a fixed rule (a
  dependency under `bin/` or `ci/`, a base image of a Dockerfile under `ci/`). A build image's Dockerfile elsewhere
  (fleet-seatrials' `images/tacplus-build.Dockerfile`, its #56: Trivy's DS-0002 on it is a config finding, so shipped)
  or a tools module outside `ci/` is shipped. A `tooling:` list of path globs in a file the repository owns would cover
  them, a public contract for Jody to settle. Two more left as they were: the nightly scan still files a HIGH/CRITICAL
  tooling finding as a `bug` (the decision's item 3, a nightly job that bumps a tool pin or writes a 14-day exception,
  would take them instead: tacplus-dev/roadmap `decisions/security-gates-ship-only-2026-11-23.md`), and
  `looper-scan image` counts the looper image's base-image binaries as shipped (the image is published).
- **Text the model reads itself, past the rule** (2026-11-22, #219): `repo-looper --issue-text` and `--pr-text` wrap a
  run's later reads in its prompt's nonce blocks, but only the prompt's rules send the model there: its `gh` still
  reads an issue unwrapped. A `gh` first on the model's PATH (as its `pkill` and `docker` are, looper#61, #71) that
  answers `gh issue view` and `gh pr view` through them would hold for the common reads, not `gh api`. The nightly
  scan's prompts draw no nonce, so a scan's reads have the rule alone. And `REPO#N` of another repository is judged
  by the permission on the run's repository, not that one's (a writer there, not here, is data).
- **HISTORY.md lines in the batch's own push** (2026-11-22, #215): the train now adds a closed issue's HISTORY.md
  line queued in a batch once the batch is done, and rebases a green candidate onto a main moved by planning files
  alone, so a line no longer strands a build. The issue's "better" form, the lines committed on top of the green
  candidate and pushed with it (one push, main moved once), is left out: a batch with nothing green would still need
  them pushed on their own. Two more left as they were: a red batch's round (#205) builds each land on the main
  fetched before the batch's build, not again before the round; and the split verdict job (#90) stages on the main
  it started with, the manager job alone rebasing onto planning files (#114).
- **A land's build preempts report builds** (2026-11-21, #209): every build but a land's is now `report: true`, its
  slots held below `BUILD_POOL_NODES` (2), and its child jobs on `BUILD_REPORT_TAGS`; a land's build not started within
  `LOOPER_BUILD_START` waits on while other builds run. Preemption itself is the cluster's: a `build-report` runner
  entry with a low PriorityClass (tacplus-dev/cluster#42, a `feature`), then the hub sets `BUILD_REPORT_TAGS` to
  `arm64, build-report`. Until then a land's build waits up to a report build's run (~55 min for tacplus) when the
  free node is taken by another land's or a nightly's. Three things left out: `BUILD_POOL_NODES` is a fixed number the
  hub keeps in step with the spot pool (cloud's `max_nodes`, or the nodes it runs: a plan reading the pool's size
  would need a Kubernetes token in the build project); the manager cancelling report builds instead (its
  `GITLAB_TOKEN` reads the build project, it cannot cancel, and a cancelled report build is red to its model); and a
  verify run's `verify-<repo>` job (6h at most) holds no report slot, so it could fill a node at night beside the
  nightly. Also: a red round's builds (#205) now share the report slots, one at a time on two nodes, so a 24-land
  round takes far longer than at once; if that shows in the recap, the round could take a slot class of its own.
- **tacplus's security job sized in the cloud stack** (2026-11-21, #207): a build's `security-<repo>` now asks
  `BUILD_SCAN_REQUESTS_<repo>`, else `BUILD_SCAN_REQUESTS` (`2 8Gi 3500m 12Gi`), and runs its scanners as many at a
  time as it has CPUs. tacplus-dev/cloud's `stacks/gitlab` sets `BUILD_GATES_REQUESTS_tacplus` and its `ci/policy.sh`
  caps `BUILD_GATES_REQUESTS_*` at 3 CPU and 10Gi (cloud#87); `BUILD_SCAN_REQUESTS_tacplus = "3 10Gi 3500m 12Gi"` and
  the same cap on `BUILD_SCAN_*` are cloud's to add (not this repository's), once a tacplus land's `### Durations`
  shows whether 2 CPUs are enough for under 15 minutes.
- **The generated code's other scanners, incremental too** (2026-11-21, #207): a land's Semgrep now reads only the
  generated files its base's build read differently (`semgrep-generated.sha256`), because Semgrep CE reads each file
  on its own. gosec, clippy and Bandit read the generated code per module, not per file: a generated set whose files
  are all the same as the base's (its directory's hashes) could take the base's findings for it in the same way.
  Worth it if `### Durations` shows one of them on a tacplus land's critical path.
- **Semgrep's rules of the base's day** (2026-11-21, #207): the findings a land takes from its base for unchanged
  generated files were found with the rules the registry served the base's build (`p/default` is fetched each run),
  hours earlier at most; the nightly reads every file with the day's. If a rule change should reach a land at once,
  the read could record the rules' digest instead of the config name.
- **The issue's per-scanner table read one row off** (2026-11-21, #207, for the record): a security job's log line
  `[time] <tool>: <tree>` marks the tool's start, so the 29 minutes #207 gave gitleaks were Semgrep's (on the
  generated tree: 525 CPU-seconds for 2 of tacplus's ~21 proto sets, measured here), and gitleaks's were the 3m 23s
  given gosec. The summary's `### Durations` now gives each tool's own time.
- **The merge-train decision's red path, after #205** (2026-11-20, #205): tacplus-dev/roadmap
  `decisions/merge-train-2026-11-04.md` still describes a red batch as bisected; since #205 a red batch with build
  jobs is first judged in one round (each land built on its own, at once; reds sent back, the rest one batch), the
  bisection kept for a round that sends nothing back and for `LOOPER_RED_ROUND=0`. The record wants a line saying so,
  in roadmap (not this repository's to change).
- **The red round's gate set** (2026-11-20, #205): the accepted suggestion asked for each land's `pre-land` set in the
  round when `gates.yaml` names one; the round runs the set each land's own diff calls for instead, because the
  manager's pre-land gate (#196) already ran `pre-land` on every land on that same main before the batch was staged,
  so a `pre-land` round would be green for all and say nothing of the batch's red (then a second build of the same
  batch, then the bisection). If a cheaper round is wanted (tacplus's lands' own sets are full), the round could run
  `pre-land` only for the lands whose pre-land gate had no verdict.
- **The red round sized by the pool's room** (2026-11-20, #205): `LOOPER_RED_ROUND` (40) caps the lands a round builds
  at once, a fixed number. The suggestion's evidence read the pool's room from the recap (`capacity.pool_full`): the
  manager could read it at the round's start (the build project's pending pipelines) and bisect when the pool is full.
- **Report builds' slots, after the copy** (2026-11-19, #195): a report's `--build` now asks for `report: true`, and its
  gates job holds one of `BUILD_REPORT_SLOTS` (4) resource groups, so the lands' builds find a runner. It takes effect
  once the hub copies `ci/build.gitlab-ci.yml` into tacplus-dev/build: until then GitLab refuses the input and
  `repo-looper` starts the build again without it (one refused request a report build). After the copy that fallback
  can go. Two things to watch in the recap's queue times: a slot is the pipeline id mod 4, so two report builds can
  share a slot while another is free (a GitLab-side counter, or a group per runner, would spread them evenly); and a
  land that reuses its report's still-queued build (#134) waits in that slot. If either shows up, a land could start
  its own build instead of reusing a report build that hasn't started.
- **A report in a pinned repository asks for no full build** (2026-11-19, #195; Jody on #195, 04:01Z): a land build
  (42 lands) once waited 41 min behind 31 report builds, each a full build, while the pool runs about 4 at once. With
  every pinned land gated by the batch's one build and, since #196, by the pre-land gate on current main, a report's
  own full `--build` only tells its run early. A report's `--build` in a pinned repository could run its `pre-land`
  set alone (full only where the map names none), cutting build demand by about the batch size. It changes what a
  run's prompt (rule 4) and `--build` promise, so it wants Jody's yes and a ROADMAP.md entry. **Done** (#204): it
  gains nothing until a pinned repository's map names a `pre-land`, and none does yet: this repository's `gates.yaml`
  has none (its fast unit gate, which of its tests, is to choose), tacplus's waits on the entry below (#196). The
  build runner's concurrent from the spot pool's room, #204's other half, is tacplus-dev/cluster#41.
- **`--build --full`** (2026-11-20, #204): a pinned report's `--build` on full builds its `pre-land` set, so a run
  fixing a land the batch sent back for a gate outside that set cannot see the fix pass before it lands again: the
  next batch's build tells it. A `--full` flag (the full set, as before #204) would let it ask, at a full build's cost.
- **Trivy and gosec built on `golang.org/x/net` v0.62.0** (2026-11-20, #203): moving `build.lock` to d37ff98's image
  drops CVE-2026-78661 (HIGH, fixed in x/net 0.62.0) from gh, osv-scanner and syft. It stays in `usr/local/bin/trivy`
  (x/net v0.60.0) and `usr/local/bin/gosec` (v0.61.0), which the `Dockerfile` builds from source. #203 says
  govulncheck finds it unreachable in both. A `-require golang.org/x/net@v0.62.0` in the trivy build, and the same
  for gosec's (the way syft once had `SYFT_XNET_VERSION`, #142), would clear it from the image trivy scans. Seven
  more of #203's 134 advisories remain only in base-image packages that have no Debian fix yet: sqlite's
  CVE-2026-119373/119374/119379 and util-linux's CVE-2026-76642/78408/78409/78410.
- **looper-build's tests run with the stub scanners in the build gates too** (2026-11-18, #183): in the build image
  every scanner is installed, so `tests/looper-build.test.sh` runs the security tests with the real scanners
  (`REAL_SCAN=1`). The image workflow's GitHub runner has none, so there they run with the stubs. The stub branch
  of a test is first run on main, by the `image` workflow: #182's scoped exceptions passed their land's build and
  failed every `image` run after it (#183), and no image was published for a day. A gate that runs the same file
  with `REAL_SCAN=0` forced (an env override the test reads) would catch a stub-only failure before the land.
- **CodeQL's pod resized from the nightlies' peaks** (2026-11-18, #189): the security job that runs CodeQL now asks
  `2 12Gi 3500m 12Gi` (`BUILD_SCAN_CODEQL_REQUESTS`), the build runner's ceilings. That is three times the `--ram`
  that measurement showed each of eventbus's, stratum's, mailbox's and llmproxy's source trees needs. The generated
  trees the nightly also scans could not be measured outside a build. A week of nightlies' `### Memory` lines
  (each analysis's peak against the job's memory) would show the real need. If the peaks sit well under 12Gi, a
  smaller request frees the spot pool for the lands' builds. If one comes close, the next step is splitting the
  source and generated trees' analyses into jobs of their own.
- **The image scan reads the image's npm packages too** (2026-11-18, nightly scan; #186, #187, #188): the build's
  image scan (#167) puts only the Go binaries of `/usr/local/bin` under the policy, so the packages bundled in the
  base image's npm (`/usr/local/lib/node_modules/npm`) are seen by no deterministic check. The nightly scan's model
  found four advisories there with `trivy rootfs --scanners vuln /usr/local/lib/node_modules` (ip-address, glob,
  minimatch, picomatch). tacplus's image sweep (tacplus#128) doesn't see them either: it runs HIGH/CRITICAL with
  `--ignore-unfixed`. The same Trivy run in the image build and in `looper-scan`'s image check, under the same policy and
  `security-exceptions.yaml`, with the base image's packages attributed to tacplus-dev/tacplus as #167 does for its
  binaries, would make these build findings, not the nightly model's.
- **The nightly on a runner entry of its own, at its quietest hour** (2026-11-18, #185): the fan-out now runs
  `BUILD_NIGHTLY_SLOTS` (1) repositories at a time and every nightly job on `BUILD_NIGHTLY_TAGS`. The cluster half:
  the runner entry `arm64, build-nightly` on the spot pool at a PriorityClass between the report builds' and the
  lands' (tacplus-dev/cluster#46, landed 2026-11-26, the hub's option A), its ceilings build's (3500m, 12Gi: no
  repository's nightly needs the build runner's tags kept); its registration and token tacplus-dev/cloud#116 (landed
  2026-11-27); `BUILD_NIGHTLY_TAGS: "arm64, build-nightly"` in `ci/build.gitlab-ci.yml` (#220), live with the hub's
  copy once cluster runs the entry, never before (no runner would take them). The
  cloud half: the one nightly schedule (tacplus-dev/cloud#67) at the hour the recap's build hours name the
  quietest, a week of nights in. One at a time makes the nightly long (tacplus's gates alone take over 3h): if it
  outlasts the day, 2 slots, or the nightly entry, is the next step.
- **The verify runs beside the nightly** (2026-11-18, #185): a scheduled verify run (`"verify": true`) waits on
  nobody either, but runs on the build runner's tags with no slot; once there is a nightly runner entry it could
  run on `BUILD_NIGHTLY_TAGS` too.
- **The security packages of each commit pruned** (2026-11-17, #180): `looper-scan report` now publishes every
  build's findings as its commit's too (`security-<repo>/<sha>`), so a land can read its base's. That is a package
  version a build, branch builds included, in tacplus-dev/build's registry, which grows without end. Only main's
  commits are ever read as a base; a GitLab package cleanup policy (keep the newest N versions per package), or the
  report publishing a commit's version only when the build has a base or is a nightly, would bound it.
- **The nightly scan reads main's findings, not the last build's** (2026-11-17, #180): `security-<repo>/latest` is
  whatever build published last, a branch's `--build` or a red land's included, and the nightly agent scan files
  from it. Reading `security-<repo>/<main's head>` (the nightly's own, published as its commit's since #180) would
  file main's findings alone.
- **The first land after #180 is strict** (2026-11-17, #180): a base whose build ran before #180 has no findings
  of its commit published, so the land fails on every blocking finding, as before, until a land has merged with
  the new report (the summary says so). If main is red then, the nightly (which publishes main's head's) makes
  its findings standing for the next land.
- **The nightly scan files no issue for test code's SAST findings** (2026-11-17, #179): `looper-scan` now marks a
  SAST finding in test code `test: true`, never `blocking`, but the nightly scan's item 1 (`security_item` in
  `repo-looper`) still files every new HIGH or CRITICAL finding, so oauth's 13 CRITICAL CodeQL findings in its
  `#[cfg(test)]` modules would still be filed (the suggestion's "no needs-decision issue is filed for them"). Saying
  "not `test`" there, or listing them in one issue of their own, is a change to the prompt (full gates).
- **A Rust `#[cfg(test)] mod name;` declaration's file as test code** (2026-11-17, #179): `looper-scan` reads a
  `#[cfg(test)]` module by its braces in the file that holds it, and a file whose inner `#![cfg(test)]` says so; a
  module declared `#[cfg(test)] mod tests;` lives in `tests.rs` or `tests/mod.rs` beside it (or under its parent's
  directory), which is counted as production code. Following the declarations from each crate root would mark them
  too, if a repository's findings are ever seen there.
- **A backed-off issue's reads every pass, and a first run that finds nothing** (2026-11-17, #181): each kicker pass
  (every 3 minutes) and each plan reads, for every backed-off issue, its repository's main, its comments since and its
  label events: three requests an issue, about 60 an hour each. At tens of backed-off issues it is worth a
  pre-filter: the search already returns each issue, and its `updatedAt` after the back-off's since is what a comment
  or a label change moves (a push to main and a blocker closing do not; main's head could be read once a pass per
  repository). And a first run that changes nothing and checkpoints a step is resumed once before it backs off, so
  that a run that plans before it writes is not held a day; if first runs that only re-check prove common, the
  looper could back those off too. The GitLab paths (notes, resource label events, the branch API) are written to
  its API's documentation but only the GitHub ones are tested.
- **A backed-off issue's compare, once a pass per repository** (2026-11-21, #213): a push to main wakes a backed-off
  issue only when it changes more than HISTORY.md, STATE.md and PROPOSALS.md, or a path its `--wait-until --path`
  named, and the kicker reads that with one compare from the line's sha to main's head. Once main has moved past an
  issue's sha with only planning files, every pass compares again until the issue wakes: a fourth request an issue,
  about 20 an hour. The issues backed off at the same sha could share one compare a pass, or the looper could move
  the line's sha forward to main's head when the push it compared wakes nothing (a body edit each time, which the
  search's `updatedAt` pre-filter above would then read as a change). The paths are exact files or directories, not
  globs (`**/go.sum`); a run that needs one asks.
- **Retry a build's failed jobs alone, not the whole build** (2026-11-17, #173): when a land's build fails only
  because of its infrastructure and its gates passed, the manager now builds it again once (`build_again`). That
  runs the gates again (tacplus's full gates take about 3.5h), because the manager's GitLab credentials cannot
  retry jobs: `BUILD_TRIGGER_TOKEN` is a trigger token and `GITLAB_TOKEN` is `read_api`. A token that may retry jobs
  in tacplus-dev/build (`POST /pipelines/:id/retry` on the child pipeline) would re-run only the failed security
  jobs. It is a new write credential for the manager's job, so it is Jody's call.
- **The control jobs retried on an image not pulled too** (2026-11-17, #173): `ci/tacplus-dev.gitlab-ci.yml`,
  `ci/instance.gitlab-ci.yml` and the jobs that `looper-dispatch` writes retry on `runner_system_failure`,
  `scheduler_failure` and `unknown_failure`, but not on `runner_external_dependency_failure`. They pull the same looper
  image on control nodes. Adding it (and `api_failure`) is the same one-line change as the build's, if a report or
  manager is ever seen lost to a pull.
- **The image build's other fetches retried too** (2026-11-16, #169): `go-fetch` retries the Dockerfile's Go
  fetches alone, the failures seen so far; the npm install of the claude CLI, the scanners' pip install and the
  release archives' `curl -fsSL` (cargo-deny, SpotBugs, FindSecBugs) still fail the image build on one reset. curl's
  `--retry 5 --retry-all-errors` and pip's `--retries` would cover two of them, if one is ever seen failing. And
  image.yml's Test step does not run `tests/go-fetch.test.sh` (nor several other gates): a land runs it, in full.
- **A nightly gates record that is days old is not flagged** (2026-11-16, #73): the scan's item 3 reads
  `gates-<repo>/latest` as the nightly build left it; when the fan-out stops planning a repository (its pin gone, the
  schedule off), the record stays and the scan goes on reading an old main's verdict, said only by its `checked` and
  `at`. `repo-looper` could compare `at` with the scan's time and tell the model when it is over a day old (a finding
  of the build pipeline, not of the repository).
- **The nightly scan without Docker, so it runs on the control runner** (2026-11-15, #84): every scan still runs on
  the interim VM runners, since its model holds `looper-docker` to run the repository's gates on main (its checklist's
  item 3) and the ecosystem's auditors through `tacplus`. In a pinned repository the nightly build of tacplus-dev/build
  (cloud#26's schedule) runs the full gates on main already: the scan's item 3 could read that build's verdict (its
  commit status, or the pipeline's record) instead of running the gates, and its model would then have no container
  runtime, as a pinned report has (`BUILD_JOBS`). Then `looper-dispatch plan`'s `where_it_runs` moves the scans by the
  same pin rule (one line), and nothing is left on the VM runners once tacplus and fleet-seatrials are pinned, so the hub
  can remove the pools (the hub's step after #84). **Done** 2026-11-16 (#73, step 2): the nightly's `gates-report`
  publishes the gates' verdict on main (`gates-<repo>/latest`), the scan reads it, and a pinned repository's scan
  runs on `arm64, control` with no container runtime. Left: tacplus's scan, until its pin (tacplus#340).
- **The gates job retried on `stuck_or_timeout_failure` too** (2026-11-15, #84): the issue asks every build job for
  `retry: {max: 2, when: [runner_system_failure, stuck_or_timeout_failure]}`; the build pipeline's own jobs have it,
  the child pipeline's gates job keeps #148's choice (its runner lost alone), since its 11h timeout is its own and a
  retry of a real timeout would run up to 22 more hours on the spot pool. A spot preemption reaches the runner as
  `runner_system_failure`, which is retried. If a build is ever lost to a stuck gates job (a node that never came past
  the runner's `poll_timeout`), add it there with a shorter timeout for the wait.
- **The control runner's `concurrent` as the cap** (2026-11-15, #84): tacplus-dev/cluster's `control` runner takes 8
  jobs at once (`gitlab-runner/runners/control.yaml`), the kicker among them for 57 minutes of every hour, so 7
  reports and managers run at once across all repositories whatever the nodes have room for; a 9th waits in GitLab's
  queue, which the recap reports as its queue time, not a pending pod. With requests of 500m/1Gi a report, the 3
  nodes fit more than that beside the platform: raise `concurrent` (and the ceilings) with the recap's numbers, or
  the pods' requests are not what bounds concurrency.
- **The control runner's `concurrent` after #165's requests** (2026-11-16, #165): at 100m a report and 50m a manager
  the 3 normal nodes fit far more than 8 pods by CPU, so tacplus-dev/cluster's `concurrent: 8` (the entry above) is
  now what bounds the reports and managers running at once. Raise it in tacplus-dev/cluster once the recap's
  **Requests against use** has a few nights at the new requests and its `capacity` shows reports queued for the
  runner rather than Pending.
- **Memory requests from Cloud Monitoring's p90** (2026-11-16, #165): the issue asks the memory requests be sized
  from `kubernetes.io/container/memory/used_bytes` p90 with headroom; #165's run had no GCP credentials, so a report
  asks the issue's 512Mi and a manager 256Mi. Each pod now logs its memory's peak and the recap sets it against the
  request (`requests/<kind>`): read a few nights of it, or the metric, and set `LOOPER_REQUESTS_<kind>` from them.
- **A pod's CPU peak beside its mean** (2026-11-16, #165): a pod logs its CPU as the mean over its run (its cgroup's
  `usage_usec` over the job's seconds), which is what a request should cover; #165's evidence was a 10-minute max.
  If the recap's means stay far under the metric's maxima, sample `cpu.stat` in the job (every few minutes, the
  checkpoint's loop) and log the highest window too.
- **The pod's Pending time from timestamps, not the preparation** (2026-11-15, #84): the recap reads a pod's wait for
  room as its executor's preparation (started to its script) when its log says `status is Pending`, which includes
  the image pull and the containers' start. GitLab Runner's timestamped logs (`FF_TIMESTAMPS`) would give the Pending
  lines their own times; with them, read the wait between the first `Pending` line and `Running on`, and keep the
  pull apart.
- **The manager's `workflows: write` per batch** (2026-11-15, #112): the manager's token names `workflows: write`
  only with `LOOPER_MANAGER_WORKFLOWS=write`, a project variable the hub sets once `tacplus-manager` holds the
  permission (Jody's step); until then a land that changes `.github/workflows/` is refused by GitHub at the push.
  The issue's other reading, asking for it only when the batch touches `.github/workflows/`, would need the token
  minted per land rather than per job (the set is chosen at `looper-token start`, refreshed every 45 minutes), and
  would still be a 422 while the app lacks it: not worth it until the grant exists, and then the variable is simpler.
  Since #194 (2026-11-19) the refusal is no longer a red that bisects the batch: the land changing a workflow is
  sent back at once, `needs-decision`, the rest land. #194's other option, staging such a land in a batch of its
  own pushed with a token holding the permission when its issue carries `looper:workflows`, is this entry's per-land
  token, and waits on the same grant. Until `tacplus-manager` holds it, each such land is a person's push.
- **The prompt warns of `.github/workflows/` before the model changes it** (2026-11-06, #99): the report's App
  cannot push a change under `.github/workflows/` (no `workflows` permission), so a run that changes one checkpoints
  nothing from then on; #99 makes that failure loud, but only after the work is done. A prompt rule naming the limit
  (a person applies a workflow change, or the issue asks for one) would steer the run sooner. Whether the App gets
  the permission is Jody's decision (tacplus#315 asks; `looper/tacplus-283` pushed an `images.yml` change on
  2026-11-06 at 02:07Z, so the permission or the credential differed then).
- **A started build whose gates never get a slot** (2026-11-10, updated 2026-11-15, #113): `--build` and the manager
  tell "no runner" only from a build with no status at all within `LOOPER_BUILD_START` (its `pending` job never ran).
  A build whose `pending` job ran but whose plan or child gates job then waits for a slot (operator#26's pipeline
  3048020460, llmproxy#25's 3047711242, opa#9's 3052481439, gateway#29's 3052487181: pending at once, then nothing
  for 3h) is waited for until its gate set's wait from its start (#158), then red. A status the gates job's pipeline
  sets when its gates start (from a job in the looper image beside them, never from the gates job, which runs the
  repository's code and must hold no `statuses: write` token) would let the looper tell that case too, and bound it
  the same way.
- **A build the looper stops waiting for, cancelled** (2026-11-10, #113): a pipeline no runner took stays queued in
  tacplus-dev/build when its requester is gone for good (a land sent back for conflicts, its commit superseded; a
  report whose run ended), and runs when a runner comes, setting statuses no one reads (a build of the same key is
  taken up again, #134, #128, so only a dead key's build is waste). The trigger token cannot cancel a pipeline, and
  the looper has no other access to that project; a token that may (the reader app's side, or a project token with
  `api` on it alone) would let the looper cancel the one it leaves for good.
- **What a crate `include_str!`s outside a tacplus tree** (2026-11-14, #155): the gates' `built/` now keeps each
  tacplus.yaml's generated tree whole, so gateway's `registry.json` and `AGENT.md` reach the security job's clippy;
  everything else untracked is still kept by extension (sources, manifests, bytecode, release jars). A crate that
  `include_str!`s or `include_bytes!`s a file its gates write elsewhere (a `.json` a `build.rs` emits into the source
  tree, a `.proto`, a `.bin`) would fail the security job's clippy the same way. Keeping, outside dependency and
  `target/(debug|release|deps|build)/` trees, the non-source files a crate can include (`.json`, `.md`, `.yaml`,
  `.proto`, `.bin`) would cover it; or `looper-build gates` could read the `include_str!`/`include_bytes!` paths of
  the checkout's `.rs` files and keep those files. Neither is a known failure today.
- **The high model's share by cost, not by tokens** (2026-11-15, #162): the recap names a day the high model's share
  of the tokens passes `LOOPER_RECAP_HIGH_SHARE`, every kind of token counted alike; cache reads, most of a run's
  tokens, cost a tenth of an input token, so the share by tokens is not the share of the quota. Weighting each kind by
  its price (input, output, cache read, cache write), from one table beside the threshold, would name the day the
  quota goes, not the day the cache does.
- **A manager or verdict job's model step on the default** (2026-11-15, #162): `choose_model`'s rule still gives a
  manage, verdict or merge job's model step the high model (#136); none has one yet (conflicts are resolved by
  regenerating). When one is added, whether it needs Fable is its issue's decision, as `model:high` is for a report's.
- **The hold for the scan's and the manager's model steps** (2026-11-15, #157): a report the account's usage limit
  refuses ends as a hold and the kicker starts nothing until the reset, but the nightly scan (a schedule, not the
  kicker's) still runs its model steps during a hold and ends with the CLI's error, and a manager or verdict job
  still probes the high model at its start. The scan could read the hold before its model steps (and record one when
  its own run is refused), and a job's probe could be skipped while a hold stands.
- **A hold that outlives a GitHub hiccup** (2026-11-15, #157): a kick whose read of the hub's hold issue fails fails
  its pass, as an unreadable forge does, so nothing starts; a run whose record of the hold fails only logs it, and the
  kicker then starts runs the limit ends again, each trying to record the hold once more (no comment while one
  stands). Retrying the record from the next such run is what happens today; a retry within the run would make the
  first one count.
- **The start comment of a run the limit ends** (2026-11-15, #157): every report posts `The looper of R starts this
  issue on M` before its model runs, so an issue a usage limit ends still gets that one comment per run, though no
  outcome comment. Posting the start comment once the model has produced its first output (or editing it into the
  hold's comment) would leave such an issue untouched, as the hold intends.
- **The image's revision baked in, so a job knows the image it runs** (2026-11-14, #153): a manager or verdict job
  now ends between lands once `ghcr.io/tacplus-dev/looper:main` names another digest than it read at its start, but
  that first read stands for the image the runner pulled moments before: an image published between the pull and
  the read is never seen, and that job runs the stale one out (up to 11 h, as before #153). `image.yml` labels the
  image with `org.opencontainers.image.revision` and tags it `main-<sha7>`, but nothing inside the container can
  read either. A `--build-arg REVISION=$GITHUB_SHA` baked as `ENV LOOPER_IMAGE_REVISION` would let the job resolve
  its own digest exactly (`ghcr.io/tacplus-dev/looper:main-<sha7>`'s) and compare that with `:main`'s, closing the
  window; a job whose image has no revision keeps today's first read. The same revision would let the recap's stale
  image item (#58) and the plan's image by digest (#115) name the commit a running job is on.
- **The security tests' stub branch run by the gates too** (2026-11-14, #154): `tests/looper-build.test.sh`'s
  security section runs with the real scanners where they are (the looper image: every land's gates) and with its
  stubs where they are not (GitHub's `ubuntu-24.04-arm`: the `image` workflow's Test step, the only place the stubs
  run). #146's baseline test passed the gates and failed the image build twice, because only the stub branch compared
  the file's text, so main went unpublished from 85dce58 until #154. A switch that forces the stubs
  (`LOOPER_TEST_STUB_SCAN=1`, say; a PATH without the scanners does it by hand) run once more by the `build` and
  `full` sets, or by the image workflow's Test step before the push, would make a land fail where the image build will.
- **looper-trace's generated tree as tacplus writes it** (2026-11-14, #152): looper-scan now takes a service's
  generated tree as tacplus's runner does (the `output-name`, default `model`, in the `output-dir`, through `import:`),
  but looper-trace's `output_dirs` still prunes the bare `output-dir`: operator's `output-dir: .` prunes nothing
  (its `tacplus/` is left to the `Code generated` header check). Why: one reading of the tree for both tools; low
  stakes while every generated file carries the header. Its test: operator's layout in `tests/looper-trace.test.sh`.
- **Trivy in the tacplus build image, or stratum's `audit-jar` out of `just gates`** (2026-11-13, #144): stratum's
  full gates pass Maven, then `audit-jar` fails `sh: 1: trivy: not found`: the pinned `build:2.6.1` has no trivy.
  The looper image's `security-<repo>` job already scans with trivy, so the choice is tacplus's (trivy in the build
  image, then re-pinned) or stratum's (the recipe out of `gates`). Not this repository's to settle.
- **The red-build reruns, once the image carries #137 and #109** (2026-11-13, #144): eventbus's `generate` failed on
  `tools/tacplus.sh`'s `docker run` (#137's `TACPLUS_BIN=tacplus` fixes it) and deploymentproxy's `security` job on
  govulncheck built with go1.26 (#109); neither is verified until a build runs on an image with both, and
  deploymentproxy then still fails the policy on gosec G404 (deploymentproxy#20, needs-decision).
- **The logs unioned on a report's resume too** (2026-11-07, #105): the manager's rebase now unions PROPOSALS.md
  and HISTORY.md (`LOG_ATTRS`), but a report resuming from its branch (`resume`) still rebases it on main
  with plain git: a branch whose only conflict is a PROPOSALS.md append falls back to main merged in, its conflict
  marked for the model to resolve by hand. The same attributes on that rebase (and on the model's own
  `git rebase origin/main`, via the checkout's config) would spare that run its hand merge.
- **A baseline's stale entries told** (2026-11-13, #146): a `security-baseline.json` entry whose findings were fixed
  keeps its count, so as many new ones of the same rule in the same file would be baselined unseen. The summary could
  list the entries a run used less than their count (and the run could say "record the baseline again"), so a fix
  shrinks the baseline as the decision on tacplus-dev/tacplus#585 intends.
- **New findings compared by file too** (2026-11-13, #146): a finding the baseline does not take is still `new` by
  `tool|id|where` against the previous run, its line included, so a finding beyond a baseline's count is filed again
  when an edit moves it. Comparing with the previous run per tool, rule and file (counts, as the baseline does) would
  make `new` line-independent everywhere.
- **A build's wait as long as tacplus's full gates** (2026-11-13, #140): the gates job now has its own 11h
  timeout, but `repo-looper --build` and a manager's merge wait for a verdict `LOOPER_BUILD_WAIT` (default 3h),
  and tacplus's full gates take about 3h15m before the security checks: such a build ends "no verdict within 3h"
  while the pipeline still runs. Sizing the wait per repository (as `land_wait` sizes a land's, from gates.yaml's
  `minutes` of the set) would keep it from giving up on a build that is still on time. Done: looper#158.
- **A high model refused mid-run, retried on the default** (2026-11-13, #136; **done** 2026-11-15, #157: a run whose
  result is the usage limit's refusal with no usage falls back to the default at once, and holds when that refuses
  too): a report's high model (`claude-fable-5-1`) is probed before the run and falls back to the default when
  refused; one whose weekly quota runs out during the run ended with the CLI's error, and only the next run fell
  back. Still open: the probe is one turn of the high model for every such run; a refusal could be remembered for
  the job (or the night) instead of probed again.
- **The managers' model steps** (2026-11-13, #136): the rule puts every model step of a manager or verdict job on the
  high model, but neither has one today (a conflict is resolved only by regenerating the files `generated.yaml`
  maps; any other is sent back). A model resolving a code conflict in the manager, on that model, would save the
  report a run; it needs a design (what it may change, the gates after it).
- **A queued build found from any host** (2026-11-13, #134): a build is reused by its key once its `pending` job has
  set the commit status; before that (the build pipeline queued for a runner, which #128 saw for hours), only the
  host that triggered it knows of it (`$LOOPER_WORK/<repo>/builds/`), so a report and a manager on two VMs can still
  each start one. The trigger's caller could set a status of its own at once (another context, say
  `tacplus-dev/build/requested`, linking the pipeline), or the build project could set the pending status from a
  job that needs no runner; either makes a queued build findable everywhere.
- **A build's key in full, whatever its gate set** (2026-11-13, #134): the status naming the key is cut at GitHub's
  140 characters, so a gate set of many names (with the 40-hex base) is never reused, only built again. The base
  abbreviated, or the sets hashed, would keep every key whole.
- **SpotBugs without the generated tree's bytecode** (2026-11-13, #149): SpotBugs reads every `target/classes`,
  kernel's `tacplus/target/classes` too, the compiled code tacplus generates, whose findings are tacplus's to scan
  (#108); leaving it out would cut the heap kernel's analysis needs. The classes a module compiles from an
  `output-dir` are not named by tacplus.yaml (Maven's module layout says which), so it needs a rule for telling them
  apart, e.g. a `target/classes` whose module's sources all lie under an `output-dir`.
- **The kicker resource group's `newest_first`** (2026-11-07, #104): a kick now stops once a newer one is queued, but
  GitLab's default `unordered` process mode may still hand the `kicker` group to a stale kick first, which takes a VM
  to start and stop. `PUT /projects/:id/resource_groups/kicker` with `process_mode=newest_first` (a token with `api`
  scope, the hub's one-time step) gives it to the newest at once; it is a setting of the project, not of the CI file.
- **The secret scan on every gate set** (2026-11-10, #117): `tests/looper-secrets.test.sh` runs with full and its own
  set, so a token-shaped literal added in a file only a smaller set maps (`tests/looper-recap.test.sh`, the recap set)
  is caught by the build's `security-looper` job, not the gates. A set that every land runs beside the ones its paths
  call for (gates.yaml has none) would close it, as would gitleaks in a pre-commit check the agents run.
- **A build that never starts, told** (2026-11-11, #128): a build with no verdict by the manager's job end now
  leaves its land queued for the next manager, however long it stays queued, so a pipeline that never starts (#113:
  no runner, no commit status) holds its repository's queue, oldest first, across managers with no red verdict and
  nothing on the issue. A comment on the issue once a build has been queued past a bound (`LOOPER_BUILD_QUEUE_WAIT`,
  say, a day), or the recap's `builds_not_started` as an item over a threshold, would surface it; reading the
  pipeline's own status from tacplus-dev/build (a token the manager lacks today) would tell queued from lost.
- **A stale build branch cleared** (2026-11-11, #128): a land left queued keeps `looper/build-<repo>-<n>` with its
  build's record; if the land is then sent back or its main moves, no manager reuses it, and the branch stays until
  the issue's next land builds (the manager force-pushes it afresh and deletes it after the verdict). A manager could
  delete a build branch whose issue has no land queued.
- **The CI files' looper digest bumped by a tool** (2026-11-10, #115): `ci/`'s files name the looper image by digest,
  bumped by hand (a reviewed commit, then the hub's copy into each GitLab project), so a change to `looper-dispatch` or
  the kicker takes effect only after both. A `looper-dispatch pin` that writes main's newest attested digest into them
  (verified as the plan verifies it), run by the hub before its copy, would keep them current without trusting a tag.
  The pin is main's first attested build (#115's last land, 2026-11-14); every bump since is by hand, and a pin that
  predates #115 (a plan on `:main`) or names an unattested build fails `plan-image` or every plan.
- **The image's release tags guarded as main is** (2026-11-10, #115): `image.yml` builds a `vX.Y.Z` tag only at a
  commit of main, but a report's token (contents: write) may push a tag, and main's ruleset names no tag; a tag
  ruleset (only the manager creates `v*`) would close it, and `gh attestation verify` of a release could then require
  `--source-ref refs/tags/v…` as the plan requires main.
- **An abandoned build's security checks skipped too** (2026-11-11, #130): a gates job past its requester's wait
  writes `abandoned` and runs no gates, but the child pipeline's `security-<repo>` job (`needs: gates`, `when:
  always`) still runs the scanners on the commit nobody waits for; `looper-scan run` could read the gates' artifact
  `build-verdict` and end at once on `fail: abandoned:`, saving the runner the scan as well.
- **A gates job dropped as stale** (2026-11-13, #148): the build's jobs are retried on `runner_system_failure`, but
  not on `stuck_or_timeout_failure`, which GitLab also gives a running job whose runner manager went away without a
  word (no update for an hour): retrying on it would retry the gates' own 11h timeout twice too (33h of a manager's
  wait). If the recap shows lost VMs ending that way, the gates could take a timeout below the job's own (`timeout`
  in looper-build gates), so a job timeout means only a lost runner, and the retry could then include it.
- **clippy on a service whose generated crates the scan does not have** (2026-11-11, #126): cargo-deny now falls back
  to the gates' `generated/` at the tacplus.yaml `output-dir`, then to the `Cargo.lock`'s crates alone; clippy, which
  compiles, still fails the run (`no matching package named grpcserver`, gateway at cfe4600 by `looper-scan local`)
  when the gates kept no `built/` (red gates) or generate out of tree. The same `generated/` overlay would cover the
  second; the first is red anyway (gateway's passing gates keep `target/generated-sources/model/**` in `built/`, so
  its `20261111T093923Z` scan's `cargo-deny: exited 1` most likely followed red gates: the security job runs
  `when: always`; the build project's logs, which a report cannot read, would say).
- **A ready issue's wait from when it became ready** (2026-11-08, #107): the recap's `concurrency` counts a ready
  issue's wait with no report job from the kicker's passes, which see an issue only while one runs (a gap between
  kicker jobs or a looper-plan under way logs no line), and a report's own queue for a VM from its job; the time from
  `approved` (or its last blocker closed) to its report's start, from GitHub's timeline, would be the whole wait in
  one number.
- **Every gate hermetic** (2026-11-07, #103): forge, repo-looper, looper-dispatch and tacplus now run under
  `env -i` (`tests/hermetic.sh`); the other fourteen gates pass in a looper job today but still read its
  environment (its apps, job tags, gh's configuration, git's credential helper), so a new scenario in one of them
  can fail only in a job, or send the job's token to a stub. Sourcing the helper in every test file (and a
  planning-files check that each does) would close it; the tests that drive a real docker (looper-docker,
  runner-image, looper-build) need checking for what they read from the job first (`DOCKER_HOST`, the broker).
- **The scanners' dependency overrides found before the nightly scan** (2026-11-06, #101): the image build pins
  overrides per tool (`*_XZ_VERSION`, `*_XNET_VERSION`, `*_COMPRESS_VERSION`, `*_BROTLI_VERSION`) that each go when
  an upstream release requires the fixed version, and only the nightly scan's govulncheck of the built binaries
  finds a new one. The image build could run `govulncheck -mode=binary` on the Go scanners it builds and fail on a
  fixable finding, and tell when an override has become redundant.
- **A closed issue's HISTORY.md line beside its queued land** (2026-11-05, #93): a run that closes its issue while
  its land is still queued (no verdict yet) has its report queue the issue's HISTORY.md line with `queue_history`,
  which force-pushes the branch afresh at main: the queued land's commits leave the branch, and the manager merges
  only the line. The prompt has the model close after the verdict, so no run is known to have hit it; the report
  could add `.looper/history` to the branch's last checkpoint instead when a land of its is pending (`post_land`
  already appends a land's history lines after merging it).
- **A stale `looper:landing` told on its issue** (2026-11-05, #93): a manager that clears a `looper:landing` with no
  land queued logs it in its job; a comment on the issue would tell whoever reads it why it lost the hold (a land
  unqueued, a verdict given by a manager that stopped before clearing it).
- **Each pool's own VM in the recap's scale-up** (2026-11-05, #92; its `capacity/<pool>` item went with the caps in
  #107, 2026-11-08): `capacity/vm` names each waiting report's pool, but prices one more VM as
  `LOOPER_RECAP_VM_MACHINE` (t2a-standard-8) whatever the pool: the 16-CPU pool's VM is another machine and price. A
  machine and price per runner description (a map in the recap's environment, say) would make each pool's advice cost
  what its scale-up costs.
- **A plan's resource groups from the plan's own job** (2026-11-05, #92): the recap reads each job's resource group
  from the plan's `planned ... resource_group` lines when the plan's job falls in the night; a scan planned before
  the window falls back to the plan's rule (`looper-<repo>`). Should a scan ever share a report's group again, the
  recap would miss it for a scan planned the night before; the plan could log the groups in the scan's own job too.
- **The verdict a test can write** (2026-11-05, #90): the manager split in two keeps the manager's token out of the
  job that runs a report's code, but the verdict job's gates run as that job's user. That user writes the verdict
  (each land's exit) and pushes `looper/staging`, so a test the batch lands can forge a green the manager job then
  merges. It can no longer hold the bypass, nor reach main past the manager job's checks (staging the commit the
  verdict named, on the main it was built on). The gates as a user of their own in the verdict job (below) would put
  the verdict and the staging push out of its reach; a build job per batch (#86) ends it.
- **A release's HISTORY.md line queued by its report** (2026-11-05, #90): the split manager job adds a release's
  line for each tag that came after its verdict job started. A tag pushed between batches gets none, as one pushed
  between the one manager's jobs got none. The report that tags a release could queue its line beside its closed
  issue's (`.looper/history`), which reaches the manager whenever it runs.
- **Regeneration in the build** (2026-11-05, #90): the one manager a pinned repository keeps holds the manager's
  token, so it regenerates nothing. A rebase that conflicts only in files `generated.yaml` maps is sent back to its
  report, where the split's verdict job, and the one manager before #90, resolved it. The build job could regenerate
  them and build the result (the merge train's batch, #86), or the pinned repositories could keep the split until it
  does.
- **The tacplus wrapper refuses a directory the host cannot see** (2026-11-05, #79): its compiler is a sibling
  container mounting the checkout at its own path, so a checkout outside the runner's `/builds` bind mount (the
  manager's scratch worktrees in the job's `/tmp`, until #79) showed it an empty directory, and every land of a
  tacplus project failed with `tacplus.yaml must declare a language`, far from the cause. The wrapper could check
  that the container sees the checkout (its `tacplus.yaml`, say, with a cheap `test -e` in the same image) and
  otherwise fail with "<root> is not on the docker host: run it under LOOPER_WORK".
- **A hold that did not take is reported** (2026-11-04, #80): every label edit of the looper is `|| true`, so
  `looper:landing` was missing from every repository from #70 until #80 and no land's hold was set, without one line
  in a log anyone read (the manager's stderr had it, among its merge's lines). Labels are now created before a run
  sets one and a failed edit retried once they are; an edit that still fails could be logged as such (`#N: could not
  label it looper:landing: <why>`), and the kicker could flag a branch whose `.looper/land` is queued while its
  issue lacks `looper:landing`.
- **A verdict only the manager can give** (2026-11-03, #70): a report's `--land` takes the newest comment on its
  issue carrying its land's id (`<!-- looper-land id=... -->`) as the manager's verdict, and the id is on its branch
  (`.looper/land`) for anyone to read. Every model holds the same `GH_TOKEN` as the manager, so another issue's model
  could post a verdict for it. The merge itself is the manager's alone (nothing reaches main without its gates), so
  the worst is a model told "merged" or "sent back" falsely. A manager identity of its own (a GitHub App), checked
  by author, or a ref only that identity may push, would close it. Since #83
  the manager comments as `tacplus-manager[bot]` once the project has the apps: `--land` can take only that
  author's verdict (the comment's `user.login` and `performed_via_github_app`), the rest left as before.
- **Lock files every repository has, without a generated.yaml** (2026-11-03, #70): the manager regenerates only
  what a repository's `generated.yaml` maps; none has one yet, so every lock-file conflict is sent back today. A
  `generated.yaml` in tacplus (its generated code: `just generate`), kernel and the Go services (`go.sum`: `go mod
  tidy`) and the Rust ones (`Cargo.lock`), or defaults for the well-known lock files, would let the manager resolve
  them. Regenerating runs the repository's tools in the manager's job: with #71, in a build job instead.
- **The manager's gates as a build job** (2026-11-03, #70, #71): done for a pinned repository whose jobs hold
  `BUILD_TRIGGER_TOKEN` (README: Build jobs); the others still run them in the manager's job until their pin issues
  (the hub's) land and the hub sets the token in tacplus-dev/looper. Regenerating a conflict's generated files
  (`generated.yaml`'s commands) still runs in the manager's job: in a pinned repository it could be a build job too,
  one that hands back the files it wrote.
- **A forged build verdict** (2026-11-03, #71): the looper takes a build's verdict only from the commit status the
  `tacplus-reader` app set, by its creator's login (`tacplus-reader[bot]`), linking the pipeline it started. A
  status's creator is GitHub's to record, so the looper's `GH_TOKEN` cannot pass for it; reading the pipeline's own
  status from GitLab would need a read token for tacplus-dev/build that the looper's jobs do not have.
- **The nightly scan's PROPOSALS.md push** (2026-11-03, #70; **done** 2026-11-04, #83: the model leaves the file
  in the checkout and the looper commits its change, as the manager's identity): the scan still commits PROPOSALS.md
  on main itself (`git pull --rebase` and push), the one push to main that is not the manager's.
- **The id_token for a job's life** (2026-11-04, #83): an app's token lasts an hour, a job up to eleven, so
  `looper-token` keeps the job's GitLab id_token, root's alone, to exchange it again at each refresh. GitLab's
  id_token lives for the job's timeout, so a refresh after it fails (the job ends first). A shorter-lived chain (a GCP service account's own credentials,
  impersonated once) would not need it kept.
- **gcloud's own parsing in the tests** (2026-11-05, #95): the first App cutover failed on `gcloud kms
  asymmetric-sign --key=<whole path> --version=1`, which gcloud refuses before any call (`argument --location: Must be
  specified`), and looper-token's stub had accepted it. It now parses `--version` as gcloud
  does, but only for that flag. A gate that runs the image's real gcloud on each command looper-token gives it,
  with a credential that cannot authenticate, and requires the failure to be the call's (an auth or permission error), not gcloud's usage, would catch the next such slip.
- **Require the build's status on main** (2026-11-04, #83): main's ruleset restricts who updates it; a required
  status check (`tacplus-dev/build` from `tacplus-reader`) would also refuse a manager's
  push whose build did not pass, once every repository builds in tacplus-dev/build (only looper is pinned today).
- **Other jobs' suggestions under main's ruleset** (2026-11-04, #83): `looper-suggest file` without `--dir` (another
  job's suggestion, tacplus-dev/chaos#1's watch, say) pushes to the roadmap's main itself, which main's ruleset refuses
  to any token but the manager's or Jody's. It could push a branch `suggestion/<slug>` instead, which the roadmap scan
  (the manager's identity) checks and commits, as it does its own model's.
- **Private repositories' reports** (2026-11-04, #83): fleet-dev and fleet-seatrials get no report while their main
  has no ruleset (GitHub Team). Jody's call: Team for the org, the reports back with `LOOPER_PRIVATE_REPORTS=1`, or
  the repositories public.
- **The manager's polling** (2026-11-03, #70): every `LOOPER_MANAGER_POLL` (30s) the manager lists its branches
  (one `ls-remote`), reads two labels (two GitHub requests) and, for a branch queued it has not judged, its issue's
  comments; a waiting `--land` reads its issue's comments every `LOOPER_LAND_POLL` (30s). With 15 reports at once
  that is about 2000 requests an hour on the shared `GH_TOKEN`. A longer poll while nothing is queued, or a
  `repository_dispatch`-style wake-up, would cut it.
- **Every report at once on the runner VMs** (2026-11-03, #70; since #107, 2026-11-08, no repository has a cap):
  every ready issue's report is planned at once, and until #84 moves the gates to build jobs each report still runs
  its gates inline in a 4-CPU/14 GB slot of a runner VM, so a burst of ready issues queues reports for VMs (the
  recap's `capacity/vm` and its `concurrency` say how many and how long) rather than for a cap. Nothing to change
  while those numbers stay small (Jody: "If we have a problem we will look to address it"); the runner's `limit` or
  pod requests (decisions/only-vms-are-k8s-nodes-2026-11-04.md) are where a bound would go, never a per-repository
  cap.
- **Drop gitleaks' xz replace** (2026-11-03, #65): the image builds gitleaks 8.30.1 from source with
  `github.com/ulikunitz/xz` replaced with v0.5.15 (`GITLEAKS_XZ_VERSION`, Dockerfile; 8.30.1 pins v0.5.12, GO-2025-3922),
  a combination upstream did not test, smoke-tested only by a planted AWS key. When gitleaks releases with xz >= 0.5.15
  (or drops it), move `GITLEAKS_VERSION`, remove the replace and its README note; a release whose own binary
  `govulncheck -mode=binary` reads clean could go back to its release sha256.
- **`child-timeout` is load-sensitive** (2026-11-03, #64; **superseded** 2026-11-03 by #70: no children, and the scenario is gone): `tests/repo-looper.test.sh`'s scenario failed once
  (`expected "#5: closed" in: stub gh: HTTP 404`) while a Go build ran on the same machine, and passed alone right
  after. Its children's time limits are wall-clock; a margin scaled to the load, or limits the stub clock drives,
  would keep a land's gates from failing on it.
- **A cheaper re-plan check** (2026-11-03, #59; **superseded** 2026-11-03 by #70: no parent re-plans; the planner reads the org once a pipeline): every `LOOPER_REPLAN_INTERVAL` the parent reads the ready set
  again (`candidates`: the approved list and each issue's `ready`, a few GitHub requests an issue), and asks the
  plan's model again whenever the set changed, even when only a running issue's areas were judged before. It could
  read the set the kicker already reads for the whole org each pass, and keep each issue's areas from its last plan,
  asking the model only about issues it has not judged.
- **A newly ready issue in a job with no free slot** (2026-11-03, #59; **superseded** 2026-11-03 by #70: an issue gets its own job when its repository is under its cap): a re-plan fills free slots only; an issue
  that becomes ready while every slot is taken waits for a child's end, and one ready after the job's last child
  ended waits for the kicker's next job. Both are as intended (no pre-emption); the recap (#57) measures them.
- **The image workflow runs the full gate set from gates.yaml** (2026-11-03, #58): `.github/workflows/image.yml`'s
  Test step lists the tests by hand and has drifted from gates.yaml's `full` (no `looper-suggest`, `looper-trace`
  nor `image-failed` tests). Reading `full.run` from gates.yaml there would keep the image's tests the land's.
- **The recap's job logs without fetching them all** (2026-11-03, #57): `looper-recap collect` reads every finished
  job's log of the night (`/jobs/:id/trace`) for its prepare time, VM, plans, holds and lands: a few hundred requests
  a night today. The plan records (`looper-runs/*-plan/plan.md`, job artifacts) and a per-job summary line the
  parent logs at its end would let it read the looper jobs' logs only, and the others' first lines.
- **Waits the recap cannot see yet** (2026-11-03, #57): an issue ready while no looper job of its repository runs
  (waiting for the kicker's next pass or GitLab's queue) shows only as its job's queue time, and the image's
  staleness (#58) as hours behind main, not per issue. The kicker could log when it first saw each issue ready, so
  the recap counts every hour from ready to started.
- **The recap without the retired parent's lines** (2026-11-03, #72): `looper-recap` still parses the parent's plan,
  hold and lander lines (slot use, held reasons, `queued since`), which #70 retired; they matter only for logs from
  before it. Once the 7 nights' history holds none, drop them and the report's slot-use line, so the summary shows
  only the managers, caps and capacity.
- **One more VM's cost from the billing** (2026-11-03, #72): the recap's cost of a VM a day is
  `LOOPER_RECAP_VM_USD_HOUR` (the t2a-standard-8 on-demand list price, 0.308) times 24, not what jody1-328023 pays.
  The Cloud Billing catalog API (`gcloud billing` SKUs) or the billing export would give the real price, disk included.
- **The recap's thresholds from the history** (2026-11-03, #57): the thresholds are fixed (environment
  `LOOPER_RECAP_*`); once a few weeks of `suggestions/recap/*.json` exist, a p90 against the 7 nights' own p90
  would flag a regression the fixed numbers miss.
- **A suggestion's sameness beyond its name** (2026-11-01, #50): `looper-suggest` refuses a rejected or deferred
  suggestion raised again by its slug or its name; one reworded under another name passes the check, and only the
  prompt (read every rejected one first) guards it. The doppelganger panel's pre-screen (doppelganger#10), or a
  model-judged similarity check against the rejected list before the commit, could catch rewordings.
- **The suggestion pass reads more of the pipelines** (2026-11-01, #50): the looper hands the model the week's
  failed jobs (name, stage, reason, link), not their logs, and the model holds no GitLab credential (#25). The
  tails of the failed jobs' logs (`/jobs/:id/trace`), read by the looper into `context/`, would let it tell a
  disk-full from a timeout without guessing from the job name.
- **Ready the repositories before the security checks start** (2026-11-01, #49): run by hand on 2026-11-01
  (`looper-scan local`), tacplus fails the policy on 136 findings (gosec: 55 G122, 49 G703, 11 G115, ...; six OSV
  advisories with fixes) and kernel on 8 gitleaks findings (PEM markers in its Java sources and tests). The checks start
  with the next looper image, so the first build of each fails. Before the hub copies `ci/build.gitlab-ci.yml`, a
  nightly agent scan per repository (or a looper issue each) could fix the real ones and propose each other as a
  `security-exceptions.yaml` entry (or a `.gitleaksignore` line) for Jody to decide.
- **tacplus's `generated` recipe** (2026-11-01, #49): tacplus's cross-test models (what consumers ship) are generated
  out of the tree during its gates, so the security checks see them only once tacplus's justfile has
  `generated <dir>` writing them there (README, Security checks). A tacplus issue, as part of #49's roadmap entry.
  Since #108 (2026-11-13) services no longer count their generated tree's SAST findings, so until the recipe exists
  generated code is SAST-scanned nowhere: https://github.com/tacplus-dev/tacplus/issues/376 (feature, for approval).
- **Pin Semgrep's rules** (2026-11-01, #49): `p/default` is fetched from the registry each run, so the same commit
  can get other SAST findings another day; the run records the fetch time only. A pinned semgrep-rules commit,
  fetched at run time (the license forbids redistributing the rules, not fetching them), would make Semgrep as
  reproducible as the tools.
- **Drop Semgrep's dependency override** (2026-11-02, #53): `scanners/requirements.txt` runs Semgrep 1.183.0 on
  mcp 1.30.0 and OpenTelemetry 1.45.2/0.66b2, not the mcp==1.29.0 and ~=1.37.0 it declares (their advisories); the
  image build's smoke scan is all that shows it works. When a Semgrep release requires the fixed versions, move to it
  and make the file again without the override. Raising it upstream with Semgrep (option 3 of #53) would hasten that.
- **The baseline per branch** (2026-11-01, #49): "the previous run" is the repository's latest published findings,
  whatever commit or branch built them (a land's branch build updates it too). A version per branch
  (`security-<repo>/<branch>`) would compare main with main.
- **Prune the findings packages** (2026-11-01, #49): each run uploads `security-<repo>/latest` again; the package
  registry keeps every duplicate file. tacplus-dev/build's duplicate-package settings, or a cleanup policy, should
  keep the last few.
- **Base images the scan cannot read** (2026-11-01, #49): Trivy scans the Dockerfiles' base images by name, and a
  private one (Artifact Registry's tacplus build images) is listed as not analyzed: the security job has no registry
  identity. A read-only WIF binding for it would cover them.
- **Cache CodeQL's bundle** (2026-11-01, #49): 680 MB fetched by every nightly and release of every repository (fresh
  VMs); a scanner image with it, or a cache bucket, would save the transfer.
- **Check who approved, on GitLab** (2026-11-01, #29): on GitHub only write access sets a label, so `approved` is
  the gate. On GitLab a Reporter or a Planner may set one too, so an instance's gate is only as strong as its group's
  roles (README, Forges). The looper could read the issue's label events
  (`GET /projects/:id/issues/:iid/resource_label_events`) and take an issue only when a DEVELOPER or above added
  `approved`, as it reads roles for prompt provenance.
- **SeaBeam's tacplus and GitHub** (2026-11-01, #29): SeaBeam's instance holds no GitHub credential (no coupling),
  but the `tacplus` wrapper reads tacplus' releases from GitHub, and a tacplus 2.4+ repository's `depends` clone the
  private tacplus-dev/registry with `GH_TOKEN` (#11, #27). A SeaBeam repository that builds with tacplus needs either a
  read-only token of tacplus-dev's (a coupling Jody decides) or the releases and registry mirrored to SeaBeam's GitLab.
  Until then, SeaBeam repositories that run tacplus are not ready for the instance.
- **One pipeline file for both instances** (2026-11-01, #29; 2026-11-03, #56): both pipelines now plan with
  `looper-dispatch plan`, but from two files: `ci/tacplus-dev.gitlab-ci.yml` (its nightly
  scan planned as a job per repository) and `ci/instance.gitlab-ci.yml` (its nightly scan one job over
  `LOOPER_SCAN_REPOS`). The instance's scan could be the plan's too (a `LOOPER_SCAN_REPOS` filter on `forge_repos`),
  and the two files one. Neither file is linted by a test yet ("Check
  the CI files' rules in a test" below).
- **Fewer GitLab requests for the blockers' states** (2026-11-01, #29): on GitLab `forge_issue_states` asks once per
  distinct blocker (REST), where GitHub's is one GraphQL query. gitlab.com allows 2000 authenticated requests a
  minute, far above a pass's, but one aliased GraphQL query (`project(fullPath:) { issue(iid:) { state } }`) would
  match GitHub's shape if the group grows.
- **Keep gitlab-runner-mgr's config here** (2026-10-31, #43): the runner entries (`[runners.autoscaler]`: #42's keys,
  #43's `instance_ready_command`) and the instance templates are README snippets that the hub applies by hand,
  and nothing checks that the manager matches them. A `runner/config.toml` (tokens as placeholders) and a hub
  check that diffs it against the manager and lists each group's template would keep the record honest. The README
  also says the runner entries connect as `username = "runner"`, but the workers' docker socket is group `fleeting`
  and the startup-script's comment says the manager connects as `fleeting` (seen on a worker, 2026-10-31). One of
  the two is stale, and only the manager's config.toml can say which.
- **Pin the bake's Docker** (2026-10-31, #43; **superseded** 2026-11-03: the pools boot a pinned
  Container-Optimized OS and nothing is baked, roadmap `decisions/builds-in-containers-2026-11-03.md`, looper#67
  closed): `runner-image build` installs the newest `docker-ce` from Docker's
  apt repository, so two bakes a month apart differ, and a bad Docker release reaches the workers by the monthly
  schedule (the boot check catches only a Docker that does not start). Pinning the version in `runner/startup.sh`
  (bumped by a looper issue) would make each rebake a change on main; deprecating the newest image is the rollback
  meanwhile.
- **Stop a job's containers when it ends** (2026-10-31, #42): a worker per job (`max_use_count = 1`) deletes a
  failed job's containers with its VM, but nothing in the job stops them itself: a VM the manager fails to delete,
  or any later return to reused workers, brings orphans back. `looper-docker` could label each container
  `looper.job=<CI_JOB_ID>`, and `repo-looper` remove its own on exit and, at a job's start, every one whose job
  GitLab no longer runs. That costs the job API reads, and the label holds only for the model's `docker`.
- **The lander's processes out of the models' reach** (2026-11-03, #61): every model runs as root in the job's
  one PID namespace, beside the parent, the lander and the other children, so any model can signal any of them.
  `looper-pkill` (the model's `pkill`) spares what its run did not start, and rule 4 asks for a PID, never a
  pattern, but `kill $(pgrep -f 'just gates')`, `kill <pid>` of another run's process, or a process started with
  a cleared environment are not guarded. A boundary needs either a PID namespace per model (`unshare --pid`, which
  the job's container refuses without `CAP_SYS_ADMIN`; the runner's docker config could grant it), with
  `--land` finding the lander by a file rather than `kill -0 $LOOPER_LANDER_PID` (see tacplus#200's land, above),
  or each model as its own non-root user, with the docker socket, its worktree and its credentials made its own.
  Seen twice on tacplus#222 (tacplus#256's and tacplus#283's models, 2026-11-03), whose land passed its gates when
  they were cut off. Done in #68 (2026-11-03): each child's model as its own user, docker through a broker
  (README, Credentials).
- **The land's gates as a user of their own** (2026-11-03, #68): a model runs as its own user, but the land's
  gates run its commits (its tests, its gate map's commands, `--gates CMD`) as the job's user, which holds the
  withheld credentials and the Docker socket: what a model cannot read itself, a test it lands can. Since #90 that
  job (the verdict job) holds the report app's token, not the manager's, and its gates' environment none of the
  job's credentials; the user still owns them on disk. The gates
  could run as a gates user per land (its clone, no socket but a broker of its own, the credentials out of its
  environment), as the model does; the push and the comments after them stay the lander's.
- **The model's users across jobs** (2026-11-03, #68): `repo-looper` makes `looper-<issue>` when the child starts
  (its uid and gid the first free id of the reserved range, #69) and chowns its worktree and home each time, so a worker reused by a later
  job, whose container numbers the users afresh, cannot hand one issue's files to another's model; nothing deletes
  the users, which end with the job's container. A fixed uid per issue (within that range) would make that
  independent of the order the children start in.
- **Warm caches for the models' users** (2026-11-03, #68): a model's home is its own, so its Go module and build
  caches, cargo's registry (`CARGO_HOME` in its home), npm's, Maven's and tacplus's start empty each run, where the
  job's user had one cache for every child: more downloads and longer first builds. A seed each home starts
  from (a copy of the job's caches, or a module proxy and a registry mirror on the runner) would keep the runs
  apart without the cost.
- **Room for the land's gates** (2026-10-31, #41): the lander runs a land's gates in the parent, unlimited, while
  the children go on; the child whose land it is waits meanwhile, so its share is mostly free, but a gate heavier
  than a child (Kani) can still press the VM. The capacity could keep one child's memory for the lander, or the
  lander run the gates through `looper-docker` with a land's own limit.
- **Verify-run follow-ups** (2026-11-05, #74): a red verification is filed by the nightly scan, so a bug can wait up
  to a day after a red nightly or a red release; a credential the build project may use to write issues (the
  tacplus-reader app with `issues: write`, which would break "a build holds no credential that can change a
  repository" only for issues) would file it at once. And the scan reads only `verify-<repo>/latest`: two red runs
  between two scans file only the last.
- **Wrapped issue text when the model reads it again** (2026-10-31, #40): the prompt carries the issue's text in
  nonce blocks, but a comment posted during the run, a linked issue or a pull request the model reads itself
  (`gh issue view`) comes unwrapped: there only the prompt's rule (its author's association) stands between it and
  the run. A `repo-looper --issue-text N` the model calls instead (the same blocks, the run's nonce from its
  `.nonce`) would carry the provenance to those reads too. Done in #219 (2026-11-22): `--issue-text` and
  `--pr-text`, which the prompt's rules send every later read through.
- **Limit who may comment on the public repositories** (2026-10-31, #40): GitHub's interaction limits (org or
  repository: collaborators only, renewable for up to six months) would stop strangers' comments at the source,
  where looper#40 only marks them as data; it also stops legitimate outside reports, so it is Jody's call, maybe only
  on the repositories whose loopers push. Put to Jody with #219's suggestion (2026-11-22).
- **A land's time across jobs** (2026-10-31, #38): the lander's estimate is the repository's last land that passed
  its gates, kept in `LOOPER_WORK/<repo>/land-seconds`, which a fresh runner VM does not have: a job's first land uses
  `LOOPER_LAND_MINUTES` or the built-in default (70 minutes for tacplus, 30 for the others). Recording each land's
  time where the next job reads it (a git note on the landed commit, say, or the job's cache) would make it the
  repository's real last land, and would let `--job-timeout` size a job for its children's lands too.
- **ROADMAP.md guard that a model cannot skip** (2026-10-27, #13): repo-looper refuses a push touching ROADMAP.md
  with a pre-push hook in its checkout, which `git push --no-verify` skips. Main is protected since #83 (only the
  manager writes it, after its gates). Once reviews are wanted (README, Later),
  require Jody's review for ROADMAP.md (CODEOWNERS); until then, repo-looper could also check the run's pushed
  range (`head_before..head_after`) after the run and mark the issue `looper:stuck` if it touched ROADMAP.md.
- **Pin the planning-files check to the caller's ref** (2026-10-27, #13): the reusable workflow checks out
  `planning-files-check` from tacplus-dev/looper `main`, whatever ref the caller pinned; fine while every caller
  uses `@main`, wrong if one pins a tag.
- **Patch tags on release branches** (2026-10-27, #14): a bug's backport pull request names the patch tag to cut
  once it merges, but nothing cuts it; a release-branch workflow (or the looper, on the merge) could tag it.
- **Check that a bug's patch shipped** (2026-10-27, #14): the patch release is the prompt's rule; repo-looper could
  comment when a run closes a bug in a released repository without a new tag on main.
- **Hold the proposal run to PROPOSALS.md** (2026-10-27, #14): a feature that is not on a roadmap is only proposed,
  but the guard is the prompt; repo-looper could refuse (pre-push hook) any push from that run touching other files.
- **The scan's label guard by issue number** (2026-10-27, #14): after the nightly scan, issues numbered after the
  newest one before it are taken for the scan's; one a person opens during the scan would get `bug` or lose
  `approved` too. Filing through a wrapper that records what the scan filed would make it exact.
- **Priority within a capacity-short pipeline** (2026-10-30, #31): the order holds only as far as GitLab starts
  pending jobs in creation order. A `priority:high` issue whose repository's job is already pending behind its
  `resource_group` waits for it; a separate high-priority runner tag or GitLab job priorities would make it firm.
- **A run's limit within its job's timeout** (2026-10-27, #16): a planned job whose issue was taken meanwhile works
  the oldest ready issue instead, but keeps the job timeout computed for the planned one; if the new issue asks for a
  longer `Timeout:`, GitLab stops the job before the model's limit (its work survives as a checkpoint).
  repo-looper could cap the run's limit at `CI_JOB_TIMEOUT` less the hour it reserves.
- **An orphan's last checkpoint and its retry** (2026-10-28, #21): a run whose job GitLab no longer runs stops within
  one `LOOPER_JOB_POLL` and checkpoints to `looper/<repo>-<n>`; a retry that has already resumed from the branch
  meanwhile overwrites that checkpoint with its own (force-with-lease against what it read), losing at most that
  interval's work. The retry could wait one poll interval before resuming when the job it retries was the issue's
  last checkpointer (`CI_JOB_URL` is in each checkpoint's record), or merge a newer orphan checkpoint in.
- **The job poll and the job token** (2026-10-28, #21): with only `CI_JOB_TOKEN`, an orphan is told by GitLab
  refusing the token (`GET /job`, HTTP 401) after it was accepted; a token that never worked (an instance that limits
  job-token API access) leaves the poll blind and the run going. `GITLAB_TOKEN` (read-only) in the looper jobs'
  variables makes it exact (`GET /projects/:id/jobs/:id`), and is worth checking in the GitLab project's settings.
- **Say why a Blocked-by outcome was rejected** (2026-10-29, #22): an outcome naming a closed or missing issue, or
  the issue itself, is rejected whole and the issue is `looper:stuck` with the generic "ended without finishing"
  comment; naming the rejected blocker and the reason in that comment would save the person a trip to the run record.
- **A narrower credential for the kicker** (2026-10-29, #24): the issue asked for a project access token with `api`
  scope, held as a protected project variable; gitlab.com's Free tier does not offer project access tokens (an Owner
  gets "does not have permission"), so the kicker uses the group's `GITLAB_TOKEN`, which already has `api` and
  `write_repository`. A pipeline trigger token (protected project variable, `POST /projects/:id/trigger/pipeline`)
  could only start pipelines; the kicker would still need a read token for the jobs. Or a paid tier's project token.
  Done in #25 (2026-10-30): the trigger token for the start, a `read_api` bot for the reads (README, Credentials).
- **The model reads its parent's environment** (2026-10-30, #25): `repo-looper` withholds the GitLab credentials from
  the model's environment, but the model runs as the job's user, so `/proc/<parent>/environ` still holds them; and
  every `curl -H "PRIVATE-TOKEN: ..."` puts its token on a command line any process of the job can read. Running the
  model as another user (or in a sandbox without the job's processes), and headers from a file (`-H @file`), would make
  the withholding a boundary; until then the tokens' reach is (README, Credentials). Done in #68 (2026-11-03): the
  model as its own user, `repo-looper`'s GitLab reads with `-H @<(...)`. Still open: `looper-dispatch`'s
  `curl -H "PRIVATE-TOKEN: ..."` (the kicker's and the plan's jobs, no model beside them).
- **Rotate the bots' tokens** (2026-10-30, #25): `tacplus-looper-bot`'s token and
  membership expire within a year; nothing reminds anyone. A scheduled check of `GET /personal_access_tokens/self`
  (`expires_at`) filing an issue a month ahead would.
- **Whether fleet-seatrials' key material counts as exposed** (2026-10-30, #25): the jobs' former `GITLAB_TOKEN`
  (`api`, Owner) could read fleet-seatrials' protected variables, `FLEET_CRYPTO_YAML` among them, since they were
  stored. Jody decides whether to re-key (a fleet re-init, `deploy/init.sh` in fleet-seatrials).
- **The kicker holds a worker around the clock** (2026-10-29, #24): its job runs 57 minutes of every hour on the
  autoscaled arm64 runner (t2a-standard-8 workers, size 0 at rest before), in the full looper image, for a few `gh`
  and `curl` calls. A small runner of its own (a tag on the manager VM, say) or a slim image would cost a fraction;
  a paid tier's 5-minute schedules would let a one-pass job end in seconds.
- **The loopers' GitHub budget** (2026-10-29, #24): every looper job, the plan, the scans and the kicker share
  `GH_TOKEN`, and so one user's 5000 GraphQL points an hour (the Mac's `gh` login too, while it runs the old kicker).
  The kicker's pass used about 270 (now three requests); on 2026-10-29 the budget ran out at 06:36 and a run's own
  `gh` calls failed with it. A GitHub App installation token for the loopers (5000+ an hour of its own, per
  installation) would take them off a person's budget; `repo-looper --list` could also use `ready_by_repo`.
- **Pin the build pipeline's own image** (2026-10-29, #17): `ci/build.gitlab-ci.yml` runs plan, status and publish
  in `ghcr.io/tacplus-dev/looper:main`, a moving tag, and that image carries the claude CLI (inert there: the build
  project holds no Anthropic credential). A digest written by the image workflow, or a slim `looper-build` image
  (git, curl, jq, openssl, gcloud, buildx), would make the orchestration as fixed as the gates' image.
- **Keep ci/build.gitlab-ci.yml in step with the build project** (2026-10-29, #17): it is copied into
  gitlab.com/tacplus-dev/build by hand (as fleet-seatrials' is). A job of the looper pipeline, or the image workflow,
  could commit it there when it changes on main, or the build project could `include:` it from a project that
  mirrors this repository.
- **Line tags for released images** (2026-10-29, #17): publish pushes `<repo>:X.Y.Z` only. The services' GitHub
  release workflows also move `X.Y` (scripts/release-tags.sh) for fleets that pin a line; a step after publish,
  through the same federated token, could move it when the release is its line's highest.
- **Private dependencies in a release image** (2026-10-29, #17): publish's build (`buildctl`, or `docker buildx build`) gets no credential,
  so a Dockerfile that fetches private tacplus-dev modules cannot. A BuildKit secret (`--secret id=github,env=...`)
  holding the read-only token would give it one without it landing in a layer.
- **Gates that need the reader app's key** (2026-10-29, #17): the gates job mints its read-only token, then deletes
  the app's key file before the repository's code runs, because the key could mint tokens with the app's every
  permission (commit statuses). Scoping `TACPLUS_READER_APP_KEY` to environments that only plan, status and publish
  declare would keep it from the gates job altogether; the gates would then need their token from elsewhere (a
  short-lived token passed in a masked, expiring way).
- **The build trigger's owner needs Maintainer** (2026-10-29, #28): the reports and managers start
  `tacplus-dev/build` with a trigger token (#71) owned by a bot that #28's D5 made a Developer there. GitLab runs a
  triggered pipeline as the token's owner, and on a protected main only a user allowed to merge to it may run one; GitLab Free grants that by role, so the bot
  must be a Maintainer of `tacplus-dev/build` (its token is revoked once the trigger exists, so only the trigger token
  is stored). Alternatives: let Developers merge to build's main (they could then merge changes to its CI), or have the
  build project watch pull requests itself.

- **Size the job for what fills a slot later** (2026-10-30, #33): `--job-timeout` now sizes the job for the
  longest limit among the issues ready at planning time, so they can all start together; an issue that becomes ready
  later, or one that waits for a free slot and then needs the whole limit, starts only if it still fits the job's
  remaining time. Sizing for a second round (the longest limit plus the next one's, at most 11h) would trade that for
  a job held longer when a run hangs. `looper-dispatch plan` takes the timeout from `--job-timeout`, so it needs no change.
- **The plan's areas, kept** (2026-10-30, #32): each plan asks the model about every running and candidate issue
  again (tokens are not the concern, but a plan takes minutes). The parent could keep each issue's areas from its
  first plan and ask only about the new ones, and the record could show how well the areas matched what landed
  (`git diff --name-only` of each child's commits), to tune the planning prompt.
- **A landing lock across jobs** (2026-10-30, #32): the landing lock is a file lock in the job's work directory,
  which serializes the children of one parent; one parent per repository (the `resource_group`) is what makes it the
  repository's. A second writer of main (a person, the scan's PROPOSALS.md commit) only makes a landing rebase and
  retry. If a repository ever gets two parents, the lock would have to be on GitHub (a merge queue, or a ref the
  landing creates and deletes).
- **The landing guard is a hook** (2026-10-30, #32): a push to main from a child's worktree other than `--land` is
  refused by the checkout's pre-push hook, which `git push --no-verify` (or setting `LOOPER_LANDING`) skips, as with
  the ROADMAP.md guard (above). Main's protection with a required check (the build pipeline's status, #17) would
  make "broken work never lands" hold for any push.
- **Time a land out of the model's limit, not only out of its loss** (2026-10-30, #34): the parent's lander now owns
  every land, so a child's limit no longer loses a finished fix; but the model still waits for the lock and the gates
  inside its limit, and when the limit fires first the next run (a later job) only comments and closes. The child's
  limit could pause while its land is queued or running (the watchdog already sees it), or the parent could finish
  the issue itself after landing it when the run's last checkpoint says nothing else is left.
- **Size the job for the lands left queued** (2026-10-30, #34): the parent waits for the lander before the job
  ends, inside the hour the job keeps for itself; with full gates over an hour (tacplus, 2026-10-30) a queue of two
  can outlast it. `--job-timeout` or the plan's deadline could count a land per child (the repository's last gates
  time, say).
- **A transient read failure is not stuck** (2026-10-30, #34): a feature whose platform roadmap cannot be read is
  still `looper:stuck`; a GitHub hiccup there needs no person. It could stay `approved` and be retried a few times
  before it is held.
- **Let the build image's launcher pick tacplus** (2026-10-30, #27): the wrapper now downloads, verifies and
  caches the release itself, as tacplus's `images/tacplus.sh` does, because `build:2.5` has no launcher (it came
  with tacplus#193, from 2.6) and the launcher refuses a repository without `tacplus.lock` (none has one yet, opa
  included). Once every supported line's build image has the launcher and the repositories pin, the wrapper could
  run the image's own `tacplus` and drop its copy of that logic.
- **The smoke's tacplus line** (2026-10-30, #27): `looper-smoke` generates Go at the image's own line
  (`LOOPER_TACPLUS_LINE`, the Dockerfile's `TACPLUS_LINE`); a repository on an older supported floor (2.4) is
  covered only by the wrapper's test. It could loop over every supported line.
- **Size the job when it starts, not when it is planned** (2026-10-30, #35): `--job-timeout` reads the issues when
  the plan job runs; a `Timeout:` line added while the job waits for a runner now only shortens that run (capped), and
  the next job resumes it. The kicker could re-plan a pending job whose issues' limits grew.
- **Check the CI files' rules in a test** (2026-10-31, #36): no test reads `ci/build.gitlab-ci.yml`, so
  which pipeline shapes its workflow and job rules admit (a push: none; `(repo, sha)`:
  the build; `smoke: true`: only `macos-smoke`) is reviewed by hand. GitLab's CI lint (`POST /projects/:id/ci/lint`,
  `dry_run`) with a read token in the image's CI, or a small rules evaluator in a test, would catch a rule that lets a
  smoke run report a status or a push create a pipeline.
- **Close an idle-after-landed issue in the same run** (2026-10-31, #37): a run that goes idle after its fix landed
  now stays `approved` and the next run only comments and closes, a whole run (worktree, prompt, model) for two
  `gh` calls. When the run's last checkpoint says only "comment and close" is left, the looper could post the
  landed range and close it itself; it needs a reliable reading of the checkpoint (a structured "left:" field
  rather than free text). Also open: an idle run that only checkpointed a new step, nothing landed or queued, is
  still `looper:stuck` (#34's rule); if headless sessions going quiet is the harness, not the model, it could
  resume instead.
- **Release a conflicting issue once the land-pending one has landed** (2026-10-31, #39): the plan now ranks a
  land-pending issue first between conflicting issues, and a conflicting issue waits until that child ends,
  which is after its land and its model's comment, any patch release and backports. Its land is what the
  conflict is about: the parent could plan again when the child's prior land lands (`land_prior`'s outcome) and
  start the conflicting issue then, from the new main. It needs the child to tell the parent (a file in the
  lands queue, say) and a rule for a land-pending issue whose model then changes more code.
- **Find how tacplus#200's land left the parent's queue** (2026-10-31, #44): the watchdog counts a queued or
  running land as activity, so #200 could only go idle at 20:05Z with its request no longer `N.req` or
  `N.running`. The one path in the code that takes it without an outcome is `land_wait` landing it itself when
  `kill -0 $LOOPER_LANDER_PID` fails (`N.taken`), which a model whose processes cannot see the parent's (a PID
  namespace) would always take. #44 makes any end with the run's `land` still `state=queued` land-pending; open:
  read job 17633047780's log (`[lander]`, "landing here") to confirm, then have `--land` find the lander by a
  file it refreshes rather than by its pid, count `N.taken` as a running land in the watchdog, and have a land
  the model's process ran report on the issue like an orphaned one.

- **Gate sets beyond the land** (2026-11-01, #48): only the lander scales the gates to the diff. The build pipeline's
  `gates` job (`looper-build`) always runs `just gates`: it gets a commit, no base. A `base` input (the PR's base)
  and the same `gates.yaml` reading in `looper-build` would let a kernel docs change build in minutes; a release build
  (`tag`) would stay full. `looper-build` is self-contained (no looper-lib.sh), so the map's reader would be
  embedded there too, or moved to a file both carry.
- **A link check and a secrets scan in this repository's docs set** (2026-11-01, #48): its `gates.yaml` `docs` set
  runs only `planning-files-check`; tacplus's design has a link check and a secrets scan too, but the image has
  neither tool. #49's scanners (gitleaks) are the natural home.
- **Preview a land's gate set** (2026-11-01, #48): a `repo-looper --gate-set [BASE]` that prints the set, why and
  its command for the current checkout would let the model verify with exactly what its land will run.
- **Trace propagation in Java handlers** (2026-11-02, #51): `looper-trace` reads Go and Rust and only names the
  Java files (kernel, stratum, eventbus are Java), so their handlers rest on the model's reading. A Java reader
  (grpc-java's `ImplBase` methods, `setTraceId(request.getTraceId())` on the builders, JUnit tests) would make the
  floor the same for all three service targets.
- **Calls through a handler's helpers** (2026-11-02, #51): `looper-trace` sees only the client calls in the
  handler's own body; a helper it calls with the request (mailbox's `RecordPlaneStore`, which the check flags as
  handlers of their own) is read by the model. Following one level of same-file helper calls, the inbound message
  or its `trace_id` passed in, would name the real handler in the finding.
- **Seams that take only references and a trace_id** (2026-11-03, #66): `looper-trace` reads a function taking a
  `trace_id` parameter as a seam only when it also takes a message by value (mailbox's `insert_if_absent`); one
  taking only references (mailbox's `get`, oauth's `exchange_token`) is still not read, so a dropped trace in it
  is not seen. Reading every function with a `trace_id` parameter and a client call would flag oauth's
  `exchange_token` (no test reaches it with a `trace_id`; its one caller passes `""`). Its coverage lookup also
  follows callers by name only, so a seam named like a common method (`get`) is credited by almost any test.
- **USER.md's propagation test example per language** (2026-11-02, #51): the rule points at USER.md's pattern for
  the test, but USER.md's Distributed Tracing section shows only the propagation, not the test; tacplus#265 adds a
  test example per language, and is parked until the trace huddle with Jody. Until then the fixture in
  tests/looper-trace.test.sh is the nearest example (a fake downstream client recording the request it got).
- **The first scan findings** (2026-11-02, #51): run by hand on tacplus-dev's services, the check flags
  gateway's `mint_token`/`mint_x509_cert` (proxies, with no propagation test), oauth's `mint_callback_tokens` (no
  propagation test) and mailbox's record-plane calls (no `trace_id` anywhere in its source). The nightly scans file
  them as bugs once this lands; nothing was filed by hand.
- **The hub lints before it copies a CI file** (2026-11-05, #94): `looper-ci-lint` gates a land, but the hub's copy
  to GitLab (README, The pipeline file) is a manual PUT; running `looper-ci-lint` (or GitLab's `POST
  /projects/:id/ci/lint`) on the exact content first, and refusing on an error, would close the gap for a file that
  reaches GitLab another way. Shipping `looper-ci-lint` and its schema in the image would let the hub run it anywhere.
- **Lint each CI file in its own project** (2026-11-05, #94): with `GITLAB_TOKEN`, `looper-ci-lint` sends only
  `ci/tacplus-dev.gitlab-ci.yml` to GitLab's lint API (project 88136765); `build`, `looper` and `instance` are linted
  offline only, their projects' ids not mapped (and `instance` is on SeaBeam's group). Mapping them, and checking a
  token with the `api` scope reaches the land's gates, would make GitLab's own verdict the gate everywhere.
- **Refresh the vendored CI schema** (2026-11-05, #94): `ci/gitlab-ci.schema.json` is GitLab's `ci.json` at
  a38e1992; a keyword GitLab adds later is refused offline until it is refreshed. The nightly scan could compare it
  with GitLab's current file and propose the update.
- **The published image's binaries, nightly** (2026-11-16, #167): the `Dockerfile`'s last step reads the looper
  image's Go binaries with `govulncheck -mode=binary` (`looper-scan image`), so an advisory published after main's
  image was built waits for the next land's image build, or the nightly agent scan by hand. A nightly run of
  `looper-scan image /` in main's published image (the nightly `security-looper` job already runs in it), its findings
  published beside the tree's, would put those under the same deterministic floor. A release's published image could
  have the same scan beside its SBOM (`looper-build sbom`, of `image.tar`), though its build already ran it.
  `image.yml` could pass `--build-arg REVISION="$GITHUB_SHA"` so the scan's summary names main's commit (it says
  `unknown` there): a change under `.github/workflows/` a person pushes, the looper's credential has no `workflows`.
- **A secret's identity that survives a moved line** (2026-11-12, #120, #129): a gitleaks finding's id is
  `<path>:<rule>:<line>` (looper-scan, README: Security checks), both for `new` and for an exception's `id`. So an
  unchanged fixture that moves is a new finding: #120's withheld `GITLAB_TOKEN` fixture at
  `tests/repo-looper.test.sh:2253` came back as a new CRITICAL at `:2290` once 4ade983 (#105) added lines above it, and
  any dated exception for a secret would stop matching on the next edit above it. Keying `new` (and accepting an
  exception's id) on gitleaks' own `Fingerprint` without its line, or on the path, rule and a hash of the matched
  secret, would keep a moved secret the same finding; the line stays in `where`. #129's one issue per cause is the
  issue-side half of the same noise.
- **The release jars' scan, cached and bounded** (2026-11-13, #147): every security run of a repository with release
  jars now runs `trivy rootfs` on them, so a land's security job downloads Trivy's databases (its Java database is
  some hundreds of MB) as a nightly's does, and the gates' `built/` artifact carries the jars (a shaded service jar
  is tens of MB, GitLab's artifact limit applies). A cache of `~/.cache/trivy` on the security job (keyed by the day)
  would spare the download; a jar over the limit would need another way to the security job (the gates' Syft SBOM
  of it, say, scanned by `trivy sbom`).
- **The build project's CI file checked against ci/build.gitlab-ci.yml** (2026-11-11, #127): gitlab.com/tacplus-dev/build's
  `.gitlab-ci.yml` is a hand copy of `ci/build.gitlab-ci.yml`, and a copy that lags (an input #71 or later added and
  the copy lacks) refuses every trigger with a 422. #127 could not tell whether gateway's 422s were the empty gates
  input or such a drift: no run holds a token that reads the build project's files. A nightly (the recap's job, say,
  with a `read_repository` reader) comparing the two and filing a bug on a difference would catch it before a land
  does; since #127 the trigger's refusal carries GitLab's body, which names the input.
- **The looper project's CI file written by a job** (2026-11-28, #277): gitlab.com/tacplus-dev/looper's `.gitlab-ci.yml`
  is still the hub's hand copy of `ci/tacplus-dev.gitlab-ci.yml` (README, The pipeline file); since #277 a land that
  changes it says so in its verdict and is labelled `looper:hub-copy`, but stays not live until the copy (#274's
  change ran three hours after its merge). #277's better fix: a job, the kicker's hourly pipeline say, that compares
  looper main's file (GitHub, no credential) with the project's, lints main's with GitLab's `ci/lint` (`valid: true`,
  `looper-ci-lint`'s request) and only then commits it as the project's `.gitlab-ci.yml`, as tacplus-dev/cloud's
  gitlab stack writes build's (`gitlab_repository_file`, linted by its `ci/build-ci.sh`). What it needs and #277 could
  not settle: a credential that may write the project's protected main, which none of its jobs holds (`GITLAB_TOKEN`
  is a Reporter's `read_api`; gitlab.com Free has no project access tokens), made by cloud's gitlab stack under the
  secrets-by-pipeline rule and scoped to that job's environment alone; and the trust it adds, any green land on
  GitHub main rewriting the pipeline that holds the project's credentials without the hub's look. Or the project's CI/CD
  configuration path set to the raw file on main (roadmap suggestion 2026-11-19). The hub-only jobs in the live file
  (`looper-vm-diagnose`) belong in `ci/tacplus-dev.gitlab-ci.yml` first, or the first write drops them.

- **A nightly's red gates set a commit status on main** (2026-11-16, #164): the child pipeline's `gates-failed` job
  (looper#148) is written for every kind of build, a nightly's too, so a nightly whose gates fail sets
  `tacplus-dev/build` failure on main's head, though the build pipeline says a nightly "sets no commit status: it is
  no commit's verdict" (and `security-failed` is already left out of a nightly's, looper#144). The fan-out runs each
  repository's nightly exactly as before, so this is unchanged by #164; leaving `gates-failed` out when
  `BUILD_NIGHTLY` is true would match the promise. A `bug` to file once confirmed it is unwanted (a red main may be
  a status someone reads).
- **The fan-out starts every repository's nightly at once** (2026-11-16, #164): one schedule now plans about 25
  nightlies whose gates and scans all start together on the spot pool, where 25 schedules could be spread over the
  night. If the pool's scale-up or the registry's pulls suffer, a `resource_group` per slot, or the plan writing the
  children in waves (`needs` on the previous wave's triggers, with `when: always` so a red one still stops none),
  would spread them.
- **An exception scoped to where the finding is** (2026-11-16, #166): a `security-exceptions.yaml` entry names an
  id only, so GO-2026-6859, accepted for the docker CLI alone (a client: the server-side crash is not reachable),
  would accept it in any binary or tree the scan reads, gosec's or glab's (#159) should they regress. Once the scan
  reads the image's binaries (above: "Scan the looper image's own binaries"), an optional `where` key (a path or
  prefix the finding's `where` must match) would keep an exception to the place it was decided for.
- **The image scan reads the docker CLI's plugins too** (2026-11-17, nightly scan, #167, #177): `looper-scan image`
  reads the Go binaries under `/usr/local/bin` only. The base image's `docker-buildx` and `docker-compose` are in
  `/usr/local/libexec/docker/cli-plugins/`, so their advisories go unread. `trivy image` of
  `ghcr.io/tacplus-dev/tacplus/build:2.6` lists `github.com/docker/docker v28.5.2+incompatible` in docker-buildx
  (GO-2026-5746, GO-2026-5617, GO-2026-5668, GO-2026-4883, two of them HIGH). They are moby daemon advisories, so
  govulncheck's symbol reading would probably find them not called by a client, but no scan says so. Adding
  `/usr/local/libexec` (or every ELF in the image the `Dockerfile` installs) to the binaries it reads would put them
  under the same policy. Since #73 no model has a docker at all; the CLI stays in the image for the looper's own
  use (the `tacplus` wrapper, a looper VM's local builds).
- **The recap says when `build.lock` lags main's image** (2026-11-20, nightly scan, #203; like #163 and #200 for
  `ci/`): `build.lock` pinned the image of a691d64 (2026-11-03) for 17 days, with 134 HIGH/CRITICAL advisories that
  main's image had fixed, and no check noticed. The build's security checks scan the source and the Dockerfiles'
  base images, never the image that pin names, and the recap's image check compares `:main` with `main-<sha7>` only.
  The recap (or `looper-scan`'s nightly) could read the pin's `org.opencontainers.image.revision` and say how many of
  main's commits, and how many days, it is behind main's attested image, past a threshold (a week, say). It could
  also trivy-scan the pinned image under the image build's policy, so a stale pin is a finding instead of a scanner's
  chance discovery. The same holds for `ci/`'s pins.
- **A build job's dockerd, checked in the cluster** (2026-11-29, #290): a gate set with `docker: true` gets a
  privileged `docker:dind` service in its gates job, on `BUILD_DIND_TAGS` (`arm64, build-dind`), tested here with a
  stub docker only. Unchecked until tacplus-dev/cluster's runner of that tag exists and tacplus's `images` set
  declares the key (the halves filed from #290): whether that runner's services share the job's build directory
  (`just images` runs `docker run -v "$PWD:/src:ro"`, a path of the job's container that dind must see at the same
  path), and whether the service's resources (the `docker build` of tacplus's base and build images runs in dind,
  not in the gates container) are sized for it. Until then such a build pends on that tag, and the manager's
  "no runner" (`LOOPER_BUILD_START`) leaves its land queued.
- **The dind runner's priority** (2026-11-29, #290): every gates job with `docker: true` runs on the one
  `build-dind` runner, a land's, a report's and a nightly's alike, so a report build's images gates are not
  preemptible by a land's as `build-report`'s are (#209). A `build-dind-report` entry (BUILD_DIND_REPORT_TAGS) would
  restore it, if image sets come to fill the pool.
- **`BUILD_DOCKER_TAGS` names a pool that is gone** (2026-11-29, #290): `build-docker` was the VM build pool's tag
  (tacplus-dev/cloud#70), and tacplus-dev/cloud#11 (closed 2026-11-27) removed every VM outside GKE; no in-cluster
  runner holds it (tacplus-dev/cluster's gitlab-runner/runners). So a release's publish while `BUILD_BUILDER_IMAGE`
  is empty has no runner. #172 sets the builder image (2026-12-01), so none is; the fallback could go with it.
- **A looper VM's local build could spare the sidecar** (2026-11-29, #290): #267 starts a dockerd for every local
  build; the gate map's `docker:` now says which sets need one, so `looper-vm` could start it for those alone.
- **The hub's `looper-vm-diagnose` prints the KICK section, and the loopers read it themselves** (2026-12-02, #365;
  tacplus-dev/cloud#153): #365 adds `looper-vm kick-lines` (the check machines' orchestrator's lines and a check
  machine's own, from tacplus-ci's Cloud Logging) and a manual `looper-vm-diagnose-kick` job in
  `ci/tacplus-dev.gitlab-ci.yml`, which works only once `ci/` pins a looper image that has it and the hub copies the
  file. The live `looper-vm-diagnose` is hub-only, so no looper can add the section to it: the hub adds one line,
  `looper-vm kick-lines --since "<its window>" --group check-tacplus`, and moves the job into `ci/` (*The looper
  project's CI file written by a job*, below). Next: an hourly run of that section published where `looper-recap`
  reads it (as the VM run records are), so that `check-lag/<repo>` names the cause, and the looper VMs' account given
  `logging.viewer` on the merger's and check machines' logs alone, so that a report reads them in its run. Why: #365
  and cloud#143 were each worked without the one line that says why, and the cause of #365's idle machine is still
  unread.
- **A check machine sizes its build slots from its own builds' times** (2026-12-02, #365): #365 sets a check
  machine's `LOOPER_VM_BUILDS` to half its CPUs, from one day's numbers (three at once on check-tacplus-dev's 4 CPUs,
  each 70 to 108 minutes, two to three gates' age, at 60 to 68% CPU: not CPU-bound, so memory or disk). The slots'
  ended lines already hold each build's run time and the gate's minutes are in `gates.yaml`: the parent could lower
  its slots by one while builds run over one gate's age and raise them while they finish well inside it, saying so
  in its builds line. Why: a fixed fraction is right for one machine type and one day's repositories; the check's
  bound (one gate's age) is the measure that matters.

## Promoted / declined
- **Tacplus main pins relocked with no issue, a red relock reported on tacplus** (2026-12-01, #344; parent
  tacplus-dev/tacplus#1154): promoted 2026-12-01 (ROADMAP.md 2d41470, part of tacplus#1154's approved scope; hub,
  2026-12-01), built by #344: a `tacplus: main` pin moves commit and image together to main-green's build, forward
  only, as an issue-less pull request from `looper/relock-main`, which the kicker builds and the merger merges, or,
  red, closes and reports on tacplus as one `bug` a range. Left: the merger's App (`tacplus-merger`) must be installed
  on tacplus-dev/tacplus with issues write for the red report (the design's question 3); until then its report is
  logged as refused and retried each pass, and the pull request stays open, red.
- **A VM's builds fetch crates through the crates.io proxy** (2026-11-30, #310; tacplus-dev/cloud#136): promoted
  2026-12-01 (ROADMAP.md, Jody decided the proxy on 2026-11-30) and built in #310: `looper-vm build` probes
  `LOOPER_CRATES_MIRROR`'s `config.json` and, on a registry's answer, writes crates-io's replacement into
  `.cargo/config.toml` above the checkout; otherwise one line and crates from crates.io. Its follow-up, a
  Dockerfile's cargo, is open above.
- **A security scan reused by what it scanned** (2026-11-30, #309; tacplus-dev/cloud#134, the bill): promoted
  2026-11-30 (ROADMAP.md b077510, Jody: "yes to both"), built in #309: a build's scanners' output stored in
  `security-<repo>` as `scan-<key hash>`, keyed by the tree, the gates' `built/` and `generated/`, the tools, the rules
  and `looper-scan`; a build of the same key within `BUILD_SCAN_REUSE_HOURS` (24) reuses it and runs the policy again.
  Where it differs from the proposal: only a build's scan is stored and reused (a release always scans, as the nightly
  does, and the nightly stores nothing a build would reuse, its tool set being another); the job count stays (each
  build keeps its now short security job: run-minutes fall, not jobs; a plan-time skip, the follow-up if jobs are what is
  billed). Left: the hub's census before and after.
- **Retire the managers, then the merge train and the GitLab land builds** (2026-11-30, #273; step 6 of
  tacplus-dev/roadmap decisions/agentic-dev-flow-2026-11-25.md): promoted 2026-11-30 (ROADMAP.md 2ac6521, Jody: "yes to
  both", the merger verified live), design on #273, not built. The managers cost about 1,500 job-minutes a day
  beside the VMs, the merger and the rolling check. They still do things nothing else does, so these must be moved or
  dropped first. Moved: every closed issue's HISTORY.md line is queued with the manager even on a VM
  (`queue_history`), and so are the releases' lines and the planning templates; the proposal moves all three into a
  nightly merge request. The nightly scan's relock and maintenance lands move to merge requests. Dropped: a VM
  repository's GitLab fallback report, which queues with the manager. Moved too: the ROADMAP.md check at merge. The
  merger does not have it (a green merge request changing ROADMAP.md merges unchecked today) and would get it.
  Dropped: gatemiss's and the recap's manager readers. Step 2 must keep the `looper/gates` status build, the merger's
  trust anchor, which is a build-project job, somewhere once the `build` runner and spot pool go (cloud#114, cluster#74).
  **Step 1 built** (2026-11-30, #273's merge request): no manager is planned or kicked, and no report runs in a GitLab
  job (a repository on no VM, or whose VM did not start, waits); `--land` off a VM refuses; `--manage`, `--verdict` and
  `--merge` exit 0, retired; the nightly scan commits the day's HISTORY.md lines (closed issues', recent releases')
  and missing planning files on main directly, as its PROPOSALS.md already was, instead of the proposed nightly merge
  request (no build to buy for a docs commit), and frees every `looper:landing`, telling an issue whose land was
  queued; the relock is a merge request; the merger holds a ROADMAP.md change `repo-looper --roadmap-allowed` refuses;
  a proposal run's `--land` on a VM opens a merge request (the gap found landing this entry). `LOOPER_MANAGERS=1` keeps
  the old flow whole, the hub's rollback and the tests', until step 2. **Left, step 2:** delete the train, the managers'
  modes, `LOOPER_MANAGERS` and their tests (well over 1,500 lines of `repo-looper` and most of
  `tests/repo-looper.test.sh`'s manager scenarios); the build project's land jobs, `build-light` and `build-report`;
  where `looper/gates`, release and nightly builds run (the design's option a, the rolling check's machines,
  recommended); the hub drops the `looper-manager` GitLab environment and its variables after a day with no manager
  job; then the comment on cloud#114 and cluster#74 that they block on.
- **Retire looper-docker, its broker and the host socket's path** (2026-11-03, #71): done in #73 (2026-11-26): `looper-docker`, `looper-docker-broker`, their
  test and the `looper-docker` user are gone; no model has a container runtime; an unpinned repository's report
  holds its issue stuck and its land is sent back, each saying to pin it first. The socket-gid guard (#68, #69)
  stays: a looper VM's looper holds the VM's socket for its local builds (#238). tacplus-dev/cloud#113 retires the
  runner pools whose job containers mounted the socket; the rootless image-build test moved to #172.
- **A child's memory as one cgroup** (2026-10-31, #41): moot since #73 (2026-11-26): no model has a container runtime, so there is no child's container to limit; a build's are the build job's or the looper VM's (#248).
- **The full gates as a model's user** (2026-11-03, #69): moot since #73 (2026-11-26): no model has a docker, so none runs the full gates; they are its builds' (build jobs, a looper VM's local builds).
- **The broker's path checks are check, then use** (2026-11-03, #68): moot since #73 (2026-11-26): the broker is gone.
- **Size a child by its issue, not its repository** (2026-10-31, #41; narrowed 2026-11-05, #74): moot since #73 (2026-11-26): a report's containers, the only thing its size limited, are gone.
- **The build pipeline's looper image re-pinned to one with release builds** (2026-11-26, #261): promoted for
  tacplus-dev/cloud#112 (the hub, for Jody, 2026-11-26) and done in #261 (2026-11-26): `ci/build.gitlab-ci.yml` pins
  main-7c1dc4d (`sha256:c3a8b379…`, verified with `gh attestation verify`), whose `looper-build` has #252's release
  builds, as the hub's correction asked. Its first suggestion, main-02e684b, predates #252. The relock moving this pin
  stays unproposed.
- **Branch releases published to tacplus-ci's release registry** (2026-11-26, #265; tacplus-dev/cloud#115, design B):
  promoted 2026-11-26 (the hub, on Jody's standing word: values in the CI file, a branch release with none refused,
  tags unchanged), built in #265: `ci/build.gitlab-ci.yml` carries `BUILD_RELEASE_REGISTRY`, `GCP_RELEASE_WIF_PROVIDER`
  and `GCP_RELEASE_PUBLISH_SA`; the plan writes them into a branch release's publish job. It takes effect when the hub
  copies a file pinning a looper image that has it, after cloud#115's `apply:ci` (with #261's re-pin, or after it).
- **Every gate map miss recorded when main's full check is red** (2026-11-26, #253): promoted 2026-11-26 (ROADMAP.md,
  at Jody's request) and done in #253: the nightly's gates record carries its last green and its reds in a row, and
  `looper-gatemiss` files a miss from it in the scan, its land read from the manager's verdict (its `looper-land`
  marker and text) rather than a new git note. The rolling check's part is open above.
- **Scan the looper image's own binaries** (2026-11-03, #62–#65, #47) and **The security checks scan the binaries the
  image builds** (2026-11-06, #101): done in #167 (2026-11-16): the `Dockerfile`'s last step, `looper-scan image`,
  runs `govulncheck -mode=binary` on every Go binary under `/usr/local/bin` under the tree's policy and
  `security-exceptions.yaml`, says which it read stripped and attributes a base-image binary (recorded by sha256
  right after `FROM`) to tacplus-dev/tacplus.
- **Report the image's revision against main's head** (2026-11-03, #58): done in #57 (2026-11-03): the recap
  compares `ghcr.io/tacplus-dev/looper:main`'s `org.opencontainers.image.revision` with main's head.
- **A manual macOS smoke job in the build pipeline** (2026-10-31, #36): `ci/build.gitlab-ci.yml` gets a `smoke`
  boolean input (default false) and a workflow rule for a web run on `main` with it set, whose pipeline holds only a
  manual `macos-smoke` job (tag `macos`, the Tart image `macos-tahoe-xcode:27.1`, no credentials) checking arm64,
  `sw_vers`, Xcode 27.x and Swift; the build's own jobs and publish get rules that leave it. It proves Jody's Mac
  runner before tacplus#195's `swift:` and darwin/arm64 `rust:` recipes rely on it. Approved, but no ROADMAP.md
  links it (tacplus's lists #195 only); the design and Jody's questions are on the issue.
  **Promoted** (2026-10-30, ROADMAP.md Next; built 2026-10-31, #36).
- **Syft 1.57.1, and drop `SYFT_XNET_VERSION`** (2026-11-13, #142; **done** 2026-11-15, #101, with OSV-Scanner 2.7.1): Syft v1.57.1 requires `golang.org/x/net v0.62.0`,
  the Dockerfile's own condition for dropping `SYFT_XNET_VERSION` and its replace. A mechanical bump, verified by the
  image's smoke and a `govulncheck -mode binary /usr/local/bin/syft`; it does not fix GO-2026-6905
  (github.com/blakesmith/ar, accepted in `security-exceptions.yaml` until 2026-12-13): v1.57.1 still requires it.
- **Report GO-2026-6905 upstream** (2026-11-13, #142): github.com/blakesmith/ar's `Reader.Next` accepts a negative
  member size and `Reader.Read` panics; no release fixes it and Syft requires it. An upstream fix (blakesmith/ar, or
  anchore/syft dropping it) is what retires the exception before it expires; a `replace` with a patched fork (as
  gitleaks' xz, #65) is the fallback if it does not come by 2026-12-13.
- **Scope looper's own GO-2026-6905 exception** (2026-11-17, #182): its entry has no `where`, so it accepts the
  advisory in every file and the report warns. The build's security job reads `security-exceptions.yaml` with the
  pinned looper's looper-scan, which refuses `where` until a release carries #182 (its build failed on it:
  `unknown key "where"`). Once looper pins that release: `where: "github.com/blakesmith/ar@* (/usr/local/bin/syft, **"`
  (the image's syft binary, read stripped or not). The same holds for every repository's entries (cluster#28,
  cluster#30, operator#40, oauth#31) and cluster's `ci/security.sh` mirror of `read_exceptions`, which accepts
  `where` only once it is changed in cluster.
- **The recap counts dropped STATE.md commits** (2026-11-11, #131): the manager logs `#N: dropped its STATE.md
  commit` when STATE.md was a land's only conflict; `looper-recap` reads `resolved its conflicts by regenerating`
  and `not merged (exit 3)` only, so a drop counts as a plain merge. Counting them beside the sent-backs would show
  whether the docs-only lands again they cause are worth a union or a regeneration of STATE.md instead.
- **repo-looper's pollers read a GitHub API error as "nothing yet"** (seen on #118, 2026-11-11). With the core rate
  limit spent (0/5600), `build_verdict` (`gh api .../statuses ... 2>/dev/null || v=""`) kept polling until
  "no verdict within 3h", and `--land`'s wait for the manager's verdict comment fed the error object to jq
  (`object ({"message":...) and string ... cannot have their containment checked`). Both should tell an API error
  (rate limit: wait for its reset; else say so) from an absent verdict. A `bug` to file once confirmed.
- **The split manager's verdict job as a train** (2026-11-15, #86): the merge train is the one manager's
  (`repo-looper --manage`). The manager split in two (#90: `--verdict` and `--merge`, for a repository whose gates
  would run beside the manager's token) still judges its lands one at a time onto `looper/staging`, each on its own
  gates. Its verdict job could stage the batch and run one gates command on the candidate as `batch_gates` does, and
  bisect in the same job, so an unpinned repository with the apps gets one build a batch too; or every repository
  pins its build image (its pin issue) and the split retires, as #90 foresaw.
- **The manager's own commits reach main without a build** (2026-11-15, #86): the train lands nothing on main
  without a green build of exactly that commit, but the manager's planning-file commits (`HISTORY.md: #N`, the
  templates) go to main by `land()`, docs only, unbuilt, as before. A docs-only build is cheap; if "main stays
  green" is to mean every commit, the HISTORY.md lines could ride on the next candidate instead (appended to the
  staging ref before its build), which also removes a push between batches.
- **A land staged twice counts from its second staging in the recap** (2026-11-15, #86): a land after a batch's
  culprit is staged again in the next batch, and `looper-recap` keeps the last `merging #N (..., queued T)` as its
  start, so the hours it waited for the manager (`waited_hours`) miss its first wait; its queued-to-landed time is
  right (from `queued=`). Keeping the first `merging` would count the wait whole.
- **Bisection builds the prefixes, not the halves** (2026-11-15, #86): the decision says "build the first half and
  the second half"; the train builds the candidate after the first half (a prefix of the batch, so its green lands
  as it is), and on green the candidate after the first half of the rest, and so on: ceil(log2 n) builds, each a
  commit main can fast-forward to. Building the second half alone (the later lands rebased without the first) would
  need another rebase and could land out of queue order; it is not done.
- **Reports' `--wait` is for tests and hands only** (2026-11-15, #86): a report's `--land` queues and returns, and
  the issue's next run, a whole model run, closes the issue once the verdict is in. That run costs a start (the
  clone, the prompt) for a comment and a close; a cheaper closer (the manager posting the report's closing comment
  from its last checkpoint and closing a `closes-on-green` issue itself) would save it, but changes who closes
  issues (the report's model does today, rule 8) and so is Jody's call.
- **A release published in its own pinned build image** (2026-11-16, #73): publish runs in one builder image for
  every repository (`BUILD_BUILDER_IMAGE`, a tacplus build image with rootless BuildKit, set by the hub), not the
  repository's pin, because no pinned image has `tacplus-image-build` yet (it ships with tacplus 2.7, tacplus#315),
  and publish needs gcloud and the embedded `looper-build`, which every build image has. Once the pins reach a line
  with it, publish could run in the repository's own pinned image, as the gates and the verification do, so a
  release's builder is its pin's (deterministic builds: the BuildKit that built it is the commit's), and
  `BUILD_BUILDER_IMAGE` and the Docker fallback (`BUILD_DOCKER_TAGS`, `docker buildx`) could go.
- **Drop the docker CLI override once build:2.6 carries 29.10.0** (2026-11-17, #177): the `Dockerfile` copies
  `/usr/local/bin/docker` from `docker:29.10.0-cli` by digest over the base's 29.9.3 (go1.26.10, GO-2026-6859).
  tacplus's `images/build.Dockerfile` takes `docker:29-cli` unpinned, so the next build:2.6 rebuild (a tacplus 2.6
  patch) carries 29.10.0; then the `COPY --from` and its check can go, and the CLI is the base's again. A pinned
  digest also ages: a later docker CLI advisory is not picked up until it is bumped or dropped. Done: looper#270
  (build:2.7's CLI is 29.10.1, go1.27.4).
- **A deterministic rebase, and a pinned land's green reused by tree** (2026-11-18, #191): the verdict job's green is
  now recorded by tree and reused (`looper/green-<repo>-<n>`), but the rebase still gives a new commit each time (its
  committer's time). `git rebase --committer-date-is-author-date` (or the branch commit's committer date) would make
  the same branch on the same main the same sha, so the pinned path's build reuse, keyed by commit (#134), would take
  up a green build of an earlier manager that stopped before merging; today that path reuses by tree only a build
  left to run (#128's record) or one of the commit queued. It changes the committer dates main carries, so it is
  proposed, not done.
- **tacplus's `pre-land` set** (2026-11-19, #196): the pre-land gate runs only where a repository's `gates.yaml` names
  one, and tacplus's does not yet: `pre-land:` with `run: just test` (its `go test ./...` with generation and
  soundness, the `test` step of `scripts/gates.sh`) and `minutes: 5`. It must land in tacplus only once the looper
  image carrying #196 runs its manager and reports: an older looper reads a set with no `paths:` as a map it cannot
  read, and lands nothing. The issue for it is #196's closing run's to open in tacplus.
- **A pre-land build without the security checks** (2026-11-19, #196): a pinned repository's pre-land gate is a build
  job of tacplus-dev/build, which runs the security checks beside the gates and gives its verdict after both, so a
  ~3.5-minute unit gate waits on the scanners too, and a scanner's infrastructure failure is no verdict. A
  `security: false` input (gates only, no status but the gates') for a pre-land build would make it as fast as its
  gate; the batch's build still runs them all.
- **The manager's pre-land re-run on a re-staged land** (2026-11-19, #196): the manager runs a land's pre-land on each
  new main its report's was not green on, so a land that waits through several batches runs it once a batch. A
  green recorded by tree (as #191's verdict-job greens are) would skip it when main moved by files the gate cannot
  read (the planning files).
- **The recap's history of queue figures before #206** (2026-11-20, #206): from the night after #206 lands, a job's
  queue is GitLab's `queued_duration` and created to started is `waited_s`; the kept nights of tacplus-dev/roadmap's
  `suggestions/recap/` hold only the per-project distributions and the five longest queues, not each job's
  `queued_duration`, so they cannot be recomputed from that JSON. Their `queue/tacplus-dev/build` items (7 of 7 nights,
  p90 107.6 min on 2026-11-20) were largely the gates' runs seen from the jobs behind them; classify still counts them
  as seen nights, so until they age out (6 nights) a new `queue/tacplus-dev/build` over the threshold reads as
  recurring at once. Recomputing them means re-reading the jobs API for those windows (`looper-recap collect --until`
  each night's end, while GitLab still lists the jobs) and rewriting the roadmap's files: the roadmap's change, or let
  them age out.
- **The manager closes a green relock's bug itself** (2026-11-21, #212): the nightly relock's bug is closed by its
  next report, a model run whose only work is the closing comment, once a night per repository whose pins moved
  (looper's own `build.lock` follows `looper:main`, which moves most days). The manager could close a relock bug
  (`<!-- looper-relock -->`) on its green verdict, its comment naming the range and the gate set, as it appends a
  HISTORY.md line; a red one still goes to its report.
- **A relock rewrites the lock's prose too** (2026-11-21, #212): the relock moves only `build_image:`, `tacplus:` and
  the FROM refs; a comment naming the version (fleet-dev's `build.lock`: "tacplus build 2.6 at v2.6.13's digest")
  goes stale. `tacplus pin` writing the lock's header for a tacplus project, and no version in a hand-written
  comment, would keep them true.
- **The relock on a GitLab forge** (2026-11-21, #212): it runs only where `LOOPER_FORGE=github` (the pins the build
  pipeline reads); a SeaBeam instance's repositories, once pinned, need the same step and the tacplus releases read
  from where that instance mirrors them.
- **The release lines of the repositories the build pipeline builds** (2026-11-27, #275): the nightly dispatches
  `ci.yml` (`LOOPER_RECAP_LINE_WORKFLOW`) on every supported line, which only tacplus, deploymentproxy and llmproxy
  have; gateway, operator and stratum have release lines and no `ci.yml`, their builds in tacplus-dev/build, whose
  nightly fan-out builds main only. Their supported lines read `line-stale` (no run) until the fan-out builds each
  supported line too (an input `ref: release/X.Y` beside `repo`) and the recap reads that pipeline's status for it.
- **The looper's app and `workflow run`** (2026-11-27, #275): `looper-recap act` dispatches with the scan's token, the
  looper's app, which needs Actions: write on each repository with release lines; without it the dispatch is refused,
  logged (`scan: recap act:`), and the line goes `line-stale` the next night. A scheduled workflow on each repository's
  main dispatching its own lines with `GITHUB_TOKEN` (`actions: write`) would need no app permission, at the cost of a
  workflow per repository.
- **A red line's issue approved** (2026-11-27, #275): the issue `release/X.Y: its CI is red` is filed `bug` only, for the
  hub to approve; an approved one would have the looper mend the line by itself (a fix on main and its backports, or a
  pull request against the line), which is the issue-flow decision's to allow for an issue no member wrote.
- **How long a backport has been ready, from its events** (2026-11-27, #275): ready since is the latest of its creation,
  its checks' completion and its main issue's close; a pull request that went red and green again counts from its last
  check, but one that was DIRTY and rebased counts from its checks too, not from when it became CLEAN, which GitHub
  records in no event the recap reads.
- **A GitLab merge request as a blocker** (2026-11-28, #276): on GitHub a `Blocked-by:` may name a pull request (one
  number space with the issues); on GitLab a merge request is `!N` and `/-/merge_requests/N`, which parse_blockers reads
  as unreadable, so it holds its issue for ever. Reading them (the merge requests API's `state`: merged, closed) would
  give GitLab the same rule.
- **An unmerged blocker's replacement** (2026-11-28, #276): a pull request closed without merging makes its blocked
  issue `needs-decision`. GitHub often names its replacement (a cross-reference from a newer pull request with the same
  closing issue); the kicker could propose it in its comment, or the run's outcome could name the issue rather than the
  pull request in the first place, as the prompt's rule 9 asks.
- **The real buildx dry run on a local build** (2026-11-28, #279): `tests/looper-build.test.sh`'s "publish --dry-run,
  real buildx" runs wherever `docker info` answers, which on a looper VM's local build (#238, #267's own dockerd) it
  does: since #279 it reaches that dockerd (its DOCKER_HOST, which build's env -i dropped: "no buildx builder"), but
  the arm64 VM's builder "cannot build linux/amd64" (looper-build's binfmt install does not take there), and the test
  skips saying so. So no local build holds the same-digest property, nor the merge builds (no docker in the gates):
  the VM's dockerd registering binfmt (tonistiigi/binfmt, privileged, binfmt_misc mounted) would make it run.
- **Lint the CI files' rules for a bare variable** (2026-11-28, #279): a `rules: if:` that reads `$V` as "V is not
  empty" inside `&&` or `||` is wrong under GitLab's Ruby semantics ("" is true there) and refused every manager's
  build at b40b42b. looper-ci-lint could flag a bare `$V` operand of `&&`/`||` in every ci/*.gitlab-ci.yml (the hub's
  `ci/tacplus-dev.gitlab-ci.yml` among them), not only the build project's, which tests/looper-build.test.sh holds.
- **The hub's report carrying the VMs' day line of local builds** (2026-11-28, #280): looper-vm's log now has, for
  each local build, the line of its slot (how long it waited) and of its end (how long it ran, its verdict), and a
  `local builds of DAY: N ended, the longest wait Ns (REPO#N SHA7), the busiest hour HH:00Z (K took their slot in
  it)` line once the day (UTC) turns and when the parent exits (a VM scaled to zero logs it at its idle exit, "so
  far"). `looper-vm-diagnose` and the hub's report could read those lines from each VM's log so the slots
  (LOOPER_VM_BUILDS) can be sized from them without reading the log by hand.
- **The release slots' and nightly slots' process mode** (2026-11-28, #281): a branch release now holds
  `release-slot-<n>`, never a nightly's `nightly-slot-<n>`, and a repository's nightly starting 20h late
  (`BUILD_NIGHTLY_STALE`) builds nothing. GitLab's default `unordered` mode may still hand a slot to a newer job
  before an older one; neither queue's order matters today (each job is its own repository's or branch's, and a
  superseded nightly lets its slot go at once). Should it come to matter (two schedules' releases of one branch,
  say), `PUT /projects/:id/resource_groups/release-slot-0` with `process_mode=oldest_first` (a token with `api`
  scope, the hub's one-time step per group) sets it: a setting of the project, not of the CI file, as the
  kicker's `newest_first` (#104).
- **Release jobs still `waiting_for_resource` hours after the slots were freed** (2026-11-29, #282): in the branch
  release of 2026-11-28 (tacplus-dev/build child pipeline 3126974860), tacplus release/2.2, 2.3 and 2.6, operator 0.1,
  kernel 0.1 and gateway 0.2 were still `waiting_for_resource` at 00:55Z 11-29, over 4 h after they were unstuck at
  20:3xZ (#281). That pipeline was written before #281 gave a release its own `release-slot-<n>`, so it may be the old
  `nightly-slot-0` queue still draining; #282 also takes the five unpinned lines' red jobs out of the slot. The next
  schedule's pipeline tells: if its jobs wait on `release-slot-<n>` with no job of that group running, read the
  group's holder (`GET /projects/:id/resource_groups/release-slot-0/current_job` or its `upcoming_jobs`) for the one
  that never let it go (a trigger whose `strategy: depend` child never ended, say) and file it as a bug.
- **A line's relock by the scan, opened as a backport pull request** (2026-11-29, #282): the recap's `act` files one
  relock per supported line with no pin (`release/X.Y has no build.lock: pin it to the line's build image`), which a
  looper backports. The pin of the line's build image is mechanical for a tacplus project (`tacplus pin` at the line's
  tacplus release) and could be opened as the backport pull request itself by the scan, as `tacplus pin` is run on
  main by the relock (#212), leaving the issue only for a line whose build image cannot be told.
- **The check machine's build slots sized from its measured CPU** (2026-11-29, #295): `check-tacplus-dev`
  (t2a-standard-4) has `LOOPER_VM_BUILDS`' default of a quarter of its CPUs, one slot for every repository but tacplus.
  #295 stops the waste (a main at `main-green` is never built again, a waiting build of a superseded head gives way),
  but two repositories merging at once still queue one behind the other. The VM's log has each local build's wait and
  run (#280) and the recap now each repository's check lag (`check-lag/<repo>`): if the lag stays over the merger's
  bound with the waste gone, set `LOOPER_VM_BUILDS` on the check machine (tacplus-dev/cloud's `looper-env`, a setting)
  from the builds' measured CPU (most of the org's full gates are a few minutes of one or two cores), or size the
  machine up. #348 made a check machine's default three quarters of its CPUs, at least 2 (3 on check-tacplus-dev),
  and its builds line logs the one-minute load; left: size it from that load over a few days (a cloud `looper-env`
  setting, or the machine), and a per-build CPU figure (the build container's cgroup) beside the load, which mixes
  the builds.
- **A lighter check for a main that moved only by planning files** (2026-11-29, #295): the looper's own pushes to main
  (`HISTORY.md: #N (looper)`, a `STATE.md` or `PROPOSALS.md` line) each move main and each get the full gates on the
  check machine, as a merge does: on 2026-11-29 gateway's and cloud's newest heads were such pushes, waiting behind
  the slot. The back-off already reads those three files as no move (#213). The check could build only the sets the
  diff since `main-green` calls for in main's `gates.yaml` (docs for `*.md`) when every changed path is one of them,
  full otherwise; a decision for the hub, as the check's full gates on every head are the decision record's
  (agentic-dev-flow-2026-11-25.md, step 6), and a gate-map miss on such a diff is what gatemiss (#253) reads.
  Done by #348 at Jody's asking (the set `repo-looper --gate-set` gives the diff since `main-green`, full while closed).
- **A gate set that builds nothing** (2026-12-02, #348): #348 asked that a merge mapping to no set, or to docs, be
  checked "by that set alone, or by none where gates.yaml says so", but no `gates.yaml` can say "none" today (every
  set has a `run:`, `read_gate_map` refuses one without, and a path no set names is full): a docs-only head builds
  the `docs` set, about a minute plus its slot and image pull. A `none` (say `run: none`, or a set's `build: false`)
  would be a change to the gate map's format, which every repository's `gates.yaml`, the merge request's build and
  gatemiss read: a decision for the hub, worth it only if the docs set's builds show in the check's lag.
- **The check machine's cache lost with its VM** (2026-11-29, #295): tacplus-dev/cloud's check machine keeps its cache
  on its boot disk, "deleted with the VM", and a template change (a new image digest) replaces the VM: every record of
  `looper-check` (`NAME.checked`, its clones) goes with it. Since #295 a lost record costs no build (main at
  `main-green` is checked by it), only a clone and a status read per repository; a cache disk of its own, kept across
  replacements, would keep the clones and the dependency caches warm too.
- **The gates' own ghcr.io and Docker Hub pulls off the NAT** (2026-11-30, #307, tacplus-dev/cloud#134): `looper-vm`
  now pulls the build image (and a ghcr.io dockerd image) through `LOOPER_GHCR_MIRROR`, but what a gate pulls inside
  its dockerd sidecar (tacplus's `images` set building `FROM ghcr.io/tacplus-dev/...`) still crosses the NAT, and the
  sidecar starts empty each build, so it pulls again every time. dockerd's `registry-mirrors` mirrors Docker Hub only,
  so ghcr.io cannot be rewritten in the sidecar transparently, and the cache's credential is never to be in a build
  container. Options: the sidecar's data root kept across builds on the cache (its image store, not its containers),
  or the parent pre-pulling a gate's `FROM` digests through the cache and loading them into the sidecar
  (`docker save | docker load`). The default sidecar image, Docker Hub's `docker:29.10.1-dind`, is ~104 MiB (arm64,
  compressed), pulled once a VM through the NAT: a remote repository of Docker Hub in tacplus-ci (a cloud change) would
  take it off too.
- **A project VM's list from one search too** (2026-12-01, #304): an org's VM (`--org`) now lists from one search of
  the org's approved issues (`LOOPER_LIST_ISSUES`), but a project's own VM (`looper-vm --repo tacplus`) still runs
  `repo-looper --list` the old way: a GraphQL list of the approved issues, another of the `looper:in-progress` ones
  and of the `looper:merge-request` ones, and a read of each. `gh search issues --repo tacplus-dev/NAME` with the
  same fields would make it one search as well; the tacplus VM shares the same installation's budget.
- **A list's blockers in one query** (2026-12-01, #304): with the search's bodies, what a list still asks GraphQL for
  is each `Blocked-by:` reference's state, one `gh issue view` per blocker per issue per list (and the back-off's
  reads). `forge_issue_states` already reads many issues in one aliased GraphQL query (the kicker's); `ready_body`
  could gather a list's blockers first and read them so, one query a list.
- **The kicker's own spend of the reports' budget, measured** (2026-12-01, #304): the kicker, the scan, the plan,
  every report's `gh` calls and the VMs' lists share installation 179024135's 5750 points an hour, and #304 cut the
  lists' part without knowing the others'. A line a run (or the hub's diagnose) with `gh api rate_limit`'s graphql
  `used` at its start and end would say who spends it, before the next limit is reached.
- **A red branch release built again only when something changed** (2026-12-02, #377): `branches` runs every 3 hours
  and lists each line whose head is not its record's, so a red line is built again on every schedule at the same
  commit, with the same file and image: on 2026-12-02 one fan-out's slot spent hours rebuilding gateway, kernel,
  operator, llmproxy and tacplus lines red since 2026-11-29, and fan-outs made every 3 hours queued behind each other
  for days. #377 makes a queued one build nothing once a later build recorded its commit, or a day after it was made
  (`BUILD_RELEASE_STALE`). The red record could also carry the looper image that wrote it, and the fan-out skip a line
  whose red record names its head and this pipeline's image (`nothing new: red at <commit> with this image`), a
  build-now trigger retrying it by hand; a red with no verdict (a lost runner) would still be built again.
