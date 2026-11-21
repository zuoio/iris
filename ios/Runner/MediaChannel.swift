import Flutter
import Foundation
import Photos
import UIKit
import UniformTypeIdentifiers

/// One outstanding call owns the system sheet, staged copy, and terminal callback.
final class MediaChannel: NSObject, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
  private let files = FileManager.default
  private var pending: FlutterResult?
  private var picker: UIDocumentPickerViewController?
  private var stage: URL?

  func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "iris/media", binaryMessenger: messenger)
    channel.setMethodCallHandler(handle)
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    if call.method == "preparePrivateStorage" {
      do {
        try PrivateStoragePolicy.prepare()
        result(true)
      } catch {
        result(error("backup_exclusion_failed", "暂时无法保护本地存储，请解锁设备后重试。"))
      }
      return
    }
    guard ["exportFile", "saveToGallery"].contains(call.method) else {
      result(FlutterMethodNotImplemented)
      return
    }
    guard pending == nil else {
      result(error("busy", "请先完成当前保存操作。"))
      return
    }
    guard let args = call.arguments as? [String: Any],
          let path = args["path"] as? String, path.hasPrefix("/"),
          let name = args["name"] as? String, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
          name != ".", name != "..", name.utf8.count <= 255,
          name.rangeOfCharacter(from: CharacterSet(charactersIn: "/\\:").union(.controlCharacters)) == nil,
          let mime = args["mime"] as? String,
          mime.range(of: #"\A[A-Za-z0-9.+_-]+/[A-Za-z0-9.+_-]+\z"#, options: .regularExpression) != nil,
          call.method != "saveToGallery" || mime.hasPrefix("image/") else {
      result(error("invalid_arguments", "文件参数无效。"))
      return
    }
    let source = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath()
    let directories: [FileManager.SearchPathDirectory] = [.documentDirectory, .applicationSupportDirectory, .cachesDirectory]
    let roots = directories.flatMap { files.urls(for: $0, in: .userDomainMask) } + [files.temporaryDirectory]
    guard roots.contains(where: { source.path.hasPrefix($0.standardizedFileURL.resolvingSymlinksInPath().path + "/") }),
          (try? source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
          files.isReadableFile(atPath: source.path) else {
      result(error("source_unavailable", "找不到可读取的原文件。"))
      return
    }
    pending = result
    if call.method == "saveToGallery" {
      savePhoto(source, name: name, mime: mime)
    } else {
      export(source, name: name)
    }
  }

  private func error(_ code: String, _ message: String) -> FlutterError {
    FlutterError(code: code, message: message, details: nil)
  }

  private func savePhoto(_ source: URL, name: String, mime: String) {
    PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
      guard status == .authorized || status == .limited else {
        DispatchQueue.main.async { self.finish(self.error("permission_denied", "没有相册写入权限，可改用导出文件。")) }
        return
      }
      PHPhotoLibrary.shared().performChanges({
        let options = PHAssetResourceCreationOptions()
        options.originalFilename = name
        options.uniformTypeIdentifier = UTType(mimeType: mime)?.identifier
        PHAssetCreationRequest.forAsset().addResource(with: .photo, fileURL: source, options: options)
      }) { success, _ in
        DispatchQueue.main.async {
          if success { self.finish(true) }
          else { self.finish(self.error("write_failed", "相册未能保存原图，请检查空间或改用导出文件。")) }
        }
      }
    }
  }

  private func export(_ source: URL, name: String) {
    // The picker derives its proposed filename from the URL; never rename the private original.
    let directory = files.temporaryDirectory.appendingPathComponent("iris-file-exports", isDirectory: true)
      .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let file = directory.appendingPathComponent(name)
    stage = directory
    DispatchQueue.global(qos: .userInitiated).async {
      do {
        try self.files.createDirectory(at: directory, withIntermediateDirectories: true)
        try self.files.copyItem(at: source, to: file)
        DispatchQueue.main.async { self.presentPicker(for: file) }
      } catch {
        DispatchQueue.main.async { self.finish(self.error("write_failed", "无法准备导出文件，请检查剩余空间。")) }
      }
    }
  }

  private func presentPicker(for file: URL) {
    let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      .first { $0.activationState == .foregroundActive }
    guard let presenter = scene?.windows.first(where: { $0.isKeyWindow })?.rootViewController,
          presenter.presentedViewController == nil, presenter.viewIfLoaded?.window != nil else {
      finish(error("unavailable", "当前无法打开文件选择器，请重试。"))
      return
    }
    let sheet = UIDocumentPickerViewController(forExporting: [file], asCopy: true)
    picker = sheet
    sheet.delegate = self
    sheet.presentationController?.delegate = self
    presenter.present(sheet, animated: true)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard controller === picker else { return }
    if urls.isEmpty { finish(error("export_failed", "未能获取保存位置，请重试。")) }
    else { finish(true) }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    if controller === picker { finish(false) }
  }

  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    if presentationController.presentedViewController === picker { finish(false) }
  }

  private func finish(_ value: Any) {
    let result = pending
    pending = nil
    picker = nil
    if let directory = stage { try? files.removeItem(at: directory) }
    stage = nil
    result?(value)
  }
}
