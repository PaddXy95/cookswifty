/// String values from the API that a newer server may extend (a new import status, a new kind of note). The generated
/// client uses these open types instead of closed enums (`typeOverrides` in `openapi-generator-config.yaml`), so an
/// unknown value decodes, can be shown neutrally and is sent back unchanged.
public protocol OpenStringValue: RawRepresentable, Codable, Hashable, Sendable where RawValue == String {
    /// Creates a value from any string, known to this client or not.
    init(rawValue: String)
    /// The values this client was generated with, in the order of the API description.
    static var known: [Self] { get }
}

extension OpenStringValue {
    /// Whether this client knows the value (it is in `known`).
    public var isKnown: Bool { Self.known.contains(self) }

    public init(from decoder: any Decoder) throws {
        self.init(rawValue: try decoder.singleValueContainer().decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// Schema `ImportJobStatus`: the stage of a file import.
public struct ImportJobStatusValue: OpenStringValue {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let reading = Self(rawValue: "reading")
    public static let running = Self(rawValue: "running")
    public static let finished = Self(rawValue: "finished")
    public static let failed = Self(rawValue: "failed")
    public static let known: [Self] = [.reading, .running, .finished, .failed]
}

/// Schema `ImportNoteKind`: something an import could not take over.
public struct ImportNoteKindValue: OpenStringValue {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let timeUnreadable = Self(rawValue: "time_unreadable")
    public static let imageMissing = Self(rawValue: "image_missing")
    public static let commentWithoutAccount = Self(rawValue: "comment_without_account")
    public static let sourceDropped = Self(rawValue: "source_dropped")
    public static let known: [Self] = [.timeUnreadable, .imageMissing, .commentWithoutAccount, .sourceDropped]
}
