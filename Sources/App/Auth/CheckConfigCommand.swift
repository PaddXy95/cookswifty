import Foundation
import OIDCKit
import Vapor

/// `check-config`: the configuration was already read at startup; this loads the provider's discovery and keys and
/// reports the result (exit code 1 on failure).
struct CheckConfigCommand: AsyncCommand {
    struct Signature: CommandSignature {}

    var help: String { "Checks the configuration and the connection to the OIDC provider." }

    func run(using context: CommandContext, signature: Signature) async throws {
        let app = context.application
        do {
            let check = try await app.oidcProvider.check()
            context.console.print("Issuer: \(check.issuer)")
            context.console.print("Signing keys: \(check.keyCount)")
            context.console.print("Configuration OK.")
        } catch let error as OIDCError {
            context.console.error(error.logDescription)
            throw CommandFailure()
        }
    }
}
