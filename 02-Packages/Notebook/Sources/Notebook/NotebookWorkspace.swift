import DocumentModel
import Foundation
import Formula

public struct NotebookID: Hashable, Codable, Sendable {
    public let rawValue: UUID
    public init(rawValue: UUID = UUID()) { self.rawValue = rawValue }
}

public struct NotebookPageID: Hashable, Codable, Sendable {
    public let rawValue: UUID
    public init(rawValue: UUID = UUID()) { self.rawValue = rawValue }
}

public struct NotebookModuleInstanceID: Hashable, Codable, Sendable {
    public let rawValue: UUID
    public init(rawValue: UUID = UUID()) { self.rawValue = rawValue }
}

public struct NotebookDependencyID: Hashable, Codable, Sendable {
    public let rawValue: UUID
    public init(rawValue: UUID = UUID()) { self.rawValue = rawValue }
}

public struct NotebookModuleTypeID: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: String

    public init(rawValue: String) { self.rawValue = rawValue }
}

public struct NotebookModuleConfiguration: Hashable, Codable, Sendable {
    public static let maximumPayloadBytes = 1_048_576

    public let schemaVersion: Int
    public let jsonPayload: Data

    public init(schemaVersion: Int, jsonPayload: Data) throws {
        guard schemaVersion > 0, jsonPayload.count <= Self.maximumPayloadBytes,
              (try? JSONSerialization.jsonObject(with: jsonPayload, options: [.fragmentsAllowed])) != nil else {
            throw NotebookWorkspaceError.invalidModuleConfiguration
        }
        self.schemaVersion = schemaVersion
        self.jsonPayload = jsonPayload
    }

    public static let empty = NotebookModuleConfiguration(uncheckedSchemaVersion: 1, jsonPayload: Data("{}".utf8))

    private init(uncheckedSchemaVersion schemaVersion: Int, jsonPayload: Data) {
        self.schemaVersion = schemaVersion
        self.jsonPayload = jsonPayload
    }

    fileprivate func validate() throws {
        guard schemaVersion > 0, jsonPayload.count <= Self.maximumPayloadBytes,
              (try? JSONSerialization.jsonObject(with: jsonPayload, options: [.fragmentsAllowed])) != nil else {
            throw NotebookWorkspaceError.invalidModuleConfiguration
        }
    }

    private enum CodingKeys: String, CodingKey { case schemaVersion, jsonPayload }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                schemaVersion: values.decode(Int.self, forKey: .schemaVersion),
                jsonPayload: values.decode(Data.self, forKey: .jsonPayload)
            )
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .jsonPayload, in: values, debugDescription: "Invalid Notebook module configuration."
            )
        }
    }
}

public struct NotebookLayoutMetadata: Hashable, Codable, Sendable {
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double
    public let zIndex: Int

    public init(x: Double, y: Double, width: Double, height: Double, zIndex: Int = 0) throws {
        guard x.isFinite, y.isFinite, width.isFinite, height.isFinite, width > 0, height > 0 else {
            throw NotebookWorkspaceError.invalidLayoutMetadata
        }
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.zIndex = zIndex
    }

    fileprivate func validate() throws {
        guard x.isFinite, y.isFinite, width.isFinite, height.isFinite, width > 0, height > 0 else {
            throw NotebookWorkspaceError.invalidLayoutMetadata
        }
    }

    private enum CodingKeys: String, CodingKey { case x, y, width, height, zIndex }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(x: values.decode(Double.self, forKey: .x),
                          y: values.decode(Double.self, forKey: .y),
                          width: values.decode(Double.self, forKey: .width),
                          height: values.decode(Double.self, forKey: .height),
                          zIndex: values.decode(Int.self, forKey: .zIndex))
        } catch {
            throw DecodingError.dataCorruptedError(forKey: .width, in: values,
                debugDescription: "Notebook layout dimensions and origins must be finite with positive dimensions.")
        }
    }
}

public struct NotebookObjectReference: Hashable, Codable, Sendable {
    public let entityID: EntityID
    public let role: String

    public init(entityID: EntityID, role: String) throws {
        guard !role.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw NotebookWorkspaceError.invalidReferenceRole
        }
        self.entityID = entityID
        self.role = role
    }

    fileprivate func validate() throws {
        guard !role.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw NotebookWorkspaceError.invalidReferenceRole
        }
    }

    private enum CodingKeys: String, CodingKey { case entityID, role }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(entityID: values.decode(EntityID.self, forKey: .entityID),
                          role: values.decode(String.self, forKey: .role))
        } catch {
            throw DecodingError.dataCorruptedError(forKey: .role, in: values,
                debugDescription: "Notebook object references require a nonempty role.")
        }
    }
}

/// Stable key into an owning module's resource service; it is not a file path or URL.
public struct NotebookResourceReference: Hashable, Codable, Sendable {
    public let provider: String
    public let key: String
    public let version: String?

    public init(provider: String, key: String, version: String? = nil) throws {
        guard !provider.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              Self.isStableIdentityPart(key),
              version.map(Self.isStableIdentityPart) ?? true else {
            throw NotebookWorkspaceError.invalidResourceReference
        }
        self.provider = provider
        self.key = key
        self.version = version
    }

    fileprivate func validate() throws {
        guard !provider.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              Self.isStableIdentityPart(key),
              version.map(Self.isStableIdentityPart) ?? true else {
            throw NotebookWorkspaceError.invalidResourceReference
        }
    }

    private static func isStableIdentityPart(_ value: String) -> Bool {
        guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              value != ".", value != "..",
              !value.hasPrefix("/"), !value.hasPrefix("\\"), !value.hasPrefix("~/"),
              URLComponents(string: value)?.scheme == nil else {
            return false
        }
        return true
    }

    private enum CodingKeys: String, CodingKey { case provider, key, version }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(provider: values.decode(String.self, forKey: .provider),
                          key: values.decode(String.self, forKey: .key),
                          version: values.decodeIfPresent(String.self, forKey: .version))
        } catch {
            throw DecodingError.dataCorruptedError(forKey: .key, in: values,
                debugDescription: "Notebook resource references require a provider and stable key/version values, not URLs or absolute paths.")
        }
    }
}

public struct NotebookModuleInstance: Hashable, Codable, Sendable {
    public let id: NotebookModuleInstanceID
    public let moduleType: NotebookModuleTypeID
    public let moduleVersion: String
    public let configuration: NotebookModuleConfiguration
    public let displayConfiguration: NotebookModuleConfiguration
    public let objectReferences: [NotebookObjectReference]
    public let resources: [NotebookResourceReference]
    public let layout: NotebookLayoutMetadata?

    public init(
        id: NotebookModuleInstanceID = NotebookModuleInstanceID(),
        moduleType: NotebookModuleTypeID,
        moduleVersion: String,
        configuration: NotebookModuleConfiguration = .empty,
        displayConfiguration: NotebookModuleConfiguration = .empty,
        objectReferences: [NotebookObjectReference] = [],
        resources: [NotebookResourceReference] = [],
        layout: NotebookLayoutMetadata? = nil
    ) throws {
        self.id = id
        self.moduleType = moduleType
        self.moduleVersion = moduleVersion
        self.configuration = configuration
        self.displayConfiguration = displayConfiguration
        self.objectReferences = objectReferences
        self.resources = resources
        self.layout = layout
        try validate()
    }

    fileprivate func validate() throws {
        guard !moduleType.rawValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !moduleVersion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw NotebookWorkspaceError.invalidModuleIdentity
        }
        try configuration.validate()
        try displayConfiguration.validate()
        try layout?.validate()
        for reference in objectReferences { try reference.validate() }
        for resource in resources { try resource.validate() }
        guard Set(objectReferences).count == objectReferences.count,
              Set(resources).count == resources.count else {
            throw NotebookWorkspaceError.duplicateModuleReference(id)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case id, moduleType, moduleVersion, configuration, displayConfiguration, objectReferences, resources, layout
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                id: values.decode(NotebookModuleInstanceID.self, forKey: .id),
                moduleType: values.decode(NotebookModuleTypeID.self, forKey: .moduleType),
                moduleVersion: values.decode(String.self, forKey: .moduleVersion),
                configuration: values.decode(NotebookModuleConfiguration.self, forKey: .configuration),
                displayConfiguration: values.decode(NotebookModuleConfiguration.self, forKey: .displayConfiguration),
                objectReferences: values.decode([NotebookObjectReference].self, forKey: .objectReferences),
                resources: values.decode([NotebookResourceReference].self, forKey: .resources),
                layout: values.decodeIfPresent(NotebookLayoutMetadata.self, forKey: .layout)
            )
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .moduleType, in: values, debugDescription: "Invalid Notebook module instance."
            )
        }
    }
}

public struct NotebookPage: Hashable, Codable, Sendable {
    public let id: NotebookPageID
    public let title: String
    public let moduleInstanceIDs: [NotebookModuleInstanceID]
    public let layout: NotebookModuleConfiguration
    public let canvas: NotebookCanvas

    public init(
        id: NotebookPageID = NotebookPageID(),
        title: String,
        moduleInstanceIDs: [NotebookModuleInstanceID] = [],
        layout: NotebookModuleConfiguration = .empty,
        canvas: NotebookCanvas = try! NotebookCanvas()
    ) throws {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw NotebookWorkspaceError.emptyPageTitle(id)
        }
        guard Set(moduleInstanceIDs).count == moduleInstanceIDs.count else {
            throw NotebookWorkspaceError.duplicatePageModule(id)
        }
        try layout.validate()
        self.id = id
        self.title = title
        self.moduleInstanceIDs = moduleInstanceIDs
        self.layout = layout
        self.canvas = canvas
    }

    fileprivate func replacingModules(_ moduleInstanceIDs: [NotebookModuleInstanceID]) throws -> Self {
        try Self(id: id, title: title, moduleInstanceIDs: moduleInstanceIDs, layout: layout, canvas: canvas)
    }

    public func insertingCanvasObject(_ object: NotebookCanvasObject, at index: Int? = nil) throws -> Self {
        try Self(id: id, title: title, moduleInstanceIDs: moduleInstanceIDs, layout: layout,
                 canvas: canvas.inserting(object, at: index))
    }

    public func replacingCanvasObject(_ object: NotebookCanvasObject) throws -> Self {
        try Self(id: id, title: title, moduleInstanceIDs: moduleInstanceIDs, layout: layout,
                 canvas: canvas.replacing(object))
    }

    public func replacingCanvasTable(objectID: UUID, with table: NotebookTableContent) throws -> Self {
        guard let object = canvas.object(id: objectID) else { throw NotebookCanvasError.objectNotFound(objectID) }
        return try replacingCanvasObject(object.replacingTable(table))
    }

    public func replacingCanvasMindMap(objectID: UUID, with mindMap: NotebookMindMapContent) throws -> Self {
        guard let object = canvas.object(id: objectID) else { throw NotebookCanvasError.objectNotFound(objectID) }
        return try replacingCanvasObject(object.replacingMindMap(mindMap))
    }

    /// Applies a Formula-owned edit result to a canvas Formula after checking its captured basis.
    /// The returned caret/mapping comes from Formula and the canvas object's identity/spatial state is preserved.
    public func replacingCanvasFormula(objectID: UUID, expectedBasis: FormulaBasis,
                                       with editResult: FormulaEditResult) throws -> NotebookCanvasFormulaUpdate {
        guard let object = canvas.object(id: objectID) else { throw NotebookCanvasError.objectNotFound(objectID) }
        guard case .formula(let currentFormula) = object.content else {
            throw NotebookCanvasError.invalidFormulaContent
        }
        try Self.validateCanvasFormulaEdit(editResult, current: currentFormula, expectedBasis: expectedBasis)
        return NotebookCanvasFormulaUpdate(
            page: try replacingCanvasObject(object.replacingFormula(editResult.formula)),
            editResult: editResult
        )
    }

    /// Edits one structured Formula paragraph without rebuilding the surrounding text.
    /// Paragraph indices locate the target; its Formula basis rejects stale or redirected callbacks.
    public func replacingCanvasTextFormula(objectID: UUID, paragraphIndex: Int, expectedBasis: FormulaBasis,
                                           with editResult: FormulaEditResult) throws -> NotebookCanvasFormulaUpdate {
        guard let object = canvas.object(id: objectID) else { throw NotebookCanvasError.objectNotFound(objectID) }
        guard case .text(let text) = object.content else { throw NotebookCanvasError.invalidTextContent }
        guard text.paragraphs.indices.contains(paragraphIndex) else { throw NotebookCanvasError.textIndexOutOfBounds }
        guard let formula = text.paragraphs[paragraphIndex].formula else {
            throw NotebookCanvasError.invalidFormulaContent
        }
        try Self.validateCanvasFormulaEdit(editResult, current: formula, expectedBasis: expectedBasis)
        let updatedText = try text.replacingParagraph(at: paragraphIndex, with: .init(formula: editResult.formula))
        return NotebookCanvasFormulaUpdate(
            page: try replacingCanvasObject(object.replacingText(updatedText)),
            editResult: editResult
        )
    }

    private static func validateCanvasFormulaEdit(_ editResult: FormulaEditResult, current: Formula,
                                                  expectedBasis: FormulaBasis) throws {
        guard current.basis == expectedBasis,
              editResult.mapping.sourceBasis == expectedBasis else {
            throw NotebookCanvasError.staleFormulaBasis
        }
        guard editResult.mapping.targetBasis == editResult.formula.basis,
              editResult.caret.basis == editResult.formula.basis,
              (try? editResult.formula.position(at: editResult.caret.address)) == editResult.caret else {
            throw NotebookCanvasError.invalidFormulaEditResult
        }
    }

    public func removingCanvasObject(id objectID: UUID) throws -> Self {
        try Self(id: id, title: title, moduleInstanceIDs: moduleInstanceIDs, layout: layout,
                 canvas: canvas.removing(id: objectID))
    }

    public func movingCanvasObject(id objectID: UUID, to index: Int) throws -> Self {
        try Self(id: id, title: title, moduleInstanceIDs: moduleInstanceIDs, layout: layout,
                 canvas: canvas.moving(id: objectID, to: index))
    }

    public func settingCanvasObjectZIndex(id objectID: UUID, to zIndex: Int) throws -> Self {
        try Self(id: id, title: title, moduleInstanceIDs: moduleInstanceIDs, layout: layout,
                 canvas: canvas.settingZIndex(for: objectID, to: zIndex))
    }

    public func transformingCanvasObjects(ids: Set<UUID>, around anchor: NotebookCanvasPoint,
                                          scale: Double = 1, rotationRadians: Double = 0,
                                          translation: NotebookCanvasPoint) throws -> Self {
        try Self(id: id, title: title, moduleInstanceIDs: moduleInstanceIDs, layout: layout,
                 canvas: canvas.transforming(ids: ids, around: anchor, scale: scale,
                    rotationRadians: rotationRadians, translation: translation))
    }

    public func transformingCanvasGroup(_ groupID: UUID, around anchor: NotebookCanvasPoint,
                                        scale: Double = 1, rotationRadians: Double = 0,
                                        translation: NotebookCanvasPoint) throws -> Self {
        try Self(id: id, title: title, moduleInstanceIDs: moduleInstanceIDs, layout: layout,
                 canvas: canvas.transforming(groupID: groupID, around: anchor, scale: scale,
                    rotationRadians: rotationRadians, translation: translation))
    }

    public func removingCanvasGroup(_ groupID: UUID) throws -> Self {
        try Self(id: id, title: title, moduleInstanceIDs: moduleInstanceIDs, layout: layout,
                 canvas: canvas.removing(groupID: groupID))
    }

    public func replacingStroke(objectID: UUID, with stroke: NotebookStyledStroke) throws -> Self {
        try editingHandwriting(objectID: objectID) { try $0.replacingStroke(stroke) }
    }

    public func appendingStroke(objectID: UUID, stroke: NotebookStyledStroke) throws -> Self {
        try editingHandwriting(objectID: objectID) { try $0.appendingStroke(stroke) }
    }

    public func movingStroke(objectID: UUID, strokeID: UUID, by delta: NotebookCanvasPoint) throws -> Self {
        try editingHandwriting(objectID: objectID) { try $0.movingStroke(id: strokeID, by: delta) }
    }

    public func transformingStroke(objectID: UUID, strokeID: UUID, around pivot: NotebookCanvasPoint,
                                   scale: Double = 1, rotationRadians: Double = 0,
                                   translation: NotebookCanvasPoint) throws -> Self {
        try editingHandwriting(objectID: objectID) {
            try $0.transformingStroke(id: strokeID, around: pivot, scale: scale,
                                      rotationRadians: rotationRadians, translation: translation)
        }
    }

    public func transformingStrokes(objectID: UUID, strokeIDs: Set<UUID>, around pivot: NotebookCanvasPoint,
                                    scale: Double = 1, rotationRadians: Double = 0,
                                    translation: NotebookCanvasPoint) throws -> Self {
        try editingHandwriting(objectID: objectID) {
            try $0.transformingStrokes(ids: strokeIDs, around: pivot, scale: scale,
                                       rotationRadians: rotationRadians, translation: translation)
        }
    }

    public func transformingStrokeGroup(objectID: UUID, groupID: UUID, around pivot: NotebookCanvasPoint,
                                        scale: Double = 1, rotationRadians: Double = 0,
                                        translation: NotebookCanvasPoint) throws -> Self {
        try editingHandwriting(objectID: objectID) {
            try $0.transformingGroup(groupID, around: pivot, scale: scale,
                                     rotationRadians: rotationRadians, translation: translation)
        }
    }

    public func removingStrokeGroup(objectID: UUID, groupID: UUID) throws -> Self {
        try editingHandwriting(objectID: objectID) { try $0.removingGroup(groupID) }
    }

    public func copyingStroke(objectID: UUID, strokeID: UUID, as newID: UUID = UUID()) throws -> Self {
        try editingHandwriting(objectID: objectID) { try $0.copyingStroke(id: strokeID, as: newID) }
    }

    public func removingStroke(objectID: UUID, strokeID: UUID) throws -> Self {
        try editingHandwriting(objectID: objectID) { try $0.removingStroke(id: strokeID) }
    }

    public func settingStrokeGroup(objectID: UUID, strokeIDs: Set<UUID>, to groupID: UUID?) throws -> Self {
        try editingHandwriting(objectID: objectID) { try $0.settingGroup(groupID, forStrokeIDs: strokeIDs) }
    }

    private func editingHandwriting(objectID: UUID,
                                    _ edit: (NotebookHandwritingContent) throws -> NotebookHandwritingContent) throws -> Self {
        guard let object = canvas.object(id: objectID) else { throw NotebookCanvasError.objectNotFound(objectID) }
        guard case .handwriting(let ink) = object.content else { throw NotebookCanvasError.invalidStroke }
        return try replacingCanvasObject(object.replacingHandwriting(edit(ink)))
    }

    public func replacingCanvasObjects(_ replacements: [NotebookCanvasObject]) throws -> Self {
        guard Set(replacements.map(\.id)).count == replacements.count else { throw NotebookCanvasError.duplicateIdentity }
        var candidate = canvas
        for object in replacements { candidate = try candidate.replacing(object) }
        return try Self(id: id, title: title, moduleInstanceIDs: moduleInstanceIDs, layout: layout, canvas: candidate)
    }

    public func copyingCanvasObject(id objectID: UUID, as newID: UUID = UUID(), at index: Int? = nil) throws -> Self {
        guard let source = canvas.object(id: objectID) else { throw NotebookCanvasError.objectNotFound(objectID) }
        var moduleMap: [NotebookModuleInstanceID: NotebookModuleInstanceID] = [:]
        if case .embeddedCalculator(let instanceID) = source.content { moduleMap[instanceID] = instanceID }
        let copy = NotebookCanvasObject(id: newID, transform: source.transform, zIndex: source.zIndex,
                                        groupID: nil, content: try source.copiedContent(moduleInstanceIDMap: moduleMap))
        return try insertingCanvasObject(copy, at: index)
    }

    /// Copies a selected set as one candidate. Source page order is retained, object and
    /// group identities are remapped together, and domain/resource references remain shared.
    public func copyingCanvasObjects(ids: Set<UUID>, withIDs newIDs: [UUID: UUID],
                                     at index: Int? = nil) throws -> Self {
        guard !ids.isEmpty, Set(newIDs.keys) == ids,
              Set(newIDs.values).count == newIDs.count,
              newIDs.values.allSatisfy({ canvas.object(id: $0) == nil }),
              ids.allSatisfy({ canvas.object(id: $0) != nil }) else {
            throw NotebookCanvasError.invalidCanvasObjectCopyMapping
        }
        let insertionIndex = index ?? canvas.objects.count
        guard (0...canvas.objects.count).contains(insertionIndex) else {
            throw NotebookCanvasError.invalidObjectOrder
        }

        let selectedSources = canvas.objects.filter { ids.contains($0.id) }
        var groupMap: [UUID: UUID] = [:]
        var moduleMap: [NotebookModuleInstanceID: NotebookModuleInstanceID] = [:]
        for source in selectedSources {
            if case .embeddedCalculator(let instanceID) = source.content { moduleMap[instanceID] = instanceID }
        }
        let copies = try selectedSources.map { source -> NotebookCanvasObject in
            let copiedGroupID = source.groupID.map { sourceGroupID -> UUID in
                if let mapped = groupMap[sourceGroupID] { return mapped }
                let mapped = UUID()
                groupMap[sourceGroupID] = mapped
                return mapped
            }
            return NotebookCanvasObject(id: newIDs[source.id]!, transform: source.transform,
                zIndex: source.zIndex, groupID: copiedGroupID,
                content: try source.copiedContent(moduleInstanceIDMap: moduleMap))
        }
        var objects = canvas.objects
        objects.insert(contentsOf: copies, at: insertionIndex)
        let nextCanvas = try NotebookCanvas(objects: objects, background: canvas.background)
        return try Self(id: id, title: title, moduleInstanceIDs: moduleInstanceIDs,
                        layout: layout, canvas: nextCanvas)
    }

    /// Copies the selected objects and applies one selection transform to the copies as a single
    /// immutable page candidate. The source objects and their transforms remain unchanged.
    public func copyingAndTransformingCanvasObjects(
        ids: Set<UUID>,
        withIDs newIDs: [UUID: UUID],
        around anchor: NotebookCanvasPoint,
        scale: Double = 1,
        rotationRadians: Double = 0,
        translation: NotebookCanvasPoint,
        at index: Int? = nil
    ) throws -> Self {
        let copied = try copyingCanvasObjects(ids: ids, withIDs: newIDs, at: index)
        return try copied.transformingCanvasObjects(
            ids: Set(newIDs.values), around: anchor, scale: scale,
            rotationRadians: rotationRadians, translation: translation
        )
    }

    /// Copies every canvas object in a group as one candidate while keeping the copied group distinct.
    public func copyingCanvasGroup(
        _ groupID: UUID,
        withIDs newIDs: [UUID: UUID],
        at index: Int? = nil
    ) throws -> Self {
        let memberIDs = Set(canvas.objectIDs(inGroup: groupID))
        guard !memberIDs.isEmpty else { throw NotebookCanvasError.invalidObjectOrder }
        return try copyingCanvasObjects(ids: memberIDs, withIDs: newIDs, at: index)
    }

    public func groupingCanvasObjects(_ objectIDs: Set<UUID>, as groupID: UUID = UUID()) throws -> Self {
        guard !objectIDs.isEmpty, objectIDs.allSatisfy({ canvas.object(id: $0) != nil }) else {
            throw NotebookCanvasError.invalidObjectOrder
        }
        let updated = canvas.objects.map { object -> NotebookCanvasObject in
            guard objectIDs.contains(object.id) else { return object }
            return NotebookCanvasObject(id: object.id, transform: object.transform, zIndex: object.zIndex,
                                        groupID: groupID, content: object.content)
        }
        return try Self(id: id, title: title, moduleInstanceIDs: moduleInstanceIDs, layout: layout,
                        canvas: NotebookCanvas(objects: updated, background: canvas.background))
    }

    public func settingBackground(_ background: NotebookPageBackground) throws -> Self {
        try Self(id: id, title: title, moduleInstanceIDs: moduleInstanceIDs, layout: layout,
                 canvas: canvas.settingBackground(background))
    }

    public func erasingStroke(objectID: UUID, strokeID: UUID, from pointRange: Range<Int>) throws -> Self {
        try Self(id: id, title: title, moduleInstanceIDs: moduleInstanceIDs, layout: layout,
                 canvas: canvas.erasingStroke(objectID: objectID, strokeID: strokeID, from: pointRange))
    }

    /// Erases a circular region in stroke-local coordinates. The returned immutable page is
    /// suitable as one Document edit, so undo restores the original stroke and its identity.
    public func erasingStroke(objectID: UUID, strokeID: UUID,
                              centeredAt center: NotebookCanvasPoint, radius: Double) throws -> Self {
        try Self(id: id, title: title, moduleInstanceIDs: moduleInstanceIDs, layout: layout,
                 canvas: canvas.erasingStroke(objectID: objectID, strokeID: strokeID,
                                              centeredAt: center, radius: radius))
    }

    fileprivate func validate() throws {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw NotebookWorkspaceError.emptyPageTitle(id)
        }
        guard Set(moduleInstanceIDs).count == moduleInstanceIDs.count else {
            throw NotebookWorkspaceError.duplicatePageModule(id)
        }
        try layout.validate()
    }

    private enum CodingKeys: String, CodingKey { case id, title, moduleInstanceIDs, layout, canvas }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                id: values.decode(NotebookPageID.self, forKey: .id),
                title: values.decode(String.self, forKey: .title),
                moduleInstanceIDs: values.decode([NotebookModuleInstanceID].self, forKey: .moduleInstanceIDs),
                layout: values.decode(NotebookModuleConfiguration.self, forKey: .layout),
                canvas: values.decodeIfPresent(NotebookCanvas.self, forKey: .canvas) ?? (try NotebookCanvas())
            )
        } catch {
            throw DecodingError.dataCorruptedError(forKey: .title, in: values, debugDescription: "Invalid Notebook page.")
        }
    }
}

/// Canvas page candidate plus Formula's caret and position mapping for the host editor.
public struct NotebookCanvasFormulaUpdate: Sendable {
    public let page: NotebookPage
    public let editResult: FormulaEditResult

    fileprivate init(page: NotebookPage, editResult: FormulaEditResult) {
        self.page = page
        self.editResult = editResult
    }
}

public enum NotebookDataSource: Hashable, Codable, Sendable {
    case moduleInstance(NotebookModuleInstanceID)
    case documentObject(NotebookObjectReference)
    case resource(NotebookResourceReference)
}

public enum NotebookDependencyUpdatePolicy: Hashable, Codable, Sendable {
    case followSource
    /// Pins the source revision identifier; it does not itself persist or capture source bytes.
    case pinSourceRevision(sourceRevision: String)
}

public enum NotebookPageRemovalPolicy: String, Hashable, Codable, Sendable {
    case rejectIfReferenced
    case removeIncidentDependencies
}

public struct NotebookDataDependency: Hashable, Codable, Sendable {
    public let id: NotebookDependencyID
    public let source: NotebookDataSource
    public let consumerInstanceID: NotebookModuleInstanceID
    public let role: String
    public let updatePolicy: NotebookDependencyUpdatePolicy

    public init(
        id: NotebookDependencyID = NotebookDependencyID(),
        source: NotebookDataSource,
        consumerInstanceID: NotebookModuleInstanceID,
        role: String,
        updatePolicy: NotebookDependencyUpdatePolicy = .followSource
    ) throws {
        guard !role.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw NotebookWorkspaceError.invalidDependencyRole
        }
        if case .pinSourceRevision(let revision) = updatePolicy,
           revision.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw NotebookWorkspaceError.invalidSnapshotRevision
        }
        self.id = id
        self.source = source
        self.consumerInstanceID = consumerInstanceID
        self.role = role
        self.updatePolicy = updatePolicy
    }

    fileprivate func validate() throws {
        guard !role.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw NotebookWorkspaceError.invalidDependencyRole
        }
        if case .pinSourceRevision(let revision) = updatePolicy,
           revision.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw NotebookWorkspaceError.invalidSnapshotRevision
        }
        switch source {
        case .moduleInstance:
            break
        case .documentObject(let reference):
            try reference.validate()
        case .resource(let resource):
            try resource.validate()
        }
    }

    private enum CodingKeys: String, CodingKey { case id, source, consumerInstanceID, role, updatePolicy }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(id: values.decode(NotebookDependencyID.self, forKey: .id),
                          source: values.decode(NotebookDataSource.self, forKey: .source),
                          consumerInstanceID: values.decode(NotebookModuleInstanceID.self, forKey: .consumerInstanceID),
                          role: values.decode(String.self, forKey: .role),
                          updatePolicy: values.decode(NotebookDependencyUpdatePolicy.self, forKey: .updatePolicy))
        } catch {
            throw DecodingError.dataCorruptedError(forKey: .role, in: values,
                debugDescription: "Notebook data dependencies require a nonempty role and valid update policy.")
        }
    }
}

public enum NotebookDependencyRemovalPolicy: Equatable, Sendable {
    case rejectIfReferenced
    case removeIncidentDependencies
}

public struct NotebookWorkspaceEdit: Sendable {
    public let workspace: NotebookWorkspace
    public let removedDependencyIDs: [NotebookDependencyID]
    public let removedModuleInstanceIDs: [NotebookModuleInstanceID]
    public let removedCanvasObjectIDs: [UUID]
    public let unreferencedResourceCandidates: [NotebookResourceReference]

    public init(
        workspace: NotebookWorkspace,
        removedDependencyIDs: [NotebookDependencyID],
        removedModuleInstanceIDs: [NotebookModuleInstanceID] = [],
        removedCanvasObjectIDs: [UUID] = [],
        unreferencedResourceCandidates: [NotebookResourceReference] = []
    ) {
        self.workspace = workspace
        self.removedDependencyIDs = removedDependencyIDs
        self.removedModuleInstanceIDs = removedModuleInstanceIDs
        self.removedCanvasObjectIDs = removedCanvasObjectIDs
        self.unreferencedResourceCandidates = unreferencedResourceCandidates
    }
}

public enum NotebookWorkspaceError: Error, Equatable, Sendable {
    case emptyWorkspaceTitle
    case emptyPageTitle(NotebookPageID)
    case invalidModuleIdentity
    case invalidModuleConfiguration
    case invalidLayoutMetadata
    case invalidReferenceRole
    case invalidResourceReference
    case duplicateModuleReference(NotebookModuleInstanceID)
    case duplicatePageIdentity(NotebookPageID)
    case duplicateModuleIdentity(NotebookModuleInstanceID)
    case duplicateDependencyIdentity(NotebookDependencyID)
    case dependencyNotFound(NotebookDependencyID)
    case duplicatePageModule(NotebookPageID)
    case duplicateDependencyEdge
    case pageNotFound(NotebookPageID)
    case pageNotEmpty(NotebookPageID)
    case pageHasDependencies(NotebookPageID, [NotebookDependencyID])
    case pageHasCanvasObjects(NotebookPageID)
    case invalidPageCopyModuleMapping(NotebookPageID)
    case moduleNotFound(NotebookModuleInstanceID)
    case moduleAlreadyPlaced(NotebookModuleInstanceID)
    case modulePlacementMissing(NotebookModuleInstanceID)
    case invalidPageIndex(Int)
    case invalidModuleIndex(Int)
    case invalidModuleOrder(NotebookPageID)
    case selfDependency(NotebookModuleInstanceID)
    case missingDependencyEndpoint(NotebookModuleInstanceID)
    case invalidDependencyRole
    case invalidSnapshotRevision
    case workspaceLimitExceeded
    case changeSetAcrossDifferentWorkspaces
    case changeRecordAcrossDocuments
    case changeRecordAcrossWorkspaces
    case changeRecordDidNotAdvanceRevision
    case invalidChangeRecordDate
    case invalidChangeRecord
    case moduleHasDependencies(NotebookModuleInstanceID, [NotebookDependencyID])
    case independentCopyRequiresModuleProvider(NotebookModuleTypeID)
    case canvasCalculatorNotPlaced(NotebookModuleInstanceID)
}

/// Immutable, platform-neutral Notebook workspace data. It stores ordering and optional layout
/// metadata but never computes a layout or executes a calculator.
public struct NotebookWorkspace: Hashable, Codable, Sendable {
    public static let maximumPages = 10_000
    public static let maximumModuleInstances = 100_000
    public static let maximumDependencies = 500_000

    public let id: NotebookID
    public let title: String
    public let pages: [NotebookPage]
    public let moduleInstances: [NotebookModuleInstance]
    public let dependencies: [NotebookDataDependency]

    public init(
        id: NotebookID = NotebookID(),
        title: String,
        pages: [NotebookPage] = [],
        moduleInstances: [NotebookModuleInstance] = [],
        dependencies: [NotebookDataDependency] = []
    ) throws {
        self.id = id
        self.title = title
        self.pages = pages
        self.moduleInstances = moduleInstances
        self.dependencies = dependencies
        try validate()
    }

    public func page(id: NotebookPageID) -> NotebookPage? { pages.first { $0.id == id } }
    public func moduleInstance(id: NotebookModuleInstanceID) -> NotebookModuleInstance? {
        moduleInstances.first { $0.id == id }
    }

    public var allResourceReferences: [NotebookResourceReference] {
        let dependencyResources = dependencies.compactMap { dependency -> NotebookResourceReference? in
            guard case .resource(let reference) = dependency.source else { return nil }
            return reference
        }
        let values = moduleInstances.flatMap(\.resources)
            + pages.flatMap { $0.canvas.resourceReferences }
            + dependencyResources
        var seen = Set<NotebookResourceReference>()
        return values.filter { seen.insert($0).inserted }
    }

    /// Creates an independent workspace identity while preserving stable child IDs and references.
    /// IDs are scoped to their containing Notebook; source entities/resources are shared.
    public func copying(as newID: NotebookID = NotebookID(), title newTitle: String? = nil) throws -> Self {
        try Self(id: newID, title: newTitle ?? title, pages: pages, moduleInstances: moduleInstances, dependencies: dependencies)
    }

    public func renaming(to newTitle: String) throws -> Self {
        try Self(id: id, title: newTitle, pages: pages, moduleInstances: moduleInstances, dependencies: dependencies)
    }

    public func addingPage(_ page: NotebookPage, at index: Int? = nil) throws -> Self {
        guard !pages.contains(where: { $0.id == page.id }) else {
            throw NotebookWorkspaceError.duplicatePageIdentity(page.id)
        }
        let insertionIndex = index ?? pages.count
        guard (0...pages.count).contains(insertionIndex) else { throw NotebookWorkspaceError.invalidPageIndex(insertionIndex) }
        var updated = pages
        updated.insert(page, at: insertionIndex)
        return try Self(id: id, title: self.title, pages: updated, moduleInstances: moduleInstances, dependencies: dependencies)
    }

    public func renamingPage(id pageID: NotebookPageID, to title: String) throws -> Self {
        guard let index = pages.firstIndex(where: { $0.id == pageID }) else {
            throw NotebookWorkspaceError.pageNotFound(pageID)
        }
        let old = pages[index]
        var updated = pages
        updated[index] = try NotebookPage(id: old.id, title: title, moduleInstanceIDs: old.moduleInstanceIDs, layout: old.layout, canvas: old.canvas)
        return try Self(id: id, title: self.title, pages: updated, moduleInstances: moduleInstances, dependencies: dependencies)
    }

    public func movingPage(id pageID: NotebookPageID, to index: Int) throws -> Self {
        guard let sourceIndex = pages.firstIndex(where: { $0.id == pageID }) else {
            throw NotebookWorkspaceError.pageNotFound(pageID)
        }
        guard (0..<pages.count).contains(index) else { throw NotebookWorkspaceError.invalidPageIndex(index) }
        var updated = pages
        let page = updated.remove(at: sourceIndex)
        updated.insert(page, at: index)
        return try Self(id: id, title: title, pages: updated, moduleInstances: moduleInstances, dependencies: dependencies)
    }

    public func removingPage(id pageID: NotebookPageID) throws -> Self {
        guard let page = pages.first(where: { $0.id == pageID }) else {
            throw NotebookWorkspaceError.pageNotFound(pageID)
        }
        guard page.moduleInstanceIDs.isEmpty else { throw NotebookWorkspaceError.pageNotEmpty(pageID) }
        guard page.canvas.objects.isEmpty else { throw NotebookWorkspaceError.pageHasCanvasObjects(pageID) }
        return try Self(id: id, title: title, pages: pages.filter { $0.id != pageID }, moduleInstances: moduleInstances, dependencies: dependencies)
    }

    public func removingPageAndContents(
        id pageID: NotebookPageID,
        dependencyPolicy: NotebookPageRemovalPolicy = .rejectIfReferenced
    ) throws -> NotebookWorkspaceEdit {
        guard let page = page(id: pageID) else { throw NotebookWorkspaceError.pageNotFound(pageID) }
        let removedIDs = Set(page.moduleInstanceIDs)
        let incident = dependencies.filter { dependency in
            if removedIDs.contains(dependency.consumerInstanceID) { return true }
            if case .moduleInstance(let sourceID) = dependency.source { return removedIDs.contains(sourceID) }
            return false
        }
        guard incident.isEmpty || dependencyPolicy == .removeIncidentDependencies else {
            throw NotebookWorkspaceError.pageHasDependencies(pageID, incident.map(\.id))
        }
        let nextPages = pages.filter { $0.id != pageID }
        let nextInstances = moduleInstances.filter { !removedIDs.contains($0.id) }
        let nextDependencies = dependencies.filter { !incident.contains($0) }
        let candidate = try Self(id: id, title: title, pages: nextPages, moduleInstances: nextInstances,
                                 dependencies: nextDependencies)
        let remainingResources = Set(candidate.allResourceReferences)
        let removedDependencyResources = incident.compactMap { dependency -> NotebookResourceReference? in
            guard case .resource(let reference) = dependency.source else { return nil }
            return reference
        }
        let removedResources = Set(moduleInstances.filter { removedIDs.contains($0.id) }.flatMap(\.resources)
            + page.canvas.resourceReferences
            + removedDependencyResources)
        return NotebookWorkspaceEdit(
            workspace: candidate,
            removedDependencyIDs: incident.map(\.id),
            removedModuleInstanceIDs: page.moduleInstanceIDs,
            removedCanvasObjectIDs: page.canvas.objects.map(\.id),
            unreferencedResourceCandidates: removedResources.subtracting(remainingResources).sorted {
                ($0.provider, $0.key, $0.version ?? "") < ($1.provider, $1.key, $1.version ?? "")
            }
        )
    }

    public func replacingPage(_ page: NotebookPage) throws -> Self {
        guard let index = pages.firstIndex(where: { $0.id == page.id }) else {
            throw NotebookWorkspaceError.pageNotFound(page.id)
        }
        var updated = pages
        updated[index] = page
        return try Self(id: id, title: title, pages: updated, moduleInstances: moduleInstances, dependencies: dependencies)
    }

    /// Copies a page after the host has prepared adapter-approved shared-reference module copies.
    /// Canvas objects and nested handwriting/mind-map identities are fresh; media/domain resources remain shared.
    public func copyingPage(
        id sourcePageID: NotebookPageID,
        as newPageID: NotebookPageID = NotebookPageID(),
        title: String? = nil,
        at index: Int? = nil,
        moduleCopies: [NotebookModuleInstanceID: NotebookModuleInstance]
    ) throws -> Self {
        guard let sourcePage = page(id: sourcePageID) else { throw NotebookWorkspaceError.pageNotFound(sourcePageID) }
        guard page(id: newPageID) == nil else { throw NotebookWorkspaceError.duplicatePageIdentity(newPageID) }
        let expectedIDs = Set(sourcePage.moduleInstanceIDs)
        guard Set(moduleCopies.keys) == expectedIDs,
              moduleCopies.allSatisfy({ entry in
                  guard let original = moduleInstance(id: entry.key) else { return false }
                  let copy = entry.value
                  return copy.id != entry.key && moduleInstance(id: copy.id) == nil
                      && copy.moduleType == original.moduleType
                      && copy.moduleVersion == original.moduleVersion
              }),
              Set(moduleCopies.values.map(\.id)).count == moduleCopies.count else {
            throw NotebookWorkspaceError.invalidPageCopyModuleMapping(sourcePageID)
        }
        let idMap = Dictionary(uniqueKeysWithValues: moduleCopies.map { ($0.key, $0.value.id) })
        let copiedCanvas = try sourcePage.canvas.copying(moduleInstanceIDMap: idMap)
        let copiedPage = try NotebookPage(
            id: newPageID, title: title ?? "\(sourcePage.title) Copy",
            moduleInstanceIDs: sourcePage.moduleInstanceIDs.compactMap { idMap[$0] },
            layout: sourcePage.layout, canvas: copiedCanvas
        )
        let insertion = index ?? ((pages.firstIndex(where: { $0.id == sourcePageID }) ?? 0) + 1)
        guard (0...pages.count).contains(insertion) else { throw NotebookWorkspaceError.invalidPageIndex(insertion) }
        var nextPages = pages
        nextPages.insert(copiedPage, at: insertion)
        let nextInstances = moduleInstances + sourcePage.moduleInstanceIDs.compactMap { moduleCopies[$0] }
        let copiedDependencies = try dependencies.compactMap { dependency -> NotebookDataDependency? in
            guard let consumerID = idMap[dependency.consumerInstanceID] else { return nil }
            let source: NotebookDataSource
            if case .moduleInstance(let sourceID) = dependency.source, let mapped = idMap[sourceID] {
                source = .moduleInstance(mapped)
            } else {
                source = dependency.source
            }
            return try NotebookDataDependency(source: source, consumerInstanceID: consumerID,
                                              role: dependency.role, updatePolicy: dependency.updatePolicy)
        }
        return try Self(id: id, title: self.title, pages: nextPages, moduleInstances: nextInstances,
                        dependencies: dependencies + copiedDependencies)
    }

    /// Adds a calculator instance and its canvas window in one returned workspace candidate.
    public func addingEmbeddedCalculator(
        _ instance: NotebookModuleInstance,
        object: NotebookCanvasObject,
        to pageID: NotebookPageID,
        at index: Int? = nil
    ) throws -> Self {
        guard case .embeddedCalculator(let embeddedID) = object.content, embeddedID == instance.id else {
            throw NotebookWorkspaceError.canvasCalculatorNotPlaced(instance.id)
        }
        let withInstance = try addingModuleInstance(instance, to: pageID)
        guard let page = withInstance.page(id: pageID) else { throw NotebookWorkspaceError.pageNotFound(pageID) }
        let withWindow = try page.insertingCanvasObject(object, at: index)
        return try withInstance.replacingPage(withWindow)
    }

    /// Copies one embedded calculator window and its module instance as a single workspace candidate.
    /// The caller prepares `moduleCopy` through the owning module adapter/catalog; this method
    /// verifies it is a shared-reference copy of the source instance before placing both values.
    public func copyingEmbeddedCalculator(
        objectID: UUID,
        as newObjectID: UUID = UUID(),
        moduleCopy: NotebookModuleInstance
    ) throws -> Self {
        guard let sourcePage = pages.first(where: { $0.canvas.object(id: objectID) != nil }),
              let sourceObject = sourcePage.canvas.object(id: objectID),
              case .embeddedCalculator(let sourceInstanceID) = sourceObject.content,
              let sourceInstance = moduleInstance(id: sourceInstanceID),
              sourcePage.moduleInstanceIDs.contains(sourceInstanceID) else {
            throw NotebookCanvasError.objectNotFound(objectID)
        }
        guard moduleCopy.id != sourceInstanceID,
              moduleInstance(id: moduleCopy.id) == nil,
              moduleCopy.moduleType == sourceInstance.moduleType,
              moduleCopy.moduleVersion == sourceInstance.moduleVersion,
              moduleCopy.configuration == sourceInstance.configuration,
              moduleCopy.displayConfiguration == sourceInstance.displayConfiguration,
              moduleCopy.objectReferences == sourceInstance.objectReferences,
              moduleCopy.resources == sourceInstance.resources,
              moduleCopy.layout == sourceInstance.layout else {
            throw NotebookWorkspaceError.invalidModuleConfiguration
        }
        guard newObjectID != objectID,
              pages.allSatisfy({ $0.canvas.object(id: newObjectID) == nil }) else {
            throw NotebookCanvasError.invalidCanvasObjectCopyMapping
        }

        let windowCopy = NotebookCanvasObject(
            id: newObjectID,
            transform: sourceObject.transform,
            zIndex: sourceObject.zIndex,
            groupID: nil,
            content: .embeddedCalculator(moduleCopy.id)
        )
        let withModule = try addingModuleInstance(moduleCopy, to: sourcePage.id)
        guard let updatedPage = withModule.page(id: sourcePage.id) else {
            throw NotebookWorkspaceError.pageNotFound(sourcePage.id)
        }
        return try withModule.replacingPage(try updatedPage.insertingCanvasObject(windowCopy))
    }

    public func addingModuleInstance(
        _ instance: NotebookModuleInstance,
        to pageID: NotebookPageID,
        at index: Int? = nil
    ) throws -> Self {
        guard moduleInstance(id: instance.id) == nil else {
            throw NotebookWorkspaceError.duplicateModuleIdentity(instance.id)
        }
        guard let pageIndex = pages.firstIndex(where: { $0.id == pageID }) else {
            throw NotebookWorkspaceError.pageNotFound(pageID)
        }
        let oldPage = pages[pageIndex]
        let insertionIndex = index ?? oldPage.moduleInstanceIDs.count
        guard (0...oldPage.moduleInstanceIDs.count).contains(insertionIndex) else {
            throw NotebookWorkspaceError.invalidModuleIndex(insertionIndex)
        }
        var order = oldPage.moduleInstanceIDs
        order.insert(instance.id, at: insertionIndex)
        var updatedPages = pages
        updatedPages[pageIndex] = try oldPage.replacingModules(order)
        return try Self(
            id: id, title: title, pages: updatedPages,
            moduleInstances: moduleInstances + [instance], dependencies: dependencies
        )
    }

    public func replacingModuleInstance(_ instance: NotebookModuleInstance) throws -> Self {
        guard let index = moduleInstances.firstIndex(where: { $0.id == instance.id }) else {
            throw NotebookWorkspaceError.moduleNotFound(instance.id)
        }
        var updated = moduleInstances
        updated[index] = instance
        return try Self(id: id, title: title, pages: pages, moduleInstances: updated, dependencies: dependencies)
    }

    /// Moves the instance and preserves its identity, references, configuration, and dependencies.
    public func movingModuleInstance(
        id instanceID: NotebookModuleInstanceID,
        to pageID: NotebookPageID,
        at index: Int
    ) throws -> Self {
        guard moduleInstance(id: instanceID) != nil else { throw NotebookWorkspaceError.moduleNotFound(instanceID) }
        guard let sourcePageIndex = pages.firstIndex(where: { $0.moduleInstanceIDs.contains(instanceID) }) else {
            throw NotebookWorkspaceError.modulePlacementMissing(instanceID)
        }
        guard let destinationPageIndex = pages.firstIndex(where: { $0.id == pageID }) else {
            throw NotebookWorkspaceError.pageNotFound(pageID)
        }
        var updatedPages = pages
        let sourceOrder = updatedPages[sourcePageIndex].moduleInstanceIDs.filter { $0 != instanceID }
        if sourcePageIndex == destinationPageIndex {
            guard (0...sourceOrder.count).contains(index) else { throw NotebookWorkspaceError.invalidModuleIndex(index) }
            var order = sourceOrder
            order.insert(instanceID, at: index)
            updatedPages[sourcePageIndex] = try updatedPages[sourcePageIndex].replacingModules(order)
        } else {
            guard (0...updatedPages[destinationPageIndex].moduleInstanceIDs.count).contains(index) else {
                throw NotebookWorkspaceError.invalidModuleIndex(index)
            }
            let destinationOrder = updatedPages[destinationPageIndex].moduleInstanceIDs
            var nextDestinationOrder = destinationOrder
            nextDestinationOrder.insert(instanceID, at: index)
            let sourcePage = updatedPages[sourcePageIndex]
            let destinationPage = updatedPages[destinationPageIndex]
            let embeddedWindows = sourcePage.canvas.objects.filter { object in
                guard case .embeddedCalculator(let embeddedID) = object.content else { return false }
                return embeddedID == instanceID
            }

            var updatedSourcePage = try sourcePage.replacingModules(sourceOrder)
            for window in embeddedWindows {
                updatedSourcePage = try updatedSourcePage.removingCanvasObject(id: window.id)
            }
            var updatedDestinationPage = try destinationPage.replacingModules(nextDestinationOrder)
            for window in embeddedWindows {
                updatedDestinationPage = try updatedDestinationPage.insertingCanvasObject(window)
            }
            updatedPages[sourcePageIndex] = updatedSourcePage
            updatedPages[destinationPageIndex] = updatedDestinationPage
        }
        return try Self(id: id, title: title, pages: updatedPages, moduleInstances: moduleInstances, dependencies: dependencies)
    }

    /// Copies an instance with a new identity while explicitly sharing its referenced objects/resources.
    /// Creating independent domain objects requires the owning module provider's rewrite operation.
    public func copyingModuleInstance(
        id instanceID: NotebookModuleInstanceID,
        as newID: NotebookModuleInstanceID = NotebookModuleInstanceID(),
        to pageID: NotebookPageID,
        at index: Int? = nil
    ) throws -> Self {
        guard let source = moduleInstance(id: instanceID) else { throw NotebookWorkspaceError.moduleNotFound(instanceID) }
        guard moduleInstance(id: newID) == nil else { throw NotebookWorkspaceError.duplicateModuleIdentity(newID) }
        let copy = try NotebookModuleInstance(
            id: newID, moduleType: source.moduleType, moduleVersion: source.moduleVersion,
            configuration: source.configuration, displayConfiguration: source.displayConfiguration,
            objectReferences: source.objectReferences, resources: source.resources, layout: source.layout
        )
        return try addingModuleInstance(copy, to: pageID, at: index)
    }

    public func removingModuleInstance(
        id instanceID: NotebookModuleInstanceID,
        dependencyPolicy: NotebookDependencyRemovalPolicy = .rejectIfReferenced
    ) throws -> NotebookWorkspaceEdit {
        guard let removedInstance = moduleInstance(id: instanceID) else { throw NotebookWorkspaceError.moduleNotFound(instanceID) }
        let incident = dependencies.filter { dependency in
            dependency.consumerInstanceID == instanceID || dependency.source == .moduleInstance(instanceID)
        }
        if !incident.isEmpty, dependencyPolicy == .rejectIfReferenced {
            throw NotebookWorkspaceError.moduleHasDependencies(instanceID, incident.map(\.id))
        }
        var removedCanvasObjectIDs: [UUID] = []
        let updatedPages = try pages.map { page -> NotebookPage in
            let windows = page.canvas.objects.filter { object in
                guard case .embeddedCalculator(let embeddedID) = object.content else { return false }
                return embeddedID == instanceID
            }
            removedCanvasObjectIDs.append(contentsOf: windows.map(\.id))
            var updatedPage = try page.replacingModules(page.moduleInstanceIDs.filter { $0 != instanceID })
            for window in windows {
                updatedPage = try updatedPage.removingCanvasObject(id: window.id)
            }
            return updatedPage
        }
        let updatedDependencies = dependencies.filter { dependency in
            dependency.consumerInstanceID != instanceID && dependency.source != .moduleInstance(instanceID)
        }
        let updated = try Self(
            id: id, title: title, pages: updatedPages,
            moduleInstances: moduleInstances.filter { $0.id != instanceID }, dependencies: updatedDependencies
        )
        let removedResources = Set(removedInstance.resources + incident.compactMap { dependency -> NotebookResourceReference? in
            guard case .resource(let reference) = dependency.source else { return nil }
            return reference
        })
        let remainingResources = Set(updated.allResourceReferences)
        return NotebookWorkspaceEdit(
            workspace: updated,
            removedDependencyIDs: incident.map(\.id),
            removedModuleInstanceIDs: [instanceID],
            removedCanvasObjectIDs: removedCanvasObjectIDs,
            unreferencedResourceCandidates: removedResources.subtracting(remainingResources).sorted {
                ($0.provider, $0.key, $0.version ?? "") < ($1.provider, $1.key, $1.version ?? "")
            }
        )
    }

    public func addingDependency(_ dependency: NotebookDataDependency) throws -> Self {
        guard !dependencies.contains(where: { $0.id == dependency.id }) else {
            throw NotebookWorkspaceError.duplicateDependencyIdentity(dependency.id)
        }
        try validateDependencyEndpoints(dependency)
        guard !dependencies.contains(where: {
            $0.source == dependency.source && $0.consumerInstanceID == dependency.consumerInstanceID && $0.role == dependency.role
        }) else { throw NotebookWorkspaceError.duplicateDependencyEdge }
        return try Self(id: id, title: title, pages: pages, moduleInstances: moduleInstances, dependencies: dependencies + [dependency])
    }

    public func removingDependency(id dependencyID: NotebookDependencyID) throws -> Self {
        guard dependencies.contains(where: { $0.id == dependencyID }) else {
            throw NotebookWorkspaceError.dependencyNotFound(dependencyID)
        }
        return try Self(id: id, title: title, pages: pages, moduleInstances: moduleInstances,
                        dependencies: dependencies.filter { $0.id != dependencyID })
    }

    public func reorderingModuleInstances(
        on pageID: NotebookPageID,
        as orderedIDs: [NotebookModuleInstanceID]
    ) throws -> Self {
        guard let index = pages.firstIndex(where: { $0.id == pageID }) else {
            throw NotebookWorkspaceError.pageNotFound(pageID)
        }
        let current = pages[index].moduleInstanceIDs
        guard orderedIDs.count == current.count,
              Set(orderedIDs).count == orderedIDs.count,
              Set(orderedIDs) == Set(current) else {
            throw NotebookWorkspaceError.invalidModuleOrder(pageID)
        }
        var updatedPages = pages
        updatedPages[index] = try updatedPages[index].replacingModules(orderedIDs)
        return try Self(id: id, title: title, pages: updatedPages, moduleInstances: moduleInstances, dependencies: dependencies)
    }

    public func validating() throws { try validate() }

    private func validate() throws {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw NotebookWorkspaceError.emptyWorkspaceTitle
        }
        guard pages.count <= Self.maximumPages,
              moduleInstances.count <= Self.maximumModuleInstances,
              dependencies.count <= Self.maximumDependencies else {
            throw NotebookWorkspaceError.workspaceLimitExceeded
        }
        for page in pages { try page.validate() }
        for instance in moduleInstances { try instance.validate() }
        for dependency in dependencies { try dependency.validate() }
        if let duplicate = firstDuplicate(pages.map(\.id)) { throw NotebookWorkspaceError.duplicatePageIdentity(duplicate) }
        if let duplicate = firstDuplicate(moduleInstances.map(\.id)) {
            throw NotebookWorkspaceError.duplicateModuleIdentity(duplicate)
        }
        if let duplicate = firstDuplicate(dependencies.map(\.id)) {
            throw NotebookWorkspaceError.duplicateDependencyIdentity(duplicate)
        }
        var placements: [NotebookModuleInstanceID: Int] = [:]
        for page in pages {
            for instanceID in page.moduleInstanceIDs {
                guard moduleInstance(id: instanceID) != nil else {
                    throw NotebookWorkspaceError.moduleNotFound(instanceID)
                }
                placements[instanceID, default: 0] += 1
            }
            for object in page.canvas.objects {
                if case .embeddedCalculator(let instanceID) = object.content,
                   !page.moduleInstanceIDs.contains(instanceID) {
                    throw NotebookWorkspaceError.canvasCalculatorNotPlaced(instanceID)
                }
            }
        }
        for instance in moduleInstances {
            let count = placements[instance.id, default: 0]
            guard count == 1 else {
                throw count == 0 ? NotebookWorkspaceError.modulePlacementMissing(instance.id)
                    : NotebookWorkspaceError.moduleAlreadyPlaced(instance.id)
            }
        }
        var edges = Set<NotebookDependencyEdgeIdentity>()
        for dependency in dependencies {
            try validateDependencyEndpoints(dependency)
            let edge = NotebookDependencyEdgeIdentity(
                source: dependency.source, consumerInstanceID: dependency.consumerInstanceID, role: dependency.role
            )
            guard edges.insert(edge).inserted else { throw NotebookWorkspaceError.duplicateDependencyEdge }
        }
    }

    private func validateDependencyEndpoints(_ dependency: NotebookDataDependency) throws {
        guard moduleInstance(id: dependency.consumerInstanceID) != nil else {
            throw NotebookWorkspaceError.missingDependencyEndpoint(dependency.consumerInstanceID)
        }
        if case .moduleInstance(let sourceID) = dependency.source {
            guard sourceID != dependency.consumerInstanceID else { throw NotebookWorkspaceError.selfDependency(sourceID) }
            guard moduleInstance(id: sourceID) != nil else {
                throw NotebookWorkspaceError.missingDependencyEndpoint(sourceID)
            }
        }
    }

    private func firstDuplicate<Value: Hashable>(_ values: [Value]) -> Value? {
        var seen = Set<Value>()
        for value in values where !seen.insert(value).inserted { return value }
        return nil
    }

    private enum CodingKeys: String, CodingKey { case id, title, pages, moduleInstances, dependencies }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                id: values.decode(NotebookID.self, forKey: .id),
                title: values.decode(String.self, forKey: .title),
                pages: values.decode([NotebookPage].self, forKey: .pages),
                moduleInstances: values.decode([NotebookModuleInstance].self, forKey: .moduleInstances),
                dependencies: values.decode([NotebookDataDependency].self, forKey: .dependencies)
            )
        } catch {
            throw DecodingError.dataCorruptedError(forKey: .title, in: values, debugDescription: "Invalid Notebook workspace.")
        }
    }
}

private struct NotebookDependencyEdgeIdentity: Hashable {
    let source: NotebookDataSource
    let consumerInstanceID: NotebookModuleInstanceID
    let role: String
}
