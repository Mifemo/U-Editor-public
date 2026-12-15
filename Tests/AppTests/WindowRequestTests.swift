import XCTest
@testable import UEditorKit

final class WindowRequestTests: XCTestCase {
    private let keys = [SettingsKey.showWelcomeAtLaunch, SettingsKey.restoreTabsOnLaunch]
    private var saved: [String: Any] = [:]

    override func setUp() {
        super.setUp()
        for key in keys { saved[key] = UserDefaults.standard.object(forKey: key) }
    }

    override func tearDown() {
        for key in keys {
            if let value = saved[key] { UserDefaults.standard.set(value, forKey: key) }
            else { UserDefaults.standard.removeObject(forKey: key) }
        }
        super.tearDown()
    }

    func testRequestsCompareByContent() {
        XCTAssertEqual(WindowRequest.open("/tmp/a.md"), .open("/tmp/a.md"))
        XCTAssertNotEqual(WindowRequest.open("/tmp/a.md"), .open("/tmp/b.md"))
        XCTAssertEqual(WindowRequest.newDocument(nil), .newDocument(nil))
        XCTAssertNotEqual(WindowRequest.newDocument(nil), .newProject)
    }

    func testWelcomeWindowFollowsTheSetting() {
        UserDefaults.standard.set(false, forKey: SettingsKey.restoreTabsOnLaunch)
        UserDefaults.standard.set(true, forKey: SettingsKey.showWelcomeAtLaunch)
        XCTAssertTrue(EditorWindows.showsWelcomeAtLaunch)
        UserDefaults.standard.set(false, forKey: SettingsKey.showWelcomeAtLaunch)
        XCTAssertFalse(EditorWindows.showsWelcomeAtLaunch)
    }

    func testRetiredSettingsAreRemoved() {
        let defaults = UserDefaults(suiteName: "WindowRequestTests.retired")!
        defaults.set(false, forKey: "showToolbar")
        defaults.set("home,files", forKey: "toolbar.hiddenItems")
        defaults.set(300.0, forKey: "layout.sidebarWidth")
        defaults.set(true, forKey: SettingsKey.showStatusBar)
        EditorSettings.removeRetiredSettings(from: defaults)
        XCTAssertNil(defaults.object(forKey: "showToolbar"))
        XCTAssertNil(defaults.object(forKey: "toolbar.hiddenItems"))
        XCTAssertNil(defaults.object(forKey: "layout.sidebarWidth"))
        XCTAssertNotNil(defaults.object(forKey: SettingsKey.showStatusBar))
        defaults.removePersistentDomain(forName: "WindowRequestTests.retired")
    }
}
