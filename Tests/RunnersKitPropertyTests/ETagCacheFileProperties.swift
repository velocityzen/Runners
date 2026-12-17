import Foundation
import HegelTesting
import Testing

@testable import RunnersKit

extension Draw {
    static let maxAge = ETagCache.maxAge

    /// How long ago an entry was used: at and around a week, within it, past it, and in the
    /// future, as for a process whose clock runs ahead.
    static let ages: Gen<TimeInterval> = .oneOf(
        .element(of: [0, maxAge, maxAge - 1, maxAge + 1, maxAge + 0.001, 86_400, -60]),
        .double(in: -86_400...(2 * maxAge))
    )

    /// Path segments and query values as the services use them: GitHub, GitLab and Forgejo
    /// names hold letters, digits, `-`, `_` and `.`, and a GitLab project ID holds `/`.
    static let serviceText: Gen<String> = .oneOf(
        .element(of: ["repos", "octo", "app", "actions", "runs", "group/sub/app", "123", "true"]),
        .string(of: .characters("aZ09-_./"), count: 0...8)
    )

    /// Any text: some with characters that need escaping or that RFC 3986 lets stand in a
    /// URL as delimiters, such as `,`, `;` and `+`, and any Unicode.
    static let anyText: Gen<String> = .oneOf(
        serviceText,
        .string(of: .characters("aZ09-._~ /%?#&=+,;@:\u{E9}\u{FC}"), count: 0...6),
        .string(count: 0...4)
    )

    /// Request URLs as `APIClient` builds them: a base URL, path segments, each escaped on its
    /// own, and query items, from `text`.
    static func requestURLs(text: Gen<String> = anyText) -> Gen<URL> {
        Gen { tc in
            let base = try tc.draw(
                .element(of: [
                    "https://api.github.com", "https://gitlab.example.com/api/v4/",
                    "http://localhost:3000/api/v1",
                ])
            )
            let segments = try tc.draw(.array(of: text, count: 1...4))
            let query = try tc.draw(
                .array(
                    of: zip(Gen.element(of: ["status", "per_page", "page", "scope[]"]), text),
                    count: 0...3
                )
            )
            let client = APIClient(
                baseURL: Fixtures.url(base),
                headers: [:],
                transport: ScriptedServer()
            )
            return client.url(segments, query.map { URLQueryItem(name: $0, value: $1) })
        }
    }

    /// What the cache file holds before a save.
    enum FileState: Equatable, Sendable {
        case current
        case absent
        /// A file another version of `runners` wrote, with entries in this version's form or
        /// in another.
        case otherVersion(Int, sameEntries: Bool)
        /// Text that is not a cache file.
        case corrupt
    }

    static let fileStates = Gen<FileState>
        .element(of: [
            .current, .current, .current, .current, .absent, .otherVersion(0, sameEntries: true),
            .otherVersion(2, sameEntries: false), .otherVersion(2, sameEntries: true), .corrupt,
        ])

    static let responses: Gen<HTTPResponse> = zip(
        .element(of: [200, 203]),
        otherHeaders,
        bodies
    ).map { HTTPResponse(status: $0, headers: $1, body: $2) }

    /// An entry used `age` seconds before `now`.
    static func entries(at now: Date) -> Gen<ETagCache.Entry> {
        zip(etags, responses, ages).map { etag, response, age in
            ETagCache.Entry(etag: etag, response: response, usedAt: now.addingTimeInterval(-age))
        }
    }
}

/// A file in a directory of its own, removed with the directory.
struct ScratchFile: ~Copyable {
    let directory = FileManager.default.temporaryDirectory
        .appending(path: "runners-properties-\(ProcessInfo.processInfo.globallyUniqueString)")

    var url: URL {
        directory.appending(path: "cache/responses.json")
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }
}

@Suite("Response cache file properties", .hegel)
struct ETagCacheFileProperties {
    /// `kept` keeps the entries used within a week, at most `capacity` of them, the most
    /// recently used, unchanged.
    @Test(.hegel(testCases: 200))
    func keepsTheMostRecentlyUsedWithinAWeek() throws {
        try property(reaching: [
            "dropped entries over the capacity", "dropped an entry over a week old",
        ]) {
            tc in
            let capacity = ETagCache.capacity
            let count = try #draw(
                .oneOf(
                    .element(of: [0, 1, capacity - 1, capacity, capacity + 1, 2 * capacity]),
                    .int(in: 0...20)
                ),
                from: tc
            )
            // The entries take their ages from a short pattern, so that a large count costs
            // few choices, and ages repeat.
            let ages = try #draw(.array(of: Draw.ages, count: 1...4), from: tc)
            let now = Fixtures.now
            let entries = Dictionary(
                uniqueKeysWithValues: (0..<count).map { index in
                    (
                        Fixtures.url("https://api.example.com/\(index)"),
                        ETagCache.Entry(
                            etag: "\"\(index)\"",
                            response: Loaded.response,
                            usedAt: now.addingTimeInterval(-ages[index % ages.count])
                        )
                    )
                }
            )

            let kept = ETagCache.kept(entries, at: now)

            let recent = entries.filter { now.timeIntervalSince($0.value.usedAt) <= Draw.maxAge }
            #expect(kept.count == min(recent.count, capacity), "as many as fit, of the recent ones")
            #expect(
                kept.allSatisfy { recent[$0.key] == $0.value },
                "only recent entries, unchanged"
            )
            let dropped = recent.filter { kept[$0.key] == nil }
            if let newestDropped = dropped.values.map(\.usedAt).max(),
                let oldestKept = kept.values.map(\.usedAt).min()
            {
                try tc.event("dropped entries over the capacity")
                #expect(oldestKept >= newestDropped, "the most recently used")
            }
            if recent.count < entries.count { try tc.event("dropped an entry over a week old") }
        }
    }

    /// Saving merges with the file: for each URL the entry used last, this cache's on a tie,
    /// and none unused for over a week. No file, a file of another version and a file that is
    /// not a cache count as empty, and the last fails to load. The file is the user's only.
    /// Loading gives the entries back, under the same URLs.
    @Test(.hegel(testCases: 300))
    func saveMergesWithTheFile() throws {
        try property(reaching: [
            "the file's entry was newer",
            "this cache's entry was newer",
            "a tie went to this cache",
            "dropped an entry over a week old",
            "a file of another version",
            "a file of another version, in another form",
            "no file yet",
            "a file that is not a cache",
        ]) { tc in
            let now = Fixtures.now
            let urls = try #draw(.array(of: Draw.requestURLs(), count: 1...6), from: tc)
            let theirs = try #draw(
                .dictionary(keys: .element(of: urls), values: Draw.entries(at: now)),
                from: tc
            )
            let mine = try #draw(
                .dictionary(keys: .element(of: urls), values: Draw.entries(at: now)),
                from: tc
            )
            let before = try #draw(Draw.fileStates, from: tc)

            let file = ScratchFile()
            switch before {
                case .current:
                    try write(theirs, version: ETagCache.Stored.currentVersion, to: file.url)
                case .otherVersion(let version, let sameEntries):
                    try tc.event("a file of another version")
                    if sameEntries {
                        try write(theirs, version: version, to: file.url)
                    } else {
                        try tc.event("a file of another version, in another form")
                        try writeOtherForm(theirs, version: version, to: file.url)
                    }
                    #expect(
                        (try? ETagCache.load(from: file.url, now: { now }).get())?.count == 0,
                        "a file of another version: an empty cache"
                    )
                case .absent:
                    try tc.event("no file yet")
                    let loaded = try ETagCache.load(from: file.url, now: { now }).get()
                    #expect(loaded.count == 0, "no file: an empty cache")
                case .corrupt:
                    try tc.event("a file that is not a cache")
                    try FileManager.default.createDirectory(
                        at: file.url.deletingLastPathComponent(),
                        withIntermediateDirectories: true
                    )
                    try Data(#"{"version":1,"entries":"#.utf8).write(to: file.url)
                    #expect(
                        (try? ETagCache.load(from: file.url).get()) == nil,
                        "a file that is not a cache fails to load"
                    )
            }
            try ETagCache(entries: mine, now: { now }).save(to: file.url).get()
            let saved = try ETagCache.load(from: file.url, now: { now }).get().all

            let attributes = try FileManager.default.attributesOfItem(atPath: file.url.path)
            #expect(attributes[.posixPermissions] as? Int == 0o600, "the file is the user's only")
            if case .absent = before {
                let folder = try FileManager.default.attributesOfItem(
                    atPath: file.url.deletingLastPathComponent().path
                )
                #expect(
                    folder[.posixPermissions] as? Int == 0o700,
                    "the folder the save made is the user's only"
                )
            }

            let fromFile = before == .current ? theirs : [:]
            var expected: [URL: ETagCache.Entry] = [:]
            for url in Set(fromFile.keys).union(mine.keys) {
                switch (fromFile[url], mine[url]) {
                    case let (old?, new?) where new.usedAt > old.usedAt:
                        try tc.event("this cache's entry was newer")
                        expected[url] = new
                    case let (old?, new?) where new.usedAt == old.usedAt:
                        try tc.event("a tie went to this cache")
                        expected[url] = new
                    case let (old?, _?):
                        try tc.event("the file's entry was newer")
                        expected[url] = old
                    case let (old, new):
                        expected[url] = new ?? old
                }
            }
            let recent = expected.filter { now.timeIntervalSince($0.value.usedAt) <= Draw.maxAge }
            if recent.count < expected.count { try tc.event("dropped an entry over a week old") }

            #expect(
                Set(saved.keys.map(\.absoluteString)) == Set(recent.keys.map(\.absoluteString)),
                "the same URLs, as text"
            )
            #expect(Set(saved.keys) == Set(recent.keys), "the same URLs")
            for (url, entry) in recent {
                #expect(saved[url] == entry, "each entry as it was")
            }
        }
    }

    /// Writes `entries` as a cache file of `version` would hold them.
    func write(_ entries: [URL: ETagCache.Entry], version: Int, to file: URL) throws {
        let stored = ETagCache.Stored(
            version: version,
            entries: Dictionary(
                entries.map { ($0.key.absoluteString, $0.value) },
                uniquingKeysWith: { first, _ in first }
            )
        )
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try JSONEncoder().encode(stored).write(to: file)
    }

    /// Writes `entries` in a form a later version could use: under the same URLs, with other
    /// fields.
    func writeOtherForm(_ entries: [URL: ETagCache.Entry], version: Int, to file: URL) throws {
        struct Later: Encodable {
            let version: Int
            let entries: [String: [String: String]]
        }
        let later = Later(
            version: version,
            entries: Dictionary(
                entries.map { url, entry in
                    (url.absoluteString, ["tag": entry.etag, "seen": "\(entry.usedAt)"])
                },
                uniquingKeysWith: { first, _ in first }
            )
        )
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try JSONEncoder().encode(later).write(to: file)
    }
}
