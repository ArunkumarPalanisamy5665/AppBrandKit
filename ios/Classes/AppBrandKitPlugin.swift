import Flutter
import UIKit

public class AppBrandKitPlugin: NSObject, FlutterPlugin {
  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "app_brand_kit", binaryMessenger: registrar.messenger())
    let instance = AppBrandKitPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "isSupported":
      if #available(iOS 10.3, *) {
        result(UIApplication.shared.supportsAlternateIcons)
      } else {
        result(false)
      }

    case "getCurrentIcon":
      if #available(iOS 10.3, *) {
        result(UIApplication.shared.alternateIconName)
      } else {
        result(nil)
      }

    case "setIcon":
      guard #available(iOS 10.3, *) else {
        result(FlutterError(code: "UNSUPPORTED", message: "Alternate icons require iOS 10.3+", details: nil))
        return
      }
      guard UIApplication.shared.supportsAlternateIcons else {
        result(FlutterError(code: "UNSUPPORTED", message: "Alternate icons are not supported on this device", details: nil))
        return
      }
      let args = call.arguments as? [String: Any]
      let iconName = args?["iconName"] as? String

      UIApplication.shared.setAlternateIconName(iconName) { error in
        if let error = error {
          result(FlutterError(code: "SET_ICON_FAILED", message: error.localizedDescription, details: nil))
        } else {
          result(nil)
        }
      }

    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
