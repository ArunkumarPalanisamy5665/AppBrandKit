import Cocoa
import FlutterMacOS

public class AppBrandKitPlugin: NSObject, FlutterPlugin {
  private static let defaultsKey = "app_brand_kit.current_icon"
  private var appliedInSession = false
  private var lastAppliedTiffData: Data?

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "app_brand_kit", binaryMessenger: registrar.messenger)
    let instance = AppBrandKitPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "isSupported":
      result(true)

    case "getCapabilities":
      result([
        "platform": "macos",
        "launcherIcon": "unsupported",
        "dockIcon": "supported",
        "windowIcon": "unsupported",
        "taskbarIcon": "unsupported",
        "browserFavicon": "unsupported",
        "installedPwaIcon": "unsupported",
        "shortcutIcon": "unsupported",
        "immediateSwitch": "supported",
        "deferredSwitch": "unsupported",
        "requiresRestart": false,
        "supportsPersistence": true,
        "notes": "Updates the macOS Dock and Cmd+Tab switcher icon via NSApplication.applicationIconImage. Finder/Launchpad .app bundle icons cannot be modified at runtime due to code signing and App Sandbox."
      ])

    case "initialize":
      let saved = UserDefaults.standard.string(forKey: Self.defaultsKey)
      if let saved = saved, !saved.isEmpty {
        let applyRes = applyIcon(named: saved)
        if let err = applyRes.error {
          result([
            "status": "failed",
            "requestedIcon": saved,
            "persistedIcon": saved,
            "osVerified": false,
            "message": err
          ])
        } else {
          result([
            "status": "applied",
            "requestedIcon": saved,
            "appliedIcon": saved,
            "persistedIcon": saved,
            "osVerified": true,
            "message": "Restored macOS Dock icon."
          ])
        }
      } else {
        result([
          "status": "unchanged",
          "osVerified": true,
          "message": "Default macOS Dock icon active."
        ])
      }

    case "getCurrentIcon":
      let saved = UserDefaults.standard.string(forKey: Self.defaultsKey)
      result((saved?.isEmpty ?? true) ? nil : saved)

    case "setIconWithResult", "setIcon":
      let isDetailed = call.method == "setIconWithResult"
      let args = call.arguments as? [String: Any]
      let rawName = args?["iconName"] as? String
      let iconName = (rawName?.isEmpty ?? true) ? nil : rawName
      let savedRaw = UserDefaults.standard.string(forKey: Self.defaultsKey)
      let currentSaved = (savedRaw?.isEmpty ?? true) ? nil : savedRaw

      let isNativeSynced = appliedInSession &&
        (lastAppliedTiffData == nil ||
          NSApplication.shared.applicationIconImage?.tiffRepresentation == lastAppliedTiffData)

      if isDetailed && currentSaved == iconName && isNativeSynced {
        result([
          "status": "unchanged",
          "requestedIcon": iconName as Any,
          "appliedIcon": currentSaved as Any,
          "persistedIcon": currentSaved as Any,
          "osVerified": true,
          "message": iconName == nil
            ? "Default macOS Dock icon is already active."
            : "macOS Dock icon '\(iconName!)' is already active."
        ])
        return
      }

      let applyRes = applyIcon(named: iconName)
      if let err = applyRes.error {
        if isDetailed {
          result([
            "status": "failed",
            "requestedIcon": iconName as Any,
            "persistedIcon": currentSaved as Any,
            "osVerified": false,
            "message": err
          ])
        } else {
          result(FlutterError(code: "SET_ICON_FAILED", message: err, details: nil))
        }
        return
      }

      if let iconName = iconName {
        UserDefaults.standard.set(iconName, forKey: Self.defaultsKey)
      } else {
        UserDefaults.standard.removeObject(forKey: Self.defaultsKey)
      }

      if isDetailed {
        result([
          "status": "applied",
          "requestedIcon": iconName as Any,
          "appliedIcon": iconName as Any,
          "persistedIcon": iconName as Any,
          "osVerified": true,
          "message": iconName == nil
            ? "Restored default macOS Dock icon."
            : "Updated macOS Dock icon to '\(iconName!)'."
        ])
      } else {
        result(nil)
      }

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func applyIcon(named iconName: String?) -> (ok: Bool, error: String?) {
    let setOnMain: (NSImage?) -> Void = { image in
      if Thread.isMainThread {
        NSApplication.shared.applicationIconImage = image
      } else {
        DispatchQueue.main.sync {
          NSApplication.shared.applicationIconImage = image
        }
      }
    }

    guard let iconName = iconName else {
      setOnMain(nil)
      appliedInSession = true
      lastAppliedTiffData = NSApplication.shared.applicationIconImage?.tiffRepresentation
      return (true, nil)
    }

    guard let iconPath = resolveIconPath(named: iconName),
          let image = NSImage(contentsOfFile: iconPath) else {
      return (
        false,
        "Bundled macOS alternate icon '\(iconName).png' not found in AlternateIcons/. Run `dart run app_brand_kit` first."
      )
    }

    setOnMain(image)
    appliedInSession = true
    lastAppliedTiffData = NSApplication.shared.applicationIconImage?.tiffRepresentation
    return (true, nil)
  }

  private func resolveIconPath(named iconName: String) -> String? {
    if let path = Bundle.main.path(forResource: iconName, ofType: "png", inDirectory: "AlternateIcons") {
      return path
    }
    if let resPath = Bundle.main.resourcePath {
      let direct = (resPath as NSString).appendingPathComponent("AlternateIcons/\(iconName).png")
      if FileManager.default.fileExists(atPath: direct) {
        return direct
      }
    }
    return nil
  }
}
