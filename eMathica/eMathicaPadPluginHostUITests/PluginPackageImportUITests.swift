import XCTest

@MainActor
final class PluginPackageImportUITests: XCTestCase {
    func testImportButtonOpensAndCancelsSystemFilePicker() {
        let app = XCUIApplication()
        app.launchArguments.append("-reset-plugin-import-store")
        app.launch()
        defer { app.terminate() }

        let importButton = app.buttons["plugin-package-import-button"]
        XCTAssertTrue(importButton.waitForExistence(timeout: 10))
        importButton.tap()

        let localizedCancelButton = app.buttons["取消"]
        let englishCancelButton = app.buttons["Cancel"]
        let pickerWasPresented = localizedCancelButton.waitForExistence(timeout: 5)
            || englishCancelButton.waitForExistence(timeout: 1)
        XCTAssertTrue(pickerWasPresented, "The system file picker should present a cancel action.")

        if localizedCancelButton.exists {
            localizedCancelButton.tap()
        } else {
            englishCancelButton.tap()
        }

        XCTAssertTrue(importButton.waitForExistence(timeout: 5))
        XCTAssertFalse(localizedCancelButton.exists || englishCancelButton.exists)
    }

    func testFilesPickerImportsPackageFromHostDocuments() throws {
        let app = try makeAppWithTestPackage(inspectFixtureDirectly: false)
        app.launch()
        defer { app.terminate() }

        app.buttons["plugin-package-import-button"].tap()
        var packageFile = app.cells.matching(
            NSPredicate(format: "identifier CONTAINS %@", "PluginImportUITest.emugin")
        ).firstMatch
        if !packageFile.waitForExistence(timeout: 3) {
            let onMyIPad = app.cells["DOC.sidebar.item.我的iPad"]
            if onMyIPad.waitForExistence(timeout: 5) {
                onMyIPad.tap()
            }
            let hostAppFolder = app.cells.matching(
                NSPredicate(format: "identifier CONTAINS[c] %@", "eMathicaPadPluginHost, Container")
            ).firstMatch
            XCTAssertTrue(hostAppFolder.waitForExistence(timeout: 10), "The host app's Files folder should be available.\n\(app.debugDescription)")
            hostAppFolder.tap()
            packageFile = app.cells.matching(
                NSPredicate(format: "identifier CONTAINS %@", "PluginImportUITest.emugin")
            ).firstMatch
        }
        guard packageFile.waitForExistence(timeout: 10) else {
            XCTFail("The seeded package should appear in the system Files picker.\n\(app.debugDescription)")
            return
        }
        packageFile.doubleTap()

        let packageName = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "iPad 插件导入验收")
        ).firstMatch
        XCTAssertTrue(packageName.waitForExistence(timeout: 15), "The selected file should be statically inspected.")
        XCTAssertTrue(app.buttons["暂不信任"].waitForExistence(timeout: 10), "Import must stop at the trust prompt.")
        app.buttons["暂不信任"].tap()
        XCTAssertFalse(app.buttons["安装插件…"].isEnabled, "Declining trust must keep installation disabled.")
    }

    func testFilesPickerImportsPackageFromAnotherAppDocuments() throws {
        let app = try makeAppWithTestPackage(inspectFixtureDirectly: false)
        app.launch()
        defer { app.terminate() }

        app.buttons["plugin-package-import-button"].tap()

        let packageInCurrentFolder = app.cells.matching(
            NSPredicate(format: "identifier CONTAINS %@", "PluginSourceFixture.emugin")
        ).firstMatch
        if !packageInCurrentFolder.waitForExistence(timeout: 3) {
            let browse = app.buttons.matching(
                NSPredicate(format: "label CONTAINS[c] %@", "浏览")
            ).firstMatch
            let englishBrowse = app.buttons.matching(
                NSPredicate(format: "label CONTAINS[c] %@", "Browse")
            ).firstMatch
            if browse.exists {
                browse.tap()
            } else if englishBrowse.exists {
                englishBrowse.tap()
            }
        }

        let onMyIPad = app.cells["DOC.sidebar.item.我的iPad"]
        let englishOnMyIPad = app.cells.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "On My iPad")
        ).firstMatch
        if onMyIPad.waitForExistence(timeout: 5) {
            onMyIPad.tap()
        } else if englishOnMyIPad.exists {
            englishOnMyIPad.tap()
        }

        let sourceAppFolder = app.cells.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "PluginSourceFixture")
        ).firstMatch
        guard sourceAppFolder.waitForExistence(timeout: 10) else {
            throw XCTSkip("Install the temporary PluginSourceFixture File Sharing app to exercise a second app's security-scoped Documents URL.\n\(app.debugDescription)")
        }
        sourceAppFolder.tap()

        let packageFile = app.cells.matching(
            NSPredicate(format: "identifier CONTAINS %@", "PluginSourceFixture.emugin")
        ).firstMatch
        XCTAssertTrue(packageFile.waitForExistence(timeout: 10), "The package should be listed in the source app's Documents folder.\n\(app.debugDescription)")
        packageFile.doubleTap()

        let packageName = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "iPad 插件导入验收")
        ).firstMatch
        XCTAssertTrue(packageName.waitForExistence(timeout: 15), "The external file should be staged and statically inspected.")
        XCTAssertTrue(app.buttons["暂不信任"].waitForExistence(timeout: 10), "Import must stop at the trust prompt.")
        app.buttons["暂不信任"].tap()
        XCTAssertFalse(app.buttons["安装插件…"].isEnabled, "Declining trust must keep installation disabled.")
    }

    func testInspectingPackageShowsPreviewAndStopsAtTrustPrompt() throws {
        let app = try makeAppWithTestPackage()
        app.launch()
        defer { app.terminate() }
        selectTestPackage(in: app)

        let packageName = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "iPad 插件导入验收")
        ).firstMatch
        guard packageName.waitForExistence(timeout: 15) else {
            XCTFail("The selected package should render its preview before any trust decision.")
            return
        }

        // iPad exposes the confirmationDialog title as a popover/sheet label,
        // while its actions remain queryable as buttons.
        let declineTrust = app.buttons["暂不信任"]
        guard declineTrust.waitForExistence(timeout: 10) else {
            XCTFail("Importing an unknown package should show its trust prompt.")
            return
        }
        declineTrust.tap()

        let requestTrust = app.buttons["仅信任当前文件…"]
        XCTAssertTrue(requestTrust.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["安装插件…"].isEnabled, "Declining trust must keep installation disabled.")
    }

    func testTrustingAndInstallingSelectedPackage() throws {
        let app = try makeAppWithTestPackage()
        app.launch()
        defer { app.terminate() }
        selectTestPackage(in: app)

        XCTAssertTrue(app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "iPad 插件导入验收")
        ).firstMatch.waitForExistence(timeout: 15))

        let fileTrust = app.buttons["仅信任当前文件"]
        XCTAssertTrue(fileTrust.waitForExistence(timeout: 10), "The unknown package should require explicit file-level trust.")
        fileTrust.tap()

        let installButton = app.buttons["安装插件…"]
        XCTAssertTrue(installButton.waitForExistence(timeout: 10))
        XCTAssertTrue(installButton.isEnabled)
        installButton.tap()

        XCTAssertTrue(app.buttons["更新插件…"].waitForExistence(timeout: 15), "A trusted package should install into the iPad host library.")
        XCTAssertTrue(app.staticTexts["当前已安装版本：1.0.0"].exists)
        scrollToWorkflowControls(in: app)
        let runWorkflowButton = app.buttons["plugin-workflow-run-button"]
        XCTAssertTrue(runWorkflowButton.waitForExistence(timeout: 10))
        XCTAssertFalse(runWorkflowButton.isEnabled, "The host must not invent a binding for a required capability.")
        XCTAssertTrue(app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "宿主尚未提供必需能力")
        ).firstMatch.exists)
    }

    func testInstalledWorkflowRequiresAndUsesOneRunCapabilityApproval() throws {
        let app = try makeAppWithTestPackage(enableWorkflowUITestCapability: true)
        app.launch()
        defer { app.terminate() }
        selectTestPackage(in: app)
        trustAndInstallSelectedPackage(in: app)

        scrollToWorkflowControls(in: app)
        let runWorkflowButton = app.buttons["plugin-workflow-run-button"]
        XCTAssertTrue(runWorkflowButton.waitForExistence(timeout: 10))
        XCTAssertTrue(runWorkflowButton.isEnabled)

        runWorkflowButton.tap()
        let authorizeOnceButton = app.buttons["plugin-workflow-run-confirm"]
        XCTAssertTrue(authorizeOnceButton.waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@", "只返回固定测试文本")
        ).firstMatch.exists)

        // iPad presents confirmationDialog as a popover and omits its cancel
        // button from the popover action list; tapping outside dismisses it.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.95)).tap()
        XCTAssertFalse(authorizeOnceButton.waitForExistence(timeout: 1))
        XCTAssertFalse(app.staticTexts["plugin-workflow-run-status"].exists)

        runWorkflowButton.tap()
        XCTAssertTrue(authorizeOnceButton.waitForExistence(timeout: 10), "Each invocation must request fresh capability approval.")
        authorizeOnceButton.tap()

        let workflowStatus = app.staticTexts["plugin-workflow-run-status"]
        XCTAssertTrue(workflowStatus.waitForExistence(timeout: 15))
        XCTAssertTrue(workflowStatus.label.contains("completed"))
        XCTAssertTrue(workflowStatus.label.contains("1/1"))
        let workflowResult = app.staticTexts["plugin-workflow-run-result"]
        XCTAssertTrue(workflowResult.waitForExistence(timeout: 10))
        XCTAssertTrue(workflowResult.label.contains("test capability completed"))

        runWorkflowButton.tap()
        XCTAssertTrue(authorizeOnceButton.waitForExistence(timeout: 10), "A previous approval must not silently authorize a later run.")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.95)).tap()
    }

    func testRealPackageCapabilitiesComposeAcrossWorkflowSteps() throws {
        let app = try makeAppWithTestPackage(fixtureName: "PluginMathWorkflowUITest")
        app.launch()
        defer { app.terminate() }
        selectTestPackage(in: app, displayName: "iPad 数学包组合验收")
        trustAndInstallSelectedPackage(in: app)

        scrollToWorkflowControls(in: app)
        let runWorkflowButton = app.buttons["plugin-workflow-run-button"]
        XCTAssertTrue(runWorkflowButton.waitForExistence(timeout: 10))
        XCTAssertTrue(runWorkflowButton.isEnabled, "The real symbolic and numerical package adapters should satisfy both declared operations.")
        runWorkflowButton.tap()

        let authorizeOnceButton = app.buttons["plugin-workflow-run-confirm"]
        XCTAssertTrue(authorizeOnceButton.waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@", "符号求导")
        ).firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@", "实数数值求值")
        ).firstMatch.exists)
        authorizeOnceButton.tap()

        let workflowStatus = app.staticTexts["plugin-workflow-run-status"]
        XCTAssertTrue(workflowStatus.waitForExistence(timeout: 15))
        XCTAssertTrue(workflowStatus.label.contains("completed"))
        XCTAssertTrue(workflowStatus.label.contains("2/2"))
        let workflowResult = app.staticTexts["plugin-workflow-run-result"]
        XCTAssertTrue(workflowResult.waitForExistence(timeout: 10))
        XCTAssertTrue(workflowResult.label.contains("\"kind\" : \"value\""))
        XCTAssertTrue(workflowResult.label.contains("\"value\" : 6"), "d(x²)/dx evaluated at x = 3 should produce 6.")
    }

    func testManualFileTrustPersistsAcrossHostRestartWithoutReprompt() throws {
        let app = try makeAppWithTestPackage()
        app.launch()
        defer { app.terminate() }
        selectTestPackage(in: app)

        XCTAssertTrue(app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "iPad 插件导入验收")
        ).firstMatch.waitForExistence(timeout: 15))

        let trustPromptDecline = app.buttons["暂不信任"]
        if !trustPromptDecline.waitForExistence(timeout: 8) {
            let requestTrust = app.buttons["仅信任当前文件…"]
            XCTAssertTrue(requestTrust.waitForExistence(timeout: 5))
            requestTrust.tap()
        }

        XCTAssertTrue(trustPromptDecline.waitForExistence(timeout: 10))
        let confirmTrust = app.buttons["仅信任当前文件"]
        XCTAssertTrue(confirmTrust.exists)
        confirmTrust.tap()
        XCTAssertTrue(app.staticTexts["此插件已信任"].waitForExistence(timeout: 10))

        app.terminate()
        app.launchArguments = ["-inspect-plugin-import-fixture-directly"]
        app.launchEnvironment = [:]
        app.launch()

        selectTestPackage(in: app)

        XCTAssertTrue(app.staticTexts["此插件已信任"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["撤销信任"].exists)
        XCTAssertFalse(app.buttons["仅信任当前文件…"].exists)
        XCTAssertFalse(app.buttons["暂不信任"].exists)
    }

    func testChangedFileAfterManualTrustRequiresConfirmationAgain() throws {
        let app = try makeAppWithTestPackage()
        app.launch()
        defer { app.terminate() }
        selectTestPackage(in: app)

        let initialTrustPrompt = app.buttons["暂不信任"]
        XCTAssertTrue(initialTrustPrompt.waitForExistence(timeout: 10))
        let initialTrust = app.buttons["仅信任当前文件"]
        XCTAssertTrue(initialTrust.exists)
        initialTrust.tap()
        XCTAssertTrue(app.staticTexts["此插件已信任"].waitForExistence(timeout: 10))

        let changedFixtureURL = try XCTUnwrap(
            Bundle(for: PluginPackageImportUITests.self)
                .url(forResource: "PluginImportChangedUITest", withExtension: "emugin")
        )
        let changedFixtureData = try Data(contentsOf: changedFixtureURL)
        app.terminate()
        app.launchArguments = [
            "-seed-plugin-import-fixture",
            "-inspect-plugin-import-fixture-directly"
        ]
        app.launchEnvironment = [
            "EMATHICA_PLUGIN_IMPORT_UI_TEST_FIXTURE": changedFixtureData.base64EncodedString()
        ]
        app.launch()

        selectTestPackage(in: app)

        XCTAssertTrue(app.staticTexts["与此前已信任的身份或内容不同"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["确认新身份并信任"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["暂不信任"].exists)
        XCTAssertFalse(app.buttons["安装插件…"].isEnabled)
    }

    private func selectTestPackage(
        in app: XCUIApplication,
        displayName: String = "iPad 插件导入验收"
    ) {
        XCTAssertTrue(app.buttons["plugin-package-import-button"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", displayName)
        ).firstMatch.waitForExistence(timeout: 15))
    }

    private func makeAppWithTestPackage(
        enableWorkflowUITestCapability: Bool = false,
        fixtureName: String = "PluginImportUITest",
        inspectFixtureDirectly: Bool = true
    ) throws -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-reset-plugin-import-store",
            "-seed-plugin-import-fixture"
        ]
        if inspectFixtureDirectly {
            app.launchArguments.append("-inspect-plugin-import-fixture-directly")
        }
        if enableWorkflowUITestCapability {
            app.launchArguments.append("-enable-plugin-workflow-ui-test-capability")
        }
        let fixtureURL = try XCTUnwrap(
            Bundle(for: PluginPackageImportUITests.self)
                .url(forResource: fixtureName, withExtension: "emugin")
        )
        let fixtureData = try Data(contentsOf: fixtureURL)
        app.launchEnvironment["EMATHICA_PLUGIN_IMPORT_UI_TEST_FIXTURE"] = fixtureData.base64EncodedString()
        return app
    }

    private func trustAndInstallSelectedPackage(in app: XCUIApplication) {
        let fileTrust = app.buttons["仅信任当前文件"]
        XCTAssertTrue(fileTrust.waitForExistence(timeout: 10))
        fileTrust.tap()

        let installButton = app.buttons["安装插件…"]
        XCTAssertTrue(installButton.waitForExistence(timeout: 10))
        XCTAssertTrue(installButton.isEnabled)
        installButton.tap()
        XCTAssertTrue(app.buttons["更新插件…"].waitForExistence(timeout: 15))
    }

    private func scrollToWorkflowControls(in app: XCUIApplication) {
        let runButton = app.buttons["plugin-workflow-run-button"]
        for _ in 0..<6 where !runButton.exists {
            app.swipeUp()
        }
        XCTAssertTrue(runButton.waitForExistence(timeout: 5), "The installed workflow controls should appear after scrolling the host page.")
    }

}
