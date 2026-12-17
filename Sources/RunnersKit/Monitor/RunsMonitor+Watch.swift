import FP
import Foundation
import Synchronization

extension RunsMonitor {
    /// A snapshot each time the sequence is read, with at least `interval` between the end of
    /// one snapshot and the start of the next.
    ///
    /// The first comes at once. A slow snapshot never shortens the wait after it, so the API
    /// is not read back to back. Nothing is fetched until it is asked for, and a failure is an
    /// element rather than the end: the next read tries again. The repositories to check are
    /// read again only once `rescan` has passed, or after a failure. A run that drops out of a
    /// snapshot is read once more: one that finished stays in the snapshots with how it ended,
    /// until a newer run of the same workflow on the same branch replaces it, and one still in
    /// a status asked for stays as read for one snapshot. The sequence finishes when the
    /// reading task is cancelled.
    ///
    /// The finished runs are kept in `finished`, which the reader can clear while it reads, to
    /// leave only the active runs on show.
    ///
    /// The sequence keeps one scope and one history, so read it in one loop: a second loop
    /// over the same sequence would share them. For another loop, call `watch` again.
    public func watch(
        _ query: StatusQuery,
        every interval: Duration,
        rescan: Duration = .seconds(300),
        keeping finished: FinishedRuns = FinishedRuns()
    ) -> some AsyncSequence<Result<StatusSnapshot, RunnersError>, Never> & Sendable {
        let state = WatchState(
            monitor: self,
            query: query,
            rescan: rescan,
            finished: finished
        )

        return withRepeat(interval: interval, from: .finish) { await state.next() }
    }

    /// What became of each run, read at the same time.
    func latest(
        of runs: [ActiveRun],
        query: StatusQuery
    ) async -> [(run: ActiveRun, latest: Result<ActiveRun, RunnersError>)] {
        let service = service
        return await runs.traverseAsync(concurrency: query.concurrency) { run in
            (run: run, latest: await service.latest(run, query: query))
        }
        .get()
    }
}

/// The runs a watch saw finish and keeps on show, which its reader can clear while it watches.
public final class FinishedRuns: Sendable {
    let history = Mutex(WatchHistory())

    public init() {}

    /// Forgets the finished runs on show and gives the last snapshot without them, to show at
    /// once, or nil before the first. A run that finishes afterwards shows as usual.
    public func clear() -> StatusSnapshot? {
        history.withLock { $0.clearFinished() }
    }
}

/// What a watch keeps between snapshots: the scope, reused for a while, and the runs it saw
/// finish, in ``FinishedRuns``.
///
/// `withRepeat` never starts a call before the last one returns, so only a clear can change
/// the history between a read and the write after it, and it only drops finished runs: the
/// runs read as finished in between still show. The locks are never held across an `await`.
final class WatchState: Sendable {
    let monitor: RunsMonitor
    let query: StatusQuery
    let rescan: Duration
    let finished: FinishedRuns
    private let scope = Mutex<ReadScope?>(nil)

    init(monitor: RunsMonitor, query: StatusQuery, rescan: Duration, finished: FinishedRuns) {
        self.monitor = monitor
        self.query = query
        self.rescan = rescan
        self.finished = finished
    }

    /// A snapshot, with the runs that finished since the last one still on show.
    func next() async -> Result<StatusSnapshot, RunnersError> {
        await snapshot().mapAsync { snapshot in
            let ended = finished.history.withLock { $0.ended(in: snapshot) }
            let latest = await monitor.latest(of: ended, query: query)
            return finished.history.withLock {
                $0.record(snapshot, ended: latest, asking: query.statuses)
            }
        }
    }

    /// A snapshot in the kept scope, or in a fresh one. A failure drops the scope, in case a
    /// repository in it is gone.
    func snapshot() async -> Result<StatusSnapshot, RunnersError> {
        let scope = await currentScope(at: monitor.now())
        let snapshot = await scope.flatMapAsync { read in
            await monitor.snapshot(query, in: read.scope)
        }
        self.scope.withLock { $0 = snapshot.isSuccess ? try? scope.get() : nil }
        return snapshot
    }

    func currentScope(at now: Date) async -> Result<ReadScope, RunnersError> {
        if let scope = scope.withLock({ $0 }), scope.isFresh(at: now, within: rescan) {
            return .success(scope)
        }
        return await monitor.service.scope(for: query)
            .map { ReadScope(scope: $0, readAt: now) }
    }
}

/// A scope and when it was read.
struct ReadScope: Sendable {
    let scope: MonitorScope
    let readAt: Date

    func isFresh(at now: Date, within age: Duration) -> Bool {
        now.timeIntervalSince(readAt) < age.seconds
    }
}

extension Duration {
    var seconds: TimeInterval {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}
