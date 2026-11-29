/// A server that hands on what other apps, and its own dashboard, ask of this one, for a signed-in user.
/// While connected, it tells the server this app can be controlled, and what it can be asked, and keeps
/// the connection alive, reconnecting after it drops.
public protocol RemoteCommandSource: Sendable {
    /// What's asked of this app, for `session`'s user, in order, from when the server is reached.
    ///
    /// The connection lasts as long as the stream is read: cancelling the task reading it closes the
    /// connection, and the server stops offering control of this app. It ends by itself only once the
    /// server won't take the session, such as when its sign-in has been revoked.
    func commands(for session: UserSession) -> AsyncStream<RemoteCommand>
}
