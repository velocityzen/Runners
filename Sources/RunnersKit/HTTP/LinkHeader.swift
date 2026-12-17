import Foundation

/// Reads the pagination `Link` header GitHub and GitLab send:
/// `<https://api.github.com/…&page=2>; rel="next", <…>; rel="last"`.
///
/// It reads the header as RFC 8288 writes it. A link's URL stands between `<` and `>`, and can
/// hold `,` and `;`. So can a parameter's quoted value. `rel` is a list of relation types,
/// apart by spaces and compared without regard to case, and only a link's first `rel` counts.
enum LinkHeader {
    static func next(in header: String?) -> URL? {
        header.flatMap { header in
            links(in: header).first { $0.relations.contains("next") }?.target
        }
    }

    /// The links of a header, in order: each one's URL, nil when it does not parse, and its
    /// relation types, lowercased.
    static func links(in header: String) -> [(target: URL?, relations: [String])] {
        var links: [(target: URL?, relations: [String])] = []
        var rest = header[...]
        while let open = rest.firstIndex(of: "<"), let close = rest[open...].firstIndex(of: ">") {
            let target = rest[rest.index(after: open)..<close]
            let afterTarget = rest[rest.index(after: close)...]
            let parameters = afterTarget[..<end(of: afterTarget, at: ",")]
            links.append(
                (
                    URL(string: target.trimmingCharacters(in: .whitespaces)),
                    relations(in: parameters)
                )
            )
            rest = afterTarget[parameters.endIndex...].dropFirst()
        }
        return links
    }

    /// The relation types of a link's first `rel` parameter.
    private static func relations(in parameters: Substring) -> [String] {
        split(parameters, at: ";").lazy
            .map { $0.split(separator: "=", maxSplits: 1) }
            .first { $0.first?.trimmingCharacters(in: .whitespaces).lowercased() == "rel" }
            .map { parameter in
                parameter.dropFirst().first.map(unquoted)?
                    .split(whereSeparator: \.isWhitespace)
                    .map { $0.lowercased() } ?? []
            } ?? []
    }

    /// A parameter value without the quotes around it, if it has them.
    private static func unquoted(_ value: Substring) -> Substring {
        let value = value.trimmingCharacters(in: .whitespaces)[...]
        guard value.count >= 2, value.first == "\"", value.last == "\"" else { return value }
        return value.dropFirst().dropLast()
    }

    /// The parts of `text` between the `separator`s outside quoted strings.
    private static func split(_ text: Substring, at separator: Character) -> [Substring] {
        var parts: [Substring] = []
        var rest = text
        while true {
            let end = end(of: rest, at: separator)
            parts.append(rest[..<end])
            guard end < rest.endIndex else { return parts }
            rest = rest[rest.index(after: end)...]
        }
    }

    /// Where the first `separator` outside a quoted string is, or the end of `text`.
    private static func end(of text: Substring, at separator: Character) -> Substring.Index {
        var quoted = false
        var escaped = false
        for index in text.indices {
            let character = text[index]
            if escaped {
                escaped = false
            } else if quoted, character == "\\" {
                escaped = true
            } else if character == "\"" {
                quoted.toggle()
            } else if !quoted, character == separator {
                return index
            }
        }
        return text.endIndex
    }
}
