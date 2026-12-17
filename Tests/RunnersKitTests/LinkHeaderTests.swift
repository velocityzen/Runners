import Foundation
import Testing

@testable import RunnersKit

@Suite("Link header")
struct LinkHeaderTests {
    @Test("finds the next page among other relations")
    func next() {
        let header =
            #"<https://api.github.com/user/repos?page=1>; rel="prev", <https://api.github.com/user/repos?page=3>; rel="next", <https://api.github.com/user/repos?page=9>; rel="last""#
        #expect(
            LinkHeader.next(in: header)?.absoluteString
                == "https://api.github.com/user/repos?page=3"
        )
    }

    @Test("keeps , and ; in a link's URL and in quoted values, as RFC 8288 allows")
    func delimiters() {
        let next = "https://api.github.com/search/issues?q=a,b;c&page=2"
        let header =
            #"<https://x.test/1>; title="a, <b>; c"; rel=prev, <"# + next
            + #">; REL="last NEXT""#
        #expect(LinkHeader.next(in: header)?.absoluteString == next)
    }

    @Test("has no next page on the last page or without a header")
    func last() {
        #expect(LinkHeader.next(in: #"<https://api.github.com/x?page=1>; rel="first""#) == nil)
        #expect(LinkHeader.next(in: nil) == nil)
    }
}
