import Flutter
import UIKit
import os.log

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let media = MediaChannel()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    applyBackupPolicy()
    NotificationCenter.default.addObserver(self, selector: #selector(becameActive(_:)),
                                           name: UIApplication.didBecomeActiveNotification, object: nil)
    // A terminated picker cannot reply; clear only the staging area owned by this bridge.
    let exports = FileManager.default.temporaryDirectory.appendingPathComponent("iris-file-exports")
    try? FileManager.default.removeItem(at: exports)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  @objc private func becameActive(_ notification: Notification) { applyBackupPolicy() }

  private func applyBackupPolicy() {
    do { try PrivateStoragePolicy.prepare() }
    catch { os_log("Unable to apply private-directory backup exclusion", type: .error) }
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    media.register(with: engineBridge.applicationRegistrar.messenger())
  }
}

enum PrivateStoragePolicy {
  // Startup can await this check before opening the store and surface any OS failure.
  static func prepare() throws {
    let files = FileManager.default
    let support = try files.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    let iris = support.appendingPathComponent("iris", isDirectory: true)
    try files.createDirectory(at: iris, withIntermediateDirectories: true)
    let library = try files.url(for: .libraryDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    let documents = try files.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    var policy = URLResourceValues()
    policy.isExcludedFromBackup = true
    for var directory in [iris, support, library, documents] {
      try directory.setResourceValues(policy)
      // Re-read via a fresh URL rather than accepting a cached resource value.
      let check = URL(fileURLWithPath: directory.path, isDirectory: true)
      guard try check.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true else {
        throw CocoaError(.fileWriteUnknown)
      }
    }
  }
}
