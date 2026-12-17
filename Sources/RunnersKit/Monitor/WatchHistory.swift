import FP

/// What a watch remembers between snapshots, so a run that finishes stays on show with how it
/// ended until a newer run of the same workflow on the same branch takes its place.
struct WatchHistory: Sendable {
    /// Runs last seen unfinished, by id, including ones whose final state could not be read yet.
    private(set) var unfinished: [String: ActiveRun] = [:]
    /// Finished runs still on show.
    private(set) var finished: [ActiveRun] = []
    /// Runs the last listing missed and a read found in a status asked for.
    private(set) var missed: Set<String> = []
    /// The last snapshot with the runs it missed, without the finished runs.
    private(set) var latest: StatusSnapshot?

    /// Runs that were unfinished and are not among the snapshot's: they ended, or left the
    /// statuses asked for.
    func ended(in snapshot: StatusSnapshot) -> [ActiveRun] {
        let current = Set(snapshot.runs.map(\.id))
        return unfinished.values
            .filter { !current.contains($0.id) }
            .sorted { $0.id < $1.id }
    }

    /// Takes in a snapshot and what became of the runs that ended, and gives the snapshot with
    /// the finished runs still on show.
    ///
    /// A run read as finished goes on show. A run read in one of the `statuses` asked for did
    /// not end: the listing missed it, as when it changed status between two requests. It
    /// shows as read, and is read again if the next listing misses it too. When that read
    /// finds it in a status asked for again, it leaves: the listing leaves it out on purpose,
    /// as GitLab's does a pipeline that waits for a manual job. A run that is gone, or not
    /// finished and in another status, leaves. A run that could not be read is tried again
    /// next time.
    mutating func record(
        _ snapshot: StatusSnapshot,
        ended: [(run: ActiveRun, latest: Result<ActiveRun, RunnersError>)],
        asking statuses: [RunStatus] = RunStatus.active
    ) -> StatusSnapshot {
        let retries = ended.compactMap { $0.latest.isRetryable ? $0.run : nil }
        let read = ended.map(\.latest).successes()
        let missedNow = read.filter { statuses.contains($0.run.status) && !missed.contains($0.id) }
        let justFinished = read.filter(\.isFinished)
        let active = snapshot.with(runs: snapshot.runs + missedNow)
        unfinished = Dictionary(
            (active.runs + retries).map { ($0.id, $0) },
            uniquingKeysWith: { new, _ in new }
        )
        missed = Set(missedNow.map(\.id))
        finished = Self.onShow(finished + justFinished, besides: active.runs)
        latest = active
        return active.with(runs: ActiveRun.ordered(active.runs + finished))
    }

    /// Forgets the finished runs on show and gives the last snapshot without them, or nil
    /// before the first. Runs still unfinished are kept, so one that finishes later shows.
    mutating func clearFinished() -> StatusSnapshot? {
        finished = []
        return latest.map { $0.with(runs: ActiveRun.ordered($0.runs)) }
    }

    /// Finished runs that are not running again and that no newer run of theirs replaced.
    static func onShow(_ finished: [ActiveRun], besides current: [ActiveRun]) -> [ActiveRun] {
        let running = Set(current.map(\.id))
        let everything = current + finished
        return finished.uniqued(by: \.id)
            .filter { !running.contains($0.id) }
            .filter { run in !everything.contains { $0.replaces(run) } }
    }
}

extension ActiveRun {
    public var isFinished: Bool {
        run.status == .completed
    }

    /// A newer run of the same workflow on the same branch of the same repository.
    func replaces(_ other: ActiveRun) -> Bool {
        id != other.id
            && repository.id == other.repository.id
            && run.name == other.run.name
            && run.branch == other.run.branch
            && run.createdAt > other.run.createdAt
    }
}

extension Result where Failure == RunnersError {
    /// A failure worth asking again about; a run that is gone is not.
    var isRetryable: Bool {
        guard case .failure(let error) = self else { return false }
        if case .notFound = error { return false }
        return true
    }
}
