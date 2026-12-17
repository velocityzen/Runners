import Foundation
import HegelTesting
import Testing

@testable import RunnersKit

/// One watch: the history under test, the service it watches, and the model it is checked
/// against.
///
/// Each `watch` step does what `WatchState.next` does: it lists the runs in the statuses asked
/// for, reads each run that `ended(in:)` names, and records the snapshot with what the reads
/// gave.
struct WatchRun: Sendable {
    var history = WatchHistory()

    // This test case's policy.
    let repositories: [Repository]
    let workflows: [String]
    let branches: [String?]
    let asked: Set<RunStatus>
    /// How often reading a run that ended fails in a way worth retrying.
    let readFailureRate: Double
    /// How often an active run is missing from a listing, as when it changed status between
    /// two pages of it.
    let listingGapRate: Double

    // The service: every run there is, by id, and the ids in the order the runs started.
    // A run keeps its repository, workflow, branch and creation time; its status changes.
    var service: [String: ActiveRun] = [:]
    var started: [String] = []
    /// Runs the listing leaves out on purpose while their status stays as it is, as GitLab's
    /// does a pipeline that waits for a manual job.
    var leftOut: Set<String> = []
    var clock = Fixtures.now
    var runNumber = 0

    // The model.
    /// Runs the watch must read once they leave the listing: the ones last listed or missed,
    /// and the ones it could not read.
    var toRead: [String: ActiveRun] = [:]
    /// The ones of `toRead` it could not read.
    var failedReads: Set<String> = []
    /// Runs the last listing missed and a read found in a status asked for.
    var missedOnce: Set<String> = []
    /// The finished runs on show.
    var onShow: [String: ActiveRun] = [:]
    /// The runs of the last snapshot, listed or missed, without the finished ones; nil before
    /// the first.
    var lastActive: [ActiveRun]?

    /// The ids of the runs in the service that match, in the order they started.
    func runIDs(where isIncluded: (ActiveRun) -> Bool) -> [String] {
        started.filter { service[$0].map(isIncluded) ?? false }
    }

    /// A run of the service to change.
    func drawRun(_ tc: TestCase, where isIncluded: (ActiveRun) -> Bool) throws -> String {
        let ids = runIDs(where: isIncluded)
        try tc.assume(!ids.isEmpty)
        return try tc.draw(.element(of: ids), named: "run")
    }
}

extension WatchRun {
    mutating func startRun(_ tc: TestCase) throws {
        let name = try tc.draw(.element(of: repositories.map(\.fullName)), named: "repository")
        let workflow = try tc.draw(.element(of: workflows), named: "workflow")
        let branch = try tc.draw(.element(of: branches), named: "branch")
        // Runs start about now: the same minute as another, a little before, or after.
        let minutes = try tc.draw(.int(in: -2...2), named: "createdMinutesFromNow")
        let status = try tc.draw(Draw.activeStatuses, named: "status")
        guard let repository = repositories.first(where: { $0.fullName == name }) else { return }
        runNumber += 1
        let run = ActiveRun(
            repository: repository,
            run: Run(
                id: String(runNumber),
                name: workflow,
                status: status,
                branch: branch,
                webURL: Fixtures.url("https://example.com/\(name)/runs/\(runNumber)"),
                createdAt: clock.addingTimeInterval(Double(minutes) * 60)
            )
        )
        service[run.id] = run
        started.append(run.id)
    }

    /// One snapshot of the watch, checked against the model.
    mutating func watch(_ tc: TestCase) throws {
        clock = clock.addingTimeInterval(60)
        var listed: [ActiveRun] = []
        for id in started {
            guard let run = service[id], asked.contains(run.run.status), !leftOut.contains(id)
            else { continue }
            if listingGapRate > 0,
                try tc.draw(.bool(probability: listingGapRate), named: "missingFromListing")
            {
                continue
            }
            listed.append(run)
        }
        let listedIDs = Set(listed.map(\.id))
        let snapshot = Fixtures.snapshot(listed, at: clock)

        let ended = history.ended(in: snapshot)
        #expect(
            ended.map(\.id) == toRead.keys.filter { !listedIDs.contains($0) }.sorted(),
            "the runs to read are the ones last listed or not read, and not listed now"
        )
        if ended.contains(where: { failedReads.contains($0.id) }) {
            try tc.event("asked again about a run it could not read")
        }

        var reads: [(run: ActiveRun, latest: Result<ActiveRun, RunnersError>)] = []
        for run in ended {
            reads.append((run, try read(run, tc)))
        }
        // The reader can clear the finished runs while the watch reads the runs that ended.
        // The runs those reads find finished still show.
        if try tc.draw(.bool(probability: 0.1), named: "clearedWhileReading") {
            if !onShow.isEmpty { try tc.event("cleared finished runs while reading") }
            _ = history.clearFinished()
            onShow = [:]
        }
        let shown = history.record(snapshot, ended: reads, asking: Array(asked))

        let active = try update(listed: listed, reads: reads, tc)
        check(shown, active: active)
        if shown.runs.count > active.count { try tc.event("a finished run on show") }
    }

    /// What the service says about a run now.
    func read(_ run: ActiveRun, _ tc: TestCase) throws -> Result<ActiveRun, RunnersError> {
        guard let latest = service[run.id] else { return .failure(.notFound(run.id)) }
        if readFailureRate > 0,
            try tc.draw(.bool(probability: readFailureRate), named: "readFails")
        {
            return .failure(try tc.draw(Draw.retryableFailures, named: "failure"))
        }
        return .success(latest)
    }

    /// The model's take on a snapshot: what to read next time, and the finished runs on show.
    /// Gives the active runs: the ones listed, and the ones the listing missed.
    mutating func update(
        listed: [ActiveRun],
        reads: [(run: ActiveRun, latest: Result<ActiveRun, RunnersError>)],
        _ tc: TestCase
    ) throws -> [ActiveRun] {
        var retries: [String: ActiveRun] = [:]
        var justFinished: [ActiveRun] = []
        var missed: [ActiveRun] = []
        for (run, latest) in reads {
            switch latest {
                case .success(let latest) where latest.run.status == .completed:
                    justFinished.append(latest)
                    try tc.event("read a run as finished")
                case .success(let latest) where asked.contains(latest.run.status):
                    if missedOnce.contains(latest.id) {
                        try tc.event("a run missed twice in a row left")
                    } else {
                        missed.append(latest)
                        try tc.event("a run the listing missed shows as read")
                    }
                case .success:
                    try tc.event("a run left the statuses asked for")
                case .failure(.notFound):
                    try tc.event("a run is gone")
                case .failure:
                    retries[run.id] = run
            }
        }
        let active = listed + missed
        toRead = retries
        for run in active { toRead[run.id] = run }
        failedReads = Set(retries.keys)
        missedOnce = Set(missed.map(\.id))

        for run in active where onShow.removeValue(forKey: run.id) != nil {
            try tc.event("a re-run took a finished run off show")
        }
        for run in justFinished { onShow[run.id] = run }
        let everything = active + Array(onShow.values)
        let replaced = onShow.values.filter { old in everything.contains { $0.isNewerRun(of: old) }
        }
        for run in replaced { onShow[run.id] = nil }
        if !replaced.isEmpty { try tc.event("a newer run replaced a finished one") }
        lastActive = active
        return active
    }

    func check(_ shown: StatusSnapshot, active: [ActiveRun]) {
        let activeIDs = Set(active.map(\.id))
        let shownIDs = shown.runs.map(\.id)
        #expect(Set(shownIDs).count == shownIDs.count, "each run shows once")
        #expect(
            Set(shownIDs) == activeIDs.union(onShow.keys),
            "the runs listed or missed now and the finished runs on show"
        )
        for run in shown.runs {
            if activeIDs.contains(run.id) {
                #expect(active.contains(run), "a run shows as listed, or as read when missed")
            } else {
                #expect(run == onShow[run.id], "a finished run shows as it was read")
                #expect(run.run.status == .completed, "a run not active shows only finished")
                #expect(
                    !shown.runs.contains { $0.isNewerRun(of: run) },
                    "a finished run shows only while no newer run of its workflow shows"
                )
            }
        }
        for (lhs, rhs) in zip(shown.runs, shown.runs.dropFirst()) {
            #expect(mayPrecede(lhs, rhs), "by repository name, newest run first")
        }
        #expect(isGrouped(shown.runs), "each repository's runs together")
    }

    /// The reader clears the finished runs on show.
    mutating func clear(_ tc: TestCase) throws {
        if !onShow.isEmpty { try tc.event("cleared finished runs on show") }
        let cleared = history.clearFinished()
        onShow = [:]
        guard let lastActive else {
            #expect(cleared == nil, "nothing to show before the first snapshot")
            return
        }
        let runs = try #require(cleared, "the last snapshot, once there is one").runs
        #expect(runs.count == lastActive.count, "the runs last active, each once")
        #expect(
            runs.allSatisfy { lastActive.contains($0) },
            "only the runs last active, as last seen"
        )
        for (lhs, rhs) in zip(runs, runs.dropFirst()) {
            #expect(mayPrecede(lhs, rhs), "cleared: by repository name, newest run first")
        }
    }
}

let watchMachine = StateMachine<WatchRun>(steps: 60)
    .rule("start a run", weight: 2) { w, tc in
        try w.startRun(tc)
    }
    .rule("change an unfinished run's status") { w, tc in
        let id = try w.drawRun(tc) { $0.run.status != .completed }
        // `unknown` is not among the statuses a query can ask for.
        let status = try tc.draw(.element(of: RunStatus.active + [.unknown]), named: "status")
        w.service[id] = w.service[id]?.with(status: status)
        w.leftOut.remove(id)
    }
    .rule("the listing leaves a run out") { w, tc in
        let id = try w.drawRun(tc) { $0.run.status != .completed }
        w.leftOut.insert(id)
    }
    .rule("finish a run", weight: 2) { w, tc in
        let id = try w.drawRun(tc) { $0.run.status != .completed }
        let conclusion = try tc.draw(Draw.conclusions, named: "conclusion")
        w.service[id] = w.service[id]?
            .with(status: .completed, conclusion: conclusion, completedAt: w.clock)
        w.leftOut.remove(id)
    }
    .rule("re-run a finished run") { w, tc in
        let id = try w.drawRun(tc) { $0.run.status == .completed }
        let status = try tc.draw(Draw.activeStatuses, named: "status")
        w.service[id] = w.service[id]?.with(status: status)
    }
    .rule("delete a run") { w, tc in
        let id = try w.drawRun(tc) { _ in true }
        w.service[id] = nil
    }
    .rule("watch", weight: 3) { w, tc in
        try w.watch(tc)
    }
    .rule("clear the finished runs") { w, tc in
        try w.clear(tc)
    }

@Suite("Watch history properties", .hegel)
struct WatchHistoryProperties {
    /// A watch shows every run listed now, as listed, and every run it read as finished, as
    /// read, until that run is listed again, a newer run of the same workflow on the same
    /// branch shows, or the reader clears the finished runs. A clear while the watch reads
    /// leaves the runs those reads find finished. It asks again about a run it could not
    /// read, and drops one that is gone or left the statuses asked for. A run the listing
    /// misses but a read finds in a status asked for shows as read, once: missed twice in a
    /// row, it leaves.
    ///
    /// Model: the runs to read next and the finished runs on show, kept by the rules the doc
    /// comments of `WatchHistory` and `RunsMonitor.watch` state.
    @Test(.hegel(testCases: 300))
    func showsFinishedRunsUntilReplaced() throws {
        try property(reaching: [
            "a finished run on show",
            "a newer run replaced a finished one",
            "a re-run took a finished run off show",
            "asked again about a run it could not read",
            "a run is gone",
            "a run left the statuses asked for",
            "cleared finished runs on show",
            "cleared finished runs while reading",
            "a run the listing missed shows as read",
            "a run missed twice in a row left",
        ]) { tc in
            let repositories = try #draw(Draw.repositories(count: 1...3), from: tc)
            let workflowCount = try #draw(.int(in: 1...2), from: tc)
            let branchCount = try #draw(.int(in: 1...3), from: tc)
            let asked = try #draw(Draw.askedStatuses, from: tc)
            let readFailureRate = try #draw(.element(of: [0.0, 0.1, 0.5]), from: tc)
            let listingGapRate = try #draw(.element(of: [0.0, 0.1, 0.3]), from: tc)
            let watch = WatchRun(
                repositories: repositories,
                workflows: Array(["CI", "Deploy"].prefix(workflowCount)),
                branches: Array((["main", nil, "dev"] as [String?]).prefix(branchCount)),
                asked: asked,
                readFailureRate: readFailureRate,
                listingGapRate: listingGapRate
            )
            _ = try watchMachine.run(tc, from: watch)
        }
    }
}
