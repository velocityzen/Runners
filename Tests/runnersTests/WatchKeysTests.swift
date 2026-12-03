import RunnersKit
import Testing

@testable import runners

@Suite("Watch keys")
struct WatchKeysTests {
    @Test("reads r and q in either case, and nothing else")
    func keys() {
        #expect(WatchKey(UInt8(ascii: "r")) == .clearFinished)
        #expect(WatchKey(UInt8(ascii: "R")) == .clearFinished)
        #expect(WatchKey(UInt8(ascii: "q")) == .quit)
        #expect(WatchKey(UInt8(ascii: "Q")) == .quit)
        for other in "x \u{1B}[".utf8 {
            #expect(WatchKey(other) == nil)
        }
    }

    @Test("lists the keys under the watch, dim when colored")
    func hint() {
        let plain = Output(json: false, colored: false, showsPassedJobs: false)
        #expect(plain.hint([.clearFinished, .quit]) == "r clear finished · q quit")
        let colored = Output(json: false, colored: true, showsPassedJobs: false)
        #expect(colored.hint([.quit]) == "\u{1B}[2mq quit\u{1B}[0m")
    }

    @Test("hands over refreshes and keys as they come, and stops on the first false")
    func events() async {
        let (refreshes, refreshed) = AsyncStream.makeStream(of: Result<Int, RunnersError>.self)
        let (typed, typing) = AsyncStream.makeStream(of: UInt8.self)
        refreshed.yield(.success(1))
        var seen: [String] = []
        await watching(refreshes, typed: typed, keys: [.clearFinished, .quit]) { event in
            switch event {
                case .refreshed(let result):
                    seen.append("refreshed \((try? result.get()) ?? 0)")
                    for byte in (seen.count == 1 ? "xr" : "q").utf8 {
                        typing.yield(byte)
                    }
                case .pressed(.clearFinished):
                    seen.append("r")
                    refreshed.yield(.failure(.transport("offline")))
                case .pressed(.quit):
                    seen.append("q")
                    return false
                case .continued:
                    seen.append("continued")
            }
            return true
        }
        // The refreshes never finish by themselves: stopping cancelled them.
        #expect(seen == ["refreshed 1", "r", "refreshed 0", "q"])
    }

    @Test("passes over keys the watch doesn't take")
    func otherKeys() async {
        let (refreshes, _) = AsyncStream.makeStream(of: Result<Int, RunnersError>.self)
        let typed = AsyncStream<UInt8> { typing in
            for byte in "rRq".utf8 { typing.yield(byte) }
        }
        var pressed: [WatchKey] = []
        await watching(refreshes, typed: typed, keys: [.quit]) { event in
            guard case .pressed(let key) = event else { return true }
            pressed.append(key)
            return false
        }
        #expect(pressed == [.quit])
    }
}
