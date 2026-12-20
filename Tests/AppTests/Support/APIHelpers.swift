@testable import App
import Foundation
import NIOCore

/// The JSON object of a response body.
func jsonObject(_ body: ByteBuffer) -> [String: Any]? {
    try? JSONSerialization.jsonObject(with: Data(body.readableBytesView)) as? [String: Any]
}

/// The JSON array of a response body.
func jsonArray(_ body: ByteBuffer) -> [[String: Any]]? {
    try? JSONSerialization.jsonObject(with: Data(body.readableBytesView)) as? [[String: Any]]
}
