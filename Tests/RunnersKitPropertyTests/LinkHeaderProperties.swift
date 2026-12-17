import Foundation
import HegelTesting
import Testing

@testable import RunnersKit

/// One link of a `Link` header, and how the header writes it.
struct Link: Sendable, CustomStringConvertible {
    let url: URL
    let relations: [String]
    let parameterName: String
    /// Whether the relations stand in quotes; a list of several always does.
    let quoted: Bool
    /// A `title` parameter, which can hold `,`, `;`, `<` and `"`.
    let title: String?
    let titleFirst: Bool
    let separator: String

    var isNext: Bool {
        relations.contains { $0.lowercased() == "next" }
    }

    var description: String {
        let value = relations.joined(separator: " ")
        let rel = "\(parameterName)=" + (quoted || relations.count > 1 ? "\"\(value)\"" : value)
        let title = title.map { #"title=""# + $0.replacing("\"", with: #"\""#) + "\"" }
        let parameters = titleFirst ? [title, rel] : [rel, title]
        return "<\(url.absoluteString)>"
            + parameters.compactMap { $0 }.map { separator + $0 }.joined()
    }
}

extension Draw {
    /// Links as RFC 8288 lets a server write them: URLs that hold `,` and `;`, several
    /// relation types in any case, a quoted parameter that holds the header's separators, and
    /// spaces around them or none.
    static let links: Gen<Link> = Gen { tc in
        Link(
            url: try tc.draw(requestURLs()),
            relations: try tc.draw(
                .array(
                    of: .element(of: ["next", "prev", "first", "last", "Next", "NEXT", "nextpage"]),
                    count: 1...2
                )
            ),
            parameterName: try tc.draw(.element(of: ["rel", "Rel", "REL"])),
            quoted: try tc.draw(.bool(probability: 0.8)),
            title: try tc.draw(
                .optional(.element(of: ["page 2", "a, b; c", "x <y>", #"say "next""#]))
            ),
            titleFirst: try tc.draw(.bool()),
            separator: try tc.draw(.element(of: ["; ", ";", " ; "]))
        )
    }
}

@Suite("Link header properties", .hegel)
struct LinkHeaderProperties {
    /// The next page is the URL of the first link with the relation type `next`, whatever its
    /// URL holds and however the header writes its parameters. There is none when no link is
    /// `next`.
    @Test(.hegel(testCases: 500))
    func findsTheNextLink() throws {
        try property(reaching: [
            "a next link among others", "no next link", "a URL with , or ;", "a quoted , or ;",
            "next among several relation types",
        ]) { tc in
            let links = try #draw(.array(of: Draw.links, count: 0...4), from: tc)
            let separator = try #draw(.element(of: [", ", ",", " , "]), from: tc)
            let header = links.map(\.description).joined(separator: separator)

            let next = LinkHeader.next(in: header)

            if links.contains(where: { $0.url.absoluteString.contains(/[,;]/) }) {
                try tc.event("a URL with , or ;")
            }
            if links.contains(where: { $0.title?.contains(/[,;]/) == true }) {
                try tc.event("a quoted , or ;")
            }
            if let expected = links.first(where: \.isNext)?.url {
                if links.count > 1 { try tc.event("a next link among others") }
                if links.contains(where: { $0.isNext && $0.relations.count > 1 }) {
                    try tc.event("next among several relation types")
                }
                #expect(next?.absoluteString == expected.absoluteString, "the first next link")
            } else {
                try tc.event("no next link")
                #expect(next == nil, "no next page without a next link")
            }
        }
    }
}
