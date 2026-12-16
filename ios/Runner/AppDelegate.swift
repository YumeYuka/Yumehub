import CFNetwork
import Network
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let networkMonitor = NWPathMonitor()

  private static func proxySettings() -> [String: Any]? {
    guard let settings = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any] else {
      return nil
    }
    let common = settings["ExceptionsList"] as? [String] ?? []
    let excludeSimple = (settings["ExcludeSimpleHostnames"] as? NSNumber)?.boolValue == true
    // A proxy is an atomic host/port pair. Never combine a partial HTTPS
    // configuration with the HTTP port or reuse HTTPS for cleartext URLs.
    func endpoint(_ scheme: String) -> [String: Any]? {
      guard (settings[scheme + "Enable"] as? NSNumber)?.boolValue == true,
            let host = settings[scheme + "Proxy"] as? String, !host.isEmpty,
            let port = settings[scheme + "Port"] as? NSNumber,
            (1...65535).contains(port.intValue) else { return nil }
      let exceptions = settings[scheme + "ExceptionsList"] as? [String] ?? []
      return ["host": host, "port": port.intValue, "exclude": common + exceptions,
              "excludeSimple": excludeSimple]
    }
    var routes: [String: Any] = [:]
    let http = endpoint("HTTP")
    routes["http"] = http
    // A shared Wi-Fi proxy may only publish the HTTP settings.
    routes["https"] = settings["HTTPSEnable"] == nil ? http : endpoint("HTTPS")
    return routes.isEmpty ? nil : routes
  }

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "yumehub/network", binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      guard call.method == "current" else { result(FlutterMethodNotImplemented); return }
      result(AppDelegate.proxySettings())
    }
    networkMonitor.pathUpdateHandler = { _ in
      channel.invokeMethod("changed", arguments: AppDelegate.proxySettings())
    }
    networkMonitor.start(queue: .main)
  }
}
