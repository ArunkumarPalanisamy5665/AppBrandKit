import Cocoa
import FlutterMacOS
import XCTest
@testable import app_brand_kit

class RunnerTests: XCTestCase {
  private let defaultsKey = "app_brand_kit.current_icon"

  override func setUp() {
    super.setUp()
    UserDefaults.standard.removeObject(forKey: defaultsKey)
    NSApplication.shared.applicationIconImage = nil
  }

  override func tearDown() {
    UserDefaults.standard.removeObject(forKey: defaultsKey)
    NSApplication.shared.applicationIconImage = nil
    super.tearDown()
  }

  private func invoke(_ plugin: AppBrandKitPlugin, _ method: String, _ args: Any? = nil) -> Any? {
    let exp = expectation(description: method)
    var out: Any?
    plugin.handle(FlutterMethodCall(methodName: method, arguments: args)) { res in
      out = res
      exp.fulfill()
    }
    wait(for: [exp], timeout: 5.0)
    return out
  }

  func testMacosCapabilitiesAndLifecycle() {
    let plugin = AppBrandKitPlugin()

    // 1. Capabilities
    let caps = invoke(plugin, "getCapabilities") as? [String: Any]
    XCTAssertNotNil(caps)
    XCTAssertEqual(caps?["platform"] as? String, "macos")
    XCTAssertEqual(caps?["dockIcon"] as? String, "supported")
    XCTAssertEqual(caps?["launcherIcon"] as? String, "unsupported")
    XCTAssertEqual(caps?["supportsPersistence"] as? Bool, true)
    XCTAssertEqual(caps?["requiresRestart"] as? Bool, false)

    // 2. First launch initialize -> unchanged
    let defaultIconTiff = NSApplication.shared.applicationIconImage?.tiffRepresentation
    let init1 = invoke(plugin, "initialize") as? [String: Any]
    XCTAssertEqual(init1?["status"] as? String, "unchanged")
    XCTAssertNil(invoke(plugin, "getCurrentIcon"))

    // 3. Switch to pizza -> applied + live AppKit icon differs from default
    let switchPizza = invoke(plugin, "setIconWithResult", ["iconName": "pizza"]) as? [String: Any]
    XCTAssertEqual(switchPizza?["status"] as? String, "applied")
    XCTAssertEqual(switchPizza?["persistedIcon"] as? String, "pizza")
    XCTAssertEqual(switchPizza?["osVerified"] as? Bool, true)
    XCTAssertEqual(invoke(plugin, "getCurrentIcon") as? String, "pizza")
    let pizzaAppliedTiff = NSApplication.shared.applicationIconImage?.tiffRepresentation
    XCTAssertNotNil(pizzaAppliedTiff)
    XCTAssertNotEqual(pizzaAppliedTiff, defaultIconTiff)

    // 4. Duplicate request -> unchanged
    let dupPizza = invoke(plugin, "setIconWithResult", ["iconName": "pizza"]) as? [String: Any]
    XCTAssertEqual(dupPizza?["status"] as? String, "unchanged")

    // 4b. External reset of NSApplication.applicationIconImage -> duplicate request re-applies
    NSApplication.shared.applicationIconImage = nil
    let reappliedPizza = invoke(plugin, "setIconWithResult", ["iconName": "pizza"]) as? [String: Any]
    XCTAssertEqual(reappliedPizza?["status"] as? String, "applied")
    XCTAssertEqual(NSApplication.shared.applicationIconImage?.tiffRepresentation, pizzaAppliedTiff)

    // 5. Invalid icon -> failed, persistedIcon remains pizza, live icon unchanged
    let bad = invoke(plugin, "setIconWithResult", ["iconName": "nonexistent_icon"]) as? [String: Any]
    XCTAssertEqual(bad?["status"] as? String, "failed")
    XCTAssertEqual(bad?["persistedIcon"] as? String, "pizza")
    XCTAssertEqual(bad?["osVerified"] as? Bool, false)
    XCTAssertEqual(invoke(plugin, "getCurrentIcon") as? String, "pizza")
    XCTAssertEqual(NSApplication.shared.applicationIconImage?.tiffRepresentation, pizzaAppliedTiff)

    // 6. Rapid consecutive alternate-to-alternate -> burger -> pancake
    let switchBurger = invoke(plugin, "setIconWithResult", ["iconName": "burger"]) as? [String: Any]
    XCTAssertEqual(switchBurger?["status"] as? String, "applied")
    let switchPancake = invoke(plugin, "setIconWithResult", ["iconName": "pancake"]) as? [String: Any]
    XCTAssertEqual(switchPancake?["status"] as? String, "applied")
    XCTAssertEqual(switchPancake?["persistedIcon"] as? String, "pancake")
    let pancakeAppliedTiff = NSApplication.shared.applicationIconImage?.tiffRepresentation
    XCTAssertNotNil(pancakeAppliedTiff)
    XCTAssertNotEqual(pancakeAppliedTiff, pizzaAppliedTiff)
    XCTAssertNotEqual(pancakeAppliedTiff, defaultIconTiff)

    // 7. Simulated termination & relaunch: new plugin instance restores pancake on initialize()
    NSApplication.shared.applicationIconImage = nil
    let relaunchedPlugin = AppBrandKitPlugin()
    let init2 = invoke(relaunchedPlugin, "initialize") as? [String: Any]
    XCTAssertEqual(init2?["status"] as? String, "applied")
    XCTAssertEqual(init2?["appliedIcon"] as? String, "pancake")
    XCTAssertEqual(init2?["osVerified"] as? Bool, true)
    XCTAssertEqual(NSApplication.shared.applicationIconImage?.tiffRepresentation, pancakeAppliedTiff)

    // 8. Corrupted persisted icon -> initialize() reports failed, recovery with setIconWithResult succeeds
    UserDefaults.standard.set("corrupted_missing_icon", forKey: defaultsKey)
    NSApplication.shared.applicationIconImage = nil
    let initCorrupt = invoke(relaunchedPlugin, "initialize") as? [String: Any]
    XCTAssertEqual(initCorrupt?["status"] as? String, "failed")
    XCTAssertEqual(initCorrupt?["osVerified"] as? Bool, false)
    let recovered = invoke(relaunchedPlugin, "setIconWithResult", ["iconName": "burger"]) as? [String: Any]
    XCTAssertEqual(recovered?["status"] as? String, "applied")
    XCTAssertEqual(recovered?["persistedIcon"] as? String, "burger")

    // 9. Reset to default -> restores default app icon
    let reset = invoke(relaunchedPlugin, "setIconWithResult", ["iconName": NSNull()]) as? [String: Any]
    XCTAssertEqual(reset?["status"] as? String, "applied")
    XCTAssertNil(reset?["persistedIcon"] as? String)
    XCTAssertNil(invoke(relaunchedPlugin, "getCurrentIcon"))
    XCTAssertEqual(NSApplication.shared.applicationIconImage?.tiffRepresentation, defaultIconTiff)
  }
}
