import Foundation
import HegelTesting
import Testing

@testable import RunnersKit

/// An element with a key, and a tag that tells elements with the same key apart.
struct Keyed: Equatable, Sendable {
    let key: Int
    let tag: Int
}

extension Draw {
    /// A listing of runs, as several requests to a service give it: runs of a few
    /// repositories, some listed twice with a status that changed in between, and some
    /// started in the same minute.
    static let listings: Gen<[ActiveRun]> = Gen { tc in
        let repositories = try tc.draw(repositories(count: 1...4), named: "repositories")
        let runs = try tc.draw(
            .array(
                of: zip(
                    Gen.element(of: repositories.map(\.fullName)),
                    Gen.int(in: -3...3),
                    activeStatuses
                ),
                count: 0...8
            ),
            named: "runs"
        )
        let identities = runs.enumerated().map { index, run in
            let (name, minutes, status) = run
            let repository = repositories.first { $0.fullName == name } ?? repositories[0]
            return ActiveRun(
                repository: repository,
                run: Run(
                    id: String(index + 1),
                    name: "CI",
                    status: status,
                    webURL: Fixtures.url("https://example.com/\(name)/runs/\(index + 1)"),
                    createdAt: Fixtures.now.addingTimeInterval(Double(minutes) * 60)
                )
            )
        }
        guard !identities.isEmpty else { return [] }
        let listed = try tc.draw(
            .array(of: zip(Gen.int(in: 0..<identities.count), activeStatuses)),
            named: "listed"
        )
        return listed.map { index, status in identities[index].with(status: status) }
    }
}

@Suite("Run order properties", .hegel)
struct RunOrderProperties {
    /// `uniqued(by:)` keeps the first element with each key, in their order.
    @Test(.hegel(testCases: 300))
    func uniquedKeepsTheFirstOfEachKey() throws {
        try property { tc in
            let keySpace = try #draw(.element(of: [1, 2, 8, 1_000]), from: tc)
            let elements = try #draw(
                .array(of: zip(Gen.int(in: 0..<keySpace), Gen.int(in: 0...9)).map(Keyed.init)),
                from: tc
            )
            let firsts = elements.indices
                .filter { index in !elements[..<index].contains { $0.key == elements[index].key } }
                .map { elements[$0] }
            #expect(elements.uniqued(by: \.key) == firsts)
        }
    }

    /// `ActiveRun.ordered` keeps one entry per run, the first listed, grouped by repository
    /// name, newest run first.
    @Test(.hegel(testCases: 300))
    func orderedGroupsRunsByRepository() throws {
        try property(reaching: [
            "a run listed twice", "runs of several repositories", "runs created in the same minute",
        ]) { tc in
            let listing = try #draw(Draw.listings, from: tc)

            let ordered = ActiveRun.ordered(listing)

            let ids = ordered.map(\.id)
            if Set(listing.map(\.id)).count < listing.count { try tc.event("a run listed twice") }
            if Set(listing.map(\.repository.id)).count > 1 {
                try tc.event("runs of several repositories")
            }
            if Set(ordered.map(\.run.createdAt)).count < ordered.count {
                try tc.event("runs created in the same minute")
            }
            #expect(Set(ids).count == ids.count, "each run once")
            #expect(Set(ids) == Set(listing.map(\.id)), "every run listed")
            for run in ordered {
                #expect(run == listing.first { $0.id == run.id }, "a run as first listed")
            }
            for (lhs, rhs) in zip(ordered, ordered.dropFirst()) {
                #expect(mayPrecede(lhs, rhs), "by repository name, newest run first")
            }
            #expect(isGrouped(ordered), "each repository's runs together")
            #expect(
                Fixtures.snapshot(ordered).byRepository.count
                    == Set(ordered.map(\.repository.id)).count,
                "one group per repository"
            )
        }
    }
}
