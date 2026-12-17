import Foundation
import HegelTesting

@testable import RunnersKit

/// Fixed points the properties build on.
enum Fixtures {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    static func url(_ string: String) -> URL {
        URL(string: string) ?? URL(filePath: "/")
    }

    static func repository(_ fullName: String, id: String) -> Repository {
        Repository(
            id: id,
            name: String(fullName.split(separator: "/").last ?? ""),
            fullName: fullName,
            webURL: url("https://example.com/\(fullName)")
        )
    }

    static func snapshot(_ runs: [ActiveRun], at date: Date = now) -> StatusSnapshot {
        StatusSnapshot(
            provider: GitHubProvider(),
            owner: nil,
            repositoryCount: Set(runs.map(\.repository.id)).count,
            runs: runs,
            rateLimit: nil,
            fetchedAt: date
        )
    }
}

extension ActiveRun {
    /// The same run with another status, as a later read of the service gives it.
    func with(status: RunStatus, conclusion: Conclusion? = nil, completedAt: Date? = nil)
        -> ActiveRun
    {
        ActiveRun(
            repository: repository,
            run: Run(
                id: run.id,
                name: run.name,
                title: run.title,
                number: run.number,
                attempt: run.attempt,
                trigger: run.trigger,
                status: status,
                conclusion: conclusion,
                branch: run.branch,
                commit: run.commit,
                webURL: run.webURL,
                createdAt: run.createdAt,
                startedAt: run.startedAt,
                completedAt: completedAt,
                actor: run.actor
            ),
            jobs: jobs
        )
    }

    /// The test's own reading of "a newer run of the same workflow on the same branch of the
    /// same repository", kept apart from ``ActiveRun/replaces(_:)`` so that a mistake there
    /// shows.
    func isNewerRun(of other: ActiveRun) -> Bool {
        id != other.id
            && repository.id == other.repository.id
            && run.name == other.run.name
            && run.branch == other.run.branch
            && run.createdAt > other.run.createdAt
    }
}

/// Whether `lhs` may come right before `rhs` in a list "grouped by repository name, newest run
/// first": the repository names in order, and the same repository's runs newest first.
func mayPrecede(_ lhs: ActiveRun, _ rhs: ActiveRun) -> Bool {
    switch lhs.repository.fullName.localizedStandardCompare(rhs.repository.fullName) {
        case .orderedAscending: true
        case .orderedDescending: false
        case .orderedSame: lhs.run.createdAt >= rhs.run.createdAt
    }
}

/// Whether each repository's runs stand together, in one block.
func isGrouped(_ runs: [ActiveRun]) -> Bool {
    var closed = Set<String>()
    var current: String?
    for run in runs where run.repository.id != current {
        if let current { closed.insert(current) }
        guard !closed.contains(run.repository.id) else { return false }
        current = run.repository.id
    }
    return true
}

enum Draw {
    /// Repository names as GitHub, GitLab and Forgejo allow them, chosen to sort close
    /// together: numbers of different widths, a nested GitLab group, a dot and a dash. No two
    /// differ only in case: those services treat such names as the same repository.
    static let repositoryNames = [
        "octo/app", "octo/app-1", "octo/app-01", "octo/app2", "octo/app10", "octo/app.web",
        "group/sub/app", "group/app", "Octo-2/api", "octo/Zeta",
    ]

    /// `count` repositories with distinct names and ids, drawn from ``repositoryNames``.
    static func repositories(count: ClosedRange<Int>) -> Gen<[Repository]> {
        Gen.set(of: .element(of: repositoryNames), count: count)
            .map { names in
                names.sorted().enumerated()
                    .map { index, name in Fixtures.repository(name, id: "r\(index + 1)") }
            }
    }

    static let runStatuses = Gen<RunStatus>.allCases
    static let activeStatuses = Gen.element(of: RunStatus.active)
    static let conclusions = Gen<Conclusion>.allCases

    /// The statuses a query asks for: all the active ones, as by default, or some of them,
    /// as `--status` asks.
    static let askedStatuses: Gen<Set<RunStatus>> = .oneOf(
        .just(Set(RunStatus.active)),
        .set(of: activeStatuses, count: 1...RunStatus.active.count)
    )

    /// A failed read that is worth asking again about: every error but `notFound`.
    static let retryableFailures: Gen<RunnersError> = .element(of: [
        .server(status: 502, message: "Bad Gateway"),
        .transport("The network connection was lost."),
        .rateLimited(resetAt: nil),
        .throttled(retryAfter: nil),
        .unauthorized("Bad credentials"),
        .forbidden("Resource not accessible by integration"),
        .unexpectedStatus(418, message: "I'm a teapot"),
        .decoding("missing key"),
        .tokenUnavailable("gh is not signed in"),
        .configuration("token"),
        .invalidURL("https://"),
        .encoding("output"),
        .cache("responses.json"),
    ])
}
