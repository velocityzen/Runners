import Foundation
import HegelTesting
import Synchronization

@testable import RunnersKit

/// A clock the test moves by hand.
final class TestClock: Sendable {
    private let date = Mutex(Fixtures.now)

    var now: Date {
        date.withLock { $0 }
    }

    func advance(by seconds: TimeInterval) {
        date.withLock { $0 = $0.addingTimeInterval(seconds) }
    }
}

/// A server that gives the answer the test set last, and keeps the requests it got.
final class ScriptedServer: HTTPTransport {
    private struct State {
        var answer: Result<HTTPResponse, RunnersError> = .failure(.transport("no answer set"))
        var requests: [HTTPRequest] = []
    }

    private let state = Mutex(State())

    func answer(with answer: Result<HTTPResponse, RunnersError>) {
        state.withLock { $0.answer = answer }
    }

    var lastRequest: HTTPRequest? {
        state.withLock { $0.requests.last }
    }

    func send(_ request: HTTPRequest) async -> Result<HTTPResponse, RunnersError> {
        state.withLock { state in
            state.requests.append(request)
            return state.answer
        }
    }
}

extension HTTPRequest {
    func without(header name: String) -> HTTPRequest {
        var request = self
        request.headers[name] = nil
        return request
    }
}

extension Draw {
    static let bodies = Gen.bytes(count: 0...8).map { Data($0) }

    /// ETags as servers send them: strong, weak, and one that is empty.
    static let etags = Gen.element(of: [#""a""#, #"W/"a""#, #""b""#, #""c-1""#, ""])

    /// Headers besides the ETag, under names in any case.
    static let otherHeaders: Gen<[String: String]> = .dictionary(
        keys: .element(of: ["X-RateLimit-Remaining", "link", "Date", "x-ratelimit-reset"]),
        values: .element(of: ["0", "4999", "<https://api.example.com/x?page=2>; rel=\"next\""]),
        count: 0...3
    )

    static func response(
        status: Int,
        etag: String?,
        etagName: String,
        headers: [String: String],
        body: Data
    )
        -> Result<HTTPResponse, RunnersError>
    {
        var headers = headers
        if let etag { headers[etagName] = etag }
        return .success(HTTPResponse(status: status, headers: headers, body: body))
    }

    /// What a server answers a request with, conditional or not: a fresh response with or
    /// without an ETag, a 304, an error status, or no answer at all.
    static let answers: Gen<Result<HTTPResponse, RunnersError>> = .oneOf(
        zip(
            .element(of: [200, 201, 203, 206, 299]),
            etags,
            .element(of: ["ETag", "etag", "Etag"]),
            otherHeaders,
            bodies
        ).map { response(status: $0, etag: $1, etagName: $2, headers: $3, body: $4) },
        zip(.element(of: [200, 204]), otherHeaders, bodies)
            .map { response(status: $0, etag: nil, etagName: "ETag", headers: $1, body: $2) },
        zip(.optional(etags), otherHeaders)
            .map { response(status: 304, etag: $0, etagName: "ETag", headers: $1, body: Data()) },
        zip(
            .element(of: [199, 300, 301, 400, 401, 403, 404, 429, 500, 502, 503]),
            .optional(etags),
            otherHeaders,
            bodies
        ).map { response(status: $0, etag: $1, etagName: "ETag", headers: $2, body: $3) },
        .just(.failure(.transport("The network connection was lost.")))
    )
}
