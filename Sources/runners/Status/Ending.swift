import Foundation
import RunnersKit

/// How a command ended: on its own, or stopped by the user.
enum Ending: Sendable {
    case finished(Result<Void, RunnersError>)
    case interrupted(signal: Int32)
}

extension Ending {
    /// Whether the user ended it, with `q` or Ctrl-C, so there is nothing to resume. A failure,
    /// `SIGTERM` or a lost terminal leaves the resume command for the terminal.
    var isEndedByUser: Bool {
        switch self {
            case .finished(let result): result.isSuccess
            case .interrupted(let signal): signal == SIGINT
        }
    }
}
