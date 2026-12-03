import Foundation
import OSC

/// Tells the terminal how to start a watch again when it restores the session, with the
/// [Program Resume Protocol](https://www.superlogical.com/rex/docs/build/program-resume)
/// (OSC 7577). A terminal that supports it sets `OSC7577_TOKEN`; without one, nothing is sent.
struct TerminalResume: Sendable {
    let reporter: ProgramResumeReporter?
    /// How to start the watch again.
    let command: ResumeCommand

    /// Reads the terminal's token, then removes it from the environment, so the programs
    /// `runners` asks for tokens (`gh`, `aws`, `nsc`) don't get it.
    static func fromEnvironment(command: ResumeCommand) -> TerminalResume {
        let reporter = ProgramResumeReporter()
        ResumeToken.removeFromEnvironment()
        return TerminalResume(reporter: reporter, command: command)
    }

    /// Reports how to start the watch again. A command the protocol refuses, such as one too
    /// long for it, is cleared instead, so the terminal doesn't resume an older one.
    func report() {
        guard let reporter else { return }
        let sent = reporter.send(.resume(command.arguments, directory: command.directory))
        if case .failure(let error) = sent, error.refusesReport {
            reporter.send(.clear())
        }
    }

    /// The user ended the watch, so there is nothing to resume.
    func clear() {
        reporter?.send(.clear())
    }
}

extension ProgramResumeError {
    /// The report itself was refused, rather than there being no terminal to write it to.
    var refusesReport: Bool {
        switch self {
            case .noTerminal, .writeFailed: false
            default: true
        }
    }
}

/// How to start this process again: the program as it was run, the same arguments, and the
/// directory it ran in, where `.runners` and `.env` are read.
struct ResumeCommand: Sendable, Equatable {
    let arguments: [String]
    let directory: String

    /// A program run by name stays a name, looked up on `PATH`; one run by a relative path
    /// gets an absolute one, from `directory`.
    init(running arguments: [String], in directory: String) {
        self.arguments =
            (arguments.first.map { [Self.absolute($0, in: directory)] } ?? [])
            + arguments.dropFirst()
        self.directory = directory
    }

    /// This process's.
    static var current: ResumeCommand {
        ResumeCommand(
            running: CommandLine.arguments,
            in: FileManager.default.currentDirectoryPath
        )
    }

    static func absolute(_ program: String, in directory: String) -> String {
        guard program.contains("/"), !program.hasPrefix("/") else { return program }
        return URL(filePath: directory, directoryHint: .isDirectory)
            .appending(path: program)
            .standardized
            .path(percentEncoded: false)
    }
}
