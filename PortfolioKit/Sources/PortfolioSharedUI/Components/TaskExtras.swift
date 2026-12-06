extension Task where Failure == any Error {
    /// What the task gives, as `value` does, unless the task waiting for it is cancelled first: then it
    /// throws `CancellationError` at once, and the task goes on for whoever else waits for it. Waiting
    /// on `value` itself goes on past a cancel until the task ends, so a task shared by several, such as
    /// asking the server what it has, held up whatever cancelled the wait.
    var valueUnlessCancelled: Success {
        get async throws {
            let (results, delivery) = AsyncStream.makeStream(of: Result<Success, any Error>.self)
            // Waits on, unseen, for the task to end; a stream's iterator stops at a cancel.
            Task<Void, Never> {
                delivery.yield(await result)
                delivery.finish()
            }
            for await result in results {
                return try result.get()
            }
            throw Swift.CancellationError()
        }
    }
}
