import Formula
import Foundation
import CanvasCore
import DocumentModel
import DocumentRuntime
import Geometry
import GeometryPersistence
import Observation
import SpaceFeature

struct SpaceDocumentContent: Equatable, Sendable {
    let geometry: GeometryContent<EntityID>
    let implicitSurfaces: SpaceImplicitSurfaceDocument
    let parametricCurve: SpaceParametricCurveDocument?
    let parametricSurface: SpaceParametricSurfaceDocument?
    let explicitSurface: SpaceExplicitSurfaceDocument?
    let cameraConfigurations: SpaceCameraConfigurationsDocument
    let opaquePartitions: [DocumentPartitionPayload]
    let admissionRecord: GeometryAdmissionRecord
}

private enum SpaceParametricSurfacePartitionCodec {
    static let identifier = "space.parametric-surface-definition"
    static let contentType = "org.emathica.space.parametric-surface-definition"
    static let version: UInt32 = 1

    static func encode(_ document: SpaceParametricSurfaceDocument) throws -> DocumentPartitionPayload {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let bytes = try encoder.encode(document)
        return DocumentPartitionPayload(identifier: identifier, contentType: contentType, version: version,
                                bytes: Array(bytes))
    }

    static func decode(_ payload: DocumentPartitionPayload) throws -> SpaceParametricSurfaceDocument {
        guard payload.identifier == identifier, payload.contentType == contentType,
              payload.version == version else {
            throw SpaceSpatialPointStoreError.unsupportedParametricSurfacePartition
        }
        do {
            let document = try JSONDecoder().decode(SpaceParametricSurfaceDocument.self, from: Data(payload.bytes))
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let formulas = [document.xFormula, document.yFormula, document.zFormula,
                            document.uLowerFormula, document.uUpperFormula,
                            document.vLowerFormula, document.vUpperFormula]
            guard Array(try encoder.encode(document)) == payload.bytes,
                  formulas.allSatisfy({ SpaceFormulaInfixDescription.make(from: $0) != nil }) else {
                throw SpaceSpatialPointStoreError.invalidParametricSurfaceDocument
            }
            return document
        } catch let error as SpaceSpatialPointStoreError {
            throw error
        } catch {
            throw SpaceSpatialPointStoreError.invalidParametricSurfaceDocument
        }
    }
}

private enum SpaceExplicitSurfacePartitionCodec {
    static let identifier = "space.explicit-surface-definition"
    static let contentType = "org.emathica.space.explicit-surface-definition"
    static let version: UInt32 = 1

    static func encode(_ document: SpaceExplicitSurfaceDocument) throws -> DocumentPartitionPayload {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let bytes = try encoder.encode(document)
        return DocumentPartitionPayload(identifier: identifier, contentType: contentType, version: version, bytes: Array(bytes))
    }

    static func decode(_ payload: DocumentPartitionPayload) throws -> SpaceExplicitSurfaceDocument {
        guard payload.identifier == identifier, payload.contentType == contentType,
              payload.version == version else {
            throw SpaceSpatialPointStoreError.unsupportedExplicitSurfacePartition
        }
        do {
            let document = try JSONDecoder().decode(SpaceExplicitSurfaceDocument.self, from: Data(payload.bytes))
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let formulas = [document.formula, document.xLowerFormula, document.xUpperFormula,
                            document.yLowerFormula, document.yUpperFormula]
            guard Array(try encoder.encode(document)) == payload.bytes,
                  formulas.allSatisfy({ SpaceFormulaInfixDescription.make(from: $0) != nil }) else {
                throw SpaceSpatialPointStoreError.invalidExplicitSurfaceDocument
            }
            return document
        } catch let error as SpaceSpatialPointStoreError {
            throw error
        } catch {
            throw SpaceSpatialPointStoreError.invalidExplicitSurfaceDocument
        }
    }
}

enum SpaceParametricCurveNotationProjection {
    static func coordinate(_ formula: Formula) -> String? {
        if SpaceParametricCurvePlotDefinition.isPiecewiseCoordinate(formula) { return "分段函数" }
        return SpaceFormulaInfixDescription.make(from: formula)
    }

    static func supports(_ document: SpaceParametricCurveDocument) -> Bool {
        [document.xFormula, document.yFormula, document.zFormula].allSatisfy { coordinate($0) != nil }
            && [document.parameterLowerFormula, document.parameterUpperFormula]
                .allSatisfy { SpaceFormulaInfixDescription.make(from: $0) != nil }
    }
}

private enum SpaceParametricCurvePartitionCodec {
    static let identifier = "space.parametric-curve-definition"
    static let contentType = "org.emathica.space.parametric-curve-definition"
    static let version: UInt32 = 1

    static func encode(_ document: SpaceParametricCurveDocument) throws -> DocumentPartitionPayload {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let bytes = try encoder.encode(document)
        return DocumentPartitionPayload(identifier: identifier, contentType: contentType, version: version,
                                bytes: Array(bytes))
    }

    static func decode(_ payload: DocumentPartitionPayload) throws -> SpaceParametricCurveDocument {
        guard payload.identifier == identifier, payload.contentType == contentType,
              payload.version == version else {
            throw SpaceSpatialPointStoreError.unsupportedParametricCurvePartition
        }
        do {
            let document = try JSONDecoder().decode(SpaceParametricCurveDocument.self, from: Data(payload.bytes))
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            guard Array(try encoder.encode(document)) == payload.bytes,
                  SpaceParametricCurveNotationProjection.supports(document) else {
                throw SpaceSpatialPointStoreError.invalidParametricCurveDocument
            }
            return document
        } catch let error as SpaceSpatialPointStoreError {
            throw error
        } catch {
            throw SpaceSpatialPointStoreError.invalidParametricCurveDocument
        }
    }
}

private enum SpaceImplicitSurfacePartitionCodec {
    static let identifier = "space.implicit-surface-layers"
    static let contentType = "org.emathica.space.implicit-surface-layers"
    static let version: UInt32 = 1

    static func encode(_ document: SpaceImplicitSurfaceDocument) throws -> DocumentPartitionPayload {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let bytes = try encoder.encode(document)
        return DocumentPartitionPayload(identifier: identifier, contentType: contentType, version: version,
                                bytes: Array(bytes))
    }

    static func decode(_ payload: DocumentPartitionPayload) throws -> SpaceImplicitSurfaceDocument {
        guard payload.identifier == identifier, payload.contentType == contentType,
              payload.version == version else {
            throw SpaceSpatialPointStoreError.unsupportedImplicitSurfacePartition
        }
        do {
            let document = try JSONDecoder().decode(SpaceImplicitSurfaceDocument.self, from: Data(payload.bytes))
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            guard Array(try encoder.encode(document)) == payload.bytes else {
                throw SpaceSpatialPointStoreError.invalidImplicitSurfaceDocument
            }
            for layer in document.layers {
                guard SpaceFormulaInfixDescription.make(from: layer.formula) != nil else {
                    throw SpaceSpatialPointStoreError.invalidImplicitSurfaceDocument
                }
                _ = try SpaceImplicitSurfaceExpressionParser.parse(layer.formula)
            }
            return document
        } catch let error as SpaceSpatialPointStoreError {
            throw error
        } catch {
            throw SpaceSpatialPointStoreError.invalidImplicitSurfaceDocument
        }
    }
}

private enum SpaceCameraConfigurationsPartitionCodec {
    static let identifier = "space.camera-configurations"
    static let contentType = "org.emathica.space.camera-configurations"
    static let version: UInt32 = 2

    static func encode(_ document: SpaceCameraConfigurationsDocument) throws -> DocumentPartitionPayload {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let bytes = try encoder.encode(document)
        return DocumentPartitionPayload(identifier: identifier, contentType: contentType, version: version,
                                bytes: Array(bytes))
    }

    static func decode(_ payload: DocumentPartitionPayload) throws -> SpaceCameraConfigurationsDocument {
        guard payload.identifier == identifier, payload.contentType == contentType,
              (payload.version == 1 || payload.version == version) else {
            throw SpaceSpatialPointStoreError.unsupportedCameraConfigurationsPartition
        }
        do {
            let document = try JSONDecoder().decode(
                SpaceCameraConfigurationsDocument.self, from: Data(payload.bytes)
            )
            guard payload.version != 1 || document.explicitSurfaceComparison == nil else {
                throw SpaceSpatialPointStoreError.invalidCameraConfigurations
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            guard Array(try encoder.encode(document)) == payload.bytes else {
                throw SpaceSpatialPointStoreError.invalidCameraConfigurations
            }
            return document
        } catch let error as SpaceSpatialPointStoreError {
            throw error
        } catch {
            throw SpaceSpatialPointStoreError.invalidCameraConfigurations
        }
    }
}

private enum SpaceDocumentManifestCodec {
    static let identifier = "space.document.manifest"
    static let contentType = "org.emathica.space.document-manifest"
    static let version: UInt32 = 2
    private static let version1Bytes = Array("space-document-v1:implicit-surface-layers-required".utf8)
    private static let version2Bytes = Array(
        "space-document-v2:implicit-surface-layers,camera-configurations-required".utf8
    )

    static func encode() -> DocumentPartitionPayload {
        DocumentPartitionPayload(identifier: identifier, contentType: contentType, version: version, bytes: version2Bytes)
    }

    static func validate(_ payload: DocumentPartitionPayload) throws -> UInt32 {
        guard payload.identifier == identifier, payload.contentType == contentType else {
            throw SpaceSpatialPointStoreError.unsupportedSpaceDocumentManifest
        }
        if payload.version == 1, payload.bytes == version1Bytes { return 1 }
        if payload.version == version, payload.bytes == version2Bytes { return version }
        throw SpaceSpatialPointStoreError.unsupportedSpaceDocumentManifest
    }
}

/// Feature-lifetime owner for the combined Space document and its shared Geometry points.
/// Geometry owns its typed values; this host composes them with Space's own author partition.
@MainActor
@Observable
public final class SpaceSpatialPointStore {
    private var history: DocumentHistory<SpaceDocumentContent>
    private var pendingAuthoredPlots: Set<UUID> = []
    @ObservationIgnored private(set) var latestAuthoredPlotID: UUID?
    private let untitledBaseline: SpaceDocumentContent
    private var fallbackSpace: SpatialSpace<UUID>
    @ObservationIgnored
    private var storedArchiveSnapshot: DocumentSnapshot<[DocumentPartitionPayload]>?
    public private(set) var activeDestination: SpaceDocumentDestination?
    public private(set) var documentURL: URL?
    public var pointMoveConstraint: SpatialPointMoveConstraint?
    public var pointMoveModeEnabled = false
    public private(set) var pointMoveStatus = ""
    public private(set) var pointMoveStatusIsError = false

    public var space: SpatialSpace<UUID> {
        history.current.content.geometry.spatialSpaces.first.map(Self.toViewSpace) ?? fallbackSpace
    }

    var documentRevision: DocumentRevision { history.current.revision }

    public var implicitSurfaceDocument: SpaceImplicitSurfaceDocument {
        history.current.content.implicitSurfaces
    }

    public var parametricCurveDocument: SpaceParametricCurveDocument? {
        history.current.content.parametricCurve
    }

    public var parametricSurfaceDocument: SpaceParametricSurfaceDocument? {
        history.current.content.parametricSurface
    }

    public var explicitSurfaceDocument: SpaceExplicitSurfaceDocument? {
        history.current.content.explicitSurface
    }

    public var hasUnsavedChanges: Bool {
        guard let documentURL else { return history.current.content != untitledBaseline }
        return history.hasUnsavedChanges(for: activeDestination?.identity ?? SaveDestinationIdentity(token: documentURL.standardizedFileURL.path))
    }

    public var points: [GeometrySpatialPoint<UUID>] {
        history.current.content.geometry.spatialPoints
            .map(Self.toViewPoint)
            .sorted { lhs, rhs in
                let labelOrder = lhs.label.compare(
                    rhs.label,
                    options: [.numeric, .caseInsensitive],
                    locale: Locale(identifier: "en_US_POSIX")
                )
                return labelOrder == .orderedSame
                    ? lhs.id.uuidString < rhs.id.uuidString
                    : labelOrder == .orderedAscending
            }
    }

    public var canUndo: Bool { history.canUndo }
    public var canRedo: Bool { history.canRedo }

    public init() {
        let space = Self.makeViewSpace(id: UUID())
        let documentID = DocumentID()
        let geometry = try! GeometryContent<EntityID>(points: [], circles: [])
        let record = GeometryAdmissionRecord(
            requiredPartitionIdentifiers: [GeometryPartitionCodec.identifier],
            relationship: .completeIndependent,
            requiredResourceIdentifiers: [],
            resourceManifestComplete: true
        )
        let implicitSurfaces = try! SpaceImplicitSurfaceDocument()
        let content = SpaceDocumentContent(geometry: geometry, implicitSurfaces: implicitSurfaces, parametricCurve: nil,
                                           parametricSurface: nil, explicitSurface: nil,
                                           cameraConfigurations: SpaceCameraConfigurationsDocument(),
                                           opaquePartitions: [], admissionRecord: record)
        history = DocumentHistory(content: content, documentID: documentID)
        untitledBaseline = content
        fallbackSpace = space
        storedArchiveSnapshot = nil
        activeDestination = nil
        documentURL = nil
    }

    @discardableResult
    public func addPoint(x: String, y: String, z: String) throws -> GeometrySpatialPoint<UUID> {
        let pointID = UUID()
        let parsed = try SpaceExactCoordinateParser.makePoint(
            id: pointID, label: "P\(nextPointNumber)", space: space, x: x, y: y, z: z
        )
        let entitySpace = Self.toEntitySpace(space)
        let entityPoint = Self.toEntityPoint(parsed)
        var admission = try makeGeometrySession()
        _ = try admission.addSpatialPoint(entityPoint, in: entitySpace, basedOn: history.current.revision)
        let current = history.current.content
        let candidate = SpaceDocumentContent(
            geometry: admission.history.current.content.geometry,
            implicitSurfaces: current.implicitSurfaces,
            parametricCurve: current.parametricCurve,
            parametricSurface: current.parametricSurface,
            explicitSurface: current.explicitSurface,
            cameraConfigurations: SpaceCameraConfigurationsDocument(),
            opaquePartitions: current.opaquePartitions,
            admissionRecord: current.admissionRecord
        )
        _ = try history.commit(candidate, basedOn: history.current.revision)
        return parsed
    }

    public func removePoint(_ id: UUID) throws {
        var admission = try makeGeometrySession()
        _ = try admission.removeSpatialPoint(EntityID(rawValue: id), basedOn: history.current.revision)
        let current = history.current.content
        let candidate = SpaceDocumentContent(
            geometry: admission.history.current.content.geometry,
            implicitSurfaces: current.implicitSurfaces,
            parametricCurve: current.parametricCurve,
            parametricSurface: current.parametricSurface,
            explicitSurface: current.explicitSurface,
            cameraConfigurations: SpaceCameraConfigurationsDocument(),
            opaquePartitions: current.opaquePartitions,
            admissionRecord: current.admissionRecord
        )
        _ = try history.commit(candidate, basedOn: history.current.revision)
    }

    public func updatePoint(_ id: UUID, x: String, y: String, z: String) throws {
        let exactX = try SpaceExactCoordinateParser.parse(x)
        let exactY = try SpaceExactCoordinateParser.parse(y)
        let exactZ = try SpaceExactCoordinateParser.parse(z)
        var admission = try makeGeometrySession()
        _ = try admission.updateSpatialPoint(
            EntityID(rawValue: id),
            x: exactX,
            y: exactY,
            z: exactZ,
            basedOn: history.current.revision
        )
        let current = history.current.content
        let candidate = SpaceDocumentContent(
            geometry: admission.history.current.content.geometry,
            implicitSurfaces: current.implicitSurfaces,
            parametricCurve: current.parametricCurve,
            parametricSurface: current.parametricSurface,
            explicitSurface: current.explicitSurface,
            cameraConfigurations: SpaceCameraConfigurationsDocument(),
            opaquePartitions: current.opaquePartitions,
            admissionRecord: current.admissionRecord
        )
        _ = try history.commit(candidate, basedOn: history.current.revision)
    }

    @discardableResult
    public func movePoint(
        _ id: UUID,
        to candidate: SpatialPoint3D,
        on constraint: SpatialPointMoveConstraint
    ) throws -> SpatialPointMoveQuantization {
        guard let point = points.first(where: { $0.id == id }) else {
            throw SpaceSpatialPointStoreError.missingSpatialPoint(id)
        }
        let quantized = try SpatialPointMoveQuantizer.quantize(
            candidate: candidate,
            preserving: point.definition,
            on: constraint
        )
        try updatePoint(
            id,
            x: SpaceSpatialPointCoordinates.exactText(quantized.x.numerator, quantized.x.denominator),
            y: SpaceSpatialPointCoordinates.exactText(quantized.y.numerator, quantized.y.denominator),
            z: SpaceSpatialPointCoordinates.exactText(quantized.z.numerator, quantized.z.denominator)
        )
        return quantized
    }

    @discardableResult
    func commitSpatialPointMove(
        id: UUID,
        candidate: SpatialPoint3D,
        arithmeticErrorRadius: SpatialPoint3DErrorRadius?,
        constraint: SpatialPointMoveConstraint,
        basedOn expectedRevision: DocumentRevision
    ) -> Bool {
        guard history.current.revision == expectedRevision else {
            pointMoveStatus = "Point move cancelled because the Space document changed during the drag."
            pointMoveStatusIsError = true
            return false
        }
        guard SpatialPointMoveQuantizer.arithmeticErrorFitsDecimalBudget(arithmeticErrorRadius, on: constraint) else {
            pointMoveStatus = "Point move rejected: \(SpaceSpatialPointDragPolicy.accuracyRejectionMessage)"
            pointMoveStatusIsError = true
            return false
        }
        do {
            let result = try movePoint(id, to: candidate, on: constraint)
            let label = points.first(where: { $0.id == id })?.label ?? "point"
            pointMoveStatus = "Moved \(label) on \(constraint.rawValue.uppercased()); six-place decimal snap ≤ \(String(format: "%.2g", result.maximumCoordinateSnapError))."
            pointMoveStatusIsError = false
            return true
        } catch SpatialPointMoveQuantizationError.coordinateOutOfRange {
            pointMoveStatus = "Point move rejected: coordinates exceed the exact decimal range."
        } catch {
            pointMoveStatus = "Point move failed: \(error.localizedDescription)"
        }
        pointMoveStatusIsError = true
        return false
    }

    func reportSpatialPointMoveFailure(_ message: String) {
        pointMoveStatus = "Point move cancelled: \(message)"
        pointMoveStatusIsError = true
    }

    public func replaceImplicitSurfaceDocument(_ document: SpaceImplicitSurfaceDocument) throws {
        for layer in document.layers {
            guard SpaceFormulaInfixDescription.make(from: layer.formula) != nil else {
                throw SpaceSpatialPointStoreError.invalidImplicitSurfaceDocument
            }
            _ = try SpaceImplicitSurfaceExpressionParser.parse(layer.formula)
        }
        let current = history.current.content
        let candidate = SpaceDocumentContent(
            geometry: current.geometry,
            implicitSurfaces: document,
            parametricCurve: current.parametricCurve,
            parametricSurface: current.parametricSurface,
            explicitSurface: current.explicitSurface,
            cameraConfigurations: current.cameraConfigurations,
            opaquePartitions: current.opaquePartitions,
            admissionRecord: current.admissionRecord
        )
        _ = try history.commit(candidate, basedOn: history.current.revision)
    }

    public func replaceParametricCurveDocument(_ document: SpaceParametricCurveDocument?) throws {
        if let document, !SpaceParametricCurveNotationProjection.supports(document) {
            throw SpaceSpatialPointStoreError.invalidParametricCurveDocument
        }
        let current = history.current.content
        let candidate = SpaceDocumentContent(
            geometry: current.geometry,
            implicitSurfaces: current.implicitSurfaces,
            parametricCurve: document,
            parametricSurface: current.parametricSurface,
            explicitSurface: current.explicitSurface,
            cameraConfigurations: current.cameraConfigurations,
            opaquePartitions: current.opaquePartitions,
            admissionRecord: current.admissionRecord
        )
        _ = try history.commit(candidate, basedOn: history.current.revision)
    }

    public func replaceParametricSurfaceDocument(_ document: SpaceParametricSurfaceDocument?) throws {
        if let document {
            let formulas = [document.xFormula, document.yFormula, document.zFormula,
                            document.uLowerFormula, document.uUpperFormula,
                            document.vLowerFormula, document.vUpperFormula]
            guard formulas.allSatisfy({ SpaceFormulaInfixDescription.make(from: $0) != nil }) else {
                throw SpaceSpatialPointStoreError.invalidParametricSurfaceDocument
            }
        }
        let current = history.current.content
        let candidate = SpaceDocumentContent(
            geometry: current.geometry,
            implicitSurfaces: current.implicitSurfaces,
            parametricCurve: current.parametricCurve,
            parametricSurface: document,
            explicitSurface: current.explicitSurface,
            cameraConfigurations: current.cameraConfigurations,
            opaquePartitions: current.opaquePartitions,
            admissionRecord: current.admissionRecord
        )
        _ = try history.commit(candidate, basedOn: history.current.revision)
    }

    public func replaceExplicitSurfaceDocument(_ document: SpaceExplicitSurfaceDocument?) throws {
        if let document {
            let formulas = [document.formula, document.xLowerFormula, document.xUpperFormula,
                            document.yLowerFormula, document.yUpperFormula]
            guard formulas.allSatisfy({ SpaceFormulaInfixDescription.make(from: $0) != nil }) else {
                throw SpaceSpatialPointStoreError.invalidExplicitSurfaceDocument
            }
        }
        let current = history.current.content
        let candidate = SpaceDocumentContent(
            geometry: current.geometry,
            implicitSurfaces: current.implicitSurfaces,
            parametricCurve: current.parametricCurve,
            parametricSurface: current.parametricSurface,
            explicitSurface: document,
            cameraConfigurations: current.cameraConfigurations,
            opaquePartitions: current.opaquePartitions,
            admissionRecord: current.admissionRecord
        )
        _ = try history.commit(candidate, basedOn: history.current.revision)
    }

    public func cameraConfiguration(for view: SpaceCameraViewKey) -> CanvasCameraConfiguration3D? {
        history.current.content.cameraConfigurations.configuration(for: view)
    }

    public func setCameraConfiguration(
        _ configuration: CanvasCameraConfiguration3D?,
        for view: SpaceCameraViewKey
    ) throws {
        let current = history.current.content
        guard current.cameraConfigurations.configuration(for: view) != configuration else { return }
        let candidate = SpaceDocumentContent(
            geometry: current.geometry,
            implicitSurfaces: current.implicitSurfaces,
            parametricCurve: current.parametricCurve,
            parametricSurface: current.parametricSurface,
            explicitSurface: current.explicitSurface,
            cameraConfigurations: current.cameraConfigurations.replacing(configuration, for: view),
            opaquePartitions: current.opaquePartitions,
            admissionRecord: current.admissionRecord
        )
        _ = try history.commit(candidate, basedOn: history.current.revision)
    }

    public func undo() throws {
        _ = try history.undo(basedOn: history.current.revision)
    }

    public func redo() throws {
        _ = try history.redo(basedOn: history.current.revision)
    }

    public func makeSaveRequest(to destination: SpaceDocumentDestination) throws -> SpaceDocumentSaveRequest {
        let capture = history.captureCommittedForSave(to: destination.identity)
        let archiveSnapshot = try makeArchiveSnapshot(capture.snapshot)
        let expectedStoredSnapshot = activeDestination?.identity == destination.identity ? storedArchiveSnapshot : nil
        let geometrySession = try GeometryArchiveAdmission.open(archiveSnapshot).installEditable()
        _ = try geometrySession.validateArchiveSnapshotForPublication()
        return SpaceDocumentSaveRequest(metadata: capture.publicationMetadata, snapshot: archiveSnapshot,
                                        expectedStoredSnapshot: expectedStoredSnapshot, capture: capture)
    }

    public func acknowledgeSave(_ request: SpaceDocumentSaveRequest,
                                publication: SpaceDocumentPublication) throws {
        guard publication.destination.identity == request.capture.destination else {
            throw SpaceDocumentHostError.publicationDestinationMismatch
        }
        _ = try history.acknowledgeSave(request.capture, receipt: publication.receipt)
        storedArchiveSnapshot = request.snapshot
        activeDestination = publication.destination
        documentURL = publication.destination.url.standardizedFileURL
    }

    /// Tracks authoring requests, not viewport refinement or restoration of an existing graph.
    func beginAuthoredPlot() -> UUID {
        let id = UUID()
        pendingAuthoredPlots.insert(id)
        latestAuthoredPlotID = id
        return id
    }

    func isAuthoredPlotPending(_ id: UUID) -> Bool {
        pendingAuthoredPlots.contains(id)
    }

    func finishAuthoredPlot(_ id: UUID) {
        pendingAuthoredPlots.remove(id)
    }

    func captureEmbeddedArchive() throws -> DocumentSnapshot<[DocumentPartitionPayload]> {
        guard pendingAuthoredPlots.isEmpty else { throw SpaceEmbeddedCaptureError.plotInProgress }
        let snapshot = try makeArchiveSnapshot(history.current)
        let session = try GeometryArchiveAdmission.open(snapshot).installEditable()
        _ = try session.validateArchiveSnapshotForPublication()
        return snapshot
    }

    func installEmbeddedArchive(_ snapshot: DocumentSnapshot<[DocumentPartitionPayload]>) throws {
        guard snapshot.content.contains(where: { $0.identifier == SpaceDocumentManifestCodec.identifier }) else {
            throw SpaceSpatialPointStoreError.incompleteSpaceDocument
        }
        try installArchive(snapshot, destination: nil)
    }

    public func installOpenedDocument(_ opened: SpaceOpenedDocument) throws {
        try installArchive(opened.snapshot, destination: opened.destination)
    }

    private func installArchive(
        _ archiveSnapshot: DocumentSnapshot<[DocumentPartitionPayload]>,
        destination: SpaceDocumentDestination?
    ) throws {
        let candidate = try GeometryArchiveAdmission.open(archiveSnapshot)
        let geometrySession = try candidate.installEditable()
        let spaceManifest = archiveSnapshot.content.first(where: { $0.identifier == SpaceDocumentManifestCodec.identifier })
        let spacePayload = archiveSnapshot.content.first(where: { $0.identifier == SpaceImplicitSurfacePartitionCodec.identifier })
        let curvePayload = archiveSnapshot.content.first(where: { $0.identifier == SpaceParametricCurvePartitionCodec.identifier })
        let surfacePayload = archiveSnapshot.content.first(where: { $0.identifier == SpaceParametricSurfacePartitionCodec.identifier })
        let explicitSurfacePayload = archiveSnapshot.content.first(where: { $0.identifier == SpaceExplicitSurfacePartitionCodec.identifier })
        let cameraConfigurationsPayload = archiveSnapshot.content.first(where: { $0.identifier == SpaceCameraConfigurationsPartitionCodec.identifier })
        let manifestVersion = try spaceManifest.map(SpaceDocumentManifestCodec.validate)
        let implicitSurfaces: SpaceImplicitSurfaceDocument
        switch (spaceManifest, spacePayload) {
        case (nil, nil):
            implicitSurfaces = try SpaceImplicitSurfaceDocument()
        case let (.some(manifest), .some(payload)):
            _ = manifest
            implicitSurfaces = try SpaceImplicitSurfacePartitionCodec.decode(payload)
        case (.some, nil), (nil, .some):
            throw SpaceSpatialPointStoreError.incompleteSpaceDocument
        }
        if curvePayload != nil, spaceManifest == nil {
            throw SpaceSpatialPointStoreError.incompleteSpaceDocument
        }
        let parametricCurve = try curvePayload.map(SpaceParametricCurvePartitionCodec.decode)
        if surfacePayload != nil, spaceManifest == nil {
            throw SpaceSpatialPointStoreError.incompleteSpaceDocument
        }
        let parametricSurface = try surfacePayload.map(SpaceParametricSurfacePartitionCodec.decode)
        if explicitSurfacePayload != nil, spaceManifest == nil {
            throw SpaceSpatialPointStoreError.incompleteSpaceDocument
        }
        let explicitSurface = try explicitSurfacePayload.map(SpaceExplicitSurfacePartitionCodec.decode)
        let cameraConfigurations: SpaceCameraConfigurationsDocument
        if manifestVersion == SpaceDocumentManifestCodec.version {
            guard let cameraConfigurationsPayload else {
                throw SpaceSpatialPointStoreError.incompleteSpaceDocument
            }
            cameraConfigurations = try SpaceCameraConfigurationsPartitionCodec.decode(cameraConfigurationsPayload)
        } else {
            guard cameraConfigurationsPayload == nil else {
                throw SpaceSpatialPointStoreError.incompleteSpaceDocument
            }
            cameraConfigurations = SpaceCameraConfigurationsDocument()
        }
        guard geometrySession.history.current.content.geometry.spatialSpaces.count <= 1,
              geometrySession.history.current.content.geometry.spatialPoints.isEmpty
                || geometrySession.history.current.content.geometry.spatialSpaces.count == 1 else {
            throw SpaceSpatialPointStoreError.unsupportedSpatialDocument
        }
        var opaque = candidate.opaquePartitions.filter {
            $0.identifier != SpaceImplicitSurfacePartitionCodec.identifier
                && $0.identifier != SpaceParametricCurvePartitionCodec.identifier
                && $0.identifier != SpaceParametricSurfacePartitionCodec.identifier
                && $0.identifier != SpaceExplicitSurfacePartitionCodec.identifier
                && $0.identifier != SpaceCameraConfigurationsPartitionCodec.identifier
                && $0.identifier != SpaceDocumentManifestCodec.identifier
                && $0.identifier != GeometryArchiveAdmission.manifestIdentifier
        }
        opaque.sort { $0.identifier < $1.identifier }
        let content = SpaceDocumentContent(
            geometry: geometrySession.history.current.content.geometry,
            implicitSurfaces: implicitSurfaces,
            parametricCurve: parametricCurve,
            parametricSurface: parametricSurface,
            explicitSurface: explicitSurface,
            cameraConfigurations: cameraConfigurations,
            opaquePartitions: opaque,
            admissionRecord: candidate.manifest
        )
        var restored = DocumentHistory(restoring: DocumentSnapshot(
            documentID: archiveSnapshot.documentID,
            revision: archiveSnapshot.revision,
            content: content
        ))
        if let destination {
            restored.recordRestoredSnapshot(from: destination.identity)
        }

        // Install only after archive, Geometry, and Space author values all validate.
        history = restored
        activeDestination = destination
        fallbackSpace = Self.makeViewSpace(id: UUID())
        storedArchiveSnapshot = destination == nil ? nil : archiveSnapshot
        if let restoredSpace = content.geometry.spatialSpaces.first {
            fallbackSpace = Self.toViewSpace(restoredSpace)
        }
        documentURL = destination?.url.standardizedFileURL
    }

    private var nextPointNumber: Int {
        let labels = history.current.content.geometry.spatialPoints.compactMap {
            Int($0.label.dropFirst().prefix { $0.isNumber })
        }
        return (labels.max() ?? 0) + 1
    }

    private func makeGeometrySession() throws -> GeometryAdmissionSession {
        let snapshot = try makeArchiveSnapshot(history.current)
        return try GeometryArchiveAdmission.open(snapshot).installEditable()
    }

    private func makeArchiveSnapshot(
        _ document: DocumentSnapshot<SpaceDocumentContent>
    ) throws -> DocumentSnapshot<[DocumentPartitionPayload]> {
        let geometry = try GeometryPartitionCodec.encode(document.content.geometry, ownerDocumentID: document.documentID)
        let implicit = try SpaceImplicitSurfacePartitionCodec.encode(document.content.implicitSurfaces)
        let cameraConfigurations = try SpaceCameraConfigurationsPartitionCodec.encode(
            document.content.cameraConfigurations
        )
        let manifest = try GeometryArchiveAdmission.makeManifestPayload(document.content.admissionRecord)
        var payloads = document.content.opaquePartitions.filter {
            $0.identifier != GeometryPartitionCodec.identifier
                && $0.identifier != SpaceImplicitSurfacePartitionCodec.identifier
                && $0.identifier != SpaceParametricCurvePartitionCodec.identifier
                && $0.identifier != SpaceParametricSurfacePartitionCodec.identifier
                && $0.identifier != SpaceExplicitSurfacePartitionCodec.identifier
                && $0.identifier != SpaceCameraConfigurationsPartitionCodec.identifier
                && $0.identifier != SpaceDocumentManifestCodec.identifier
                && $0.identifier != GeometryArchiveAdmission.manifestIdentifier
        }
        payloads.append(contentsOf: [geometry, implicit, cameraConfigurations,
                                     SpaceDocumentManifestCodec.encode(), manifest])
        if let curve = document.content.parametricCurve {
            payloads.append(try SpaceParametricCurvePartitionCodec.encode(curve))
        }
        if let surface = document.content.parametricSurface {
            payloads.append(try SpaceParametricSurfacePartitionCodec.encode(surface))
        }
        if let surface = document.content.explicitSurface {
            payloads.append(try SpaceExplicitSurfacePartitionCodec.encode(surface))
        }
        payloads.sort { $0.identifier < $1.identifier }
        return DocumentSnapshot(documentID: document.documentID, revision: document.revision, content: payloads)
    }

    private static func makeViewSpace(id: UUID) -> SpatialSpace<UUID> {
        SpatialSpace(id: id, label: "XYZ", frame: SpatialCoordinateFrame(unitSymbol: "unit"))
    }

    private static func toViewSpace(_ value: SpatialSpace<EntityID>) -> SpatialSpace<UUID> {
        SpatialSpace(id: value.id.rawValue, label: value.label, frame: value.frame)
    }

    private static func toEntitySpace(_ value: SpatialSpace<UUID>) -> SpatialSpace<EntityID> {
        SpatialSpace(id: EntityID(rawValue: value.id), label: value.label, frame: value.frame)
    }

    private static func toViewPoint(_ point: GeometrySpatialPoint<EntityID>) -> GeometrySpatialPoint<UUID> {
        GeometrySpatialPoint(
            id: point.id.rawValue,
            label: point.label,
            definition: SpatialFreePointDefinition(
                space: SpatialSpaceReference(point.definition.space.key.rawValue),
                x: point.definition.x,
                y: point.definition.y,
                z: point.definition.z
            )
        )
    }

    private static func toEntityPoint(_ point: GeometrySpatialPoint<UUID>) -> GeometrySpatialPoint<EntityID> {
        GeometrySpatialPoint(
            id: EntityID(rawValue: point.id),
            label: point.label,
            definition: SpatialFreePointDefinition(
                space: SpatialSpaceReference(EntityID(rawValue: point.definition.space.key)),
                x: point.definition.x,
                y: point.definition.y,
                z: point.definition.z
            )
        )
    }
}

public enum SpaceSpatialPointStoreError: Error, Equatable {
    case missingSpatialPoint(UUID)
    case noActiveDocument
    case unsupportedSpatialDocument
    case unsupportedImplicitSurfacePartition
    case invalidImplicitSurfaceDocument
    case unsupportedParametricCurvePartition
    case invalidParametricCurveDocument
    case unsupportedParametricSurfacePartition
    case invalidParametricSurfaceDocument
    case unsupportedExplicitSurfacePartition
    case invalidExplicitSurfaceDocument
    case unsupportedSpaceDocumentManifest
    case unsupportedCameraConfigurationsPartition
    case invalidCameraConfigurations
    case incompleteSpaceDocument
}
