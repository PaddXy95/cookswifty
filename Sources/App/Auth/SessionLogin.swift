import Vapor

extension Request {
    /// Signs a user in with a fresh session ID: the old session is deleted first, so an ID planted before sign-in
    /// (session fixation) is never authenticated.
    /// - Parameter user: The user.
    /// - Throws: Errors from deleting the old session.
    func signInWithNewSession(_ user: User) async throws {
        if let old = session.id {
            try await application.sessions.driver.deleteSession(old, for: self).get()
        }
        session.id = nil
        session.data = SessionData()
        auth.login(user)
        session.authenticate(user)
        session.data[WebSession.signedInAtKey] = String(Date().timeIntervalSince1970)
    }
}
