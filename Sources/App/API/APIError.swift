import Fluent
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Vapor

/// An App API error, sent as `{"code", "message"}`: `code` is stable English snake_case, `message` follows
/// `APP_LANGUAGE`.
struct APIError: Error, Sendable, Equatable {
    let status: HTTPStatus
    let code: String
    let message: String

    static func unauthorized(_ texts: Texts) -> APIError {
        APIError(status: .unauthorized, code: "unauthorized", message: texts.apiUnauthorized)
    }

    static func forbidden(_ texts: Texts) -> APIError { APIError(status: .forbidden, code: "forbidden", message: texts.forbidden) }

    static func notFound(_ texts: Texts) -> APIError { APIError(status: .notFound, code: "not_found", message: texts.notFound) }

    static func invalidInput(_ message: String, status: HTTPStatus = .unprocessableEntity) -> APIError {
        APIError(status: status, code: "invalid_input", message: message)
    }

    static func tooLarge(_ texts: Texts) -> APIError {
        APIError(status: .payloadTooLarge, code: "too_large", message: texts.requestTooLarge)
    }

    /// Any error as an API error: `APIError` stays, problems the generated code finds in a request keep their 4xx
    /// status, `Abort` maps by status (its reason becomes the message), anything else is `internal` (500).
    static func from(_ error: any Error, texts: Texts) -> APIError {
        switch error {
        case let error as APIError:
            return error
        case let error as ServerError:
            let inner = from(error.underlyingError, texts: texts)
            guard inner.status.code >= 500, (400..<500).contains(error.httpStatus.code) else { return inner }
            let status = HTTPStatus(statusCode: error.httpStatus.code)
            return status.code == 413 ? .tooLarge(texts) : .invalidInput(texts.badRequest, status: status)
        default:
            let (status, message) = HTMLErrorMiddleware.describe(error, texts: texts)
            let code: String = switch status.code {
            case 401: "unauthorized"
            case 403: "forbidden"
            case 404: "not_found"
            case 409: "conflict"
            case 413: "too_large"
            case 429: "too_many_requests"
            case 400..<500: "invalid_input"
            case 503: "unavailable"
            default: "internal"
            }
            return APIError(status: status, code: code, message: message)
        }
    }

    /// The JSON response.
    func response() -> Response {
        let response = Response(status: status)
        try? response.content.encode(["code": code, "message": message], as: .json)
        if status == .unauthorized { response.headers.replaceOrAdd(name: .wwwAuthenticate, value: "Bearer") }
        return response
    }
}

extension Request {
    /// Whether the request goes to the App API (`/api/v1/…`), which answers in JSON and only with bearer tokens.
    var isAPIRequest: Bool { url.path.hasPrefix("/api/v1/") || url.path == "/api/v1" }
}
