import Foundation
import MathSemantics
import Sampling

public enum ContractError: Error, Equatable {
    case invalidPartition
    case invalidCoordinate
    case invalidEvidence
    case duplicateAssignment(Int)
    case invalidAtom(Int)
    case missingClassificationEvidence(Int)
    case duplicateBudgetRule
    case invalidBudgetRule
}

/// One axis is partitioned into singleton strata at every cut and open intervals between cuts.
/// This makes shared boundaries and zero-measure sets explicit instead of double-owned.
public struct ParameterAxis: Equatable, Sendable {
    public enum Atom: Equatable, Sendable {
        case point(Double)
        case openInterval(Double, Double)

        public var measure: Double {
            switch self {
            case .point: 0
            case .openInterval(let lower, let upper): upper - lower
            }
        }
    }

    public let cuts: [Double]
    public var atomCount: Int { cuts.count * 2 - 1 }

    public init(cuts: [Double]) throws {
        guard cuts.count >= 2, cuts.allSatisfy(\.isFinite),
              zip(cuts, cuts.dropFirst()).allSatisfy({ $0 < $1 && ($1 - $0).isFinite }) else {
            throw ContractError.invalidPartition
        }
        self.cuts = cuts
    }

    public func atom(at index: Int) throws -> Atom {
        guard index >= 0, index < atomCount else { throw ContractError.invalidAtom(index) }
        if index.isMultiple(of: 2) { return .point(cuts[index / 2]) }
        let lower = cuts[index / 2]
        return .openInterval(lower, cuts[index / 2 + 1])
    }

    fileprivate func measure(validAtom index: Int) -> Double {
        guard !index.isMultiple(of: 2) else { return 0 }
        return cuts[index / 2 + 1] - cuts[index / 2]
    }
}

public struct CurvePartition: Equatable, Sendable {
    public let parameter: ParameterAxis
    public init(parameterCuts: [Double]) throws { parameter = try ParameterAxis(cuts: parameterCuts) }
    public var atomCount: Int { parameter.atomCount }
    public func measure(of atom: Int) throws -> Double { try parameter.atom(at: atom).measure }
    fileprivate func measure(validAtom atom: Int) -> Double { parameter.measure(validAtom: atom) }
    fileprivate func dimension(validAtom atom: Int) -> Int { atom.isMultiple(of: 2) ? 0 : 1 }
}

/// Product stratification of two axes: open rectangles, open edge pieces, and points.
/// `uIndex + vIndex * u.atomCount` is a unique, exhaustive atom identity.
public struct SurfacePartition: Equatable, Sendable {
    public let u: ParameterAxis
    public let v: ParameterAxis
    public var atomCount: Int { u.atomCount * v.atomCount }

    public init(uCuts: [Double], vCuts: [Double]) throws {
        u = try ParameterAxis(cuts: uCuts)
        v = try ParameterAxis(cuts: vCuts)
        let product = u.atomCount.multipliedReportingOverflow(by: v.atomCount)
        let uSpan = u.cuts[u.cuts.count - 1] - u.cuts[0]
        let vSpan = v.cuts[v.cuts.count - 1] - v.cuts[0]
        guard !product.overflow, (uSpan * vSpan).isFinite else {
            throw ContractError.invalidPartition
        }
    }

    public func indices(for atom: Int) throws -> (u: Int, v: Int) {
        guard atom >= 0, atom < atomCount else { throw ContractError.invalidAtom(atom) }
        return (atom % u.atomCount, atom / u.atomCount)
    }

    public func measure(of atom: Int) throws -> Double {
        let index = try indices(for: atom)
        return try u.atom(at: index.u).measure * v.atom(at: index.v).measure
    }

    fileprivate func measure(validAtom atom: Int) -> Double {
        let uIndex = atom % u.atomCount
        let vIndex = atom / u.atomCount
        return u.measure(validAtom: uIndex) * v.measure(validAtom: vIndex)
    }

    fileprivate func dimension(validAtom atom: Int) -> Int {
        let uIndex = atom % u.atomCount
        let vIndex = atom / u.atomCount
        return (uIndex.isMultiple(of: 2) ? 0 : 1) + (vIndex.isMultiple(of: 2) ? 0 : 1)
    }
}

public enum CoverageReason: UInt8, Equatable, Sendable {
    case unsupportedAnalysis
    case unresolvedCondition
    case floatingPointResolution
    case subdivisionDepth
    case budget
    case cancellation
    case invalidSource
    case regionShapeNotRepresentable
    case boundaryClassificationConflict
    case invalidPartition
}

public enum CoverageState: Equatable, Sendable {
    case covered
    case excluded
    case knownUndefined
    case unknown(CoverageReason)
    case unexecuted(CoverageReason)
}

public enum EvidenceLevel: UInt8, CaseIterable, Hashable, Sendable {
    case finiteDiagnostic
    case conditionalMathematicalBound
    case endToEndValidated
    case missing
}

public enum SamplingMetric: UInt8, CaseIterable, Hashable, Sendable {
    case worldPosition
    case screenPixels
    case normalRadians
    case connectivity
    case localMeshValidity
    case globalEmbeddingValidity
    case domainClassification
    case functionDefinedness
}

public enum MetricUnit: UInt8, Hashable, Sendable { case none, coordinateUnit, pixel, radian }

/// The metric identity includes its unit and immutable coordinate/view context.
public struct MetricKey: Hashable, Sendable {
    public let kind: SamplingMetric
    public let unit: MetricUnit
    public let contextID: UInt64

    public init(kind: SamplingMetric, unit: MetricUnit = .none, contextID: UInt64 = 0) {
        self.kind = kind; self.unit = unit; self.contextID = contextID
    }

    public var isWellFormed: Bool {
        switch kind {
        case .worldPosition: unit == .coordinateUnit && contextID != 0
        case .screenPixels: unit == .pixel && contextID != 0
        case .normalRadians: unit == .radian && contextID != 0
        case .connectivity, .localMeshValidity, .globalEmbeddingValidity,
             .domainClassification, .functionDefinedness: unit == .none
        }
    }

    public static let worldPosition = MetricKey(kind: .worldPosition, unit: .coordinateUnit, contextID: 1)
    public static let spacePosition = MetricKey(kind: .worldPosition, unit: .coordinateUnit, contextID: 2)
    public static let screenPixels = MetricKey(kind: .screenPixels, unit: .pixel, contextID: 1)
    public static let normalRadians = MetricKey(kind: .normalRadians, unit: .radian, contextID: 2)
    public static let connectivity = MetricKey(kind: .connectivity)
    public static let localMeshValidity = MetricKey(kind: .localMeshValidity)
    public static let globalEmbeddingValidity = MetricKey(kind: .globalEmbeddingValidity)
    public static let domainClassification = MetricKey(kind: .domainClassification)
    public static let functionDefinedness = MetricKey(kind: .functionDefinedness)
}

public enum EvidenceValue: Hashable, Sendable {
    case observation(Double)
    case upperBound(Double)
    case lowerBound(Double)
    case predicate(Bool)
    case unavailable

    fileprivate var hasValidPayload: Bool {
        switch self {
        case .observation(let value), .upperBound(let value), .lowerBound(let value):
            value.isFinite && value >= 0
        case .predicate, .unavailable: true
        }
    }
}

/// Inputs for a small set of reviewed mathematical relations. These values do
/// not certify that a derivative enclosure is valid for the source function.
public enum EvidenceDerivation: Hashable, Sendable {
    case curveLinearInterpolation(secondDerivativeBound: Double, parameterSpan: Double)
    case triangleAffineInterpolation(hessianNormBound: Double, parameterDiameter: Double)
    indirect case triangleQuadraticHeightGraphInterpolation(expression: Expr, variableU: Symbol,
        variableV: Symbol, parameterDiameter: Double)
    case affineGraphNormal(hessianNormBound: Double, parameterDiameter: Double)
    case exactAnalyticValue(Double)
    case domainPredicate(classifierID: UInt32)
}

/// A compact record; region is either one partition atom or nil for a genuinely global diagnostic.
/// `methodID`/`providerID` are experiment-local identifiers; assumption text stays in provenance.
public struct EvidenceRecord: Equatable, Sendable {
    public let atom: Int?
    public let metric: MetricKey
    public let level: EvidenceLevel
    public let value: EvidenceValue
    public let providerID: UInt32
    public let providerRevision: UInt64
    public let methodID: UInt32
    public let assumptionSetID: UInt32
    public let derivation: EvidenceDerivation?

    public init(atom: Int?, metric: MetricKey, level: EvidenceLevel, value: EvidenceValue,
                providerID: UInt32, providerRevision: UInt64 = 0, methodID: UInt32,
                assumptionSetID: UInt32 = 0, derivation: EvidenceDerivation? = nil) throws {
        guard metric.isWellFormed, value.hasValidPayload,
              (level == .missing) == (value == .unavailable),
              (level == .missing) || providerID != 0 else { throw ContractError.invalidEvidence }
        self.atom = atom
        self.metric = metric
        self.level = level
        self.value = value
        self.providerID = providerID
        self.providerRevision = providerRevision
        self.methodID = methodID
        self.assumptionSetID = assumptionSetID
        self.derivation = derivation
    }
}

public struct EvidenceProviderMethod: Hashable, Sendable {
    public let providerID: UInt32
    public let revision: UInt64
    public let methodID: UInt32
    public init(providerID: UInt32, revision: UInt64, methodID: UInt32) {
        self.providerID = providerID; self.revision = revision; self.methodID = methodID
    }
}

/// Trust is granted by the assessment owner for exact provider revisions and methods.
/// EvidenceCatalog is deliberately not consulted when creating this policy.
public struct EvidenceVerificationContext: Sendable {
    public let authorizedProviders: Set<EvidenceProviderMethod>
    public let verifiedAssumptionSetIDs: Set<UInt32>
    public init(authorizedProviders: Set<EvidenceProviderMethod> = [],
                verifiedAssumptionSetIDs: Set<UInt32> = []) {
        self.authorizedProviders = authorizedProviders
        self.verifiedAssumptionSetIDs = verifiedAssumptionSetIDs
    }
    public static let denyAll = EvidenceVerificationContext()
}

public enum EvidenceAssumptionState: UInt8, Equatable, Sendable { case verified, unverified }
public enum EvidencePremiseCheck: UInt8, Equatable, Sendable {
    case providerDeclarationOnly
    case supportedFormulaArithmetic
    case quadraticHessianDerivedFromExactExpression
}
public struct EvidenceAssumptionReview: Equatable, Sendable {
    public let setID: UInt32
    public let state: EvidenceAssumptionState
    public init(setID: UInt32, state: EvidenceAssumptionState) {
        self.setID = setID; self.state = state
    }
}
public enum EvidenceVerificationIssue: Equatable, Sendable {
    case providerNotAuthorized
    case missingDerivation
    case theoremMetricMismatch
    case invalidDerivationInputs
    case claimedBoundTooSmall(required: Double)
    case endToEndCertificateUnavailable
    case unknownAssumptionSet
    case assumptionsNotVerified(UInt32)
}
public enum EvidenceVerificationResult: Equatable, Sendable {
    case admitted(EvidenceLevel, assumption: EvidenceAssumptionReview?, premiseCheck: EvidencePremiseCheck)
    case rejected(EvidenceVerificationIssue)
}

public enum EvidenceVerifier {
    public static func verify(_ record: EvidenceRecord,
                              using context: EvidenceVerificationContext) -> EvidenceVerificationResult {
        guard record.level != .missing else { return .rejected(.unknownAssumptionSet) }
        guard context.authorizedProviders.contains(EvidenceProviderMethod(providerID: record.providerID,
            revision: record.providerRevision, methodID: record.methodID)) else {
            return .rejected(.providerNotAuthorized)
        }
        let assumption: EvidenceAssumptionReview?
        if record.assumptionSetID == 0 {
            assumption = nil
        } else if !EvidenceCatalog.containsAssumptionSet(record.assumptionSetID) {
            return .rejected(.unknownAssumptionSet)
        } else {
            assumption = EvidenceAssumptionReview(setID: record.assumptionSetID,
                state: context.verifiedAssumptionSetIDs.contains(record.assumptionSetID) ? .verified : .unverified)
        }
        switch record.level {
        case .finiteDiagnostic:
            return .admitted(.finiteDiagnostic, assumption: assumption, premiseCheck: .providerDeclarationOnly)
        case .conditionalMathematicalBound:
            guard let derivation = record.derivation else { return .rejected(.missingDerivation) }
            let expected: Double
            var premiseCheck = EvidencePremiseCheck.supportedFormulaArithmetic
            switch (record.metric.kind, derivation) {
            case (.domainClassification, .domainPredicate(let classifierID)),
                 (.functionDefinedness, .domainPredicate(let classifierID)):
                guard classifierID != 0, case .predicate = record.value else {
                    return .rejected(.invalidDerivationInputs)
                }
                return .admitted(.conditionalMathematicalBound, assumption: assumption,
                    premiseCheck: .providerDeclarationOnly)
            case (_, .exactAnalyticValue(let exact)):
                guard exact.isFinite, exact >= 0,
                      case .lowerBound(let claimedLower) = record.value,
                      claimedLower <= exact else { return .rejected(.theoremMetricMismatch) }
                return .admitted(.conditionalMathematicalBound, assumption: assumption,
                    premiseCheck: .supportedFormulaArithmetic)
            case (.worldPosition, .curveLinearInterpolation(let m, let h)):
                guard m.isFinite, m >= 0, h.isFinite, h >= 0 else { return .rejected(.invalidDerivationInputs) }
                expected = outwardProductBound(m, span: h, divisor: 8)
            case (.worldPosition, .triangleAffineInterpolation(let m, let h)):
                guard m.isFinite, m >= 0, h.isFinite, h >= 0 else { return .rejected(.invalidDerivationInputs) }
                expected = outwardProductBound(m, span: h, divisor: 6)
            case (.worldPosition, .triangleQuadraticHeightGraphInterpolation(let expression, let variableU,
                  let variableV, let h)):
                guard h.isFinite, h >= 0,
                      let m = QuadraticHeightHessianVerifier.frobeniusNormUpperBound(
                        expression: expression, variableU: variableU, variableV: variableV) else {
                    return .rejected(.invalidDerivationInputs)
                }
                expected = outwardProductBound(m, span: h, divisor: 6)
                premiseCheck = .quadraticHessianDerivedFromExactExpression
            case (.normalRadians, .affineGraphNormal(let m, let h)):
                guard m.isFinite, m >= 0, h.isFinite, h >= 0 else { return .rejected(.invalidDerivationInputs) }
                expected = m == 0 || h == 0 ? 0 : .infinity
            default: return .rejected(.theoremMetricMismatch)
            }
            guard case .upperBound(let claim) = record.value else { return .rejected(.missingDerivation) }
            guard expected.isFinite, claim >= expected else {
                return .rejected(.claimedBoundTooSmall(required: expected))
            }
            return .admitted(.conditionalMathematicalBound, assumption: assumption, premiseCheck: premiseCheck)
        case .endToEndValidated:
            return .rejected(.endToEndCertificateUnavailable)
        case .missing:
            return .rejected(.unknownAssumptionSet)
        }
    }
}

private func outwardProductBound(_ m: Double, span h: Double, divisor: Double) -> Double {
    guard m != 0, h != 0 else { return 0 }
    let first = (m * h).nextUp
    let second = (first * h).nextUp
    return (second / divisor).nextUp
}

/// Human-readable provenance lookup for this experiment. IDs stay compact in per-atom records;
/// the catalog explains what the adapter can identify and which assumptions remain unverified.
public struct EvidenceProvenanceMetadata: Equatable, Sendable {
    public let providerBasis: String
    public let method: String
    public let assumptions: [String]
}

public enum EvidenceCatalog {
    public static func resolve(_ record: EvidenceRecord) -> EvidenceProvenanceMetadata? {
        guard record.level != .missing else { return nil }
        let providerBasis: String
        switch record.providerID {
        case 1: providerBasis = "Plane Sampling result adapter; original evaluator revision is retained, provider implementation identity is not independently authenticated."
        case 2: providerBasis = "Space rectangular-grid adapter role; captured evaluator and Hessian closure identities are unavailable in the source result."
        case 3: providerBasis = "Space NVB result adapter role; captured evaluator and bound-provider identities are unavailable in the source result."
        case 4: providerBasis = "Analytic flat-plane fixture S(u,v)=(u,v,0), with declared Hessian operator bound zero."
        case 5: providerBasis = "Space adaptive-quadtree adapter; source cells retain bounds but omit Hessian inputs and closure identity."
        case 6: providerBasis = "Space NVB adapter; source triangles retain bounds but omit Hessian inputs and closure identity."
        case 9: providerBasis = "Explicit verifier test fixture; provider authority is granted only by the test verification context."
        default: return nil
        }
        let method: String
        switch (record.providerID, record.methodID) {
        case (1, 1): method = "Finite midpoint-deviation observation from the retained Plane result."
        case (1, 2): method = "Single-parameter evaluator returned undefined at the recorded sample."
        case (1, 3): method = "Single-parameter condition evaluator rejected the recorded parameter."
        case (2, 1): method = "Space cell position bound copied from the rectangular grid record."
        case (2, 2): method = "Space cell domain classification copied from the rectangular grid record."
        case (2, 3), (3, 3): method = "Finite local mesh consistency diagnostic copied from the sampler result."
        case (4, 1): method = "Conditional graph normal-angle bound derived from the analytic zero Hessian bound."
        case (4, 2), (9, 1): method = "Reviewed triangle interpolation bound with explicit Hessian norm and parameter diameter."
        case (9, 3): method = "Exact analytic witness for a lower-bound contradiction fixture."
        case (5, 1), (6, 1): method = "Conditional position bound copied from an adaptive Space cell record."
        case (5, 2), (6, 2): method = "Domain classification copied from an adaptive Space cell record."
        case (5, 3), (6, 3): method = "Finite local mesh consistency diagnostic copied from the sampler result."
        case (9, 2): method = "Finite point domain-classification fixture."
        default: return nil
        }
        guard let assumptions = assumptions(for: record.assumptionSetID) else { return nil }
        return EvidenceProvenanceMetadata(providerBasis: providerBasis, method: method, assumptions: assumptions)
    }

    public static func assumptions(for id: UInt32) -> [String]? {
        switch id {
        case 0: ["No theorem assumptions recorded; this is a diagnostic or source mapping only."]
        case 1: ["A valid whole-cell derivative enclosure is supplied.", "The evaluator and analysis describe the same mathematical map.", "Real-arithmetic interpolation is not an end-to-end Binary64 certificate."]
        case 2: ["The source domain classification is valid over the complete region and owned boundary strata."]
        case 3, 4: ["The analytic flat fixture and zero Hessian bound are correct.", "Binary64 evaluation and normal construction are not certified end to end."]
        case 7: ["The source value is exact for the mathematical object, not a rounded observation."]
        case 8: ["The supplied parameterization uses this exact rational quadratic for z(u,v).", "The graph interpolation theorem and triangulation conditions apply.", "This does not certify the evaluator or mesh in Binary64 end to end."]
        default: nil
        }
    }

    fileprivate static func containsAssumptionSet(_ id: UInt32) -> Bool {
        switch id {
        case 0, 1, 2, 3, 4, 7, 8: true
        default: false
        }
    }
}

public struct CoverageSummary: Equatable, Sendable {
    public let atomCount: Int
    public let assignedCount: Int
    public let coveredCount: Int
    public let excludedCount: Int
    public let undefinedCount: Int
    public let unknownCount: Int
    public let unexecutedCount: Int
    public let zeroMeasureAtomCount: Int
    public let classifiedMeasure: Double
    public let coveredMeasure: Double
    /// All atoms from the already-valid partition have exactly one disposition.
    public var ledgerComplete: Bool { assignedCount == atomCount }
    /// No atom remains unknown or unexecuted; excluded/undefined strata are explicitly classified.
    public var domainAccounted: Bool { ledgerComplete && unknownCount == 0 && unexecutedCount == 0 }
    /// Geometry exists on every stratum, including boundary points/edges.
    public var geometryComplete: Bool { ledgerComplete && coveredCount == atomCount }
}

public struct LedgerMemoryEstimate: Equatable, Sendable {
    public let stateBufferBytes: Int
    public let evidenceBufferBytes: Int
    public let axisBufferBytes: Int
    public let containerValueBytes: Int
    public var accountedStructuralBytes: Int {
        stateBufferBytes + evidenceBufferBytes + axisBufferBytes + containerValueBytes
    }
}

private struct LedgerStorage: Sendable {
    var states: [CoverageState?]
    var evidence: [EvidenceRecord] = []

    init(atomCount: Int) {
        self.states = Array(repeating: nil, count: atomCount)
    }

    mutating func assign(_ atom: Int, _ state: CoverageState, regionDimension: Int,
                         evidence newEvidence: [EvidenceRecord]) throws {
        guard atom >= 0, atom < states.count else { throw ContractError.invalidAtom(atom) }
        guard states[atom] == nil else { throw ContractError.duplicateAssignment(atom) }
        for item in newEvidence where item.atom != atom { throw ContractError.invalidEvidence }
        if state == .excluded && !newEvidence.contains(where: {
            $0.metric.kind == .domainClassification && classificationLevelIsSufficient($0.level, regionDimension: regionDimension)
                && isPredicate($0.value)
        }) {
            throw ContractError.missingClassificationEvidence(atom)
        }
        if state == .knownUndefined && !newEvidence.contains(where: {
            $0.metric.kind == .functionDefinedness
                && classificationLevelIsSufficient($0.level, regionDimension: regionDimension)
                && $0.value == .predicate(false)
        }) {
            throw ContractError.missingClassificationEvidence(atom)
        }
        states[atom] = state
        evidence.append(contentsOf: newEvidence)
    }

    private func isPredicate(_ value: EvidenceValue) -> Bool {
        if case .predicate = value { true } else { false }
    }

    private func classificationLevelIsSufficient(_ level: EvidenceLevel, regionDimension: Int) -> Bool {
        level != .missing && (regionDimension == 0 || level != .finiteDiagnostic)
    }

    mutating func addDomainEvidence(_ item: EvidenceRecord) throws {
        guard item.atom == nil else { throw ContractError.invalidEvidence }
        evidence.append(item)
    }

    mutating func addEvidence(_ item: EvidenceRecord) throws {
        guard let atom = item.atom, states.indices.contains(atom), states[atom] != nil else {
            throw ContractError.invalidEvidence
        }
        evidence.append(item)
    }

    func summary(measure: (Int) -> Double) -> CoverageSummary {
        var covered = 0, excluded = 0, undefined = 0, unknown = 0, unexecuted = 0
        var classifiedMeasure = 0.0, coveredMeasure = 0.0
        var zeroMeasure = 0
        for index in states.indices {
            let atomMeasure = measure(index)
            if atomMeasure == 0 { zeroMeasure += 1 }
            guard let state = states[index] else { continue }
            switch state {
            case .covered:
                covered += 1; classifiedMeasure += atomMeasure; coveredMeasure += atomMeasure
            case .excluded:
                excluded += 1; classifiedMeasure += atomMeasure
            case .knownUndefined:
                undefined += 1; classifiedMeasure += atomMeasure
            case .unknown: unknown += 1
            case .unexecuted: unexecuted += 1
            }
        }
        let assigned = states.reduce(into: 0) { if $1 != nil { $0 += 1 } }
        return CoverageSummary(atomCount: states.count, assignedCount: assigned,
            coveredCount: covered, excludedCount: excluded, undefinedCount: undefined,
            unknownCount: unknown, unexecutedCount: unexecuted, zeroMeasureAtomCount: zeroMeasure,
            classifiedMeasure: classifiedMeasure, coveredMeasure: coveredMeasure)
    }

    func memoryEstimate(axisBufferBytes: Int, containerValueBytes: Int) -> LedgerMemoryEstimate {
        LedgerMemoryEstimate(stateBufferBytes: states.capacity * MemoryLayout<CoverageState?>.stride,
            evidenceBufferBytes: evidence.capacity * MemoryLayout<EvidenceRecord>.stride,
            axisBufferBytes: axisBufferBytes, containerValueBytes: containerValueBytes)
    }
}

public struct CurveCoverageLedger: Sendable {
    public let partition: CurvePartition
    private var storage: LedgerStorage

    public init(partition: CurvePartition) throws {
        self.partition = partition
        storage = LedgerStorage(atomCount: partition.atomCount)
    }

    public mutating func assign(_ atom: Int, state: CoverageState, evidence: [EvidenceRecord] = []) throws {
        guard atom >= 0, atom < partition.atomCount else { throw ContractError.invalidAtom(atom) }
        try storage.assign(atom, state, regionDimension: partition.dimension(validAtom: atom), evidence: evidence)
    }

    public mutating func addDomainEvidence(_ evidence: EvidenceRecord) throws { try storage.addDomainEvidence(evidence) }
    public mutating func addEvidence(_ evidence: EvidenceRecord) throws {
        guard let atom = evidence.atom, storage.states.indices.contains(atom), storage.states[atom] != nil else {
            throw ContractError.invalidEvidence
        }
        try storage.addEvidence(evidence)
    }

    public var summary: CoverageSummary { storage.summary(measure: partition.measure(validAtom:)) }
    public var memoryEstimate: LedgerMemoryEstimate {
        let axisBytes = partition.parameter.cuts.capacity * MemoryLayout<Double>.stride
        let containers = MemoryLayout<Self>.stride
        return storage.memoryEstimate(axisBufferBytes: axisBytes, containerValueBytes: containers)
    }
    public func state(at atom: Int) -> CoverageState? { storage.states.indices.contains(atom) ? storage.states[atom] : nil }
    fileprivate var allEvidence: [EvidenceRecord] { storage.evidence }
    public func evidence(for atom: Int?, metric: MetricKey) -> [EvidenceRecord] {
        storage.evidence.filter { $0.atom == atom && $0.metric == metric }
    }
}

public struct SurfaceCoverageLedger: Sendable {
    public let partition: SurfacePartition
    private var storage: LedgerStorage

    public init(partition: SurfacePartition) throws {
        self.partition = partition
        storage = LedgerStorage(atomCount: partition.atomCount)
    }

    public mutating func assign(_ atom: Int, state: CoverageState, evidence: [EvidenceRecord] = []) throws {
        guard atom >= 0, atom < partition.atomCount else { throw ContractError.invalidAtom(atom) }
        try storage.assign(atom, state, regionDimension: partition.dimension(validAtom: atom), evidence: evidence)
    }

    public mutating func addDomainEvidence(_ evidence: EvidenceRecord) throws { try storage.addDomainEvidence(evidence) }
    public mutating func addEvidence(_ evidence: EvidenceRecord) throws {
        guard let atom = evidence.atom, storage.states.indices.contains(atom), storage.states[atom] != nil else {
            throw ContractError.invalidEvidence
        }
        try storage.addEvidence(evidence)
    }

    public var summary: CoverageSummary { storage.summary(measure: partition.measure(validAtom:)) }
    public var memoryEstimate: LedgerMemoryEstimate {
        let axisBytes = (partition.u.cuts.capacity + partition.v.cuts.capacity) * MemoryLayout<Double>.stride
        let containers = MemoryLayout<Self>.stride
        return storage.memoryEstimate(axisBufferBytes: axisBytes, containerValueBytes: containers)
    }
    public func state(at atom: Int) -> CoverageState? { storage.states.indices.contains(atom) ? storage.states[atom] : nil }
    fileprivate var allEvidence: [EvidenceRecord] { storage.evidence }
    public func evidence(for atom: Int?, metric: MetricKey) -> [EvidenceRecord] {
        storage.evidence.filter { $0.atom == atom && $0.metric == metric }
    }
}

/// Surface-specific ledger over a mixed-dimensional cell complex. It shares the
/// state/evidence implementation with the product-stratified surface ledger but
/// does not coerce triangle or adaptive-cell geometry into rectangles.
public struct SurfaceComplexCoverageLedger: Sendable {
    public let complex: SurfaceCellComplex
    private var storage: LedgerStorage

    public init(complex: SurfaceCellComplex) throws {
        self.complex = complex
        storage = LedgerStorage(atomCount: complex.atomCount)
    }

    public mutating func assign(_ atom: Int, state: CoverageState, evidence: [EvidenceRecord] = []) throws {
        guard atom >= 0, atom < complex.atomCount else { throw ContractError.invalidAtom(atom) }
        try storage.assign(atom, state, regionDimension: complex.dimensionUnchecked(atom), evidence: evidence)
    }

    public mutating func addDomainEvidence(_ evidence: EvidenceRecord) throws { try storage.addDomainEvidence(evidence) }
    public mutating func addEvidence(_ evidence: EvidenceRecord) throws {
        guard let atom = evidence.atom, storage.states.indices.contains(atom), storage.states[atom] != nil else {
            throw ContractError.invalidEvidence
        }
        try storage.addEvidence(evidence)
    }

    public var summary: CoverageSummary { storage.summary(measure: complex.measureUnchecked) }
    public var memoryEstimate: LedgerMemoryEstimate {
        storage.memoryEstimate(axisBufferBytes: complex.gridPoints.capacity * MemoryLayout<SurfaceGridPoint>.stride,
            containerValueBytes: MemoryLayout<Self>.stride)
    }
    public func state(at atom: Int) -> CoverageState? { storage.states.indices.contains(atom) ? storage.states[atom] : nil }
    fileprivate var allEvidence: [EvidenceRecord] { storage.evidence }
    public func evidence(for atom: Int?, metric: MetricKey) -> [EvidenceRecord] {
        storage.evidence.filter { $0.atom == atom && $0.metric == metric }
    }
}

public enum CoveragePolicy: Equatable, Sendable {
    case accountAll(acceptExcluded: Set<EvidenceLevel>, acceptUndefined: Set<EvidenceLevel>)
    case requireGeometryEverywhere
}

public struct MetricGoal: Equatable, Sendable {
    public let metric: MetricKey
    public let maximum: Double
    public let acceptedEvidence: Set<EvidenceLevel>

    public init(metric: MetricKey, maximum: Double, acceptedEvidence: Set<EvidenceLevel>) throws {
        guard metric.isWellFormed, maximum.isFinite, maximum >= 0 else { throw ContractError.invalidEvidence }
        self.metric = metric; self.maximum = maximum; self.acceptedEvidence = acceptedEvidence
    }
}

public struct PredicateGoal: Equatable, Sendable {
    public let metric: MetricKey
    public let acceptedEvidence: Set<EvidenceLevel>
    public init(metric: MetricKey, acceptedEvidence: Set<EvidenceLevel>) {
        self.metric = metric; self.acceptedEvidence = acceptedEvidence
    }
}

public enum AssessmentStatus: UInt8, Equatable, Sendable { case meets, doesNotMeet, unknown }
public enum AssessmentReason: Equatable, Sendable {
    case invalidMetric(MetricKey)
    case unassignedAtom(Int)
    case unresolvedAtom(Int)
    case unexecutedAtom(Int)
    case rejectedExcludedAtom(Int)
    case rejectedUndefinedAtom(Int)
    case unverifiedExcludedAtom(Int)
    case unverifiedUndefinedAtom(Int)
    case missingMetricEvidence(Int, MetricKey)
    case unacceptableEvidence(Int?, MetricKey, EvidenceLevel)
    case upperBoundInsufficient(Int?, MetricKey)
    case targetViolated(Int?, MetricKey)
    case evidenceConflict(Int?, MetricKey)
    case unverifiedEvidence(Int?, MetricKey, EvidenceVerificationIssue)
}

public struct QualityAssessment: Equatable, Sendable {
    public let status: AssessmentStatus
    public let reasons: [AssessmentReason]
}

public enum ContractAssessment {
    public static func assess(_ ledger: CurveCoverageLedger, coverage: CoveragePolicy,
                              metrics: [MetricGoal] = [], predicates: [PredicateGoal] = [],
                              verification: EvidenceVerificationContext = .denyAll) -> QualityAssessment {
        assess(atomCount: ledger.summary.atomCount, state: ledger.state, evidence: ledger.allEvidence,
            coverage: coverage, metrics: metrics, predicates: predicates, verification: verification)
    }

    public static func assess(_ ledger: SurfaceCoverageLedger, coverage: CoveragePolicy,
                              metrics: [MetricGoal] = [], predicates: [PredicateGoal] = [],
                              verification: EvidenceVerificationContext = .denyAll) -> QualityAssessment {
        assess(atomCount: ledger.summary.atomCount, state: ledger.state, evidence: ledger.allEvidence,
            coverage: coverage, metrics: metrics, predicates: predicates, verification: verification)
    }

    public static func assess(_ ledger: SurfaceComplexCoverageLedger, coverage: CoveragePolicy,
                              metrics: [MetricGoal] = [], predicates: [PredicateGoal] = [],
                              verification: EvidenceVerificationContext = .denyAll) -> QualityAssessment {
        assess(atomCount: ledger.summary.atomCount, state: ledger.state, evidence: ledger.allEvidence,
            coverage: coverage, metrics: metrics, predicates: predicates, verification: verification)
    }

    private static func assess(atomCount: Int, state: (Int) -> CoverageState?,
                               evidence: [EvidenceRecord],
                               coverage: CoveragePolicy, metrics: [MetricGoal],
                               predicates: [PredicateGoal],
                               verification: EvidenceVerificationContext) -> QualityAssessment {
        var reasons: [AssessmentReason] = []
        // Verification can include nontrivial numeric checks. Review each record once,
        // then reuse that result across coverage and metric assessment.
        // Atom IDs are dense, stable indices in every ledger. A contiguous bucket table
        // avoids hashing 130k atom/metric keys during both indexing and assessment.
        var atomEvidence = Array(repeating: ReviewedEvidenceBucket(), count: atomCount)
        var domainEvidence: [MetricKey: ReviewedEvidenceBucket] = [:]
        var verificationCache: [EvidenceVerificationCacheKey: EvidenceVerificationResult] = [:]
        for record in evidence {
            let cacheKey = EvidenceVerificationCacheKey(record)
            let verificationResult: EvidenceVerificationResult
            if let cached = verificationCache[cacheKey] {
                verificationResult = cached
            } else {
                verificationResult = EvidenceVerifier.verify(record, using: verification)
                verificationCache[cacheKey] = verificationResult
            }
            let reviewed = ReviewedEvidence(record: record, result: verificationResult)
            if let atom = record.atom {
                guard (0..<atomCount).contains(atom) else { continue }
                atomEvidence[atom].append(reviewed)
            } else {
                domainEvidence[record.metric, default: ReviewedEvidenceBucket()].append(reviewed)
            }
        }
        for goal in metrics where !goal.metric.isWellFormed { reasons.append(.invalidMetric(goal.metric)) }
        for goal in predicates where !goal.metric.isWellFormed { reasons.append(.invalidMetric(goal.metric)) }
        for atom in 0..<atomCount {
            guard let state = state(atom) else { reasons.append(.unassignedAtom(atom)); continue }
            switch (coverage, state) {
            case (_, .covered): break
            case (.accountAll(let accepted, _), .excluded):
                let records = atomEvidence[atom]
                if !records.contains(where: { reviewed in
                    reviewed.record.metric == .domainClassification
                        && reviewed.record.value == .predicate(false)
                        && isEligible(reviewed, accepted: accepted)
                }) {
                    reasons.append(.unverifiedExcludedAtom(atom))
                }
            case (.accountAll(_, let accepted), .knownUndefined):
                let records = atomEvidence[atom]
                if !records.contains(where: { reviewed in
                    reviewed.record.metric == .functionDefinedness
                        && reviewed.record.value == .predicate(false)
                        && isEligible(reviewed, accepted: accepted)
                }) {
                    reasons.append(.unverifiedUndefinedAtom(atom))
                }
            case (.requireGeometryEverywhere, .excluded): reasons.append(.rejectedExcludedAtom(atom))
            case (.requireGeometryEverywhere, .knownUndefined): reasons.append(.rejectedUndefinedAtom(atom))
            case (_, .unknown): reasons.append(.unresolvedAtom(atom))
            case (_, .unexecuted): reasons.append(.unexecutedAtom(atom))
            }
        }
        let coveredAtoms = (0..<atomCount).filter { state($0) == .covered }
        for goal in metrics {
            for atom in coveredAtoms {
                let matching = atomEvidence[atom]
                if !matching.contains(where: { $0.record.metric == goal.metric }) {
                    reasons.append(.missingMetricEvidence(atom, goal.metric)); continue
                }
                evaluateNumeric(matching, metric: goal.metric, atom: atom, goal: goal, reasons: &reasons)
            }
        }
        for goal in predicates {
            let matching = domainEvidence[goal.metric] ?? ReviewedEvidenceBucket()
            if matching.isEmpty {
                reasons.append(.missingMetricEvidence(-1, goal.metric)); continue
            }
            evaluatePredicate(matching, goal: goal, reasons: &reasons)
        }
        let status: AssessmentStatus
        if reasons.contains(where: { if case .targetViolated = $0 { true } else { false } })
            || reasons.contains(where: { if case .rejectedExcludedAtom = $0 { true } else { false } })
            || reasons.contains(where: { if case .rejectedUndefinedAtom = $0 { true } else { false } }) {
            status = .doesNotMeet
        } else if reasons.isEmpty { status = .meets }
        else { status = .unknown }
        return QualityAssessment(status: status, reasons: reasons)
    }

    private static func evaluateNumeric(_ reviewed: ReviewedEvidenceBucket, metric: MetricKey,
                                        atom: Int, goal: MetricGoal,
                                        reasons: inout [AssessmentReason]) {
        var matchingCount = 0, eligibleCount = 0, sawAdmitted = false, allMissing = true
        var maximumLower: Double?, minimumUpper: Double?, lastAdmittedLevel: EvidenceLevel?
        var sawObservation = false
        var unverifiedIssues: [EvidenceVerificationIssue] = []
        reviewed.forEach { item in
            guard item.record.metric == metric else { return }
            matchingCount += 1
            if item.record.level != .missing { allMissing = false }
            if case .rejected(let issue) = item.result {
                if item.record.level != .missing { unverifiedIssues.append(issue) }
                return
            }
            guard case .admitted(let level, let assumption, _) = item.result else { return }
            sawAdmitted = true
            lastAdmittedLevel = level
            if let assumption, assumption.state == .unverified {
                unverifiedIssues.append(.assumptionsNotVerified(assumption.setID))
            }
            guard isEligible(item, accepted: goal.acceptedEvidence) else { return }
            eligibleCount += 1
            switch item.record.value {
            case .lowerBound(let lower): maximumLower = max(maximumLower ?? lower, lower)
            case .upperBound(let upper): minimumUpper = min(minimumUpper ?? upper, upper)
            case .observation: sawObservation = true
            case .predicate, .unavailable: break
            }
        }
        guard eligibleCount > 0 else {
            for issue in unverifiedIssues { reasons.append(.unverifiedEvidence(atom, goal.metric, issue)) }
            if matchingCount == 0 || allMissing {
                reasons.append(.missingMetricEvidence(atom, goal.metric))
            } else if sawAdmitted, let lastAdmittedLevel {
                reasons.append(.unacceptableEvidence(atom, goal.metric, lastAdmittedLevel))
            }
            return
        }
        if let lower = maximumLower, let upper = minimumUpper, lower > upper {
            reasons.append(.evidenceConflict(atom, goal.metric))
            return
        }
        if let lower = maximumLower, lower > goal.maximum {
            reasons.append(.targetViolated(atom, goal.metric))
            return
        }
        if let upper = minimumUpper, upper <= goal.maximum { return }
        if minimumUpper != nil || maximumLower != nil {
            reasons.append(.upperBoundInsufficient(atom, goal.metric))
        } else if sawObservation, let lastAdmittedLevel {
            reasons.append(.unacceptableEvidence(atom, goal.metric, lastAdmittedLevel))
        } else {
            reasons.append(.missingMetricEvidence(atom, goal.metric))
        }
    }

    private static func evaluatePredicate(_ reviewed: ReviewedEvidenceBucket, goal: PredicateGoal,
                                          reasons: inout [AssessmentReason]) {
        var matchingCount = 0, sawAdmitted = false, eligibleCount = 0, allMissing = true
        var lastAdmittedLevel: EvidenceLevel?
        var trueEvidence = false, falseEvidence = false
        var unverifiedIssues: [EvidenceVerificationIssue] = []
        reviewed.forEach { item in
            matchingCount += 1
            if item.record.level != .missing { allMissing = false }
            if case .rejected(let issue) = item.result {
                if item.record.level != .missing { unverifiedIssues.append(issue) }
                return
            }
            guard case .admitted(let level, let assumption, _) = item.result else { return }
            sawAdmitted = true
            lastAdmittedLevel = level
            if let assumption, assumption.state == .unverified {
                unverifiedIssues.append(.assumptionsNotVerified(assumption.setID))
            }
            guard isEligible(item, accepted: goal.acceptedEvidence) else { return }
            eligibleCount += 1
            if item.record.value == .predicate(true) { trueEvidence = true }
            if item.record.value == .predicate(false) { falseEvidence = true }
        }
        guard eligibleCount > 0 else {
            for issue in unverifiedIssues { reasons.append(.unverifiedEvidence(nil, goal.metric, issue)) }
            if matchingCount == 0 || allMissing {
                reasons.append(.missingMetricEvidence(-1, goal.metric))
            } else if sawAdmitted, let lastAdmittedLevel {
                reasons.append(.unacceptableEvidence(nil, goal.metric, lastAdmittedLevel))
            }
            return
        }
        if trueEvidence && falseEvidence {
            reasons.append(.evidenceConflict(nil, goal.metric))
        } else if falseEvidence {
            reasons.append(.targetViolated(nil, goal.metric))
        } else if !trueEvidence {
            reasons.append(.missingMetricEvidence(-1, goal.metric))
        }
    }

    private static func isEligible(_ item: ReviewedEvidence, accepted: Set<EvidenceLevel>) -> Bool {
        guard case .admitted(let level, let assumption, _) = item.result,
              accepted.contains(level) else { return false }
        return assumption?.state != .unverified
    }
}

private struct ReviewedEvidence {
    let record: EvidenceRecord
    let result: EvidenceVerificationResult
}

private struct ReviewedEvidenceBucket {
    private var first: ReviewedEvidence?
    private var second: ReviewedEvidence?
    private var additional: [ReviewedEvidence] = []

    var isEmpty: Bool { first == nil }

    mutating func append(_ item: ReviewedEvidence) {
        if first == nil { first = item }
        else if second == nil { second = item }
        else { additional.append(item) }
    }

    func forEach(_ body: (ReviewedEvidence) -> Void) {
        if let first { body(first) }
        if let second { body(second) }
        additional.forEach(body)
    }

    func allSatisfy(_ predicate: (ReviewedEvidence) -> Bool) -> Bool {
        if let first, !predicate(first) { return false }
        if let second, !predicate(second) { return false }
        return additional.allSatisfy(predicate)
    }

    func contains(where predicate: (ReviewedEvidence) -> Bool) -> Bool {
        if let first, predicate(first) { return true }
        if let second, predicate(second) { return true }
        return additional.contains(where: predicate)
    }
}

private struct EvidenceVerificationCacheKey: Hashable {
    let metric: MetricKey
    let level: EvidenceLevel
    let value: EvidenceValue
    let providerID: UInt32
    let providerRevision: UInt64
    let methodID: UInt32
    let assumptionSetID: UInt32
    let derivation: EvidenceDerivation?

    init(_ record: EvidenceRecord) {
        metric = record.metric; level = record.level; value = record.value
        providerID = record.providerID; providerRevision = record.providerRevision
        methodID = record.methodID; assumptionSetID = record.assumptionSetID
        derivation = record.derivation
    }
}

public enum BudgetDimension: UInt8, CaseIterable, Hashable, Sendable {
    case evaluatorCalls, refinementUnits, depth, outputElements, memoryBytes, wallNanoseconds
}
public enum BudgetEnforcement: UInt8, Sendable { case strictReservation, cooperativeCheckpoint, unmeasurable }

public struct BudgetRule: Equatable, Sendable {
    public let dimension: BudgetDimension
    public let maximum: UInt64?
    public let enforcement: BudgetEnforcement

    public init(dimension: BudgetDimension, maximum: UInt64?, enforcement: BudgetEnforcement) throws {
        guard (enforcement == .unmeasurable) == (maximum == nil) else { throw ContractError.invalidBudgetRule }
        self.dimension = dimension; self.maximum = maximum; self.enforcement = enforcement
    }
}

public struct ResourceBudgetLedger: Sendable {
    private let rules: [BudgetDimension: BudgetRule]
    private var consumed: [BudgetDimension: UInt64] = [:]

    public init(rules: [BudgetRule]) throws {
        guard Set(rules.map(\.dimension)).count == rules.count else { throw ContractError.duplicateBudgetRule }
        self.rules = Dictionary(uniqueKeysWithValues: rules.map { ($0.dimension, $0) })
    }

    /// Reserve before indivisible work. Strict rules reject work that would exceed the cap;
    /// cooperative rules permit the current unit while below the cap and may overshoot by one unit.
    public mutating func reserve(_ dimension: BudgetDimension, amount: UInt64 = 1) -> Bool {
        guard let rule = rules[dimension] else { return false }
        let current = consumed[dimension, default: 0]
        switch rule.enforcement {
        case .strictReservation:
            guard let maximum = rule.maximum, amount <= maximum, current <= maximum - amount else { return false }
            consumed[dimension] = current + amount
            return true
        case .cooperativeCheckpoint:
            guard let maximum = rule.maximum, current < maximum else { return false }
            let (next, overflow) = current.addingReportingOverflow(amount)
            consumed[dimension] = overflow ? .max : next
            return true
        case .unmeasurable:
            return true
        }
    }

    /// Record an observation after an operation, e.g. elapsed wall time or measured memory.
    public mutating func observe(_ dimension: BudgetDimension, amount: UInt64) {
        guard let rule = rules[dimension], rule.enforcement != .unmeasurable else { return }
        let (next, overflow) = consumed[dimension, default: 0].addingReportingOverflow(amount)
        consumed[dimension] = overflow ? .max : next
    }

    /// Depth is a high-water mark, not cumulative work. Strict mode rejects a node deeper than
    /// its cap; cooperative mode records an indivisible expansion that can cross the cap once.
    public mutating func observeDepth(_ depth: UInt64) -> Bool {
        guard let rule = rules[.depth] else { return false }
        let previous = consumed[.depth, default: 0]
        switch rule.enforcement {
        case .strictReservation:
            guard let maximum = rule.maximum, depth <= maximum else { return false }
        case .cooperativeCheckpoint:
            guard let maximum = rule.maximum, previous <= maximum else { return false }
        case .unmeasurable:
            return true
        }
        consumed[.depth] = max(previous, depth)
        return true
    }

    public func used(_ dimension: BudgetDimension) -> UInt64 { consumed[dimension, default: 0] }
    public func exceeded(_ dimension: BudgetDimension) -> Bool {
        guard let rule = rules[dimension], let maximum = rule.maximum else { return false }
        return used(dimension) > maximum
    }
}

public enum ExecutionOutcome: Equatable, Sendable {
    case completed
    case partial
    case budgetExceeded(BudgetDimension)
    case budgetExceededUnknownDimension
    case cancelled
    case unsupported
    case failed
}

public struct PlaneResultMapping: Sendable {
    public let sourceResult: Sampling.CurveSamplingResult
    public let ledger: CurveCoverageLedger
    public let outcome: ExecutionOutcome
    public let aggregateMidpointDiagnostic: EvidenceRecord?
    public let evaluationCount: Int
    public let refinementCount: Int
    public let losslessForCoverage: Bool
}

private struct ParameterEdge: Hashable {
    let lower: Double
    let upper: Double
}

public enum ExistingResultAdapter {
    /// Maps only explicit emitted segment edges and observed point statuses. The source result has
    /// no interval ledger, so all gaps remain unknown and the global midpoint maximum stays unscoped.
    public static func mapPlane(_ result: Sampling.CurveSamplingResult) throws -> PlaneResultMapping {
        let points = result.segments.flatMap(\.samples).compactMap(\.parameter)
            + result.diagnostics.compactMap(\.parameterValue)
            + [result.basis.request.domain.lowerBound, result.basis.request.domain.upperBound]
        let cuts = Array(Set(points.filter(\.isFinite))).sorted()
        guard cuts.count >= 2 else { throw ContractError.invalidPartition }
        var ledger = try CurveCoverageLedger(partition: CurvePartition(parameterCuts: cuts))
        let edgePairs = result.segments.flatMap { segment in
            zip(segment.samples, segment.samples.dropFirst()).compactMap { pair -> (Double, Double)? in
                let (lhs, rhs) = pair
                guard let a = lhs.parameter, let b = rhs.parameter else { return nil }
                return (min(a, b), max(a, b))
            }
        }
        let edgeSet = Set(edgePairs.map { ParameterEdge(lower: $0.0, upper: $0.1) })
        let sampledParameters = Set(result.segments.flatMap(\.samples).compactMap(\.parameter))
        let diagnosticsByParameter = Dictionary(grouping: result.diagnostics.compactMap { diagnostic in
            diagnostic.parameterValue.map { ($0, diagnostic.kind) }
        }, by: \.0)
        for atom in 0..<ledger.partition.atomCount {
            let stratum = try ledger.partition.parameter.atom(at: atom)
            let state: CoverageState
            switch stratum {
            case .point(let value):
                if sampledParameters.contains(value) {
                    state = .covered
                } else if let diagnostic = diagnosticsByParameter[value]?.first?.1 {
                    switch diagnostic {
                    case .undefined:
                        state = .knownUndefined
                        try ledger.assign(atom, state: state, evidence: [EvidenceRecord(atom: atom,
                            metric: .functionDefinedness, level: .finiteDiagnostic, value: .predicate(false),
                            providerID: 1, providerRevision: result.provenance.evaluatorRevision, methodID: 2)])
                        continue
                    case .conditionNotSatisfied:
                        state = .excluded
                        try ledger.assign(atom, state: state, evidence: [EvidenceRecord(atom: atom,
                            metric: .domainClassification, level: .finiteDiagnostic, value: .predicate(false),
                            providerID: 1, providerRevision: result.provenance.evaluatorRevision, methodID: 3)])
                        continue
                    default: state = .unknown(.unresolvedCondition)
                    }
                } else {
                    state = .unknown(.unsupportedAnalysis)
                }
            case .openInterval(let lower, let upper):
                state = edgeSet.contains(ParameterEdge(lower: lower, upper: upper))
                    ? .covered : .unknown(.unsupportedAnalysis)
            }
            try ledger.assign(atom, state: state)
        }
        let outcome: ExecutionOutcome
        switch result.status {
        case .completed: outcome = .completed
        case .partial: outcome = .partial
        case .budgetExceeded(.maximumEvaluations): outcome = .budgetExceeded(.evaluatorCalls)
        case .budgetExceeded(.maximumSubdivisions): outcome = .budgetExceeded(.refinementUnits)
        case .cancelled: outcome = .cancelled
        case .unsupported: outcome = .unsupported
        case .evaluationFailure: outcome = .failed
        }
        let diagnostic: EvidenceRecord?
        if let deviation = result.maximumObservedMidpointDeviation {
            let metric: MetricKey
            if let viewport = result.basis.request.viewport {
                metric = MetricKey(kind: .screenPixels, unit: .pixel, contextID: viewportContextID(viewport))
            } else { metric = .worldPosition }
            diagnostic = try EvidenceRecord(atom: nil, metric: metric,
                level: .finiteDiagnostic, value: .observation(deviation), providerID: 1,
                providerRevision: result.provenance.evaluatorRevision, methodID: 1)
        } else { diagnostic = nil }
        return PlaneResultMapping(sourceResult: result, ledger: ledger, outcome: outcome, aggregateMidpointDiagnostic: diagnostic,
            evaluationCount: result.evaluationCount, refinementCount: result.refinementCount, losslessForCoverage: false)
    }
}

private func viewportContextID(_ viewport: Sampling.SamplingViewport) -> UInt64 {
    var hash: UInt64 = 14_695_981_039_346_656_037
    let values = [viewport.xRange.lowerBound, viewport.xRange.upperBound,
                  viewport.yRange.lowerBound, viewport.yRange.upperBound,
                  viewport.pixelWidth, viewport.pixelHeight]
    for value in values {
        hash ^= value.bitPattern
        hash &*= 1_099_511_628_211
    }
    return hash == 0 ? 1 : hash
}
