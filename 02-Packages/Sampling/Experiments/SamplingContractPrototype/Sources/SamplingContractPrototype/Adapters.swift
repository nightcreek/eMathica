import Sampling
import SpaceSurfacePrototype

public struct SurfaceQuadtreeCoverageMapping: Sendable {
    public let ledger: SurfaceComplexCoverageLedger
    public let outcome: ExecutionOutcome
    public let sourceResult: SpaceSurfacePrototype.AdaptiveQuadtreeResult
    public let sourceCellCount: Int
    public let losslessForCoverage: Bool
}

public struct SurfaceNVBComplexCoverageMapping: Sendable {
    public let ledger: SurfaceComplexCoverageLedger
    public let outcome: ExecutionOutcome
    public let sourceResult: SpaceSurfacePrototype.NVBResult
    public let sourceTriangleCount: Int
    public let losslessForCoverage: Bool
}

private struct GridCellKey: Hashable {
    let column: Int
    let row: Int
}

public struct SurfaceResultMapping: Sendable {
    public enum Fidelity: UInt8, Sendable { case rectangularCells, triangularCellsUnsupported }
    public let ledger: SurfaceCoverageLedger
    public let outcome: ExecutionOutcome
    public let fidelity: Fidelity
    public let localMeshEvidence: EvidenceRecord
    public let sourceCellCount: Int
    public let evaluationCount: Int
    public let analysisCount: Int
    public let losslessForCoverage: Bool
    public let sourceGridResult: SpaceSurfacePrototype.Result?
    public let sourceNVBResult: SpaceSurfacePrototype.NVBResult?
}

public extension ExistingResultAdapter {
    /// Normalizes the Space rectangular-grid records onto a disjoint product stratification.
    /// Shared boundary strata are assigned to the lower-index neighboring cell, except the
    /// domain's minimum boundary which belongs to cell zero. This is a representation convention,
    /// not a claim that adjacent cells have identical geometry or mathematical limits.
    static func mapSpaceGrid(
        _ result: SpaceSurfacePrototype.Result,
        domain: SpaceSurfacePrototype.Rectangle2D,
        subdivisionsU: Int,
        subdivisionsV: Int,
        budgetDimension: BudgetDimension? = nil
    ) throws -> SurfaceResultMapping {
        let cellCount = subdivisionsU.multipliedReportingOverflow(by: subdivisionsV)
        guard subdivisionsU > 0, subdivisionsV > 0, !cellCount.overflow,
              result.cells.count == cellCount.partialValue else { throw ContractError.invalidPartition }
        let uCuts = gridCuts(domain.u, subdivisions: subdivisionsU)
        let vCuts = gridCuts(domain.v, subdivisions: subdivisionsV)
        let partition = try SurfacePartition(uCuts: uCuts, vCuts: vCuts)
        var ledger = try SurfaceCoverageLedger(partition: partition)
        var cells: [GridCellKey: SpaceSurfacePrototype.CellState] = [:]
        cells.reserveCapacity(cellCount.partialValue)
        for cell in result.cells {
            guard (0..<subdivisionsU).contains(cell.column), (0..<subdivisionsV).contains(cell.row) else {
                throw ContractError.invalidPartition
            }
            let inserted = cells.updateValue(cell.state, forKey: GridCellKey(column: cell.column, row: cell.row)) == nil
            guard inserted else { throw ContractError.invalidPartition }
        }
        guard cells.count == cellCount.partialValue else { throw ContractError.invalidPartition }

        func owningCell(for axisAtom: Int, count: Int) -> Int {
            if axisAtom.isMultiple(of: 2) {
                let pointIndex = axisAtom / 2
                return pointIndex == 0 ? 0 : min(count - 1, pointIndex - 1)
            }
            return axisAtom / 2
        }

        func incidentCells(for axisAtom: Int, count: Int) -> [Int] {
            if !axisAtom.isMultiple(of: 2) { return [axisAtom / 2] }
            let pointIndex = axisAtom / 2
            if pointIndex == 0 { return [0] }
            if pointIndex == count { return [count - 1] }
            return [pointIndex - 1, pointIndex]
        }

        var boundaryFaithful = true
        for atom in 0..<partition.atomCount {
            let indices = try partition.indices(for: atom)
            let column = owningCell(for: indices.u, count: subdivisionsU)
            let row = owningCell(for: indices.v, count: subdivisionsV)
            guard let cellState = cells[GridCellKey(column: column, row: row)] else { throw ContractError.invalidPartition }
            let incidentStates = incidentCells(for: indices.v, count: subdivisionsV).flatMap { candidateRow in
                incidentCells(for: indices.u, count: subdivisionsU).compactMap { candidateColumn in
                    cells[GridCellKey(column: candidateColumn, row: candidateRow)]
                }
            }
            if let first = incidentStates.first, !incidentStates.dropFirst().allSatisfy({ $0 == first }) {
                boundaryFaithful = false
            }
            let state: CoverageState
            var evidence: [EvidenceRecord] = []
            switch cellState {
            case .included(let bound):
                state = .covered
                evidence.append(try EvidenceRecord(atom: atom, metric: .spacePosition,
                    level: .conditionalMathematicalBound, value: .upperBound(bound),
                    providerID: 2, providerRevision: 1, methodID: 1, assumptionSetID: 1))
                evidence.append(try EvidenceRecord(atom: atom, metric: .normalRadians,
                    level: .missing, value: .unavailable, providerID: 0, methodID: 0))
            case .excluded:
                state = .excluded
                evidence.append(try EvidenceRecord(atom: atom, metric: .domainClassification,
                    level: .conditionalMathematicalBound, value: .predicate(false),
                    providerID: 2, providerRevision: 1, methodID: 2, assumptionSetID: 2))
            case .unresolved:
                state = .unknown(.unsupportedAnalysis)
            case .unexecuted:
                state = .unexecuted(result.status == .cancelled ? .cancellation : .budget)
            }
            try ledger.assign(atom, state: state, evidence: evidence)
        }
        let localMeshEvidence = try EvidenceRecord(atom: nil, metric: .localMeshValidity,
            level: .finiteDiagnostic, value: .predicate(result.meshValidation.isLocallyConsistent),
            providerID: 2, providerRevision: 1, methodID: 3)
        try ledger.addDomainEvidence(localMeshEvidence)
        try ledger.addDomainEvidence(EvidenceRecord(atom: nil, metric: .globalEmbeddingValidity,
            level: .missing, value: .unavailable, providerID: 0, methodID: 0))
        let outcome: ExecutionOutcome
        switch result.status {
        case .completed: outcome = .completed
        case .budgetExceeded: outcome = budgetDimension.map(ExecutionOutcome.budgetExceeded) ?? .budgetExceededUnknownDimension
        case .cancelled: outcome = .cancelled
        case .invalidRequest: outcome = .failed
        }
        return SurfaceResultMapping(ledger: ledger, outcome: outcome, fidelity: .rectangularCells,
            localMeshEvidence: localMeshEvidence, sourceCellCount: result.cells.count,
            evaluationCount: result.evaluationCount, analysisCount: result.hessianBoundCount,
            losslessForCoverage: boundaryFaithful, sourceGridResult: result, sourceNVBResult: nil)
    }

    /// Maps actual adaptive-quadtree leaf squares to a mixed-dimensional complex.
    /// Dyadic grid coordinates make topology predicates exact and T-junction points split
    /// coarse edge atoms without duplicating the shared stratum.
    static func mapSpaceQuadtree(
        _ result: SpaceSurfacePrototype.AdaptiveQuadtreeResult,
        domain: SpaceSurfacePrototype.Rectangle2D,
        maximumDepth: Int
    ) throws -> SurfaceQuadtreeCoverageMapping {
        guard (0...20).contains(maximumDepth), !result.cells.isEmpty else {
            throw ContractError.invalidPartition
        }
        let gridScale = Int64(1 << maximumDepth)
        func parameter(_ coordinate: Int64, range: ClosedRange<Double>) -> Double {
            range.lowerBound + (range.upperBound - range.lowerBound) * Double(coordinate) / Double(gridScale)
        }
        var inputs: [SurfaceComplexFaceInput] = []
        var leafKeys = Set<QuadtreeLeafKey>()
        inputs.reserveCapacity(result.cells.count)
        let orderedCells = result.cells.sorted {
            if $0.depth != $1.depth { return $0.depth < $1.depth }
            if $0.cell.column != $1.cell.column { return $0.cell.column < $1.cell.column }
            return $0.cell.row < $1.cell.row
        }
        for record in orderedCells {
            guard (0...maximumDepth).contains(record.depth) else { throw ContractError.invalidPartition }
            let width = Int64(1 << (maximumDepth - record.depth))
            let x0 = Int64(record.cell.column), y0 = Int64(record.cell.row)
            let x1 = x0 + width, y1 = y0 + width
            guard x0 >= 0, y0 >= 0, x1 <= gridScale, y1 <= gridScale,
                  x0 % width == 0, y0 % width == 0,
                  record.cell.u.lowerBound == parameter(x0, range: domain.u),
                  record.cell.u.upperBound == parameter(x1, range: domain.u),
                  record.cell.v.lowerBound == parameter(y0, range: domain.v),
                  record.cell.v.upperBound == parameter(y1, range: domain.v) else {
                throw ContractError.invalidPartition
            }
            let leafKey = QuadtreeLeafKey(depth: record.depth, column: Int(x0), row: Int(y0))
            guard leafKeys.insert(leafKey).inserted else { throw ContractError.invalidPartition }
            for ancestorDepth in 0..<record.depth {
                let ancestorWidth = 1 << (maximumDepth - ancestorDepth)
                let ancestor = QuadtreeLeafKey(depth: ancestorDepth,
                    column: (Int(x0) / ancestorWidth) * ancestorWidth,
                    row: (Int(y0) / ancestorWidth) * ancestorWidth)
                guard !leafKeys.contains(ancestor) else { throw ContractError.invalidPartition }
            }
            let (state, bound) = mapCellState(record.state, outcomeStatus: result.status)
            inputs.append(SurfaceComplexFaceInput(vertices: [
                SurfaceGridPoint(x: x0, y: y0), SurfaceGridPoint(x: x1, y: y0),
                SurfaceGridPoint(x: x1, y: y1), SurfaceGridPoint(x: x0, y: y1),
            ], state: state, errorBound: bound))
        }
        let complex = try SurfaceCellComplex(faceInputs: inputs, gridScale: gridScale,
            domainWidth: domain.u.upperBound - domain.u.lowerBound,
            domainHeight: domain.v.upperBound - domain.v.lowerBound,
            splitAxisAlignedEdgesAtVertices: true)
        let ledger = try makeComplexLedger(complex: complex, inputs: inputs, providerID: 5,
            providerRevision: UInt64(maximumDepth), localMeshValid: result.meshValidation.isLocallyConsistent)
        return SurfaceQuadtreeCoverageMapping(ledger: ledger, outcome: mapOutcome(result.status),
            sourceResult: result, sourceCellCount: result.cells.count, losslessForCoverage: true)
    }

    /// Maps NVB's actual triangular leaves. Parameter vertices are accepted only when they
    /// round-trip exactly to the sampler's dyadic grid; a hanging non-axis edge fails closed.
    static func mapSpaceNVBComplex(
        _ result: SpaceSurfacePrototype.NVBResult,
        domain: SpaceSurfacePrototype.Rectangle2D,
        maximumDepth: Int
    ) throws -> SurfaceNVBComplexCoverageMapping {
        guard (1...20).contains(maximumDepth), !result.cells.isEmpty else {
            throw ContractError.invalidPartition
        }
        let gridScale = Int64(1 << maximumDepth)
        func quantize(_ value: Double, in range: ClosedRange<Double>) throws -> Int64 {
            let t = ((value - range.lowerBound) / (range.upperBound - range.lowerBound)) * Double(gridScale)
            let rounded = t.rounded()
            guard t.isFinite, rounded >= 0, rounded <= Double(gridScale) else { throw ContractError.invalidCoordinate }
            let integer = Int64(rounded)
            let reconstructed = range.lowerBound
                + (range.upperBound - range.lowerBound) * Double(integer) / Double(gridScale)
            guard reconstructed == value else { throw ContractError.invalidCoordinate }
            return integer
        }
        var inputs: [SurfaceComplexFaceInput] = []
        inputs.reserveCapacity(result.cells.count)
        for cell in result.cells {
            guard (0...maximumDepth).contains(cell.depth) else { throw ContractError.invalidPartition }
            let points = try cell.parameterVertices.map { point in
                SurfaceGridPoint(x: try quantize(point.u, in: domain.u),
                    y: try quantize(point.v, in: domain.v))
            }
            let (state, bound) = mapCellState(cell.state, outcomeStatus: result.status)
            inputs.append(SurfaceComplexFaceInput(vertices: points, state: state, errorBound: bound))
        }
        let complex = try SurfaceCellComplex(faceInputs: inputs, gridScale: gridScale,
            domainWidth: domain.u.upperBound - domain.u.lowerBound,
            domainHeight: domain.v.upperBound - domain.v.lowerBound,
            splitAxisAlignedEdgesAtVertices: true)
        let ledger = try makeComplexLedger(complex: complex, inputs: inputs, providerID: 6,
            providerRevision: UInt64(maximumDepth), localMeshValid: result.meshValidation.isLocallyConsistent)
        return SurfaceNVBComplexCoverageMapping(ledger: ledger, outcome: mapOutcome(result.status),
            sourceResult: result, sourceTriangleCount: result.cells.count,
            losslessForCoverage: complex.validation.parameterDomainCoverageCertified)
    }

    /// NVB's triangular coverage cannot be faithfully projected onto this rectangular atom grid.
    /// Preserve that limitation as unknown rather than pretending its triangle cells are rectangles.
    static func mapSpaceTrianglesAsUnsupported(
        _ result: SpaceSurfacePrototype.NVBResult,
        domain: SpaceSurfacePrototype.Rectangle2D,
        uCuts: [Double],
        vCuts: [Double]
    ) throws -> SurfaceResultMapping {
        guard uCuts.first == domain.u.lowerBound, uCuts.last == domain.u.upperBound,
              vCuts.first == domain.v.lowerBound, vCuts.last == domain.v.upperBound else {
            throw ContractError.invalidPartition
        }
        let partition = try SurfacePartition(uCuts: uCuts, vCuts: vCuts)
        var ledger = try SurfaceCoverageLedger(partition: partition)
        for atom in 0..<partition.atomCount {
            try ledger.assign(atom, state: .unknown(.regionShapeNotRepresentable))
        }
        let mesh = try EvidenceRecord(atom: nil, metric: .localMeshValidity,
            level: .finiteDiagnostic, value: .predicate(result.meshValidation.isLocallyConsistent),
            providerID: 3, providerRevision: 1, methodID: 3)
        try ledger.addDomainEvidence(mesh)
        let outcome: ExecutionOutcome
        switch result.status {
        case .completed: outcome = .completed
        case .budgetExceeded: outcome = .budgetExceededUnknownDimension
        case .cancelled: outcome = .cancelled
        case .invalidRequest: outcome = .failed
        }
        _ = domain // Domain remains part of the adapter input/provenance; triangle tessellation is not rectangularized.
        return SurfaceResultMapping(ledger: ledger, outcome: outcome, fidelity: .triangularCellsUnsupported,
            localMeshEvidence: mesh, sourceCellCount: result.cells.count,
            evaluationCount: result.evaluationCount, analysisCount: result.hessianBoundCount,
            losslessForCoverage: false, sourceGridResult: nil, sourceNVBResult: result)
    }
}

private struct QuadtreeLeafKey: Hashable {
    let depth: Int
    let column: Int
    let row: Int
}

private func gridCuts(_ range: ClosedRange<Double>, subdivisions: Int) -> [Double] {
    let step = (range.upperBound - range.lowerBound) / Double(subdivisions)
    return (0...subdivisions).map { index in
        index == subdivisions ? range.upperBound : range.lowerBound + Double(index) * step
    }
}

private func mapCellState(_ state: SpaceSurfacePrototype.CellState,
                          outcomeStatus: SpaceSurfacePrototype.ExecutionStatus) -> (CoverageState, Double?) {
    switch state {
    case .included(let bound): return (.covered, bound)
    case .excluded: return (.excluded, nil)
    case .unresolved(let reason):
        if reason.localizedCaseInsensitiveContains("budget") { return (.unknown(.budget), nil) }
        if reason.localizedCaseInsensitiveContains("depth") { return (.unknown(.subdivisionDepth), nil) }
        return (.unknown(.unsupportedAnalysis), nil)
    case .unexecuted:
        return (.unexecuted(outcomeStatus == .cancelled ? .cancellation : .budget), nil)
    }
}

private func mapOutcome(_ status: SpaceSurfacePrototype.ExecutionStatus) -> ExecutionOutcome {
    switch status {
    case .completed: .completed
    case .budgetExceeded: .budgetExceededUnknownDimension
    case .cancelled: .cancelled
    case .invalidRequest: .failed
    }
}

private func makeComplexLedger(complex: SurfaceCellComplex, inputs: [SurfaceComplexFaceInput],
                               providerID: UInt32, providerRevision: UInt64,
                               localMeshValid: Bool) throws -> SurfaceComplexCoverageLedger {
    guard inputs.count == complex.faces.count else { throw ContractError.invalidPartition }
    var ledger = try SurfaceComplexCoverageLedger(complex: complex)
    let faceStates = inputs.map(\.state)
    let faceBounds = inputs.map(\.errorBound)
    for faceIndex in complex.faces.indices {
        try assignComplexAtom(faceIndex, incidentFaces: [faceIndex], faceStates: faceStates,
            faceBounds: faceBounds, to: &ledger, providerID: providerID,
            providerRevision: providerRevision)
    }
    let edgeStart = complex.faces.count
    for edgeIndex in complex.edges.indices {
        try assignComplexAtom(edgeStart + edgeIndex,
            incidentFaces: complex.edges[edgeIndex].incidentFaces,
            faceStates: faceStates, faceBounds: faceBounds, to: &ledger,
            providerID: providerID, providerRevision: providerRevision)
    }
    let vertexStart = edgeStart + complex.edges.count
    var incidentFacesByVertex = Array(repeating: Set<Int>(), count: complex.vertices.count)
    for edge in complex.edges {
        for face in edge.incidentFaces {
            incidentFacesByVertex[edge.endpoints.0].insert(face)
            incidentFacesByVertex[edge.endpoints.1].insert(face)
        }
    }
    for vertexIndex in complex.vertices.indices {
        try assignComplexAtom(vertexStart + vertexIndex,
            incidentFaces: incidentFacesByVertex[vertexIndex].sorted(),
            faceStates: faceStates, faceBounds: faceBounds, to: &ledger,
            providerID: providerID, providerRevision: providerRevision)
    }
    try ledger.addDomainEvidence(EvidenceRecord(atom: nil, metric: .localMeshValidity,
        level: .finiteDiagnostic, value: .predicate(localMeshValid), providerID: providerID,
        providerRevision: providerRevision, methodID: 3))
    try ledger.addDomainEvidence(EvidenceRecord(atom: nil, metric: .globalEmbeddingValidity,
        level: .missing, value: .unavailable, providerID: 0, methodID: 0))
    return ledger
}

private func assignComplexAtom(_ atom: Int, incidentFaces: [Int],
                               faceStates: [CoverageState], faceBounds: [Double?],
                               to ledger: inout SurfaceComplexCoverageLedger,
                               providerID: UInt32, providerRevision: UInt64) throws {
    guard incidentFaces.first != nil,
          incidentFaces.allSatisfy({ faceStates.indices.contains($0) }) else {
        try ledger.assign(atom, state: .unknown(.invalidPartition))
        return
    }
    let states = incidentFaces.map { faceStates[$0] }
    guard states.allSatisfy({ $0 == states[0] }) else {
        try ledger.assign(atom, state: .unknown(.boundaryClassificationConflict))
        return
    }
    switch states[0] {
    case .covered:
        let bound = incidentFaces.compactMap { faceBounds[$0] }.max()
        guard let bound else {
            try ledger.assign(atom, state: .unknown(.unsupportedAnalysis))
            return
        }
        try ledger.assign(atom, state: .covered, evidence: [EvidenceRecord(atom: atom,
            metric: .spacePosition, level: .conditionalMathematicalBound,
            value: .upperBound(bound), providerID: providerID,
            providerRevision: providerRevision, methodID: 1, assumptionSetID: 1),
            EvidenceRecord(atom: atom, metric: .normalRadians, level: .missing,
                value: .unavailable, providerID: 0, methodID: 0)])
    case .excluded:
        try ledger.assign(atom, state: .excluded, evidence: [EvidenceRecord(atom: atom,
            metric: .domainClassification, level: .conditionalMathematicalBound,
            value: .predicate(false), providerID: providerID,
            providerRevision: providerRevision, methodID: 2, assumptionSetID: 2)])
    case .knownUndefined:
        try ledger.assign(atom, state: .unknown(.unresolvedCondition))
    case .unknown(let reason): try ledger.assign(atom, state: .unknown(reason))
    case .unexecuted(let reason): try ledger.assign(atom, state: .unexecuted(reason))
    }
}
