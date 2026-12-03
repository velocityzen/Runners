import Foundation
import OSC
import Testing

@testable import runners

@Suite("Terminal resume")
struct TerminalResumeTests {
    @Test("resumes the program as it was run, by name or by an absolute path")
    func command() {
        let watch = ["--watch", "-r", "acme/app", "--config", "ci/.runners"]
        let byName = ResumeCommand(running: ["runners"] + watch, in: "/home/me/src")
        #expect(byName.arguments == ["runners"] + watch)
        #expect(byName.directory == "/home/me/src")

        let relative = ResumeCommand(running: ["./.build/debug/runners", "-w"], in: "/home/me/src")
        #expect(relative.arguments == ["/home/me/src/.build/debug/runners", "-w"])
        let up = ResumeCommand(running: ["../bin/runners"], in: "/home/me/src")
        #expect(up.arguments == ["/home/me/bin/runners"])
        let absolute = ResumeCommand(running: ["/opt/bin/runners"], in: "/home/me/src")
        #expect(absolute.arguments == ["/opt/bin/runners"])
    }

    @Test("ends the resume when the user quits, not when stopped some other way")
    func endings() {
        #expect(Ending.finished(.success(())).isEndedByUser)
        #expect(Ending.interrupted(signal: SIGINT).isEndedByUser)
        #expect(!Ending.interrupted(signal: SIGTERM).isEndedByUser)
        #expect(!Ending.finished(.failure(.transport("offline"))).isEndedByUser)
    }

    /// What a resume for `arguments` writes, then what a clear writes.
    func sent(_ arguments: [String]) throws -> (report: String, clear: String) {
        let pipe = Pipe()
        let token = try #require(ResumeToken(String(repeating: "t", count: 32)))
        let resume = TerminalResume(
            reporter: ProgramResumeReporter(
                token: token,
                destination: .fileHandle(pipe.fileHandleForWriting)
            ),
            command: ResumeCommand(running: arguments, in: "/home/me/src")
        )
        resume.report()
        let report = String(decoding: pipe.fileHandleForReading.availableData, as: UTF8.self)
        resume.clear()
        let clear = String(decoding: pipe.fileHandleForReading.availableData, as: UTF8.self)
        return (report, clear)
    }

    @Test("reports the command signed with the terminal's token, and clears it")
    func reports() throws {
        let (report, clear) = try sent(["runners", "--watch"])
        #expect(report.hasPrefix("\u{1B}]7577;"))
        let argv = ["runners", "--watch"].map { Data($0.utf8).base64EncodedString() }
        #expect(report.contains("argv=\(argv.joined(separator: ","))"))
        #expect(report.contains("cwd=\(Data("/home/me/src".utf8).base64EncodedString())"))
        #expect(report.contains(":mac="))
        #expect(!report.contains("clear="))
        #expect(clear.contains("clear=1"))
    }

    @Test("clears instead when the protocol refuses the command")
    func refused() throws {
        let (report, _) = try sent(["runners", "--watch", "-r", "a\u{7}b"])
        #expect(report.contains("clear=1"))
        #expect(!report.contains("argv="))
    }

    @Test("sends nothing without the terminal's token")
    func noToken() {
        let resume = TerminalResume(
            reporter: ProgramResumeReporter(environment: [:]),
            command: .current
        )
        #expect(resume.reporter == nil)
        resume.report()
        resume.clear()
    }
}
