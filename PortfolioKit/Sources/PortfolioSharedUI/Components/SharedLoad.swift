/// Something asked for once, the first time anyone wants it, and shared by whoever wants it after: a
/// collection's page asks for its titles once, for both its row of them and its suggestions, which are
/// found from them.
@MainActor
final class SharedLoad<Value: Sendable> {
    private let load: @MainActor () async throws -> Value
    private var loading: Task<Value, any Error>?

    init(_ load: @escaping @MainActor () async throws -> Value) {
        self.load = load
    }

    var value: Value {
        get async throws {
            let loading = loading ?? Task { [load] in try await load() }
            self.loading = loading
            return try await loading.value
        }
    }
}
