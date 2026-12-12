import CanvasCore
import DocumentModel
import Foundation
import Geometry
import GeometryPersistence
import Persistence

public enum PlaneGeometryDocumentArchiveError: Error, Equatable, Sendable {
    case missingGeometryPartition
    case missingViewsPartition
    case duplicatePartition(String)
    case unsupportedPartition(String)
    case unsupportedViewsPartition
    case invalidViewsPartition
}

/// Domain codec for Plane's two-view Geometry author value.
/// Persistence owns the archive envelope; this codec owns only its two typed payloads.
public enum PlaneGeometryDocumentArchiveCodec {
    public static let viewsPartitionIdentifier = "plane.geometry-views"
    public static let viewsContentType = "org.emathica.plane.geometry-views"
    public static let viewsVersion: UInt32 = 1
    public static let maximumViewsPayloadBytes = 8 * 1_024 * 1_024
    public static let viewsCapability = PartitionCodecCapability(
        identifier: viewsPartitionIdentifier,
        contentType: viewsContentType,
        readableVersions: viewsVersion...viewsVersion,
        writableVersion: viewsVersion
    )

    public static func encode(
        _ snapshot: DocumentSnapshot<PlaneGeometryDocumentContent>
    ) throws -> [DocumentPartitionPayload] {
        let geometry = try GeometryPartitionCodec.encode(
            snapshot.content.geometry,
            ownerDocumentID: snapshot.documentID
        )
        let views = try encodeViews(snapshot.content.views)
        return [geometry, views]
    }

    public static func decode(
        _ partitions: [DocumentPartitionPayload],
        documentID: DocumentID,
        revision: DocumentRevision
    ) throws -> DocumentSnapshot<PlaneGeometryDocumentContent> {
        var seen = Set<String>()
        for partition in partitions where !seen.insert(partition.identifier).inserted {
            throw PlaneGeometryDocumentArchiveError.duplicatePartition(partition.identifier)
        }
        if let unexpected = partitions.first(where: {
            $0.identifier != GeometryPartitionCodec.identifier && $0.identifier != viewsPartitionIdentifier
        }) {
            throw PlaneGeometryDocumentArchiveError.unsupportedPartition(unexpected.identifier)
        }
        guard let geometryPayload = partitions.first(where: { $0.identifier == GeometryPartitionCodec.identifier }) else {
            throw PlaneGeometryDocumentArchiveError.missingGeometryPartition
        }
        guard let viewsPayload = partitions.first(where: { $0.identifier == viewsPartitionIdentifier }) else {
            throw PlaneGeometryDocumentArchiveError.missingViewsPartition
        }
        guard partitions.count == 2 else {
            throw PlaneGeometryDocumentArchiveError.invalidViewsPartition
        }
        let geometry = try GeometryPartitionCodec.decode(geometryPayload, ownerDocumentID: documentID)
        let views = try decodeViews(viewsPayload)
        let content = try PlaneGeometryDocumentContent(geometry: geometry, views: views)
        return DocumentSnapshot(documentID: documentID, revision: revision, content: content)
    }

    private static func encodeViews(_ views: [PlaneGeometryCanvasViewRequest]) throws -> DocumentPartitionPayload {
        let wire = PlaneGeometryViewsWire(views: views.map { view in
            PlaneGeometryViewWire(
                identity: view.viewConfigurationBasis.viewIdentity,
                revision: view.viewConfigurationBasis.revision,
                xLower: view.viewport.xRange.lowerBound,
                xUpper: view.viewport.xRange.upperBound,
                yLower: view.viewport.yRange.lowerBound,
                yUpper: view.viewport.yRange.upperBound,
                width: view.viewport.size.width,
                height: view.viewport.size.height,
                pointInstances: view.pointDisplayInstances.map {
                    PlaneGeometryDisplayIdentityWire(source: $0.key.rawValue, display: $0.value)
                }.sorted { $0.source.uuidString < $1.source.uuidString },
                circleInstances: view.circleDisplayInstances.map {
                    PlaneGeometryDisplayIdentityWire(source: $0.key.rawValue, display: $0.value)
                }.sorted { $0.source.uuidString < $1.source.uuidString }
            )
        })
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let bytes = Array(try encoder.encode(wire))
        guard bytes.count <= maximumViewsPayloadBytes else {
            throw PlaneGeometryDocumentArchiveError.invalidViewsPartition
        }
        return DocumentPartitionPayload(
            identifier: viewsPartitionIdentifier,
            contentType: viewsContentType,
            version: viewsVersion,
            bytes: bytes
        )
    }

    private static func decodeViews(_ payload: DocumentPartitionPayload) throws -> [PlaneGeometryCanvasViewRequest] {
        guard payload.identifier == viewsPartitionIdentifier,
              payload.contentType == viewsContentType,
              payload.version == viewsVersion else {
            throw PlaneGeometryDocumentArchiveError.unsupportedViewsPartition
        }
        guard payload.bytes.count <= maximumViewsPayloadBytes else {
            throw PlaneGeometryDocumentArchiveError.invalidViewsPartition
        }
        do {
            let data = Data(payload.bytes)
            try validateViewsSchema(data)
            let wire = try JSONDecoder().decode(PlaneGeometryViewsWire.self, from: data)
            return try wire.views.map { view in
                let viewport = CanvasCartesianViewport(
                    xRange: try CanvasRange(lowerBound: view.xLower, upperBound: view.xUpper),
                    yRange: try CanvasRange(lowerBound: view.yLower, upperBound: view.yUpper),
                    size: try CanvasSize(width: view.width, height: view.height)
                )
                return PlaneGeometryCanvasViewRequest(
                    viewConfigurationBasis: CanvasViewConfigurationBasis(
                        viewIdentity: view.identity,
                        revision: view.revision
                    ),
                    viewport: viewport,
                    pointDisplayInstances: try displayMap(view.pointInstances),
                    circleDisplayInstances: try displayMap(view.circleInstances)
                )
            }
        } catch {
            throw PlaneGeometryDocumentArchiveError.invalidViewsPartition
        }
    }

    private static func validateViewsSchema(_ data: Data) throws {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw PlaneGeometryDocumentArchiveError.invalidViewsPartition
        }
        try requireKeys(root, exactly: ["views"])
        guard let views = root["views"] as? [[String: Any]] else {
            throw PlaneGeometryDocumentArchiveError.invalidViewsPartition
        }
        let viewKeys: Set<String> = [
            "identity", "revision", "xLower", "xUpper", "yLower", "yUpper", "width", "height",
            "pointInstances", "circleInstances",
        ]
        for view in views {
            try requireKeys(view, exactly: viewKeys)
            for field in ["pointInstances", "circleInstances"] {
                guard let instances = view[field] as? [[String: Any]] else {
                    throw PlaneGeometryDocumentArchiveError.invalidViewsPartition
                }
                for instance in instances {
                    try requireKeys(instance, exactly: ["source", "display"])
                }
            }
        }
    }

    private static func requireKeys(_ object: [String: Any], exactly expected: Set<String>) throws {
        guard Set(object.keys) == expected else {
            throw PlaneGeometryDocumentArchiveError.invalidViewsPartition
        }
    }

    private static func displayMap(
        _ entries: [PlaneGeometryDisplayIdentityWire]
    ) throws -> [EntityID: UUID] {
        guard Set(entries.map(\.source)).count == entries.count else {
            throw PlaneGeometryDocumentArchiveError.invalidViewsPartition
        }
        return Dictionary(uniqueKeysWithValues: entries.map { (EntityID(rawValue: $0.source), $0.display) })
    }
}

private struct PlaneGeometryViewsWire: Codable {
    let views: [PlaneGeometryViewWire]
}

private struct PlaneGeometryViewWire: Codable {
    let identity: UUID
    let revision: UInt64
    let xLower: Double
    let xUpper: Double
    let yLower: Double
    let yUpper: Double
    let width: Double
    let height: Double
    let pointInstances: [PlaneGeometryDisplayIdentityWire]
    let circleInstances: [PlaneGeometryDisplayIdentityWire]
}

private struct PlaneGeometryDisplayIdentityWire: Codable {
    let source: UUID
    let display: UUID
}
