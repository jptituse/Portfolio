import Foundation
import PortfolioShared
import Synchronization

/// A `RemoteCommandSource` with no server: it records each connection it's asked for, and a test sends
/// commands down one as the server would.
final class FakeRemoteCommandSource: RemoteCommandSource {
    /// One connection, for one session, until whoever reads it stops.
    final class Connection: Sendable {
        let session: UserSession
        private let continuation: AsyncStream<RemoteCommand>.Continuation
        private let closed = Mutex(false)

        init(session: UserSession, continuation: AsyncStream<RemoteCommand>.Continuation) {
            self.session = session
            self.continuation = continuation
        }

        var isClosed: Bool { closed.withLock { $0 } }

        /// Hands on `command`, as the server would.
        func send(_ command: RemoteCommand) {
            continuation.yield(command)
        }

        fileprivate func close() {
            closed.withLock { $0 = true }
        }
    }

    private let made = Mutex<[Connection]>([])

    /// Every connection asked for, in order.
    var connections: [Connection] { made.withLock { $0 } }

    func commands(for session: UserSession) -> AsyncStream<RemoteCommand> {
        let (commands, continuation) = AsyncStream.makeStream(of: RemoteCommand.self)
        let connection = Connection(session: session, continuation: continuation)
        continuation.onTermination = { _ in connection.close() }
        made.withLock { $0.append(connection) }
        return commands
    }
}
