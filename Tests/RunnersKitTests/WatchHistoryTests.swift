import FP
import Foundation
import Synchronization
import Testing

@testable import RunnersKit

@Suite("Watch history")
struct WatchHistoryTests {
    let app = Fixtures.repository("octo/app")

    func active(_ id: Int, branch: String = "main", minutesAgo: Double = 5) -> ActiveRun {
        let run = Fixtures.run(id, .running, minutesAgo: minutesAgo)
        return ActiveRun(repository: app, run: run.with(branch: branch))
    }

    func finished(_ active: ActiveRun, _ conclusion: Conclusion = .success) -> ActiveRun {
        ActiveRun(repository: active.repository, run: active.run.finished(conclusion))
    }

    func snapshot(_ runs: [ActiveRun]) -> StatusSnapshot {
        StatusSnapshot(
            provider: GitHubProvider(),
            owner: nil,
            repositoryCount: 1,
            runs: runs,
            rateLimit: nil,
            fetchedAt: Fixtures.now
        )
    }

    @Test("keeps a run that finished, with how it ended")
    func keepsFinished() {
        var history = WatchHistory()
        let run = active(7)
        _ = history.record(snapshot([run]), ended: [])
        #expect(history.ended(in: snapshot([])).map(\.id) == [run.id])
        let shown = history.record(snapshot([]), ended: [(run, .success(finished(run, .failure)))])
        #expect(shown.runs.map(\.run.conclusion) == [.failure])
        #expect(history.unfinished.isEmpty)
        // It stays on later snapshots without being read again.
        #expect(history.ended(in: snapshot([])).isEmpty)
        #expect(history.record(snapshot([]), ended: []).runs.map(\.id) == [run.id])
    }

    @Test("asks again about a run it could not read, and drops one that is gone")
    func unreadable() {
        var history = WatchHistory()
        let (kept, gone) = (active(7), active(8))
        _ = history.record(snapshot([kept, gone]), ended: [])
        let shown = history.record(
            snapshot([]),
            ended: [
                (kept, .failure(.server(status: 502, message: ""))),
                (gone, .failure(.notFound("run"))),
            ]
        )
        #expect(shown.runs.isEmpty)
        #expect(history.ended(in: snapshot([])).map(\.id) == [kept.id])
    }

    @Test("drops a run that left the statuses asked for without finishing")
    func leftStatuses() {
        var history = WatchHistory()
        let run = active(7)
        _ = history.record(snapshot([run]), ended: [], asking: [.running])
        let queued = ActiveRun(repository: run.repository, run: run.run.with(status: .queued))
        let shown = history.record(
            snapshot([]),
            ended: [(run, .success(queued))],
            asking: [.running]
        )
        #expect(shown.runs.isEmpty)
        #expect(history.unfinished.isEmpty)
    }

    /// GitHub lists a repository's runs with one request per status, so a run that goes from
    /// queued to running between two of them is in neither.
    @Test("shows a run the listing missed, and how it ended when it finishes before the next")
    func missedByListing() {
        var history = WatchHistory()
        let run = active(7)
        _ = history.record(snapshot([run]), ended: [])
        let missed = history.record(snapshot([]), ended: [(run, .success(run))])
        #expect(missed.runs == [run])
        let ended = finished(run)
        let shown = history.record(snapshot([]), ended: [(run, .success(ended))])
        #expect(shown.runs == [ended])
    }

    @Test("drops a run the listing missed twice in a row, as one it leaves out on purpose")
    func missedTwice() {
        var history = WatchHistory()
        let run = active(7)
        _ = history.record(snapshot([run]), ended: [])
        _ = history.record(snapshot([]), ended: [(run, .success(run))])
        #expect(history.record(snapshot([]), ended: [(run, .success(run))]).runs.isEmpty)
        #expect(history.unfinished.isEmpty)
        #expect(history.clearFinished()?.runs.isEmpty == true)
    }

    @Test("replaces a finished run with a newer run of the same workflow on the same branch")
    func replaced() {
        var history = WatchHistory()
        let (old, other) = (active(7, minutesAgo: 10), active(8, branch: "dev", minutesAgo: 10))
        _ = history.record(snapshot([old, other]), ended: [])
        _ = history.record(
            snapshot([]),
            ended: [(old, .success(finished(old))), (other, .success(finished(other)))]
        )
        let newer = active(9, minutesAgo: 1)
        #expect(
            history.record(snapshot([newer]), ended: []).runs.map(\.id) == [newer.id, other.id]
        )
    }

    @Test("shows a finished run again as active when it is re-run")
    func rerun() {
        var history = WatchHistory()
        let run = active(7)
        _ = history.record(snapshot([run]), ended: [])
        _ = history.record(snapshot([]), ended: [(run, .success(finished(run)))])
        let shown = history.record(snapshot([run]), ended: [])
        #expect(shown.runs.map(\.run.status) == [.running])
        #expect(history.finished.isEmpty)
    }

    @Test("clears the finished runs on show, and still shows a run that finishes later")
    func clearFinished() {
        var history = WatchHistory()
        #expect(history.clearFinished() == nil)
        let (done, going, later) = (active(7), active(8, branch: "dev"), active(9, branch: "fix"))
        _ = history.record(snapshot([done, going, later]), ended: [])
        let before = history.record(
            snapshot([going, later]),
            ended: [(done, .success(finished(done)))]
        )
        #expect(Set(before.runs.map(\.id)) == [done.id, going.id, later.id])

        let cleared = history.clearFinished()
        #expect(Set(cleared?.runs.map(\.id) ?? []) == [going.id, later.id])
        #expect(history.finished.isEmpty)
        #expect(history.record(snapshot([going, later]), ended: []).runs.count == 2)

        let after = history.record(snapshot([going]), ended: [(later, .success(finished(later)))])
        #expect(Set(after.runs.map(\.id)) == [going.id, later.id])
    }

    @Test("lets the reader clear the finished runs while it watches")
    func clearWhileWatching() async throws {
        let run = active(7)
        let service = EndingService(first: run, last: finished(run))
        let finishedRuns = FinishedRuns()
        var snapshots = RunsMonitor(service: service)
            .watch(StatusQuery(), every: .zero, keeping: finishedRuns)
            .makeAsyncIterator()
        _ = await snapshots.next(isolation: #isolation)
        let ended = try #require(await snapshots.next(isolation: #isolation)).get()
        #expect(ended.runs.map(\.run.status) == [.completed])

        #expect(try #require(finishedRuns.clear()).runs.isEmpty)
        #expect(try #require(await snapshots.next(isolation: #isolation)).get().runs.isEmpty)
        #expect(service.latestReads == 1)
    }

    @Test("reads a run once more when it drops out, and keeps it in the watch")
    func watch() async {
        let run = active(7)
        let service = EndingService(first: run, last: finished(run, .timedOut))
        var results: [Result<StatusSnapshot, RunnersError>] = []
        for await result in RunsMonitor(service: service).watch(StatusQuery(), every: .zero).prefix(
            3
        ) {
            results.append(result)
        }
        let statuses = results.map { (try? $0.get())?.runs.map(\.run.status) }
        #expect(statuses == [[.running], [.completed], [.completed]])
        #expect(service.latestReads == 1)
    }

    /// Reports `first` as active on the first look only, and `last` when asked how it ended.
    final class EndingService: CIService {
        let provider: any Provider = GitHubProvider()
        let first: ActiveRun
        let last: ActiveRun
        private let looks = Atomic(0)
        private let reads = Atomic(0)

        init(first: ActiveRun, last: ActiveRun) {
            self.first = first
            self.last = last
        }

        var latestReads: Int { reads.load(ordering: .relaxed) }

        func scope(for query: StatusQuery) async -> Result<MonitorScope, RunnersError> {
            .success(MonitorScope(owner: nil, repositories: [first.repository]))
        }

        func activeRuns(
            in repositories: [Repository],
            query: StatusQuery
        ) async -> Result<[ActiveRun], RunnersError> {
            .success(looks.add(1, ordering: .relaxed).newValue == 1 ? [first] : [])
        }

        func latest(_ run: ActiveRun, query: StatusQuery) async -> Result<ActiveRun, RunnersError> {
            reads.add(1, ordering: .relaxed)
            return .success(last)
        }

        func rateLimit() async -> RateLimit? { nil }
    }
}

extension Run {
    func with(branch: String) -> Run {
        Run(
            id: id,
            name: name,
            title: title,
            number: number,
            attempt: attempt,
            trigger: trigger,
            status: status,
            conclusion: conclusion,
            branch: branch,
            commit: commit,
            webURL: webURL,
            createdAt: createdAt,
            startedAt: startedAt,
            completedAt: completedAt,
            actor: actor
        )
    }

    func with(status: RunStatus) -> Run {
        Run(
            id: id,
            name: name,
            title: title,
            number: number,
            attempt: attempt,
            trigger: trigger,
            status: status,
            conclusion: conclusion,
            branch: branch,
            commit: commit,
            webURL: webURL,
            createdAt: createdAt,
            startedAt: startedAt,
            completedAt: completedAt,
            actor: actor
        )
    }

    func with(completedAt: Date?) -> Run {
        Run(
            id: id,
            name: name,
            title: title,
            number: number,
            attempt: attempt,
            trigger: trigger,
            status: status,
            conclusion: conclusion,
            branch: branch,
            commit: commit,
            webURL: webURL,
            createdAt: createdAt,
            startedAt: startedAt,
            completedAt: completedAt,
            actor: actor
        )
    }

    func finished(_ conclusion: Conclusion, minutesAgo: Double = 1) -> Run {
        Run(
            id: id,
            name: name,
            title: title,
            number: number,
            attempt: attempt,
            trigger: trigger,
            status: .completed,
            conclusion: conclusion,
            branch: branch,
            commit: commit,
            webURL: webURL,
            createdAt: createdAt,
            startedAt: startedAt,
            completedAt: Fixtures.minutesAgo(minutesAgo),
            actor: actor
        )
    }
}
