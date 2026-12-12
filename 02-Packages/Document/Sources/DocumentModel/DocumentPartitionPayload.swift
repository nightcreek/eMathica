/// Neutral transfer value for one document partition. Archive representation belongs to Persistence.
public struct DocumentPartitionPayload: Equatable, Sendable {
    public let identifier: String
    public let contentType: String
    public let version: UInt32
    public let bytes: [UInt8]

    public init(identifier: String, contentType: String, version: UInt32, bytes: [UInt8]) {
        self.identifier = identifier
        self.contentType = contentType
        self.version = version
        self.bytes = bytes
    }
}
