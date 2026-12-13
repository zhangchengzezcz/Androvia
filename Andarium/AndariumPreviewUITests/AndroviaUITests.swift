// SPDX-License-Identifier: GPL-2.0-or-later

import XCTest

final class OrbitoUITests: XCTestCase {
    @MainActor
    private func launch(_ screen: String) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN",
                               "-screen", screen, "-orbitoDisks", "YES", "-orbitoFixture", "NO"]
        app.launch()
        return app
    }

    @MainActor
    func testSlideToInstall() {
        let app = launch("welcome")
        app.buttons["orbito-recovery"].firstMatch.tap()
        func openConfirmation() {
            app.buttons["从网址安装更新"].firstMatch.tap()
            let entry = app.alerts.textFields.firstMatch
            XCTAssertTrue(entry.waitForExistence(timeout: 5))
            entry.tap()
            entry.typeText("https://example.invalid/test.zip")
            app.alerts.buttons["下一步"].firstMatch.tap()
        }
        openConfirmation()
        let slider = app.descendants(matching: .any)["orbito-slide"].firstMatch
        XCTAssertTrue(slider.waitForExistence(timeout: 6))
        capture("Install-Confirmation")
        let thumb = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5))
        thumb.press(forDuration: 0.15, thenDragTo: slider.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.5)))
        XCTAssertTrue(slider.exists)
        app.buttons["取消"].firstMatch.tap()
        XCTAssertTrue(slider.waitForNonExistence(timeout: 5))
        openConfirmation()
        XCTAssertTrue(slider.waitForExistence(timeout: 6))
        thumb.press(forDuration: 0.15, thenDragTo: slider.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.5)))
        XCTAssertTrue(slider.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.alerts["无法完成操作"].waitForExistence(timeout: 35))
    }

    @MainActor
    func testCancelBootLock() {
        let app = launch("welcome")
        app.buttons["orbito-recovery"].firstMatch.tap()
        XCTAssertTrue(app.buttons["orbito-tile-folder.fill"].firstMatch.waitForExistence(timeout: 6))
        app.swipeUp()
        capture("Boot-Lock")
        let toggle = app.descendants(matching: .any)["androvia-boot-lock"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 8))
        if !toggle.isHittable { app.swipeUp() }
        let before = toggle.value as? String
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5))
        app.alerts.buttons["取消"].firstMatch.tap()
        XCTAssertEqual(toggle.value as? String, before)
    }

    @MainActor
    func testSetup() {
        let app = launch("welcome")
        for name in ["cpu", "bag", "folder", "create"] {
            XCTAssertTrue(app.buttons["orbito-" + name].firstMatch.waitForExistence(timeout: 12))
        }
        app.buttons["orbito-recovery"].firstMatch.tap()
        XCTAssertTrue(app.buttons["orbito-tile-folder.fill"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["orbito-tile-play.fill"].firstMatch.isEnabled)
        if !app.buttons["orbito-system-factory"].firstMatch.exists { app.swipeUp() }
        XCTAssertTrue(app.buttons["orbito-system-factory"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["完成"].firstMatch.tap()
        app.buttons["orbito-create"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars.count > 0)
    }

    @MainActor
    func testSwitchInstalledImageAndReturn() throws {
        let app = launch("welcome")
        app.buttons["orbito-recovery"].firstMatch.tap()
        let play = app.buttons["orbito-system-b3154c32"].firstMatch
        try XCTSkipUnless(play.waitForExistence(timeout: 6), "Stage the approved ZIP with -orbitoFixture YES first")
        if !play.isSelected {
            play.tap()
            app.alerts.buttons["切换系统"].firstMatch.tap()
        } else {
            app.buttons["完成"].firstMatch.tap()
        }
        XCTAssertTrue(app.staticTexts["LineageOS 24 · Google Play"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["orbito-recovery"].firstMatch.tap()
        app.buttons["orbito-system-factory"].firstMatch.tap()
        app.alerts.buttons["切换系统"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["LineageOS 24 · 原版"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    @MainActor
    func testHighlights() {
        let app = launch("androvia-highlights")
        let button = app.buttons["highlights-continue"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 8))
        capture("Highlights")
        button.tap()
        XCTAssertTrue(button.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testRenewalRequiresProfile() {
        let app = launch("info")
        let link = app.buttons["androvia-renewal"].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 8))
        link.tap()
        let account = app.textFields["Apple 账户"].firstMatch
        XCTAssertTrue(account.waitForExistence(timeout: 6))
        capture("Renewal")
        app.swipeUp()
        let renew = app.buttons["续签 Androvia"].firstMatch
        XCTAssertTrue(renew.waitForExistence(timeout: 5))
        XCTAssertFalse(renew.isEnabled)
    }

    @MainActor
    func testCredits() {
        let app = launch("info-acknowledgements")
        let credits = app.buttons["orbito-credits"].firstMatch
        XCTAssertTrue(credits.waitForExistence(timeout: 10))
        credits.tap()
        XCTAssertTrue(app.staticTexts["虚拟机与系统"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Yi Xie")).firstMatch.exists)
    }

    @MainActor
    func testPowerMenu() {
        let app = launch("settings")
        let menu = app.buttons["orbito-power"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 12))
        menu.tap()
        for id in ["system", "recovery", "shutdown"] {
            let option = app.buttons["orbito-power-" + id].firstMatch
            XCTAssertTrue(option.waitForExistence(timeout: 6))
            option.tap()
            XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 4))
            app.alerts.buttons["取消"].firstMatch.tap()
        }
    }

    @MainActor
    func testRecoveryDashboard() {
        let app = launch("home")
        let recovery = app.buttons["orbito-recovery"].firstMatch
        XCTAssertTrue(recovery.waitForExistence(timeout: 12))
        recovery.tap()
        for id in ["folder.fill", "clock.arrow.circlepath", "play.fill", "wrench.and.screwdriver.fill"] {
            XCTAssertTrue(app.buttons["orbito-tile-" + id].firstMatch.waitForExistence(timeout: 5))
        }
        capture("Androvia-Recovery")
    }

    @MainActor
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testRecoveryPad() {
        let app = launch("recovery")
        let down = app.buttons["下移"].firstMatch
        XCTAssertTrue(down.waitForExistence(timeout: 12))
        capture("Lineage-Recovery")
        down.tap()
        app.buttons["上移"].firstMatch.tap()
        app.buttons["收起按键"].firstMatch.tap()
        XCTAssertTrue(app.buttons["展开按键"].firstMatch.waitForExistence(timeout: 4))
    }
}
