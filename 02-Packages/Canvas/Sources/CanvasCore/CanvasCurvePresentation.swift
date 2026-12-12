import Foundation

/// A finite ordered interval used by a read-only two-dimensional viewport.
public struct CanvasRange: Hashable, Sendable {
    public let lowerBound: Double
    public let upperBound: Double

    /// Creates a finite, nonempty interval.
    public init(lowerBound: Double, upperBound: Double) throws {
        let span = upperBound - lowerBound
        guard lowerBound.isFinite, upperBound.isFinite, span.isFinite, span > 0 else {
            throw CanvasPresentationError.invalidViewport
        }
        self.lowerBound = lowerBound
        self.upperBound = upperBound
    }
}

/// A two-dimensional point in mathematical or projected coordinates.
public struct CanvasPoint: Hashable, Sendable {
    public let x: Double
    public let y: Double

    /// Creates a coordinate pair; finiteness is checked when it enters a viewport transform.
    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// A finite host-selected render size, such as logical points or backing pixels.
public struct CanvasSize: Hashable, Sendable {
    public let width: Double
    public let height: Double

    /// Creates a positive finite display size.
    public init(width: Double, height: Double) throws {
        guard width.isFinite, height.isFinite, width > 0, height > 0 else {
            throw CanvasPresentationError.invalidViewport
        }
        self.width = width
        self.height = height
    }
}

/// Identifies the exact Plane sampling request whose geometry is being presented.
public struct CanvasCurveBasis: Hashable, Sendable {
    public let sourceIdentity: UUID
    public let sourceRevision: UInt64
    public let requestIdentity: UUID?
    public let evaluatorRevision: UInt64?
    public let samplingDomain: CanvasRange?
    public let quality: String?
    public let maximumEvaluations: Int?
    public let maximumSubdivisions: Int?
    public let maximumSubdivisionDepth: Int?

    /// Creates display provenance copied by the host from a Plane definition and, when available, its request.
    public init(
        sourceIdentity: UUID,
        sourceRevision: UInt64,
        requestIdentity: UUID? = nil,
        evaluatorRevision: UInt64? = nil,
        samplingDomain: CanvasRange? = nil,
        quality: String? = nil,
        maximumEvaluations: Int? = nil,
        maximumSubdivisions: Int? = nil,
        maximumSubdivisionDepth: Int? = nil
    ) {
        self.requestIdentity = requestIdentity
        self.sourceIdentity = sourceIdentity
        self.sourceRevision = sourceRevision
        self.evaluatorRevision = evaluatorRevision
        self.samplingDomain = samplingDomain
        self.quality = quality
        self.maximumEvaluations = maximumEvaluations
        self.maximumSubdivisions = maximumSubdivisions
        self.maximumSubdivisionDepth = maximumSubdivisionDepth
    }
}

/// A terminal sampling fact retained for display and diagnostics.
public enum CanvasCurveTerminalState: Hashable, Sendable {
    case partial(String)
    case budgetExceeded(String)
    case cancelled
    case unsupported(String)
    case evaluationFailure(String)
}

/// Presentation eligibility based on source-basis freshness, not a mathematical quality certificate.
/// Fallback geometry never claims the target basis is current.
public enum CanvasCurvePresentationStatus: Hashable, Sendable {
    case current
    case currentPartial(CanvasCurveTerminalState)
    case samplingWithFallback(target: CanvasCurveBasis, fallback: CanvasCurveBasis)
    case samplingWithoutFallback(target: CanvasCurveBasis)
    case failureWithFallback(target: CanvasCurveBasis, failure: CanvasCurveTerminalState, fallback: CanvasCurveBasis)
    case failureWithoutFallback(target: CanvasCurveBasis, failure: CanvasCurveTerminalState)
    case noGraph
}

/// A presentation diagnostic copied from the Plane result without reinterpreting its meaning.
public struct CanvasCurveDiagnostic: Hashable, Sendable {
    public let code: String
    public let message: String
    public let parameter: Double?
    public let basis: CanvasCurveBasis?

    /// Creates a display-oriented diagnostic record.
    public init(code: String, message: String, parameter: Double? = nil, basis: CanvasCurveBasis? = nil) {
        self.code = code
        self.message = message
        self.parameter = parameter
        self.basis = basis
    }
}

/// Sampling facts retained for the geometry being shown or for the current failed attempt.
public struct CanvasCurveProvenance: Hashable, Sendable {
    public enum Role: String, Hashable, Sendable {
        case displayedGeometry
        case currentAttempt
    }

    public let basis: CanvasCurveBasis
    public let role: Role
    public let evaluatorMethod: String
    public let connectionEvidence: String
    public let evaluationCount: Int
    public let refinementCount: Int
    public let maximumObservedMidpointDeviation: Double?

    /// Creates a display provenance record without granting the Canvas freshness authority.
    public init(
        basis: CanvasCurveBasis,
        role: Role,
        evaluatorMethod: String,
        connectionEvidence: String,
        evaluationCount: Int,
        refinementCount: Int,
        maximumObservedMidpointDeviation: Double?
    ) {
        self.basis = basis
        self.role = role
        self.evaluatorMethod = evaluatorMethod
        self.connectionEvidence = connectionEvidence
        self.evaluationCount = evaluationCount
        self.refinementCount = refinementCount
        self.maximumObservedMidpointDeviation = maximumObservedMidpointDeviation
    }
}

/// One explicitly connected segment in mathematical coordinates.
public struct CanvasCurveSegment: Hashable, Sendable {
    public let points: [CanvasPoint]
    /// Producer branch identity for piecewise geometry, when the source has branches.
    public let branchIdentity: UUID?

    /// Creates a segment while preserving its supplied point order and optional branch identity.
    public init(points: [CanvasPoint], branchIdentity: UUID? = nil) {
        self.points = points
        self.branchIdentity = branchIdentity
    }
}

/// A source-provided coverage atom. Canvas displays the disposition verbatim and makes no proof inference.
public struct CanvasCurveCoverageAtom: Hashable, Sendable {
    public let branchIdentity: UUID
    public let atomIndex: Int
    public let lowerBound: Double
    public let upperBound: Double
    public let isPoint: Bool
    public let disposition: String

    public init(branchIdentity: UUID, atomIndex: Int, lowerBound: Double, upperBound: Double,
                isPoint: Bool, disposition: String) {
        self.branchIdentity = branchIdentity
        self.atomIndex = atomIndex
        self.lowerBound = lowerBound
        self.upperBound = upperBound
        self.isPoint = isPoint
        self.disposition = disposition
    }
}

/// Sampling's quality verdict and target, separate from whether geometry is eligible to display.
public struct CanvasCurveQualityAssessment: Hashable, Sendable {
    public let targetIdentity: UUID
    public let targetMetric: String
    public let maximumError: Double
    public let state: String
    public let reasons: [String]

    public init(targetIdentity: UUID, targetMetric: String, maximumError: Double,
                state: String, reasons: [String]) {
        self.targetIdentity = targetIdentity
        self.targetMetric = targetMetric
        self.maximumError = maximumError
        self.state = state
        self.reasons = reasons
    }
}

/// Immutable curve geometry and eligibility copied from a Plane-selected result.
public struct CanvasCurvePresentation: Hashable, Sendable {
    public let sourceBasis: CanvasCurveBasis?
    public let status: CanvasCurvePresentationStatus
    public let segments: [CanvasCurveSegment]
    public let diagnostics: [CanvasCurveDiagnostic]
    public let provenance: [CanvasCurveProvenance]
    public let coverage: [CanvasCurveCoverageAtom]
    public let qualityAssessments: [CanvasCurveQualityAssessment]
    public let viewport: CanvasCartesianViewport

    /// Creates a complete read-only presentation snapshot.
    public init(
        sourceBasis: CanvasCurveBasis?,
        status: CanvasCurvePresentationStatus,
        segments: [CanvasCurveSegment],
        diagnostics: [CanvasCurveDiagnostic],
        provenance: [CanvasCurveProvenance] = [],
        coverage: [CanvasCurveCoverageAtom] = [],
        qualityAssessments: [CanvasCurveQualityAssessment] = [],
        viewport: CanvasCartesianViewport
    ) {
        self.sourceBasis = sourceBasis
        self.status = status
        self.segments = segments
        self.diagnostics = diagnostics
        self.provenance = provenance
        self.coverage = coverage
        self.qualityAssessments = qualityAssessments
        self.viewport = viewport
    }
}

/// A Cartesian viewport mapping math y-up coordinates to screen y-down coordinates.
public struct CanvasCartesianViewport: Hashable, Sendable {
    public let xRange: CanvasRange
    public let yRange: CanvasRange
    public let size: CanvasSize

    /// Creates a finite viewport mapping input.
    public init(xRange: CanvasRange, yRange: CanvasRange, size: CanvasSize) {
        self.xRange = xRange
        self.yRange = yRange
        self.size = size
    }

    /// Maps a finite mathematical point into screen coordinates without clipping it.
    public func project(_ point: CanvasPoint) throws -> CanvasPoint {
        guard point.x.isFinite, point.y.isFinite else { throw CanvasPresentationError.nonFiniteCoordinate }
        let xOffset = point.x - xRange.lowerBound
        let yOffset = point.y - yRange.lowerBound
        let xFraction = xOffset / (xRange.upperBound - xRange.lowerBound)
        let yFraction = yOffset / (yRange.upperBound - yRange.lowerBound)
        let projectedX = xFraction * size.width
        let projectedY = size.height - yFraction * size.height
        guard xOffset.isFinite, yOffset.isFinite, projectedX.isFinite, projectedY.isFinite else {
            throw CanvasPresentationError.nonFiniteCoordinate
        }
        return CanvasPoint(x: projectedX, y: projectedY)
    }

    /// Maps a finite viewport-relative screen point back to approximate math coordinates.
    /// Screen coordinates may lie outside the visible rectangle; this is useful for anchors
    /// and hit-testing near clipped edges. The returned Double values are presentation values.
    public func unproject(_ point: CanvasPoint) throws -> CanvasPoint {
        guard point.x.isFinite, point.y.isFinite else { throw CanvasPresentationError.nonFiniteCoordinate }
        let xFraction = point.x / size.width
        let yFraction = (size.height - point.y) / size.height
        let xSpan = xRange.upperBound - xRange.lowerBound
        let ySpan = yRange.upperBound - yRange.lowerBound
        let x = xRange.lowerBound + xFraction * xSpan
        let y = yRange.lowerBound + yFraction * ySpan
        guard xFraction.isFinite, yFraction.isFinite, x.isFinite, y.isFinite else {
            throw CanvasPresentationError.nonFiniteCoordinate
        }
        return CanvasPoint(x: x, y: y)
    }
}

/// A projected path preserving empty, isolated-point, and polyline segment semantics.
public enum CanvasProjectedPath: Hashable, Sendable {
    case empty
    case isolatedPoint(CanvasPoint)
    case polyline([CanvasPoint])
}

/// An immutable screen-space curve ready for a platform renderer.
public struct CanvasProjectedCurve: Hashable, Sendable {
    public let sourceBasis: CanvasCurveBasis?
    public let status: CanvasCurvePresentationStatus
    public let viewport: CanvasCartesianViewport
    public let paths: [CanvasProjectedPath]
    public let diagnostics: [CanvasCurveDiagnostic]
    public let provenance: [CanvasCurveProvenance]

    /// Creates projected paths; normal callers use ``CanvasCurveProjector/project(_:)``.
    public init(
        sourceBasis: CanvasCurveBasis?,
        status: CanvasCurvePresentationStatus,
        viewport: CanvasCartesianViewport,
        paths: [CanvasProjectedPath],
        diagnostics: [CanvasCurveDiagnostic],
        provenance: [CanvasCurveProvenance] = []
    ) {
        self.sourceBasis = sourceBasis
        self.status = status
        self.viewport = viewport
        self.paths = paths
        self.diagnostics = diagnostics
        self.provenance = provenance
    }
}

/// Errors raised when Canvas display values cannot be safely presented.
public enum CanvasPresentationError: Error, Equatable, Sendable {
    case invalidViewport
    case invalidAxesGridPolicy
    case nonFiniteCoordinate
    case invalidCameraConfiguration
    case duplicateDisplayInstance(UUID)
    case invalidGeometryRadius
    case invalidDisplayAccuracy
}

/// Converts each supplied segment to exactly one screen-space path without smoothing or joining.
public enum CanvasCurveProjector {
    /// Projects immutable Plane-selected geometry, preserving segment boundaries and provenance.
    public static func project(_ presentation: CanvasCurvePresentation) throws -> CanvasProjectedCurve {
        let paths = try presentation.segments.map { segment -> CanvasProjectedPath in
            let points = try segment.points.map(presentation.viewport.project)
            switch points.count {
            case 0: return .empty
            case 1: return .isolatedPoint(points[0])
            default: return .polyline(points)
            }
        }
        return CanvasProjectedCurve(
            sourceBasis: presentation.sourceBasis,
            status: presentation.status,
            viewport: presentation.viewport,
            paths: paths,
            diagnostics: presentation.diagnostics,
            provenance: presentation.provenance
        )
    }
}
