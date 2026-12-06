import Testing

@testable import PortfolioSharedUI

/// Waiting for a task shared by whoever asks, which stops at a cancel while the task goes on.
struct TaskExtrasTests {
    @Test func givesTheTasksValue() async throws {
        let task = Task<Int, any Error> { 42 }

        #expect(try await task.valueUnlessCancelled == 42)
    }

    @Test func throwsWhatTheTaskThrows() async throws {
        struct Failure: Error {}
        let task = Task<Int, any Error> { throw Failure() }

        await #expect(throws: Failure.self) { try await task.valueUnlessCancelled }
    }

    @Test func stopsWaitingAtACancelWhileTheTaskGoesOn() async throws {
        let (finish, finishing) = AsyncStream.makeStream(of: Void.self)
        let shared = Task<Int, any Error> {
            for await _ in finish { break }
            return 7
        }
        let waiting = Task { try await shared.valueUnlessCancelled }
        try await Task.sleep(for: .milliseconds(50))

        waiting.cancel()

        // Without the shared task finishing: `value` would wait for it.
        await #expect(throws: CancellationError.self) { try await waiting.value }
        #expect(!shared.isCancelled)
        finishing.yield()
        #expect(try await shared.value == 7)
    }
}
