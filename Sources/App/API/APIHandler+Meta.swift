import Fluent
import CookSwiftyAPI

extension APIHandler {
    /// `GET /api/v1/version`: the server's version label and the API version; needs no token.
    func getVersion(_ input: Operations.getVersion.Input) async throws -> Operations.getVersion.Output {
        .ok(.init(body: .json(.init(server: AppVersion.current.label, api: "1"))))
    }
}
