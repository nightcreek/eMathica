//
//  eMathicaUITests.swift
//  eMathicaUITests
//
//  Created by 楼俊翔 on 2026/10/12.
//

import XCTest

final class eMathicaUITests: XCTestCase {

    override func setUpWithError() throws {
        // Put setup code here. This method is called before the invocation of each test method in the class.

        // In UI tests it is usually best to stop immediately when a failure occurs.
        continueAfterFailure = false

        // In UI tests it’s important to set the initial state - such as interface orientation - required for your tests before they run. The setUp method is a good place to do this.
    }

    override func tearDownWithError() throws {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
    }

    @MainActor
    func testPlaneWorkspaceEditsAndReopens() {
        let app = XCUIApplication()
        app.launch()
        defer { app.terminate() }

        let plane = app.buttons["Plane"]
        XCTAssertTrue(plane.waitForExistence(timeout: 10))
        plane.click()

        let explicit = app.buttons["plane-expression-0-explicitFunction"]
        XCTAssertTrue(explicit.waitForExistence(timeout: 8))
        let visibility = app.buttons["plane-visibility-0"]
        let visibleStateLabel = visibility.label
        XCTAssertFalse(visibleStateLabel.isEmpty)
        visibility.click()
        XCTAssertNotEqual(visibility.label, visibleStateLabel)
        visibility.click()
        XCTAssertEqual(visibility.label, visibleStateLabel)

        explicit.click()
        let keyboard = app.buttons["plane-preview-keyboard-toggle"]
        XCTAssertTrue(keyboard.waitForExistence(timeout: 4))
        let cancel = app.buttons["plane-preview-cancel"]
        let confirm = app.buttons["plane-preview-confirm"]
        XCTAssertTrue(cancel.exists)
        XCTAssertTrue(confirm.exists)
        let shownKeyboardLabel = keyboard.label
        keyboard.click()
        XCTAssertNotEqual(keyboard.label, shownKeyboardLabel)
        keyboard.click()
        XCTAssertEqual(keyboard.label, shownKeyboardLabel)

        app.typeKey("a", modifierFlags: .command)
        app.typeText("x")
        cancel.click()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 5))
        XCTAssertTrue(explicit.waitForExistence(timeout: 5))

        explicit.click()
        XCTAssertTrue(confirm.waitForExistence(timeout: 4))
        app.typeKey("a", modifierFlags: .command)
        app.typeText("x")
        confirm.click()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))

        let panel = app.buttons["plane-object-list-toggle"]
        panel.click()
        XCTAssertTrue(explicit.waitForNonExistence(timeout: 4))
        panel.click()
        XCTAssertTrue(explicit.waitForExistence(timeout: 4))

        app.buttons["Back"].click()
        XCTAssertTrue(plane.waitForExistence(timeout: 5))
        plane.click()
        XCTAssertTrue(app.buttons["plane-object-list-toggle"].waitForExistence(timeout: 5))
        XCTAssertTrue(explicit.waitForExistence(timeout: 5))
    }

    @MainActor
    func testSavingDoesNotCommitOrCloseAnActiveFormulaDraft() {
        let app = XCUIApplication()
        app.launch()
        defer { app.terminate() }

        let plane = app.buttons["Plane"]
        XCTAssertTrue(plane.waitForExistence(timeout: 10))
        plane.click()

        let explicit = app.buttons["plane-expression-0-explicitFunction"]
        XCTAssertTrue(explicit.waitForExistence(timeout: 8))
        explicit.click()

        let cancelDraft = app.buttons["plane-preview-cancel"]
        XCTAssertTrue(cancelDraft.waitForExistence(timeout: 5))
        app.typeKey("a", modifierFlags: .command)
        app.typeText("x")

        app.buttons["plane-file-menu"].click()
        app.buttons["plane-file-save"].click()
        let savePanelCancel = app.buttons["CancelButton"]
        XCTAssertTrue(savePanelCancel.waitForExistence(timeout: 5))
        savePanelCancel.click()

        XCTAssertTrue(cancelDraft.waitForExistence(timeout: 5), "Saving and then cancelling the file panel must leave the formula draft open.")
        cancelDraft.click()
        XCTAssertTrue(cancelDraft.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testOpeningFileWhileEditingRequiresExplicitDraftResolution() {
        let app = XCUIApplication()
        app.launch()
        defer { app.terminate() }

        let plane = app.buttons["Plane"]
        XCTAssertTrue(plane.waitForExistence(timeout: 10))
        plane.click()

        let explicit = app.buttons["plane-expression-0-explicitFunction"]
        XCTAssertTrue(explicit.waitForExistence(timeout: 8))
        explicit.click()
        let cancelDraft = app.buttons["plane-preview-cancel"]
        XCTAssertTrue(cancelDraft.waitForExistence(timeout: 5))

        app.buttons["plane-file-menu"].click()
        app.buttons["plane-file-open"].click()

        XCTAssertTrue(app.staticTexts["plane-authoring-notice"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.windows["Open"].exists)
        XCTAssertTrue(cancelDraft.exists, "Opening a file must not replace an unresolved formula draft.")
        cancelDraft.click()
    }

    @MainActor
    func testReturningHomeOffersDraftResolutionChoices() {
        let app = XCUIApplication()
        app.launch()
        defer { app.terminate() }

        let plane = app.buttons["Plane"]
        XCTAssertTrue(plane.waitForExistence(timeout: 10))
        plane.click()

        let explicit = app.buttons["plane-expression-0-explicitFunction"]
        XCTAssertTrue(explicit.waitForExistence(timeout: 8))
        explicit.click()
        let cancelDraft = app.buttons["plane-preview-cancel"]
        XCTAssertTrue(cancelDraft.waitForExistence(timeout: 5))
        app.typeKey("a", modifierFlags: .command)
        app.typeText("x")

        app.buttons["plane-navigation-back"].click()
        let confirmAndLeave = app.buttons["确认草稿并离开"]
        let discardAndLeave = app.buttons["丢弃草稿并离开"]
        let stay = app.buttons["留在 Plane"]
        XCTAssertTrue(confirmAndLeave.waitForExistence(timeout: 5))
        XCTAssertTrue(discardAndLeave.exists)
        XCTAssertTrue(stay.exists)

        stay.click()
        XCTAssertTrue(cancelDraft.waitForExistence(timeout: 5), "Choosing to stay must leave the draft editor open.")
        XCTAssertTrue(app.buttons["plane-expression-0-explicitFunction"].exists)

        app.buttons["plane-navigation-back"].click()
        XCTAssertTrue(discardAndLeave.waitForExistence(timeout: 5))
        discardAndLeave.click()
        XCTAssertTrue(plane.waitForExistence(timeout: 5), "Choosing discard must return to the home screen.")
    }

    @MainActor
    func testDataTableEditUpdatesStatisticsAndChart() throws {
        let app = XCUIApplication()
        app.launch()

        let dataLink = app.buttons["Data"]
        XCTAssertTrue(dataLink.waitForExistence(timeout: 5))
        dataLink.click()

        let firstCell = app.textFields["data-cell-csv-row-1-csv-column-0"]
        XCTAssertTrue(firstCell.waitForExistence(timeout: 5))
        let statistics = app.descendants(matching: .any)["statistics-result"].firstMatch
        XCTAssertTrue(statistics.waitForExistence(timeout: 5))
        XCTAssertTrue(statistics.label.contains("Mean 2"))
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "data-scatter-chart").firstMatch.exists)
        let invalidCell = app.textFields["data-cell-csv-row-5-csv-column-0"]
        XCTAssertTrue(invalidCell.label.contains("notNumeric"), invalidCell.label)

        firstCell.click()
        firstCell.typeKey("a", modifierFlags: .command)
        firstCell.typeText("1.5")
        firstCell.typeKey(.enter, modifierFlags: [])

        XCTAssertTrue(statistics.waitForExistence(timeout: 5))
        XCTAssertTrue(statistics.label.contains("Mean 2.166667"), statistics.label)
    }

    @MainActor
    func testDataViewSortPreservesRowIdentityAndStatisticsSample() throws {
        let app = XCUIApplication()
        app.launch()

        let dataLink = app.buttons["Data"]
        XCTAssertTrue(dataLink.waitForExistence(timeout: 5))
        dataLink.click()

        let sortColumn = app.popUpButtons["data-view-sort-column"]
        XCTAssertTrue(sortColumn.waitForExistence(timeout: 5))
        sortColumn.click()
        app.menuItems["study_hours"].click()

        let sortDirection = app.popUpButtons["data-view-sort-direction"]
        XCTAssertTrue(sortDirection.waitForExistence(timeout: 5))
        sortDirection.click()
        app.menuItems["Descending"].click()

        let first = app.textFields["data-cell-csv-row-1-csv-column-0"]
        let second = app.textFields["data-cell-csv-row-2-csv-column-0"]
        let third = app.textFields["data-cell-csv-row-3-csv-column-0"]
        let missing = app.textFields["data-cell-csv-row-4-csv-column-0"]
        let invalid = app.textFields["data-cell-csv-row-5-csv-column-0"]
        XCTAssertTrue(invalid.waitForExistence(timeout: 5))

        XCTAssertLessThan(third.frame.minY, second.frame.minY)
        XCTAssertLessThan(second.frame.minY, first.frame.minY)
        XCTAssertLessThan(first.frame.minY, missing.frame.minY)
        XCTAssertLessThan(missing.frame.minY, invalid.frame.minY)

        let statistics = app.descendants(matching: .any)["statistics-result"].firstMatch
        XCTAssertTrue(statistics.label.contains("Mean 2"), statistics.label)
        XCTAssertEqual(third.identifier, "data-cell-csv-row-3-csv-column-0")
    }

    @MainActor
    func testSamplingPluginSessionCanBeReenabledAfterPlaneWorkspaceReopens() {
        let app = XCUIApplication()
        app.launch()
        defer { app.terminate() }

        let plane = app.buttons["Plane"]
        XCTAssertTrue(plane.waitForExistence(timeout: 10))
        plane.click()

        let pluginControl = app.buttons["plane-sampling-inspection-plugin"]
        XCTAssertTrue(pluginControl.waitForExistence(timeout: 10))
        pluginControl.click()

        let enable = app.buttons["plane-sampling-inspection-enable"]
        XCTAssertTrue(enable.waitForExistence(timeout: 5))
        enable.click()
        XCTAssertTrue(app.buttons["plane-sampling-inspection-disable"].waitForExistence(timeout: 5))

        app.buttons["Back"].click()
        XCTAssertTrue(plane.waitForExistence(timeout: 5))
        XCTAssertTrue(pluginControl.waitForNonExistence(timeout: 5))

        plane.click()
        XCTAssertTrue(pluginControl.waitForExistence(timeout: 10))
        pluginControl.click()
        XCTAssertTrue(enable.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["plane-sampling-inspection-disable"].exists)

        enable.click()
        let disable = app.buttons["plane-sampling-inspection-disable"]
        XCTAssertTrue(disable.waitForExistence(timeout: 5))
        disable.click()
        XCTAssertTrue(enable.waitForExistence(timeout: 5))
    }

    @MainActor
    func testPluginProviderSelectionScansMatchingProviderAndStopsBeforeTrust() throws {
        let localProviderFixture = URL(
            fileURLWithPath: "/Users/\(NSUserName())/Applications/PluginProvider.app",
            isDirectory: true
        )
        let providerAppURL = ProcessInfo.processInfo.environment["EMATHICA_TEST_PROVIDER_APP_PATH"]
            .map(URL.init(fileURLWithPath:))
            ?? localProviderFixture
        let pluginBundleIdentifier = "cc.nightcreek.pluginprobe.provider.PluginProbe"

        let app = XCUIApplication()
        app.launch()
        defer { app.terminate() }

        let plugins = app.buttons["Plugins"]
        XCTAssertTrue(plugins.waitForExistence(timeout: 10))
        plugins.click()

        let chooseProvider = app.buttons["plugin-provider-app-picker"]
        XCTAssertTrue(chooseProvider.waitForExistence(timeout: 5))
        chooseProvider.click()

        let openPanel = app.descendants(matching: .any)["open-panel"]
        XCTAssertTrue(openPanel.waitForExistence(timeout: 5))
        app.typeKey("g", modifierFlags: [.command, .shift])

        let pathField = openPanel.textFields.firstMatch
        XCTAssertTrue(pathField.waitForExistence(timeout: 5))
        pathField.click()
        pathField.typeKey("a", modifierFlags: .command)
        pathField.typeText(providerAppURL.deletingLastPathComponent().path)
        pathField.typeKey(.return, modifierFlags: [])
        // The first Return accepts the Go to Folder autocomplete suggestion;
        // the next Return navigates into the selected directory.
        pathField.typeKey(.return, modifierFlags: [])

        let selectedAppName = openPanel.descendants(matching: .textField).matching(
            NSPredicate(format: "value CONTAINS %@", providerAppURL.lastPathComponent)
        ).firstMatch
        guard selectedAppName.waitForExistence(timeout: 5) else {
            openPanel.buttons["Cancel"].click()
            throw XCTSkip("The signed Provider fixture is not visible at \(providerAppURL.path).")
        }
        selectedAppName.click()
        let choose = openPanel.buttons["选择"]
        XCTAssertTrue(choose.waitForExistence(timeout: 5))
        XCTAssertTrue(choose.isEnabled)
        choose.click()

        let candidate = app.descendants(matching: .any)["plugin-provider-candidate-\(pluginBundleIdentifier)"]
        XCTAssertTrue(candidate.firstMatch.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(app.buttons["信任此插件…"].exists)
        XCTAssertTrue(app.staticTexts["尚无已信任插件。"].exists)
        XCTAssertFalse(app.buttons["连接并启动"].exists)
        XCTAssertFalse(app.buttons["连接并使用"].exists)
    }

    @MainActor
    func testOpeningWorkflowPackageAndCancellingTrustDoesNotPersistTrust() throws {
        let fixture = try makeUntrustedPluginPackageFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }

        let app = XCUIApplication()
        app.launch()
        defer { app.terminate() }

        let plugins = app.buttons["Plugins"]
        XCTAssertTrue(plugins.waitForExistence(timeout: 10))
        plugins.click()

        for _ in 0..<2 {
            let openPackage = app.buttons["plugin-package-open"]
            XCTAssertTrue(openPackage.waitForExistence(timeout: 5))
            openPackage.click()

            let openPanel = app.descendants(matching: .any)["open-panel"]
            XCTAssertTrue(openPanel.waitForExistence(timeout: 5))
            app.typeKey("g", modifierFlags: [.command, .shift])

            let pathField = openPanel.textFields.firstMatch
            XCTAssertTrue(pathField.waitForExistence(timeout: 5))
            pathField.click()
            pathField.typeKey("a", modifierFlags: .command)
            pathField.typeText(fixture.packageURL.deletingLastPathComponent().path)
            pathField.typeKey(.return, modifierFlags: [])

            let selectedPackage = openPanel.descendants(matching: .textField).matching(
                NSPredicate(format: "value CONTAINS %@", fixture.packageURL.lastPathComponent)
            ).firstMatch
            XCTAssertTrue(selectedPackage.waitForExistence(timeout: 5))
            selectedPackage.click()
            let choosePackage = openPanel.buttons["选择"]
            XCTAssertTrue(choosePackage.waitForExistence(timeout: 5))
            choosePackage.click()

            let cancelTrust = app.buttons["暂不信任"]
            XCTAssertTrue(cancelTrust.waitForExistence(timeout: 10))
            let trustMessage = app.staticTexts.matching(
                NSPredicate(format: "label CONTAINS %@", fixture.displayName)
            ).firstMatch
            let capabilityBoundary = app.staticTexts.matching(
                NSPredicate(format: "label CONTAINS %@", "信任不会自动授予这些 Package 能力")
            ).firstMatch
            XCTAssertTrue(trustMessage.exists)
            XCTAssertTrue(capabilityBoundary.exists)
            cancelTrust.click()
            XCTAssertTrue(cancelTrust.waitForNonExistence(timeout: 5))
            let stillUntrusted = app.descendants(matching: .any).matching(
                NSPredicate(format: "label CONTAINS %@", "尚未信任。打开文件只进行静态检查")
            ).firstMatch
            XCTAssertTrue(stillUntrusted.waitForExistence(timeout: 5))
            let installPackage = app.buttons["plugin-package-install"]
            XCTAssertTrue(installPackage.exists)
            XCTAssertFalse(installPackage.isEnabled)

            let closePreview = app.buttons["关闭"]
            XCTAssertTrue(closePreview.waitForExistence(timeout: 5))
            closePreview.click()
        }
    }

    private func makeUntrustedPluginPackageFixture() throws -> (root: URL, packageURL: URL, displayName: String) {
        let identifierSuffix = UUID().uuidString.lowercased()
        let pluginIdentifier = "org.emathica.uitests.untrusted.\(identifierSuffix)"
        let displayName = "UI Trust Prompt \(identifierSuffix)"
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("eMathicaPluginTrustPrompt-\(identifierSuffix)", isDirectory: true)
        let packageURL = root.appendingPathComponent("TrustPrompt.emplugin", isDirectory: true)
        let contentsURL = packageURL.appendingPathComponent("Contents", isDirectory: true)
        let resourcesURL = contentsURL.appendingPathComponent("Resources", isDirectory: true)
        try FileManager.default.createDirectory(at: resourcesURL, withIntermediateDirectories: true)

        let infoURL = packageURL.appendingPathComponent("Contents/Info.plist")
        let info: [String: String] = [
            "CFBundlePackageType": "BNDL",
            "CFBundleIdentifier": pluginIdentifier,
            "CFBundleShortVersionString": "1.0.0",
        ]
        let infoData = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try infoData.write(to: infoURL)

        let operation: [String: String] = [
            "identifier": "org.emathica.plane.sampling.workflow.inspect",
            "contractVersion": "1",
            "requestFormatIdentifier": "application/json",
            "responseFormatIdentifier": "application/json",
        ]
        let manifest: [String: Any] = [
            "formatVersion": 1,
            "plugin": [
                "identifier": pluginIdentifier,
                "version": "1.0.0",
                "displayName": displayName,
                "summary": "A temporary package for trust prompt UI testing.",
            ],
            "protocolVersion": ["major": 1, "minor": 1],
            "capabilityRequirements": [[
                "capability": operation,
                "requirement": "required",
            ]],
        ]
        let manifestData = try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
        try manifestData.write(to: resourcesURL.appendingPathComponent("manifest.json"))

        let workflow: [String: Any] = [
            "formatVersion": 1,
            "steps": [[
                "identifier": "inspect",
                "operation": operation,
                "request": ["kind": "literal", "value": ["maximumEvents": 16]],
            ]],
            "result": [
                "kind": "output",
                "stepIdentifier": "inspect",
                "jsonPointer": "",
            ],
        ]
        let workflowData = try JSONSerialization.data(withJSONObject: workflow, options: [.prettyPrinted, .sortedKeys])
        try workflowData.write(to: resourcesURL.appendingPathComponent("workflow.json"))

        return (root, packageURL, displayName)
    }

    @MainActor
    func testModernAIActionsExposeChineseAccessibleNamesWithPopulatedData() throws {
        let app = XCUIApplication()
        app.launch()
        defer { app.terminate() }

        let dataLink = app.buttons["Data"]
        XCTAssertTrue(dataLink.waitForExistence(timeout: 5))
        dataLink.click()

        let attentionRoute = app.buttons["data-ai-learning-attention"]
        XCTAssertTrue(attentionRoute.waitForExistence(timeout: 5))
        XCTAssertTrue(attentionRoute.label.contains("Attention 与 Transformer"))
        attentionRoute.click()

        let calculate = app.buttons["attention-calculate"]
        XCTAssertTrue(calculate.waitForExistence(timeout: 5))
        XCTAssertEqual(calculate.label, "计算注意力")
        let calculateByName = app.buttons["计算注意力"]
        XCTAssertTrue(calculateByName.exists)
        XCTAssertEqual(calculateByName.identifier, "attention-calculate")

        let loadCrossAttention = app.buttons["data-cross-attention-load-example"]
        XCTAssertTrue(loadCrossAttention.waitForExistence(timeout: 5))
        XCTAssertEqual(loadCrossAttention.label, "载入交叉注意力示例")
        let crossAttentionByName = app.buttons["载入交叉注意力示例"]
        XCTAssertTrue(crossAttentionByName.exists)
        XCTAssertEqual(crossAttentionByName.identifier, "data-cross-attention-load-example")

        let encoderDecoderRoute = app.buttons["data-ai-learning-encoder-decoder"]
        XCTAssertTrue(encoderDecoderRoute.waitForExistence(timeout: 5))
        XCTAssertTrue(encoderDecoderRoute.label.contains("第 5 步：编码器—解码器"))
        encoderDecoderRoute.click()

        let loadEncoderDecoderExample = app.buttons["data-encoder-decoder-load-example"]
        XCTAssertTrue(loadEncoderDecoderExample.waitForExistence(timeout: 5))
        loadEncoderDecoderExample.click()

        let save = app.buttons["data-encoder-decoder-save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        XCTAssertEqual(save.label, "保存配置")
        let addLayer = app.buttons["data-encoder-decoder-add-layer"]
        XCTAssertTrue(addLayer.waitForExistence(timeout: 5))
        XCTAssertEqual(addLayer.label, "复制一层")
        let evaluate = app.buttons["data-encoder-decoder-evaluate"]
        XCTAssertTrue(evaluate.waitForExistence(timeout: 5))
        XCTAssertEqual(evaluate.label, "保存并计算解码器")

        for (identifier, expectedName) in [
            ("data-encoder-decoder-encoder-position-toggle", "编码器输入加入正弦位置编码"),
            ("data-encoder-decoder-encoder-causal-toggle", "编码器各层使用因果可见范围"),
            ("data-encoder-decoder-decoder-position-toggle", "解码器输入加入正弦位置编码"),
        ] {
            let control = app.descendants(matching: .any)[identifier]
            XCTAssertTrue(control.waitForExistence(timeout: 5), identifier)
            XCTAssertEqual(control.label, expectedName)
            XCTAssertTrue(app.descendants(matching: .any)[expectedName].exists, expectedName)
        }

        XCTAssertTrue(app.buttons["增加自注意力头"].exists)
        XCTAssertTrue(app.buttons["增加交叉注意力头"].exists)
    }

    @MainActor
    func testCrossAttentionHidesResultsUntilChangedDraftIsRecomputed() throws {
        let app = XCUIApplication()
        app.launch()
        defer { app.terminate() }

        let dataLink = app.buttons["Data"]
        XCTAssertTrue(dataLink.waitForExistence(timeout: 5))
        dataLink.click()

        let attentionRoute = app.buttons["data-ai-learning-attention"]
        XCTAssertTrue(attentionRoute.waitForExistence(timeout: 5))
        attentionRoute.click()

        let loadExample = app.buttons["data-cross-attention-load-example"]
        XCTAssertTrue(loadExample.waitForExistence(timeout: 5))
        loadExample.click()

        let evaluate = app.buttons["data-cross-attention-evaluate"]
        XCTAssertTrue(evaluate.waitForExistence(timeout: 5))
        evaluate.click()

        let results = app.descendants(matching: .any)["data-cross-attention-results"].firstMatch
        XCTAssertTrue(results.waitForExistence(timeout: 5))
        let originalResult = results.label
        XCTAssertTrue(originalResult.contains("[0.80222, 0.59889]"), originalResult)

        let queryEditor = app.textViews["查询序列 Xq"]
        XCTAssertTrue(queryEditor.waitForExistence(timeout: 5))
        queryEditor.click()
        queryEditor.typeKey("a", modifierFlags: .command)
        queryEditor.typeText("5, 0\n0, 1")

        let draftNotice = app.staticTexts["data-cross-attention-draft-notice"]
        XCTAssertTrue(draftNotice.waitForExistence(timeout: 5))
        XCTAssertFalse(results.exists, "Results from the saved Study must be hidden while the local draft differs.")

        app.buttons["data-cross-attention-save"].click()
        XCTAssertTrue(draftNotice.waitForNonExistence(timeout: 5))
        XCTAssertFalse(results.exists, "Saving a changed Study must not restore its stale derived result.")

        evaluate.click()
        XCTAssertTrue(results.waitForExistence(timeout: 5))
        XCTAssertFalse(results.label.contains("[0.80222, 0.59889]"), results.label)
    }

    @MainActor
    func testDecoderOutputProjectionDraftInvalidatesAndRecomputes() throws {
        let app = XCUIApplication()
        app.launch()
        defer { app.terminate() }

        let dataLink = app.buttons["Data"]
        XCTAssertTrue(dataLink.waitForExistence(timeout: 5))
        dataLink.click()

        let decoderRoute = app.buttons["data-ai-learning-encoder-decoder"]
        XCTAssertTrue(decoderRoute.waitForExistence(timeout: 5))
        decoderRoute.click()

        let loadExample = app.buttons["data-encoder-decoder-load-example"]
        XCTAssertTrue(loadExample.waitForExistence(timeout: 5))
        loadExample.click()

        let projectionHeading = app.staticTexts["输出映射与候选分布"]
        XCTAssertTrue(projectionHeading.waitForExistence(timeout: 5))
        projectionHeading.click()

        let candidateLabels = app.textFields["data-encoder-decoder-output-candidate-labels"]
        XCTAssertTrue(candidateLabels.waitForExistence(timeout: 5))
        let weights = app.textFields["data-encoder-decoder-output-weights"]
        XCTAssertTrue(weights.waitForExistence(timeout: 5))

        let evaluate = app.buttons["data-encoder-decoder-evaluate"]
        XCTAssertTrue(evaluate.waitForExistence(timeout: 5))
        evaluate.click()
        let result = app.descendants(matching: .any)["data-encoder-decoder-output-projection-result"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 10))
        let original = result.label
        XCTAssertTrue(original.contains("候选 A"), original)
        XCTAssertTrue(original.contains("候选 B"), original)

        candidateLabels.click()
        candidateLabels.typeKey("a", modifierFlags: .command)
        candidateLabels.typeText("manual-left, manual-right")

        let draftNotice = app.staticTexts["data-encoder-decoder-draft-notice"]
        XCTAssertTrue(draftNotice.waitForExistence(timeout: 5))
        XCTAssertFalse(result.exists, "A result from the prior saved output mapping must be hidden while the draft changes.")

        weights.click()
        weights.typeKey("a", modifierFlags: .command)
        weights.typeText("0, 1\n1, 0")
        evaluate.click()

        XCTAssertTrue(result.waitForExistence(timeout: 10))
        XCTAssertTrue(result.label.contains("manual-left"), result.label)
        XCTAssertTrue(result.label.contains("manual-right"), result.label)
        XCTAssertNotEqual(result.label, original, "Recomputed output must reflect the changed manual candidates and weights.")
    }

    @MainActor
    func testSavedTwoLayerDecoderDocumentReopensAndRecomputes() throws {
        guard let documentPath = ProcessInfo.processInfo.environment["EMATHICA_GOAL1_DECODER_REOPEN_DOCUMENT"] else {
            throw XCTSkip("Set EMATHICA_GOAL1_DECODER_REOPEN_DOCUMENT to the saved .emathica acceptance document.")
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: documentPath), documentPath)

        let app = XCUIApplication()
        app.launch()
        defer { app.terminate() }

        let dataLink = app.buttons["Data"]
        XCTAssertTrue(dataLink.waitForExistence(timeout: 10))
        dataLink.click()

        let openDocument = app.buttons["data-open-document"]
        XCTAssertTrue(openDocument.waitForExistence(timeout: 10))
        openDocument.click()
        let replaceDocument = app.buttons["action-button-1"]
        XCTAssertTrue(replaceDocument.waitForExistence(timeout: 5))
        replaceDocument.click()

        app.typeKey("g", modifierFlags: [.command, .shift])
        let pathField = app.textFields["PathTextField"]
        XCTAssertTrue(pathField.waitForExistence(timeout: 5))
        pathField.click()
        pathField.typeKey("a", modifierFlags: .command)
        let documentURL = URL(fileURLWithPath: documentPath)
        pathField.typeText(documentURL.deletingLastPathComponent().path)
        pathField.typeKey(.return, modifierFlags: [])

        let documentName = documentURL.lastPathComponent
        let documentRow = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@ OR identifier CONTAINS %@", documentName, documentName))
            .firstMatch
        XCTAssertTrue(documentRow.waitForExistence(timeout: 15), "The selected directory should list the saved decoder document.")
        documentRow.click()

        let confirmOpen = app.buttons["OKButton"]
        XCTAssertTrue(confirmOpen.waitForExistence(timeout: 5))
        confirmOpen.click()

        let decoderRoute = app.buttons["data-ai-learning-encoder-decoder"]
        XCTAssertTrue(decoderRoute.waitForExistence(timeout: 15))
        decoderRoute.click()

        let secondLayerBias = app.textFields["data-encoder-decoder-layer-1-ffn-output-bias"]
        XCTAssertTrue(secondLayerBias.waitForExistence(timeout: 10))
        let restoredBias = secondLayerBias.value as? String ?? secondLayerBias.label
        XCTAssertTrue(restoredBias.contains("0.25"), restoredBias)
        XCTAssertTrue(restoredBias.contains("-0.15"), restoredBias)

        let selectedRow = app.descendants(matching: .any)["data-encoder-decoder-selected-row"].firstMatch
        XCTAssertTrue(selectedRow.waitForExistence(timeout: 5))
        XCTAssertTrue(selectedRow.label.contains("位置 2"), selectedRow.label)

        let outputProjection = app.descendants(matching: .any)["data-encoder-decoder-output-projection-result"].firstMatch
        XCTAssertTrue(outputProjection.waitForExistence(timeout: 15), "Restored saved Study must recompute its output projection.")
        XCTAssertTrue(app.staticTexts["data-encoder-decoder-output-label-0"].exists)
        XCTAssertTrue(app.staticTexts["data-encoder-decoder-output-label-1"].exists)
    }

    @MainActor
    func testLaunchPerformance() throws {
        // This measures how long it takes to launch your application.
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            XCUIApplication().launch()
        }
    }
}
