import Elementary
import Vapor

/// Turns every error into HTML in the instance language: a flash message (retargeted to `#flash`) for htmx requests, a
/// small error page otherwise. Replaces Vapor's JSON ErrorMiddleware.
struct HTMLErrorMiddleware: AsyncMiddleware {
    /// Passes the request on and turns a thrown error into a response; 5xx errors are logged as errors.
    /// - Parameters:
    ///   - request: The incoming request.
    ///   - next: The rest of the responder chain.
    /// - Returns: The response of `next`, or the error response.
    /// - Throws: Only when encoding the error response fails.
    func respond(to request: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        do {
            return try await next.respond(to: request)
        } catch {
            let texts = request.texts
            let (status, message) = Self.describe(error, texts: texts)
            if status.code >= 500 {
                request.logger.error("\(request.method) \(request.url.path.logSafe) → \(status.code): \(String(reflecting: error))")
            } else {
                request.logger.debug("\(request.method) \(request.url.path.logSafe) → \(status.code): \(message)")
            }
            if request.isAPIRequest { return APIError.from(error, texts: texts).response() }
            if request.isHTMX {
                return try await flashError(message, status: status).encodeResponse(for: request)
            }
            return try await HTMLResponse(status: status, ErrorPage(status: status, message: message, texts: texts))
                .encodeResponse(for: request)
        }
    }

    /// Maps an error to a status and a message: an `AbortError` keeps a custom reason, anything unknown is a 500.
    /// - Parameters:
    ///   - error: The thrown error.
    ///   - texts: The texts of the instance language.
    /// - Returns: The status and the message to show.
    static func describe(_ error: any Error, texts: Texts) -> (HTTPStatus, String) {
        guard let abort = error as? any AbortError else { return (.internalServerError, texts.internalError) }
        let status = abort.status
        let custom = abort.reason != status.reasonPhrase ? abort.reason : nil
        switch status.code {
        case 404: return (status, custom ?? texts.notFound)
        case 403: return (status, custom ?? texts.forbidden)
        case 413: return (status, custom ?? texts.requestTooLarge)
        case 400..<500: return (status, custom ?? texts.badRequest)
        default: return (status, custom ?? texts.internalError)
        }
    }
}
