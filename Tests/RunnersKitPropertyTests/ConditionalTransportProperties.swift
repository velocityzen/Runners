import Foundation
import HegelTesting
import Testing

@testable import RunnersKit

/// Requests through a `ConditionalTransport`, with the entries its cache should hold as the
/// model.
struct CacheRun: Sendable {
    let clock: TestClock
    let server: ScriptedServer
    let cache: ETagCache
    let transport: ConditionalTransport<ScriptedServer>
    /// The URLs requests go to: this test case's key space.
    let urls: [URL]
    /// The model: what the cache should hold.
    var entries: [URL: ETagCache.Entry]

    init(urls: [URL], loaded: [URL: ETagCache.Entry]) {
        let clock = TestClock()
        self.clock = clock
        self.server = ScriptedServer()
        self.cache = ETagCache(entries: loaded, now: { clock.now })
        self.transport = ConditionalTransport(server, cache: cache)
        self.urls = urls
        self.entries = loaded
    }

    /// The model's answer to a GET: a 304 swapped for the cached response, and a fresh
    /// successful response with an ETag cached. A new URL clears a full cache first.
    mutating func expectedAnswer(
        to answer: Result<HTTPResponse, RunnersError>,
        for url: URL,
        cached: ETagCache.Entry?,
        _ tc: TestCase
    ) throws -> Result<HTTPResponse, RunnersError> {
        guard case .success(let response) = answer else { return answer }
        if response.status == 304 {
            guard let cached else {
                try tc.event("a 304 with nothing cached")
                return answer
            }
            try tc.event("answered a 304 from the cache")
            entries[url] = ETagCache.Entry(
                etag: cached.etag,
                response: cached.response,
                usedAt: clock.now
            )
            var headers = cached.response.headers
            for (name, value) in response.headers { headers[name] = value }
            return .success(
                HTTPResponse(
                    status: cached.response.status,
                    headers: headers,
                    body: cached.response.body
                )
            )
        }
        if (200...299).contains(response.status), let etag = response.headers["etag"] {
            if entries[url] == nil, entries.count >= ETagCache.capacity {
                entries.removeAll()
                try tc.event("the cache filled up and was cleared")
            }
            try tc.event("cached a response")
            entries[url] = ETagCache.Entry(etag: etag, response: response, usedAt: clock.now)
        }
        return answer
    }
}

/// Responses cached before the run, as loaded from a file: under URLs the requests never go
/// to, so they only take room.
enum Loaded {
    static let urls = (0..<ETagCache.capacity).map {
        Fixtures.url("https://api.example.com/loaded/\($0)")
    }
    static let response = HTTPResponse(status: 200, headers: ["etag": #""old""#], body: Data())

    static func entries(_ count: Int) -> [URL: ETagCache.Entry] {
        Dictionary(
            uniqueKeysWithValues: urls.prefix(count).enumerated().map { index, url in
                let usedAt = Fixtures.now.addingTimeInterval(-Double(index))
                return (url, ETagCache.Entry(etag: #""old""#, response: response, usedAt: usedAt))
            }
        )
    }
}

let cacheMachine = StateMachine<CacheRun>(steps: 40)
    .rule("GET", weight: 3) { c, tc in
        let url = try tc.draw(.element(of: c.urls), named: "url")
        let headers = try tc.draw(
            .element(of: [[:], ["Accept": "application/vnd.github+json"]]),
            named: "headers"
        )
        let answer = try tc.draw(Draw.answers, named: "answer")
        c.server.answer(with: answer)
        let request = HTTPRequest(url: url, headers: headers)
        let cached = c.entries[url]

        let result = await c.transport.send(request)

        let sent = try #require(c.server.lastRequest)
        #expect(
            sent.headers["If-None-Match"] == cached?.etag,
            "a GET asks with the ETag cached for its URL, and only then"
        )
        #expect(sent.without(header: "If-None-Match") == request, "a GET goes otherwise as given")
        let expected = try c.expectedAnswer(to: answer, for: url, cached: cached, tc)
        #expect(result == expected, "a GET gets the server's answer, or for a 304 the cached one")
        #expect(c.cache[url] == c.entries[url], "the URL's entry after a GET")
    }
    .rule("another method") { c, tc in
        let method = try tc.draw(
            .element(of: ["POST", "PUT", "DELETE", "HEAD", "get"]),
            named: "method"
        )
        let url = try tc.draw(.element(of: c.urls), named: "url")
        let body = try tc.draw(.optional(Draw.bodies), named: "body")
        let answer = try tc.draw(Draw.answers, named: "answer")
        c.server.answer(with: answer)
        let request = HTTPRequest(method: method, url: url, body: body)
        if c.entries[url] != nil { try tc.event("another method to a URL with a cached response") }

        let result = await c.transport.send(request)

        #expect(c.server.lastRequest == request, "another method goes as given")
        #expect(result == answer, "another method gets the server's answer")
        #expect(c.cache[url] == c.entries[url], "another method leaves the cache as it was")
    }
    .rule("time passes") { c, tc in
        let seconds = try tc.draw(
            .oneOf(.element(of: [1.0, 60, 86_400]), .double(in: 0...1_000_000)),
            named: "seconds"
        )
        c.clock.advance(by: seconds)
    }
    .invariant("as many entries as the model, at most the capacity", everyStep: true) { c, _ in
        #expect(c.cache.count == c.entries.count, "as many entries as the model")
        #expect(c.cache.count <= ETagCache.capacity, "at most the capacity")
    }
    .invariant("the model's entries") { c, _ in
        #expect(c.cache.all == c.entries, "the model's entries")
    }

@Suite("Conditional request properties", .hegel)
struct ConditionalTransportProperties {
    /// A GET asks with the ETag cached for its URL, gets a 304 swapped for the cached
    /// response with the 304's headers, and caches a fresh successful response that has an
    /// ETag; any other method goes untouched and leaves the cache alone. A full cache is
    /// cleared before it takes a new URL.
    ///
    /// Model: the entries the cache should hold, by URL, with when each was last used.
    @Test(.hegel(testCases: 200))
    func cachesByETag() async throws {
        try await property(reaching: [
            "cached a response",
            "answered a 304 from the cache",
            "a 304 with nothing cached",
            "another method to a URL with a cached response",
            "the cache filled up and was cleared",
        ]) { tc in
            let urlCount = try #draw(.element(of: [1, 2, 4]), from: tc)
            let capacity = ETagCache.capacity
            // Loaded from a file: none, a few, or at or near the capacity.
            let loaded = try #draw(.element(of: [0, 1, capacity - 1, capacity]), from: tc)
            let urls = (1...urlCount).map {
                Fixtures.url("https://api.github.com/repos/octo/app/actions/runs?page=\($0)")
            }
            _ = try await cacheMachine.run(
                tc,
                from: CacheRun(urls: urls, loaded: Loaded.entries(loaded))
            )
        }
    }
}
