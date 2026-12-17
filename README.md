# Runners

Every CI run still going (running, queued, waiting or pending) across all repositories of a user, organization or group, down to the job, its runner and the step it is on.

`runners` is the command line; `RunnersKit` is the library under it.

```
velocityzen on GitHub · 3 active runs in 2 of 83 repositories · 10:37:13

velocityzen/fp-swift-service
  ○ CI #56  Measure the shutdown timeout benchmark on a clock that never races
    queued 30m 46s · main · push · @velocityzen · 7/12 jobs done
    https://github.com/velocityzen/fp-swift-service/actions/runs/43728004875
    ● Test macOS              6m 19s         GitHub Actions 1000003184 → Test with a one-thread concurrency pool
    ● Test iOS Simulator      6m 34s         GitHub Actions 1000003182 → Test on the iOS Simulator
    ○ Test watchOS Simulator  queued 29m 58s xcode-27

API quota 3,597/5,000 · resets 10:46
```

`●` running · `○` queued or pending · `◇` waiting · `✓` passed · `✗` failed · `⊘` cancelled

## Contents

- [Features](#features)
- [Install](#install)
- [Use](#use)
  - [Watch](#watch)
  - [Runner lists](#runner-lists)
- [Tokens](#tokens)
- [Configuration](#configuration)
- [How it works](#how-it-works)
- [Library](#library)
- [Develop](#develop)

## Features

- **Everything at once:** a whole user, organization or GitLab group, with no setup per repository.
- **Down to the job:** each run's jobs, the runner on each, and the step it is on. Passed jobs are counted rather than listed.
- **Watch mode:** redraws in place. Finished runs stay with how they ended until a newer run replaces them. Press `r` to clear them and `q` to quit.
- **Runner lists:** `--runners` shows GitHub and GitLab runners as busy, idle, paused or offline.
- **Runner vendors:** names the vendor whose machine a GitHub job asked for: Depot, Blacksmith, WarpBuild, Namespace, Ubicloud or AWS CodeBuild.
- **Light on quota:** GitHub answers are cached by `ETag` across runs, and unchanged ones are free.
- **Terminal integration:** reports progress with [Program Status](https://www.superlogical.com/rex/docs/build/program-status) (OSC 7501). A watch tells the terminal how to restart it with [Program Resume](https://www.superlogical.com/rex/docs/build/program-resume) (OSC 7577).
- **JSON:** `--json` prints a snapshot for scripts.
- **Layered settings:** flags, environment, `.env`, `.runners` and `~/.runners`.
- **macOS and Linux:** static Linux builds run on any distribution.

| Service | `-p` | Shows |
|---|---|---|
| GitHub Actions | `github` (default) | runs of a user's or organization's repositories, GitHub Enterprise included |
| GitLab CI | `gitlab` | pipelines of a group, subgroups included, or of a user, self-managed included |
| Forgejo Actions | `forgejo` | runs on Codeberg or your own Forgejo |
| Woodpecker CI | `woodpecker` | pipelines on ci.codeberg.org or your own server |
| Depot CI | `depot-ci` | your Depot organization's runs |
| Depot runners | `depot` | GitHub Actions jobs on Depot's runners |
| Namespace | `namespace` | GitHub Actions jobs on your workspace's runners |
| WarpBuild | `warpbuild` | busy and starting runner instances, by runner set |
| AWS CodeBuild | `aws` | builds of your region's GitHub Actions runner projects |

## Install

Each [release](https://github.com/velocityzen/Runners/releases) has a build for Apple silicon (macOS 27) and static builds for Linux on x86_64 and aarch64.

**macOS:**

```bash
curl -fsSLO https://github.com/velocityzen/Runners/releases/latest/download/runners-macos-arm64.tar.gz
```

```bash
curl -fsSL https://github.com/velocityzen/Runners/releases/latest/download/runners-macos-arm64.tar.gz.sha256 | shasum -a 256 -c -
```

```bash
tar -xzf runners-macos-arm64.tar.gz && mv runners /usr/local/bin/
```

It's signed and notarized, so Gatekeeper lets it run, downloaded with a browser too.

**Linux** (needs CA certificates):

```bash
curl -fsSLO https://github.com/velocityzen/Runners/releases/latest/download/runners-linux-$(uname -m).tar.gz
```

```bash
curl -fsSL https://github.com/velocityzen/Runners/releases/latest/download/runners-linux-$(uname -m).tar.gz.sha256 | sha256sum -c -
```

```bash
tar -xzf runners-linux-$(uname -m).tar.gz && sudo mv runners /usr/local/bin/
```

**From source** (Swift 6.4, macOS 27 or Linux):

```bash
swift build -c release
```

```bash
cp .build/release/runners /usr/local/bin/
```

## Use

```bash
runners                          # repositories you own
runners my-org                   # an organization (or any user)
runners -r my-org/api -r my-org/web
runners my-org --watch           # redraw every 15s
runners my-org --json            # machine-readable snapshot
runners my-org --runners         # the organization's runners, busy first
runners -p gitlab my-group       # a GitLab group, subgroups included
runners -p forgejo my-org        # a Codeberg organization or user
runners -p woodpecker            # your repositories on ci.codeberg.org
runners -p depot-ci              # your Depot organization's runs
runners -p depot                 # GitHub jobs on Depot's runners
runners -p namespace             # GitHub jobs on your Namespace runners
runners -p warpbuild -r linux    # a WarpBuild runner set, by ID, name or label
runners -p aws                   # your region's CodeBuild runner projects
```

| Option | |
|---|---|
| `-p`, `--provider` | service to ask, `github` by default |
| `-r`, `--repo` | only this repository; repeat for more |
| `-s`, `--status` | statuses to show, all active by default |
| `-w`, `--watch` | refresh until stopped; `-i` sets the seconds, 15 by default |
| `--runners` | list runners instead of runs (GitHub, GitLab) |
| `--json` | print JSON |
| `--no-jobs`, `--all-jobs` | skip jobs, or list passed ones too |
| `--forks` | include forks |
| `--no-color`, `--no-program-status`, `--no-cache` | plain output, no terminal reports, no response cache on disk |
| `-c`, `--concurrency` | requests at once, 1–32, 16 by default |
| `--api-url` | a self-hosted instance or another endpoint |
| `--config` | a settings file instead of `./.runners` |

`--jobs`, `--all-jobs`, `--forks`, `--color`, `--program-status` and `--cache` each have a `--no-` form, to override a setting. `runners --help` has the rest.

Statuses mean the same on every service:

- **queued:** waits for a runner.
- **pending:** waits on something else first, such as a concurrency group or an earlier stage.
- **waiting:** waits for a person or a timer.

### Watch

- A finished run stays on screen with how it ended (`✓ success in 3m 12s, 2m ago`) until a newer run of the same workflow and branch replaces it.
- Press `r` to clear the finished runs and `q` to quit. The keys work when both input and output are a terminal.
- A failed refresh, such as while offline, keeps the last screen with the error beneath it.
- The terminal gets a status record for the account and for each repository and run on screen. `--no-program-status` turns them off.
- A terminal that restores sessions learns how to start the watch again. Quitting with `q` or Ctrl-C clears this.

### Runner lists

`--runners` works with `--watch` and `--json`. It needs more access than runs do:

- **GitHub:**
  - Organization runners need the `admin:org` scope (`gh auth refresh -s admin:org`), or a fine-grained token with "Self-hosted runners" read access.
  - Larger hosted runners need `manage_runners:org`.
  - Repository runners need admin access to the repository.
- **GitLab:**
  - Group runners need the Owner role and the `manage_runner` scope.
  - Project runners need the Maintainer role.
  - Instance runners are left out.

## Tokens

| Service | Token | Other host |
|---|---|---|
| GitHub | `GH_TOKEN`, `GITHUB_TOKEN`, else `gh auth token`; private repositories need `repo` or Actions read access | `GITHUB_API_URL` |
| GitLab | `GITLAB_TOKEN` or `GITLAB_ACCESS_TOKEN`, with `read_api` | `GITLAB_HOST`, `CI_API_V4_URL` |
| Forgejo | `FORGEJO_TOKEN` or `CODEBERG_TOKEN`; public repositories without one | `FORGEJO_HOST` |
| Woodpecker | `WOODPECKER_TOKEN`, from your user page on the server; public `-r` repositories without one | `WOODPECKER_SERVER` |
| Depot | `DEPOT_TOKEN`, an organization API token | `DEPOT_API_URL` |
| Namespace | `NAMESPACE_TOKEN` or `NSC_TOKEN`, else `nsc auth generate-dev-token` | `NAMESPACE_API_URL`, `NSC_GLOBAL_ENDPOINT` |
| WarpBuild | `WARPBUILD_API_KEY`, with the CI scope | `WARPBUILD_API_URL` |
| AWS CodeBuild | `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN`, else the AWS CLI's profile, refreshed during a watch | `AWS_REGION`, `AWS_DEFAULT_REGION` |

AWS needs `codebuild:ListProjects`, `codebuild:BatchGetProjects`, `codebuild:ListBuildsForProject` and `codebuild:BatchGetBuilds`.

A Namespace token that lasts a long watch:

```bash
nsc token create --name runners --expires_in 365d --grant '{"resource_type":"github/runner-profile","resource_id":"*","actions":["list","get"]}' --grant '{"resource_type":"instance","resource_id":"*","actions":["list","get"]}' --output token
```

## Configuration

The first source that sets a value wins:

1. the command line
2. the environment
3. `.env`
4. `.runners`, or the file given with `--config`
5. `~/.runners`

```ini
# .runners
provider=gitlab
owner=my-group
status=running, queued
jobs=false
gitlab.host=gitlab.example.com
```

In the environment and `.env`, runner settings take a `RUNNERS_` prefix (`RUNNERS_INTERVAL`), and service settings are in capitals (`gitlab.host` is `GITLAB_HOST`).

| Setting | Default |
|---|---|
| `provider` | `github` |
| `owner` | the token's user |
| `repos` | all of the owner's |
| `status` | `running, queued, waiting, pending` |
| `jobs` / `all_jobs` / `forks` | `true` / `false` / `false` |
| `concurrency` | `16` |
| `interval` | `15` seconds, at least 5 |
| `color` | on a terminal, unless `NO_COLOR` is set |
| `program_status` / `cache` | `true` / `true` |

These service settings are also accepted:

- `github.token`, `github.api_url`
- `gitlab.token`, `gitlab.host`
- `forgejo.token`, `forgejo.host`
- `woodpecker.token`, `woodpecker.server`
- `depot.token`, `depot.api_url`
- `namespace.token`, `namespace.api_url`
- `warpbuild.api_key`, `warpbuild.api_url`
- `aws.access_key_id`, `aws.secret_access_key`, `aws.session_token`, `aws.region`

Rules for settings files:

- A name that doesn't exist is an error.
- `owner` and `repos` are decided together, by the first source that sets either.
- Keep tokens in `~/.runners` or a git-ignored `.env`.

## How it works

No service has an account-wide "active runs" endpoint, so `runners` takes three steps:

1. List the owner's repositories, or what the service has instead.
2. Ask each one for its unfinished runs.
3. Read their jobs.

A watch re-reads the repository list every five minutes. When a run drops out, the watch reads it once more to learn how it ended. If the run is still in a status the watch asks for, the list missed it, and the run stays for one more check. Transient failures are retried with backoff, honoring `Retry-After`.

| Service | Requests per check |
|---|---|
| GitHub | repositories, workflows, runs per status, jobs per run |
| GitLab | one per project, two per running pipeline |
| Forgejo | one per repository, run and running job |
| Woodpecker | four per repository with pipelines, one per unfinished pipeline |
| Depot CI | latest runs, active runs, one per run and unfinished job |
| Depot runners | installations and their repositories, active jobs, one per run |
| Namespace | latest jobs, unfinished jobs, profiles, one per running job without a runner |
| WarpBuild | runner sets, latest instances, active instances |
| AWS CodeBuild | one `BatchGetProjects` per hundred projects, two per project |

GitHub answers are cached by `ETag` in `~/Library/Caches/runners` (`~/.cache/runners` on Linux), so unchanged ones cost no quota. `--no-cache` keeps them in memory only.

GitLab `manual` jobs aren't asked for, so a pipeline held only by one doesn't show.

## Library

```swift
import RunnersKit

let monitor = RunsMonitor(service: GitHubService(token: token))
let snapshot = await monitor.snapshot(StatusQuery(target: .owner("my-org")))  // Result<StatusSnapshot, RunnersError>
```

`watch` is an async sequence of snapshots. A failure is an element, not the end. Pass a `FinishedRuns` to clear finished runs while watching:

```swift
let finished = FinishedRuns()
for await snapshot in monitor.watch(query, every: .seconds(15), keeping: finished) {
    // Result<StatusSnapshot, RunnersError>
}
let shown = finished.clear()  // the last snapshot, without finished runs
```

`TextReport` renders a snapshot as the CLI does, and `snapshot.json()` encodes it. The network sits behind `HTTPTransport`.

**Layout:**

- `Domain/`: the shared types (`Repository`, `Run`, `Job`, `Runner`, `RunnersError`, …) and `Provider`.
- `Monitor/`: `CIService` and `RunsMonitor`.
- `Services/<Service>/`: each service's provider, client and mapping. `Services/Providers.swift` lists them.
- `HTTP/`: the REST client, with pagination, retries and `ETag` caching.
- `Report/`: terminal rendering.

**Adding a service:** add a `CIService` and a `Provider` under `Services/<Service>/`, then list the provider in `Providers.builtIn`. The provider names its settings: `.setting("forge.token")` is `forge.token` in `.runners` and `FORGE_TOKEN` in the environment. It also gives a fallback token, such as a signed-in CLI's through `CLIToken`. The design notes in `docs/` cover other CI providers' APIs.

## Develop

```bash
swift test
```

```bash
swift format format --in-place --recursive Sources Tests Package.swift
```

```bash
swift format lint --strict --recursive Sources Tests Package.swift
```

The property tests in `Tests/RunnersKitPropertyTests` use [Hegel](https://hegel.dev). Each test draws many inputs, and Hegel shrinks a failure to the smallest input that shows it. The report ends with a `.hegel(reproducing:)` trait: add it to the test to replay that input. To run the property tests deeper, with new inputs each time:

```bash
HEGEL_DEFAULT_PROFILE=nightly HEGEL_TEST_CASES_SCALE=50 swift test --filter RunnersKitPropertyTests
```

CI runs on pushes to `main` and on pull requests. It lints, then builds and tests on macOS 27 and Linux (x86_64, aarch64). [zizmor](https://zizmor.sh) audits workflow changes.

**Releasing:** commit the notes as `release.md`, then tag that commit and push the tag:

```bash
git tag 0.4.0
```

```bash
git push origin 0.4.0
```

The release workflow:

- tests the tagged commit;
- builds for Apple silicon, and for Linux with swift.org's Static Linux SDK;
- publishes the archives with their `.sha256`;
- removes `release.md` from `main` afterwards, so pull before writing the next notes.

A tag with a suffix, such as `1.2.0-beta.1`, makes a pre-release. The Linux job's `swift:6.4.2` image, `SDK_URL` and `SDK_SHA256` change together.

The macOS build is signed and notarized when all five of these secrets are set. With none of them it ships unsigned, and with only some the release fails:

| Secret | Holds |
|---|---|
| `DEVELOPER_ID_P12` | the Developer ID Application `.p12`, in base64 |
| `DEVELOPER_ID_P12_PASSWORD` | its export password |
| `NOTARY_KEY` | an App Store Connect API key's `AuthKey_….p8`, its text or in base64 |
| `NOTARY_KEY_ID` | that key's ID |
| `NOTARY_ISSUER` | the issuer ID |
