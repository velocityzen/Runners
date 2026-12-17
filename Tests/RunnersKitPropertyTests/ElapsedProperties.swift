import Foundation
import HegelTesting
import Testing

@testable import RunnersKit

/// The seconds a compact duration stands for, read without `Elapsed`: `42s` is 42, `2m 05s`
/// 125, `1h 03m` any of 3780 to 3839, and `2d 4h` any of 187200 to 190799. Nil for text that
/// is none of the four forms, or has a part out of its range.
func secondsRead(from text: String) -> ClosedRange<Int>? {
    if let match = text.wholeMatch(of: /(\d+)s/), let s = Int(match.1), s < 60 {
        return s...s
    }
    if let match = text.wholeMatch(of: /(\d+)m (\d\d)s/),
        let m = Int(match.1), let s = Int(match.2), (1..<60).contains(m), s < 60
    {
        return (m * 60 + s)...(m * 60 + s)
    }
    if let match = text.wholeMatch(of: /(\d+)h (\d\d)m/),
        let h = Int(match.1), let m = Int(match.2), (1..<24).contains(h), m < 60
    {
        let low = h * 3_600 + m * 60
        return low...(low + 59)
    }
    if let match = text.wholeMatch(of: /(\d+)d (0|[1-9]\d?)h/),
        let d = Int(match.1), let h = Int(match.2), d >= 1, h < 24, match.1.first != "0"
    {
        let low = d * 86_400 + h * 3_600
        return low...(low + 3_599)
    }
    return nil
}

extension Draw {
    /// Seconds between two dates the services report: the edges of each form, a share of
    /// small values, and the rest up to tens of thousands of years either way. NaN, the
    /// infinities and values past `Int`'s range are out: two dates are never that far apart,
    /// and `Elapsed` would trap on them.
    static let intervals: Gen<TimeInterval> = .oneOf(
        .element(of: [
            0, 0.5, -0.5, 0.49999999999999994, 1, 59.49, 59.5, 60, 3_599.5, 3_600, 86_399.5,
            86_400, -1, 1e-300,
        ]),
        .double(in: -100...200_000),
        .double(in: -1e12...1e12)
    )
}

@Suite("Elapsed properties", .hegel)
struct ElapsedProperties {
    /// A duration reads as one of the four forms, and stands for the seconds it formats,
    /// rounded; a negative one reads as `0s`.
    @Test(.hegel(testCases: 500))
    func readsAsTheSecondsItFormats() throws {
        try property(reaching: ["negative", "seconds", "minutes", "hours", "days"]) { tc in
            let seconds = try #draw(Draw.intervals, from: tc)
            let text = Elapsed.format(seconds)
            let read = try #require(secondsRead(from: text), "\(text) is one of the four forms")
            if seconds < 0 { try tc.event("negative") }
            switch text.last {
                case "s" where text.contains("m"): try tc.event("minutes")
                case "s": try tc.event("seconds")
                case "m": try tc.event("hours")
                default: try tc.event("days")
            }
            #expect(seconds < Double(read.upperBound) + 0.5, "no more than it stands for")
            if read.lowerBound > 0 {
                #expect(seconds >= Double(read.lowerBound) - 0.5, "no less than it stands for")
            }
        }
    }

    /// A longer duration never reads as fewer seconds.
    @Test(.hegel(testCases: 500))
    func longerNeverReadsShorter() throws {
        try property { tc in
            let first = try #draw(Draw.intervals, from: tc)
            let second = try #draw(Draw.intervals, from: tc)
            let (shorter, longer) = (min(first, second), max(first, second))
            let short = try #require(secondsRead(from: Elapsed.format(shorter)))
            let long = try #require(secondsRead(from: Elapsed.format(longer)))
            #expect(short.lowerBound <= long.lowerBound)
        }
    }
}
