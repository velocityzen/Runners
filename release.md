`runners` now watches seven more CI services and runner vendors, lists runners with `--runners`, and lets you clear finished runs with `r` while watching.

## ✨ New

- **Seven more services**, each picked with `-p`:
  - **Forgejo Actions** (`-p forgejo`): the unfinished runs of an owner's repositories, with their jobs and the step each is on. Codeberg by default; set `FORGEJO_HOST` or pass `--api-url` for your own instance. The token is `FORGEJO_TOKEN` or `CODEBERG_TOKEN`. Without one, `runners` reads public repositories, so name an owner or `-r`. A run from a fork that awaits approval shows as waiting.
  - **Woodpecker CI** (`-p woodpecker`): the unfinished pipelines of your repositories, on ci.codeberg.org by default or the server in `WOODPECKER_SERVER`. Each workflow shows as a job, with its agent and current step. The token is `WOODPECKER_TOKEN`, a personal access token from your user page on the Woodpecker server, not your Codeberg token. Public repositories named with `-r` work without one.
  - **Depot CI** (`-p depot-ci`): your Depot organization's running and queued runs. Each workflow shows as a run of its own, linked to its page on depot.dev, and each job shows the CPUs and memory it asked for. The token is `DEPOT_TOKEN`, an organization API token.
  - **GitHub Actions jobs on Depot runners** (`-p depot`): the queued, waiting and running jobs on Depot's machines, grouped by workflow run, with the runner label, CPUs and memory, the time spent in Depot's queue and a link to the job on GitHub. It covers the repositories the Depot GitHub App can see. It takes the same `DEPOT_TOKEN`.
  - **Namespace** (`-p namespace`): the unfinished GitHub Actions jobs on your workspace's runners, grouped by workflow run, with the runner profile, the machine it gives and how long the job waited. The token is `NAMESPACE_TOKEN` or `NSC_TOKEN`; without one, `runners` borrows a signed-in `nsc`'s. The README shows how to create a token that lasts a long watch.
  - **WarpBuild** (`-p warpbuild`): busy and starting runner instances, grouped by runner set, with the job's workflow, name and repository, the instance's machine and how long it waited. `-r` picks runner sets by ID, name or label. The key is `WARPBUILD_API_KEY`, with the CI scope. WarpBuild doesn't say how a job ended, so a finished run shows without a result.
  - **AWS CodeBuild** (`-p aws`): one region's CodeBuild projects that run GitHub Actions jobs, or the projects `-r` names. Each job shows as a build, with its compute, image or fleet, and phase. Keys come from `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` and `AWS_SESSION_TOKEN`, else from the AWS CLI's profile; the region from `AWS_REGION` or `AWS_DEFAULT_REGION`, else the AWS CLI's. The README lists the four CodeBuild permissions it needs.
- **AWS credentials that expire**: credentials from the AWS CLI, such as SSO's or an assumed role's, are renewed five minutes before they run out, so a long `--watch` keeps going. If your SSO session itself has ended, the watch shows the error until you run `aws sso login`, then carries on.
- **`--runners`**: lists runners instead of runs, grouped as busy, idle, paused and offline. Each line gives the runner's kind, vendor, OS or machine and labels, and on GitLab the jobs it is running. It works with `--watch` and `--json`, on GitHub and GitLab. It needs more access than runs do:
  - GitHub organization runners need the `admin:org` scope (`gh auth refresh -s admin:org`), or a fine-grained token with "Self-hosted runners" read access. Larger hosted runners need `manage_runners:org`.
  - GitLab group runners need the Owner role and the `manage_runner` scope; project runners need the Maintainer role.
  - When the token can't read the larger runners, or can't administer a repository, those runners are left out with a note saying why.
- **Runner vendors on GitHub jobs**: a job on Depot, Blacksmith, WarpBuild, Namespace, Ubicloud or AWS CodeBuild names the vendor before its runner, or before the labels a queued job waits for. These runners register with GitHub as self-hosted, so before, a job showed only a runner name. `--json` has it as `runner_host`.
- **Keys while watching**: press `r` to clear finished runs at once, without a new request, and `q` to quit. The keys are listed under the report and work when both input and output are a terminal. Ctrl-C and Ctrl-Z still work.
- **Watches that come back**: a terminal that restores sessions and supports [Program Resume](https://www.superlogical.com/rex/docs/build/program-resume) (OSC 7577) learns how to start the watch again: the same program, arguments and directory. Quitting with `q` or Ctrl-C clears it, so only a watch that was still running comes back. A one-off check sends nothing.

## 🔧 Improvements

- **GitHub says which scope is missing**: when GitHub refuses a request with 403 and your classic token lacks the scope the endpoint takes, the error names it, the scopes the token has, and the `gh` command that adds it, such as "The token needs the admin:org scope and has gist, repo; for gh's token, gh auth refresh -s admin:org adds it." Fine-grained tokens have no scopes to compare, so their errors are as before.

## 🧩 RunnersKit

- **New services**: `ForgejoService`, `WoodpeckerService`, `DepotCIService`, `DepotService`, `NamespaceService`, `WarpBuildService` and `AWSService`, with their providers in `Providers.builtIn`. RunnersKit now depends on swift-crypto on Linux, to sign AWS requests; Apple platforms use CryptoKit.
- **Runner lists**: `RunsMonitor.runners(_:)` gives a `RunnersSnapshot`, and `watchRunners(_:every:)` a sequence of them. `CIService.runners(for:)` fails by default, so a service of your own needs no change.
- **`Job.runnerHost`**: the `RunnerHost` a job's labels ask for, if any, encoded as `runner_host`.
- **`FinishedRuns`**: pass one to `watch(_:every:keeping:)` and call `clear()` to drop the finished runs; it returns the last snapshot without them. The sequence `watch` returns is now `Sendable`.
- **`CLIToken.value(_:)`** reads what a CLI prints besides a token, such as `aws configure get region`.
- **`HTTPRequest`** has a `method` and a `body`. An `HTTPTransport` of your own needs to send them.
- **Breaking for providers of your own**: `Provider.defaultAPIURL` is replaced by `fallbackAPIURL() async -> Result<URL, RunnersError>`, which can ask another tool for the URL. `token(from:)`, `apiURLFormat(of:)`, `isRepositoryName(_:)` and `repositoryNameFormat` are new, with defaults.
