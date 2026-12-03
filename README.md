# Runners

See every CI run that is still going — running, queued, waiting for approval, or pending — across all repositories of a user, organization or GitLab group, down to the job, the runner that picked it up, and the step it is on. Works with GitHub Actions, GitLab CI, Forgejo Actions, Woodpecker CI (Codeberg's, or your own) and Depot CI, and the GitHub Actions runners that Depot, Namespace, WarpBuild and AWS CodeBuild host.

`RunnersKit` is the library; `runners` is its command-line front-end.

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

`●` running · `○` queued/pending · `◇` waiting · `✗` failed · `⊘` cancelled. Jobs that passed are counted, not listed (`--all-jobs` lists them).

## Install

Each [release](https://github.com/velocityzen/Runners/releases) has a build for Apple silicon, which needs macOS 27, and static builds for Linux on x86_64 and aarch64. `runners --version` says which release it is.

### macOS

```bash
curl -fsSLO https://github.com/velocityzen/Runners/releases/latest/download/runners-macos-arm64.tar.gz
```

```bash
curl -fsSL https://github.com/velocityzen/Runners/releases/latest/download/runners-macos-arm64.tar.gz.sha256 | shasum -a 256 -c -
```

```bash
tar -xzf runners-macos-arm64.tar.gz && mv runners /usr/local/bin/
```

The binary is not notarized. `curl` doesn't mark it as downloaded, so it runs as is; one downloaded with a browser needs `xattr -d com.apple.quarantine runners` first.

### Linux

The binary is static: it runs on any distribution, and needs only CA certificates (the `ca-certificates` package, which most systems have) to reach the API. Without the GitHub CLI, set `GITHUB_TOKEN` (see [Tokens](#tokens)).

```bash
curl -fsSLO https://github.com/velocityzen/Runners/releases/latest/download/runners-linux-$(uname -m).tar.gz
```

```bash
curl -fsSL https://github.com/velocityzen/Runners/releases/latest/download/runners-linux-$(uname -m).tar.gz.sha256 | sha256sum -c -
```

```bash
tar -xzf runners-linux-$(uname -m).tar.gz && sudo mv runners /usr/local/bin/
```

### From source

Build it with Swift 6.4, on macOS 27 or Linux (a build of your own says `dev`):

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
runners my-org --watch           # redraw every 15s (-i to change)
runners my-org --json            # machine-readable snapshot
runners -p gitlab my-group       # a GitLab group, subgroups included (or a user)
runners -p gitlab -r my-group/sub/project
runners -p forgejo my-org        # a Codeberg organization or user
runners -p woodpecker            # your repositories on ci.codeberg.org
runners -p depot-ci              # your Depot organization's Depot CI runs
runners -p depot                 # its GitHub Actions jobs on Depot's runners
runners -p namespace             # GitHub Actions jobs on your Namespace workspace's runners
runners -p warpbuild             # the busy and starting instances of your WarpBuild runner sets
runners -p warpbuild -r linux    # a runner set, by ID, name or label
runners -p aws                   # the CodeBuild runner projects of your AWS region
runners -p aws -r gh-runner      # a CodeBuild project, runner project or not
runners my-org --runners         # the organization's runners, busy first
runners -p gitlab my-group --runners
```

Options: `-s/--status` to pick which run statuses to show (default `running`, `queued`, `waiting`, `pending`), `--no-jobs` to skip job details, `--forks` to include forks, `-c/--concurrency` (default 16), `--api-url` for GitHub Enterprise, self-managed GitLab or a CodeBuild endpoint such as `https://codebuild-fips.us-east-1.amazonaws.com`, `--config` for a settings file. Flags that switch something on have a `--no-` form to override the config. `runners --help` has the rest.

With `--watch`, a run that finishes stays on screen with how it ended (`✓ success in 3m 12s, 2m ago`, `✗ failure …`, `⊘ cancelled …`) until a newer run of the same workflow on the same branch takes its place, or you stop watching. A run that is re-run shows as active again.

Keys work while watching, listed under the report: `r` clears the finished runs off the screen at once, leaving the active ones, without asking the API again; a run that finishes afterwards shows as usual. `q` quits, as Ctrl-C does. With `--runners`, only `q`. The keys are read only when both input and output are a terminal, so `runners --watch | less` leaves them to the pager.

Statuses mean the same on every service: **queued** waits for a runner; **pending** waits on something else first (a concurrency group, earlier stages, a resource); **waiting** waits for a person or a timer (an approval, a manual job, a delay).

A GitHub job whose labels ask for a runner vendor's machine names the vendor before its runner, or before the labels while it waits: Depot (`depot-…`), Blacksmith (`blacksmith-…`), WarpBuild (`warp-…`), Namespace (`namespace-profile-…`), Ubicloud (`ubicloud…`) or AWS CodeBuild (`codebuild-…`). In `--json` it is the job's `runner_host`.

On AWS, each GitHub Actions job a runner project takes runs as one CodeBuild build, so `runners` shows each build as a run with one job: the build's project, number and repository, its compute type, image or fleet, and its phase. A build is **queued** until CodeBuild has provisioned it, then **running**; it is never waiting or pending.

On Depot CI, each workflow of a run shows as a run of its own, as a GitHub workflow run does: a push that starts a build and a lint workflow is two runs, each linking to its page on depot.dev. A job held by a concurrency group is **pending**; a running job shows the CPUs and memory it asked for.

With `-p depot`, a GitHub workflow run shows with the jobs of it that Depot runs, as Depot reports them: each job's runner label, the CPUs and memory it asked for, how long it waited in Depot's queue, and its page on GitHub. Its jobs on GitHub's own runners are left out, so a run reads as finished once its Depot jobs are; `-p github` shows the whole run. A job re-run shows its newest attempt.

With `-p namespace`, a GitHub workflow run shows with its unfinished jobs on Namespace's runners: each job's runner profile (`namespace-profile-<tag>`), runner and instance, the machine its profile gives (`4 CPUs, 8 GB, linux arm64`), and how long it waited for a runner. Namespace reports no status for a job, so one is **queued** until it starts, then **running**.

On WarpBuild, each GitHub Actions job a runner set takes runs on an instance of its own, so `runners` shows each instance as a run with one job, grouped by runner set as CodeBuild builds group by project: the job's workflow, name and repository, the instance's machine (`4 CPUs, 16 GB, x64`) and how long it waited for one. An instance is **queued** while WarpBuild allocates it, then **running**. WarpBuild doesn't say how the job ended, so a finished one shows no conclusion. Its stock runners (`warp-ubuntu-latest-…`) have no runner set; their label stands in for one. WarpBuild has no owners: leave the owner out, or name runner sets with `-r`.

### Runners

`--runners` lists runners instead of runs, grouped by what they are doing: **busy**, **idle**, **paused** (taking no new jobs) and **offline**, with why (offline, stale, never contacted). Each line names the runner, then its kind, vendor, OS or machine, labels and the job it is on. It works with `--watch`, which redraws the list, and `--json`, where each runner carries its `state`. A vendor's ephemeral runners register for one job, so they show only while they're alive.

- **GitHub:** for an organization, its self-hosted runners, its repositories' included (`/orgs/{org}/actions/runners`), and its pools of larger GitHub-hosted runners (`/orgs/{org}/actions/hosted-runners`). The first need an org admin's token with the classic `admin:org` scope, or a fine-grained token with "Self-hosted runners" (read); `gh auth refresh -s admin:org` adds the scope to the GitHub CLI's token, and without it the error says which scope is missing. Larger runners need `manage_runners:org`; without it the list says they were left out. For a user or `-r`, each repository's own runners (`/repos/{owner}/{repo}/actions/runners`), which need admin access to the repository; the list says how many it couldn't read. GitHub doesn't say which job a runner is on; the runs show it, by runner name.
- **GitLab:** with no owner, the runners you can manage (`/runners`); for a group, its runners and those of the groups above it (`/groups/:id/runners`), which need the Owner role and a token with the `manage_runner` scope; for a user or `-r`, each project's (`/projects/:id/runners`), which need the Maintainer role. Instance runners are left out, and the list says how many: on GitLab.com they are GitLab's own. A busy runner is read once more for the jobs it is on (`/runners/:id/jobs?status=running`). GitLab's lists leave out runners' tags, and the machines behind a runner (`/runners/:id/managers`) are not read.

That is one request per hundred runners (two for a GitHub organization), one per repository or project for a user or `-r`, and one per busy GitLab runner, again on each `--watch` refresh. GitHub answers that haven't changed are free, as for runs.

### Terminal status

`runners` reports what it is doing to the terminal with the [Program Status Protocol](https://www.superlogical.com/rex/docs/build/program-status) (OSC 7501), through [OperatingSystemCommands](https://github.com/velocityzen/OperatingSystemCommands). A terminal that knows the protocol shows it; others ignore it. Reports go to the controlling terminal, so `--json` and pipes stay clean.

- A check is **working** while it runs, then **done** with a summary, or **error**.
- With `--watch --runners`, only the root record is sent: **working** while a runner is busy, **idle** otherwise, **error** when a refresh fails.
- With `--watch`, the root record is **idle** with no active runs, **working** with some, **blocked** while one waits for approval, and **error** when a refresh fails. Each repository on screen gets a record titled with its name, and each run one beneath it, with its jobs' progress. A finished run's record keeps how it ended: **done** when it passed, **error** when it failed or timed out, **idle** when cancelled. A repository whose runs have all finished is **error** if one failed, otherwise **done**. Records go when their runs leave the screen. A record is sent only when it changes, so a refresh where nothing changed sends nothing.
- Ctrl-C clears those records, leaves the root **idle**, and exits with 130.

`--no-program-status`, or `program_status=false`, turns it off.

A watch also tells the terminal how to start it again when the terminal restores its session, with the [Program Resume Protocol](https://www.superlogical.com/rex/docs/build/program-resume) (OSC 7577). A terminal that supports it sets `OSC7577_TOKEN`; without it, nothing is sent. The report is the command as you ran it: `runners` by name stays a name looked up on `PATH`, a relative path such as `./.build/debug/runners` becomes absolute, and it runs in the same directory, where `.runners` and `.env` are read. It is sent when the watch starts and again after Ctrl-Z and `fg`. `q` and Ctrl-C clear it, since you ended the watch; `SIGTERM`, `SIGHUP` or a closed terminal leave it, as that is when resuming matters. `runners` removes the token from its environment before anything else, so `gh`, `aws` and `nsc` never get it. A one-off check sends nothing.

### Tokens

- **GitHub:** the first of `GH_TOKEN`, `GITHUB_TOKEN`, or the token of a signed-in [GitHub CLI](https://cli.github.com) (`gh auth token`). Private repositories need the classic `repo` scope, or a fine-grained token with Actions (read). For GitHub Enterprise, pass `--api-url https://ghe.example.com/api/v3` or set `GITHUB_API_URL`.
- **GitLab:** `GITLAB_TOKEN` (or `GITLAB_ACCESS_TOKEN`), a personal access token with `read_api`. For a self-managed instance set `GITLAB_HOST` (as `glab` does), `CI_API_V4_URL`, or pass `--api-url https://gitlab.example.com/api/v4`.
- **Forgejo Actions:** `FORGEJO_TOKEN` (or `CODEBERG_TOKEN`), a personal access token with read access to repositories (Forgejo has no organization tokens), sent as `Authorization: token …`. Without one, `runners` reads public repositories only, so it needs an owner or `-r`. The default instance is Codeberg; for another set `FORGEJO_HOST` (a host or a URL) or pass `--api-url https://git.example.com/api/v1`.
- **Woodpecker CI:** `WOODPECKER_TOKEN`, a Woodpecker personal access token from your user page on the Woodpecker server, not your Codeberg token. Without one, `runners` reads only public repositories named with `-r`. The default server is ci.codeberg.org; for another set `WOODPECKER_SERVER` (as woodpecker-cli does), or pass `--api-url https://ci.example.com/api`.
- **Depot CI and Depot's runners:** `DEPOT_TOKEN`, an organization API token from Settings → API Tokens in the Depot dashboard; it covers that organization's runs and jobs. For another API endpoint set `DEPOT_API_URL` (as the depot CLI does).
- **Namespace:** `NAMESPACE_TOKEN` or `NSC_TOKEN`, a tenant token. For a long `--watch`, make a revokable one that can read jobs and profiles: `nsc token create --name runners --expires_in 365d --grant '{"resource_type":"github/runner-profile","resource_id":"*","actions":["list","get"]}' --grant '{"resource_type":"instance","resource_id":"*","actions":["list","get"]}' --output token`. Without one, `runners` asks a signed-in [nsc](https://namespace.so/docs/reference/cli/installation) for a development token (`nsc auth generate-dev-token`), which is short-lived. The GitHub runner services are on `https://global.namespaceapis.com`; for another endpoint set `NSC_GLOBAL_ENDPOINT` (as nsc does) or `NAMESPACE_API_URL`.
- **WarpBuild:** `WARPBUILD_API_KEY`, an API key with the CI scope, from API Keys in the WarpBuild dashboard. For another API endpoint set `WARPBUILD_API_URL` (the default is `https://api.warpbuild.com/api/v1`).
- **AWS CodeBuild:** `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY`, with `AWS_SESSION_TOKEN` for temporary keys; else the credentials of the [AWS CLI](https://aws.amazon.com/cli/) v2's current profile (`aws configure export-credentials`), so `AWS_PROFILE`, `aws sso login` and roles work as they do for the CLI. The region is `AWS_REGION`, else `AWS_DEFAULT_REGION`, else `aws configure get region`. Credentials from the CLI that expire, such as SSO's or a role's, are fetched from it again five minutes before they do, so a `--watch` outlives them. If the CLI can't give new ones, say because the SSO session has ended, the watch shows why, then picks up new ones once `aws sso login` succeeds. Keys set in the environment or `.runners` are used as they are. The keys need these actions:

  ```json
  {
    "Version": "2012-10-17",
    "Statement": [{
      "Effect": "Allow",
      "Action": ["codebuild:ListProjects", "codebuild:BatchGetProjects",
                 "codebuild:ListBuildsForProject", "codebuild:BatchGetBuilds"],
      "Resource": "*"
    }]
  }
  ```

Any of these can also live in a `.env` or `.runners` file (below).

### Configuration

Every option has a setting. The first place that sets one wins:

1. the command line
2. environment variables
3. `.env` in the working directory
4. `.runners` in the working directory, or the file given with `--config`
5. `~/.runners`

`.runners` holds `key=value` lines named as in the code. Lists are comma-separated, `#` starts a comment line, and values may be quoted. Environment variables and `.env` use the same names in capitals, with `RUNNERS_` in front of the runner settings:

```ini
# .runners
provider=gitlab
owner=my-group
status=running, queued
jobs=false
gitlab.host=gitlab.example.com
```

| `.runners` | Environment, `.env` | Default |
|---|---|---|
| `provider` | `RUNNERS_PROVIDER` | `github`; or `gitlab`, `aws` |
| `owner` | `RUNNERS_OWNER` | the token's user; none on AWS |
| `repos` | `RUNNERS_REPOS` | all of the owner's; `a/b, c/d`, or project names on AWS |
| `status` | `RUNNERS_STATUS` | `running, queued, waiting, pending` |
| `jobs` | `RUNNERS_JOBS` | `true` |
| `all_jobs` | `RUNNERS_ALL_JOBS` | `false` |
| `forks` | `RUNNERS_FORKS` | `false` |
| `concurrency` | `RUNNERS_CONCURRENCY` | `16`; 1–32 |
| `interval` | `RUNNERS_INTERVAL` | `15` seconds; at least 5 |
| `color` | `RUNNERS_COLOR` | on a terminal, unless `NO_COLOR` is set |
| `program_status` | `RUNNERS_PROGRAM_STATUS` | `true` |
| `cache` | `RUNNERS_CACHE` | `true` |
| `github.token` | `GH_TOKEN`, `GITHUB_TOKEN` | `gh auth token` |
| `github.api_url` | `GITHUB_API_URL` | `https://api.github.com` |
| `gitlab.token` | `GITLAB_TOKEN`, `GITLAB_ACCESS_TOKEN` | |
| `gitlab.host` | `GITLAB_HOST`, `CI_API_V4_URL` | `gitlab.com` |
| `aws.access_key_id` | `AWS_ACCESS_KEY_ID` | `aws configure export-credentials` |
| `aws.secret_access_key` | `AWS_SECRET_ACCESS_KEY` | |
| `aws.session_token` | `AWS_SESSION_TOKEN` | |
| `aws.region` | `AWS_REGION`, `AWS_DEFAULT_REGION` | `aws configure get region` |

Only these names work in `.runners`: an environment name such as `GITHUB_TOKEN`, or a typo, is an error that lists the valid settings.

`owner` and `repos` go together: the first source that sets either one decides both, so a project's `.runners` with `owner=` replaces `repos=` from `~/.runners`. A value that doesn't parse is an error that names the setting, not something silently skipped. Keep tokens in `~/.runners` or a git-ignored `.env`, not in a `.runners` you commit.

## How it works, and what it costs

No service has an account-wide "active runs" endpoint.

On **GitHub**, `runners`:

1. lists the owner's repositories, dropping archived, disabled and (unless `--forks`) forked ones;
2. skips repositories without workflows (`/actions/workflows`);
3. asks each remaining repository for its runs in each status (`/actions/runs?status=…`);
4. fetches the jobs of every run it found (`/runs/{id}/jobs?filter=latest`).

A first look at 84 repositories, 19 with workflows, takes 163 requests of the 5,000/hour quota. Every request after that carries the `ETag` of the last answer; GitHub answers unchanged resources with `304 Not Modified`, which does not count against the quota, so later checks cost only what changed: about two requests per active run. The answers are kept in `~/Library/Caches/runners/responses.json` (`~/.cache/runners/` on Linux), readable by you only, so this holds across runs too, not just within a watch. `--no-cache`, or `cache=false`, keeps them in memory only.

`--watch` also reads the repositories and which have workflows (steps 1–2) only every five minutes, so a refresh in between is 77 requests instead of 163, nearly all of them free. A repository that gets its first workflow shows within five minutes. When a run drops out of the active ones, the watch reads it once more (`/actions/runs/{id}`, plus its jobs) to learn how it ended.

On **GitLab**, `runners`:

1. lists the namespace's projects (a group's include its subgroups'), dropping archived ones, ones with CI/CD turned off and (unless `--forks`) forks;
2. asks each project once for its unfinished jobs (`/jobs?scope[]=created&scope[]=pending&scope[]=running…`), which point to its unfinished pipelines;
3. reads each of those pipelines and its jobs.

That is one request per project plus two per running pipeline (`--watch` lists the projects every five minutes), and in `--watch` mode two more for each pipeline when it finishes, to learn how it ended. `manual` jobs are not asked for: optional ones stay `manual` in finished pipelines forever. So a pipeline blocked only by a manual job, with nothing after it, does not show.

On **Forgejo Actions**, `runners`:

1. lists the owner's repositories (`/orgs/{org}/repos`, else `/users/{user}/repos`; with no owner, the token user's own from `/user/repos`), dropping archived, empty and mirrored ones, ones with Actions off and (unless `--forks`) forks;
2. asks each repository once for its unfinished runs, all statuses in one request (`/actions/runs?status=waiting&status=running&status=blocked`). The list gives its total in the body rather than a `Link` header, so `runners` pages by it, 50 at a time;
3. reads each run's jobs (`/actions/runs/{id}/jobs`), and each running job once more (`/actions/jobs/{id}`), since only that has its steps: when it started and the step it is on.

That is one request per repository plus one per run and one per running job, and in `--watch` mode two more for each run when it finishes. A run from a fork that someone has to approve is **waiting**; a run or job held back by the jobs it needs is **pending**; a job is **queued** until a runner takes it, showing the labels it asks for. Forgejo says nothing about which runner has a job. Its `…/actions/runners/jobs` would find the repositories with active jobs in one call, but it lists only jobs waiting for a runner or running, so it would miss runs that wait for approval, and it needs an admin's token.

On **Woodpecker CI**, `runners`:

1. lists your repositories on the server (`/user/repos`), keeping an owner's when one is given, and the active ones that have run a pipeline. `-r` looks each repository up instead (`/repos/lookup/{owner}/{name}`);
2. asks each repository for its pipelines in each status (`/repos/{id}/pipelines?status=…`), one request per status, since the filter takes one;
3. reads each of those pipelines (`/repos/{id}/pipelines/{number}`) for its workflows, which show as its jobs, with the agent each is on and the step it's on.

That is four requests per repository with pipelines and one per unfinished pipeline, and in `--watch` mode one more for each pipeline when it finishes. **pending** pipelines wait for an agent, so they show as queued; **blocked** ones wait for approval; **created** ones are pending. The server's queue and agents are left out: on a shared server such as Codeberg's they are for admins only.

On **Depot CI**, `runners` calls Depot's Connect API, a JSON `POST` per call:

1. lists the organization's latest hundred runs, finished or not (`ListRuns`), for the repositories they were for, keeping an owner's when one is given. Depot CI has no list of repositories, so one whose runs are all older shows once it runs again. `-r` takes repositories as they are;
2. lists the running and queued runs, paging by token, a hundred at a time (`ListRuns`): once for the organization, or once per repository named with `-r`;
3. reads each run's workflows and their jobs (`GetRunStatus`), keeping the unfinished workflows, and reads each unfinished job (`GetJob`) for its times and the machine it asks for.

That is one request for the latest runs (`--watch` makes it every five minutes) and one for the active ones, or one per repository named with `-r`, plus one per active run and one per unfinished job; in `--watch` mode, one more for each workflow when it finishes (`GetWorkflow`). Depot reports no quota, and nothing is cached: a `POST` has no `ETag`.

On **Depot's runners** (`-p depot`), `runners` calls the same API:

1. lists the GitHub accounts the Depot GitHub App is installed on (`ListGithubActionsConnections`), keeping the owner's when one is given, and the repositories each installation can see (`ListGithubActionsRepositories`, 250 at a time). `-r` takes repositories as they are;
2. lists the queued, waiting and running jobs on Depot's runners, newest first, paging by token, 250 at a time (`ListGithubActionsJobs`), for the given owner's or `-r`'s repositories when there are any, and groups them by workflow run;
3. lists each of those runs' jobs once more (`ListGithubActionsJobs` with the run's ID), finished ones too, so a run shows all its Depot jobs.

That is one request for the installations and one per installation for its repositories (`--watch` makes them every five minutes), one for the active jobs, plus one per active run; `--no-jobs` skips those. In `--watch` mode, a run that finishes is listed once more. Nothing is cached.

On **Namespace**, `runners` calls Namespace's Connect API the same way:

1. lists the workspace's latest hundred jobs, finished or not (`JobsService/ListJobs`), for the repositories they were for, keeping an owner's when one is given. Namespace has no list of repositories, so one whose jobs are all older shows once it runs again. `-r` takes repositories as they are;
2. lists the unfinished jobs, a hundred at a time, paging by cursor (`ListJobs` with `hasNotFinished`), for the given owner's or `-r`'s repositories when there are any, and groups them by workflow run;
3. reads the runner profiles once (`ProfileService/ListProfiles`) for their machines, and each running job the listing gave no runner (`DescribeJob`).

That is one request for the latest jobs (`--watch` makes it every five minutes), one per hundred unfinished jobs, and with jobs one for the profiles plus one per running job without a runner; `--no-jobs` skips those. In `--watch` mode, a run that finishes is read once more, from its repository's jobs since it began. Nothing is cached.

On **WarpBuild**, `runners`:

1. lists the organization's runner sets (`GET /runners`), keeping the active ones, and the latest hundred instances (`GET /runner_instance`) for the runner sets that list leaves out, such as the stock runners'. `-r` names runner sets by ID, name or label;
2. lists the allocating, allocated and running instances, WarpBuild's cloud runners included, a hundred at a time (`GET /runner_instance?status=…`), and keeps those of the runner sets in scope.

That is two requests for the runner sets and the latest instances (`--watch` makes them every five minutes) and one per hundred active instances. In `--watch` mode, an instance that finishes is read once more (`GET /runner_instance/{id}`). WarpBuild reports no quota, and nothing is cached.

On **AWS CodeBuild**, `runners`:

1. lists the region's projects (`ListProjects`) and reads them a hundred at a time (`BatchGetProjects`), keeping the runner projects: those whose webhook takes `WORKFLOW_JOB_QUEUED` events. `-r` names projects instead, runner projects or not;
2. reads those projects again for their timeouts, then lists each one's builds, newest first (`ListBuildsForProject`), and reads them (`BatchGetBuilds`);
3. pages back until a page reaches a build older than the longest one could go on (the project's queued timeout plus its build timeout, plus 15 minutes); a build that old has finished.

That is one `BatchGetProjects` per hundred projects plus two calls per project, more for a project that started over a hundred builds within its timeouts. `--watch` lists the projects every five minutes, and reads a build once more when it finishes. CodeBuild bills build minutes, not API calls; it throttles them instead. Nothing is cached: every CodeBuild call is a signed `POST`, which has no `ETag`.

On all of them, transient failures (network, 5xx, throttling) are retried with backoff, honoring `Retry-After`.

## Library

```swift
import RunnersKit

let monitor = RunsMonitor(service: GitHubService(token: token))      // or GitLabService(token:), AWSService(credentials:endpoint:)
let snapshot = await monitor.snapshot(StatusQuery(target: .owner("my-org")))   // Result<StatusSnapshot, RunnersError>

switch snapshot {
case .success(let snapshot):
    for group in snapshot.byRepository {
        print(group.repository.fullName, group.runs.map(\.run.status))
    }
case .failure(let error):
    print(error.localizedDescription)
}
```

To keep watching, read `watch`, an async sequence built on fp-swift's `withRepeat`. It takes a snapshot when you ask for the next one, waiting `interval` after the one before it finished, however long that took; a failure is an element, not the end, and cancelling your task finishes it. A run that finishes is read once more through `CIService.latest` and stays in later snapshots with its conclusion, until a newer run of the same workflow on the same branch replaces it; `snapshot.activeRuns` and `snapshot.finishedRuns` tell them apart. To drop the finished runs while watching, pass a `FinishedRuns` and call its `clear()`, which also gives the last snapshot without them to show at once. The repositories are read again every `rescan` (five minutes by default), or after a failure:

```swift
let finished = FinishedRuns()
for await snapshot in monitor.watch(query, every: .seconds(15), keeping: finished) {
    // Result<StatusSnapshot, RunnersError>
}
// elsewhere, while the loop runs:
let shown = finished.clear()  // StatusSnapshot?, without the finished runs
```

`TextReport` renders a snapshot the way the CLI does; `snapshot.json()` encodes it. The network sits behind `HTTPTransport`, so tests and other hosts can supply their own. `ConditionalTransport` adds `ETag`s from an `ETagCache`; `ETagCache.load(from:)` and `save(to:)` keep one in a file between runs.

### Layout

- `Domain/` — the shared types every service maps onto: `Owner`, `Repository`, `Run`, `Job`, `RunStatus`, `Conclusion`, `Runner`, `RateLimit`, `RunnersError`; and `Provider`, the protocol a service describes itself with.
- `Monitor/` — `CIService`, the protocol a service implements, and `RunsMonitor`, which drives one.
- `Services/<Service>/` — one folder per service: its `Provider`, its `CIService`, its wire types and endpoints, and the mapping from its responses to the domain types. `Services/Providers.swift` lists the built-in ones.
- `HTTP/` — the shared REST client: auth headers, `Link` pagination, retries, `ETag` caching.
- `Report/` — the terminal rendering.

The CLI's `Sources/runners/Config/` merges the command line, environment, `.env` and `.runners` files into `Settings`. It knows providers only through the `Provider` protocol: the `provider` setting picks one by `id`, and each provider's settings join the ones `.runners` files take.

To add a service, add `Services/<Service>/` with a type conforming to `CIService` and one conforming to `Provider`, then list the provider in `Providers.builtIn`. The provider gives:

- `id`, `name` and `repositoryTerm`: what the command line, config and reports call it;
- `tokenSettings` and `apiURLSettings`: the settings it reads, most preferred first. `.setting("forge.token")` is `forge.token` in `.runners` and `FORGE_TOKEN` in the environment; `.environment("ci.token")` is another tool's variable, read from the environment only;
- `token(from:)`, when the credentials span several settings, as AWS's key pair does: it puts them into the one token string its service takes;
- `apiURL(_:from:)` and `apiURLFormat(of:)`, when a setting holds something other than a URL, such as a host or a region;
- `fallbackAPIURL()`, for when no API URL is set: the public service's, or one another tool is configured with, as AWS reads the region from `aws configure get region`;
- `fallbackToken(apiURL:)`, for when no token is set. To borrow the token of a signed-in CLI, return `CLIToken("forge", ["auth", "token"], hint: "set FORGE_TOKEN").token()`, as GitHub does with `gh auth token`; a failure says why the CLI gave no token, then the hint. `CLIToken.value(_:)` reads anything else a CLI prints, with a failure of your choosing;
- `isRepositoryName(_:)` and `repositoryNameFormat`, when `--repo` takes something other than full names, such as AWS's project names;
- `service(token:apiURL:transport:)`, which builds its `CIService`.

## Develop

```bash
swift test
```

Formatting and lint rules are in `.swift-format`, shared with fp-swift:

```bash
swift format format --in-place --recursive Sources Tests Package.swift
```

```bash
swift format lint --strict --recursive Sources Tests Package.swift
```

The design notes in `docs/` cover the runner APIs of other CI providers.

### CI and releases

`.github/workflows/ci.yml` runs on pushes to `main` and on pull requests: swift-format in strict lint mode, then the build and tests on macOS 27 (GitHub's `xcode-27` image) and on Linux, x86_64 and arm64, in the `swift:6.4` container. [zizmor](https://zizmor.sh) audits the workflows first whenever `.github` changes.

To release, write the notes in `release.md` at the root of the repository, commit it, then tag that commit with the version and push the tag:

```bash
git tag 0.1.0
```

```bash
git push origin 0.1.0
```

`.github/workflows/release.yml` then tests the tagged commit, builds `runners` for Apple silicon and, with swift.org's Static Linux SDK, for Linux on x86_64 and aarch64, each with the tag as its `--version` (without a leading `v`), and publishes a GitHub release titled with the tag, with `release.md` as its notes and `runners-macos-arm64.tar.gz`, `runners-linux-x86_64.tar.gz` and `runners-linux-aarch64.tar.gz`, each with its `.sha256`, attached. The Linux job runs in the `swift:6.4.2` image because the SDK must match the compiler exactly; moving to another Swift release means changing the image, `SDK_URL` and `SDK_SHA256` together. A tag with a suffix, such as `1.2.0-beta.1`, makes a pre-release.

The release is signed with a Developer ID certificate and notarized by Apple when the repository has these five secrets; with none of them it ships unsigned, and with only some the release fails:

| Secret | What it holds |
| --- | --- |
| `MACOS_CERTIFICATE` | The Developer ID Application certificate with its private key, exported from Keychain Access as a `.p12`, in base64: `base64 -i certificate.p12 \| pbcopy` |
| `MACOS_CERTIFICATE_PASSWORD` | The password the `.p12` was exported with |
| `NOTARY_KEY` | An App Store Connect API key (Users and Access → Integrations, Developer access): the whole text of its `AuthKey_….p8` |
| `NOTARY_KEY_ID` | That key's ID |
| `NOTARY_ISSUER_ID` | The issuer ID shown above the keys |

Only the job that signs gets them, and it runs none of the repository's code. A bare binary can't be stapled, so Gatekeeper looks up its notarization online the first time it runs.

Once the release is out, the workflow removes `release.md` from `main` in a commit of its own, so pull before writing the next notes. It leaves the file alone if `main` already has different notes in it. A tag whose commit has no `release.md`, or only blank lines in it, releases nothing.
