import DocumentModel
import Foundation
import FunctionDefinitions
import MathSemantics
import Notebook
import PlaneFeature
import Sampling

enum PlaneNotebookFunctionFileStoreError: Error, Equatable, Sendable {
    case unsupportedDefinition
    case invalidResourceReference
    case resourceNotFound
    case staleDefinitionRevision
    case publicationFailed
    case archiveTooLarge
}

enum PlaneNotebookFunctionResourceLoad: Sendable {
    case found(PlaneNotebookResolvedFunction)
    case missing
    case unknown
    case failed(NotebookModuleDiagnostic)
}

/// App-hosted immutable versions for Plane-owned scalar definitions referenced by Notebook.
/// The Notebook stores only the Document/Entity identity and exact resource version.
actor PlaneNotebookFunctionFileStore {
    static let providerID = "plane.function-definition"
    static let maximumArchiveBytes = 4 * 1_024 * 1_024

    private let rootURL: URL
    private let fileManager: FileManager

    init(rootURL: URL, fileManager: FileManager = .default) {
        self.rootURL = rootURL
        self.fileManager = fileManager
    }

    func create(
        documentID: DocumentID,
        entityID: EntityID,
        input: PlaneFunctionDownstreamInput
    ) throws -> NotebookResourceReference {
        let archive = try PlaneNotebookFunctionArchive(documentID: documentID, entityID: entityID, input: input)
        return try publish(archive, documentID: documentID, entityID: entityID)
    }

    func publish(
        _ input: PlaneFunctionDownstreamInput,
        updating resource: NotebookResourceReference
    ) throws -> NotebookResourceReference {
        let identity = try Self.identity(from: resource)
        guard fileManager.fileExists(atPath: versionURL(identity, resource: resource).path) else {
            throw PlaneNotebookFunctionFileStoreError.resourceNotFound
        }
        let archive = try PlaneNotebookFunctionArchive(documentID: identity.documentID, entityID: identity.entityID, input: input)
        let current = try loadArchive(for: resource)
        guard input.functionIdentity.rawValue == current.functionIdentity else {
            throw PlaneNotebookFunctionFileStoreError.unsupportedDefinition
        }
        guard input.sourceRevision.rawValue > current.sourceRevision else {
            throw PlaneNotebookFunctionFileStoreError.staleDefinitionRevision
        }
        return try publish(archive, documentID: identity.documentID, entityID: identity.entityID)
    }

    func discardUnreferencedVersion(_ resource: NotebookResourceReference) throws {
        let identity = try Self.identity(from: resource)
        let url = versionURL(identity, resource: resource)
        guard fileManager.fileExists(atPath: url.path) else {
            throw PlaneNotebookFunctionFileStoreError.resourceNotFound
        }
        try fileManager.removeItem(at: url)
    }

    func resolve(
        _ resource: NotebookResourceReference,
        for entityID: EntityID
    ) async -> PlaneNotebookFunctionResourceLoad {
        guard !Task.isCancelled else {
            return .failed(Self.diagnostic("plane_function_load_cancelled", "Plane function restore was cancelled."))
        }
        let identity: ResourceIdentity
        do { identity = try Self.identity(from: resource) }
        catch { return .unknown }
        guard identity.entityID == entityID else { return .unknown }
        let url = versionURL(identity, resource: resource)
        guard fileManager.fileExists(atPath: url.path) else { return .missing }
        do {
            let archive = try loadArchive(at: url)
            guard archive.documentID == identity.documentID.rawValue,
                  archive.entityID == identity.entityID.rawValue else { return .unknown }
            let input = try archive.makeInput()
            guard !Task.isCancelled else {
                return .failed(Self.diagnostic("plane_function_load_cancelled", "Plane function restore was cancelled."))
            }
            return .found(PlaneNotebookResolvedFunction(entityID: entityID, input: input))
        } catch {
            return .failed(Self.diagnostic("plane_function_archive_invalid", "The saved Plane function definition could not be restored."))
        }
    }

    func resolutionSet(for instance: NotebookModuleInstance) async -> NotebookModuleReferenceResolutionSet {
        var resourceResults: [NotebookResourceReference: PlaneNotebookFunctionResourceLoad] = [:]
        var resourceResolutions: [NotebookResolvedResourceReference] = []
        for resource in instance.resources {
            let result: PlaneNotebookFunctionResourceLoad
            if let identity = try? Self.identity(from: resource) {
                result = await resolve(resource, for: identity.entityID)
            } else {
                result = .unknown
            }
            resourceResults[resource] = result
            let resolution: NotebookResourceResolution
            switch result {
            case .found: resolution = .resolved
            case .missing: resolution = .missing
            case .unknown, .failed: resolution = .unknown
            }
            resourceResolutions.append(NotebookResolvedResourceReference(reference: resource, resolution: resolution))
        }

        let objectResolutions = instance.objectReferences.map { reference in
            let matchingResource = instance.resources.first { Self.matches($0, entityID: reference.entityID) }
            guard reference.role == "function-definition", let matchingResource,
                  let result = resourceResults[matchingResource] else {
                return NotebookResolvedObjectReference(reference: reference, resolution: .missing)
            }
            switch result {
            case .found, .missing, .failed:
                return NotebookResolvedObjectReference(reference: reference, resolution: .resolved(actualRole: reference.role))
            case .unknown:
                return NotebookResolvedObjectReference(reference: reference, resolution: .unknown)
            }
        }
        return NotebookModuleReferenceResolutionSet(objects: objectResolutions, resources: resourceResolutions)
    }

    func load(
        _ resource: NotebookResourceReference,
        for entityID: EntityID
    ) async -> PlaneNotebookFunctionResourceLoad {
        await resolve(resource, for: entityID)
    }

    static func matches(_ resource: NotebookResourceReference, entityID: EntityID) -> Bool {
        guard let identity = try? identity(from: resource) else { return false }
        return identity.entityID == entityID
    }

    private func publish(
        _ archive: PlaneNotebookFunctionArchive,
        documentID: DocumentID,
        entityID: EntityID
    ) throws -> NotebookResourceReference {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(archive)
        guard data.count <= Self.maximumArchiveBytes else { throw PlaneNotebookFunctionFileStoreError.archiveTooLarge }
        let identity = ResourceIdentity(documentID: documentID, entityID: entityID)
        let directory = entityDirectory(identity)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let version = UUID()
        let destination = directory.appendingPathComponent("\(version.uuidString.lowercased()).json")
        let temporary = directory.appendingPathComponent(".\(version.uuidString.lowercased()).tmp")
        defer { try? fileManager.removeItem(at: temporary) }
        try data.write(to: temporary, options: .atomic)
        do { try fileManager.moveItem(at: temporary, to: destination) }
        catch { throw PlaneNotebookFunctionFileStoreError.publicationFailed }
        return try NotebookResourceReference(
            provider: Self.providerID,
            key: Self.key(documentID: documentID, entityID: entityID),
            version: version.uuidString.lowercased()
        )
    }

    private func loadArchive(for resource: NotebookResourceReference) throws -> PlaneNotebookFunctionArchive {
        let identity = try Self.identity(from: resource)
        return try loadArchive(at: versionURL(identity, resource: resource))
    }

    private func loadArchive(at url: URL) throws -> PlaneNotebookFunctionArchive {
        let attributes = try fileManager.attributesOfItem(atPath: url.path)
        if let size = attributes[.size] as? NSNumber,
           size.uint64Value > UInt64(Self.maximumArchiveBytes) {
            throw PlaneNotebookFunctionFileStoreError.archiveTooLarge
        }
        let data = try Data(contentsOf: url, options: [.mappedIfSafe])
        return try JSONDecoder().decode(PlaneNotebookFunctionArchive.self, from: data)
    }

    private func entityDirectory(_ identity: ResourceIdentity) -> URL {
        rootURL
            .appendingPathComponent(identity.documentID.rawValue.uuidString.lowercased(), isDirectory: true)
            .appendingPathComponent(identity.entityID.rawValue.uuidString.lowercased(), isDirectory: true)
    }

    private func versionURL(_ identity: ResourceIdentity, resource: NotebookResourceReference) -> URL {
        entityDirectory(identity).appendingPathComponent("\(resource.version ?? "").json")
    }

    private static func key(documentID: DocumentID, entityID: EntityID) -> String {
        "\(documentID.rawValue.uuidString.lowercased())_\(entityID.rawValue.uuidString.lowercased())"
    }

    private static func identity(from resource: NotebookResourceReference) throws -> ResourceIdentity {
        guard resource.provider == providerID,
              let version = resource.version,
              UUID(uuidString: version)?.uuidString.lowercased() == version.lowercased() else {
            throw PlaneNotebookFunctionFileStoreError.invalidResourceReference
        }
        let parts = resource.key.split(separator: "_", omittingEmptySubsequences: false)
        guard parts.count == 2,
              let documentUUID = UUID(uuidString: String(parts[0])),
              let entityUUID = UUID(uuidString: String(parts[1])),
              key(documentID: DocumentID(rawValue: documentUUID), entityID: EntityID(rawValue: entityUUID)) == resource.key.lowercased() else {
            throw PlaneNotebookFunctionFileStoreError.invalidResourceReference
        }
        return ResourceIdentity(documentID: DocumentID(rawValue: documentUUID), entityID: EntityID(rawValue: entityUUID))
    }

    private static func diagnostic(_ code: String, _ message: String) -> NotebookModuleDiagnostic {
        NotebookModuleDiagnostic(code: code, message: message)
    }

    private struct ResourceIdentity {
        let documentID: DocumentID
        let entityID: EntityID
    }
}

nonisolated private struct PlaneNotebookFunctionArchive: Codable {
    let schemaVersion: Int
    let documentID: UUID
    let entityID: UUID
    let functionIdentity: UUID
    let sourceRevision: UInt64
    let parameterName: String
    let definition: CurveDefinition
    let domainCondition: DomainCondition?

    init(documentID: DocumentID, entityID: EntityID, input: PlaneFunctionDownstreamInput) throws {
        self.schemaVersion = 1
        self.documentID = documentID.rawValue
        self.entityID = entityID.rawValue
        self.functionIdentity = input.functionIdentity.rawValue
        self.sourceRevision = input.sourceRevision.rawValue
        self.parameterName = input.parameter.name
        self.definition = try CurveDefinition(input.definition, parameter: input.parameter)
        self.domainCondition = try input.domainCondition.map { try DomainCondition($0, parameter: input.parameter) }
    }

    func makeInput() throws -> PlaneFunctionDownstreamInput {
        guard schemaVersion == 1, !parameterName.isEmpty else {
            throw PlaneNotebookFunctionFileStoreError.unsupportedDefinition
        }
        let scope = SymbolScope()
        let (parameterScope, _) = try scope.addingDeclaration(named: parameterName)
        guard case .unique(let parameter) = parameterScope.lookup(named: parameterName) else {
            throw PlaneNotebookFunctionFileStoreError.unsupportedDefinition
        }
        return PlaneFunctionDownstreamInput(
            functionIdentity: FunctionDefinitionIdentity(rawValue: functionIdentity),
            definition: try definition.makeDefinition(parameter: parameter),
            parameter: parameter,
            domainCondition: try domainCondition?.makeCondition(parameter: parameter),
            sourceRevision: DocumentRevision(rawValue: sourceRevision)
        )
    }
}

nonisolated private enum CurveDefinition: Codable {
    case explicit(Expression)
    case parametric(x: Expression, y: Expression)
    case polar(Expression)

    init(_ value: CurveSamplingDefinition, parameter: Symbol) throws {
        switch value {
        case .explicit(let expression):
            self = .explicit(try Expression(expression, parameter: parameter))
        case .parametric(let x, let y):
            self = .parametric(
                x: try Expression(x, parameter: parameter),
                y: try Expression(y, parameter: parameter)
            )
        case .polar(let radius):
            self = .polar(try Expression(radius, parameter: parameter))
        case .implicit:
            // The v1 archive format only persists single-parameter explicit, parametric, and polar curves.
            throw PlaneNotebookFunctionFileStoreError.unsupportedDefinition
        }
    }

    func makeDefinition(parameter: Symbol) throws -> CurveSamplingDefinition {
        switch self {
        case .explicit(let expression):
            return .explicit(try expression.makeExpr(parameter: parameter))
        case .parametric(let x, let y):
            return .parametric(
                x: try x.makeExpr(parameter: parameter),
                y: try y.makeExpr(parameter: parameter)
            )
        case .polar(let radius):
            return .polar(radius: try radius.makeExpr(parameter: parameter))
        }
    }
}

nonisolated private indirect enum Expression: Codable {
    case number(Int64, Int64)
    case pi
    case parameter
    case positive(Expression)
    case negate(Expression)
    case squareRoot(Expression)
    case add(Expression, Expression)
    case subtract(Expression, Expression)
    case multiply(Expression, Expression)
    case divide(Expression, Expression)
    case power(Expression, Expression)
    case sine(Expression)
    case cosine(Expression)

    init(_ value: Expr, parameter: Symbol) throws {
        switch value {
        case .number(let value): self = .number(value.numerator, value.denominator)
        case .pi: self = .pi
        case .symbol(let symbol):
            guard symbol == parameter else { throw PlaneNotebookFunctionFileStoreError.unsupportedDefinition }
            self = .parameter
        case .unary(.positive, let value): self = .positive(try Expression(value, parameter: parameter))
        case .unary(.negate, let value): self = .negate(try Expression(value, parameter: parameter))
        case .unary(.squareRoot, let value): self = .squareRoot(try Expression(value, parameter: parameter))
        case .binary(.add, let lhs, let rhs): self = .add(try Expression(lhs, parameter: parameter), try Expression(rhs, parameter: parameter))
        case .binary(.subtract, let lhs, let rhs): self = .subtract(try Expression(lhs, parameter: parameter), try Expression(rhs, parameter: parameter))
        case .binary(.multiply, let lhs, let rhs): self = .multiply(try Expression(lhs, parameter: parameter), try Expression(rhs, parameter: parameter))
        case .binary(.divide, let lhs, let rhs): self = .divide(try Expression(lhs, parameter: parameter), try Expression(rhs, parameter: parameter))
        case .binary(.power, let lhs, let rhs): self = .power(try Expression(lhs, parameter: parameter), try Expression(rhs, parameter: parameter))
        case .sine(let value): self = .sine(try Expression(value, parameter: parameter))
        case .cosine(let value): self = .cosine(try Expression(value, parameter: parameter))
        case .tangent, .hyperbolicSine, .hyperbolicCosine, .hyperbolicTangent, .arctangent,
             .exponential, .naturalLogarithm, .absoluteValue, .logarithm, .floor, .ceiling,
             .sign, .minimum, .maximum:
            // The v1 wire format only supports the original expression subset.
            throw PlaneNotebookFunctionFileStoreError.unsupportedDefinition
        }
    }

    func makeExpr(parameter: Symbol) throws -> Expr {
        switch self {
        case .number(let numerator, let denominator): return .number(try ExactNumber(numerator: numerator, denominator: denominator))
        case .pi: return .pi
        case .parameter: return .symbol(parameter)
        case .positive(let value): return .unary(.positive, try value.makeExpr(parameter: parameter))
        case .negate(let value): return .unary(.negate, try value.makeExpr(parameter: parameter))
        case .squareRoot(let value): return .unary(.squareRoot, try value.makeExpr(parameter: parameter))
        case .add(let lhs, let rhs): return .binary(.add, try lhs.makeExpr(parameter: parameter), try rhs.makeExpr(parameter: parameter))
        case .subtract(let lhs, let rhs): return .binary(.subtract, try lhs.makeExpr(parameter: parameter), try rhs.makeExpr(parameter: parameter))
        case .multiply(let lhs, let rhs): return .binary(.multiply, try lhs.makeExpr(parameter: parameter), try rhs.makeExpr(parameter: parameter))
        case .divide(let lhs, let rhs): return .binary(.divide, try lhs.makeExpr(parameter: parameter), try rhs.makeExpr(parameter: parameter))
        case .power(let lhs, let rhs): return .binary(.power, try lhs.makeExpr(parameter: parameter), try rhs.makeExpr(parameter: parameter))
        case .sine(let value): return .sine(try value.makeExpr(parameter: parameter))
        case .cosine(let value): return .cosine(try value.makeExpr(parameter: parameter))
        }
    }
}

nonisolated private indirect enum DomainCondition: Codable {
    case comparison(String, Expression, Expression)
    case allOf([DomainCondition])
    case isDefined(Expression)

    init(_ value: Condition, parameter: Symbol) throws {
        switch value {
        case .comparison(let relation, let lhs, let rhs):
            self = .comparison(Self.tag(relation), try Expression(lhs, parameter: parameter), try Expression(rhs, parameter: parameter))
        case .allOf(let values): self = .allOf(try values.map { try DomainCondition($0, parameter: parameter) })
        case .isDefined(let expression): self = .isDefined(try Expression(expression, parameter: parameter))
        }
    }

    func makeCondition(parameter: Symbol) throws -> Condition {
        switch self {
        case .comparison(let tag, let lhs, let rhs):
            let relation: ComparisonRelation
            switch tag {
            case "equal": relation = .equal
            case "notEqual": relation = .notEqual
            case "lessThan": relation = .lessThan
            case "lessThanOrEqual": relation = .lessThanOrEqual
            case "greaterThan": relation = .greaterThan
            case "greaterThanOrEqual": relation = .greaterThanOrEqual
            default: throw PlaneNotebookFunctionFileStoreError.unsupportedDefinition
            }
            return .comparison(relation, try lhs.makeExpr(parameter: parameter), try rhs.makeExpr(parameter: parameter))
        case .allOf(let values): return .allOf(try values.map { try $0.makeCondition(parameter: parameter) })
        case .isDefined(let expression): return .isDefined(try expression.makeExpr(parameter: parameter))
        }
    }

    private static func tag(_ relation: ComparisonRelation) -> String {
        switch relation {
        case .equal: "equal"
        case .notEqual: "notEqual"
        case .lessThan: "lessThan"
        case .lessThanOrEqual: "lessThanOrEqual"
        case .greaterThan: "greaterThan"
        case .greaterThanOrEqual: "greaterThanOrEqual"
        }
    }
}
