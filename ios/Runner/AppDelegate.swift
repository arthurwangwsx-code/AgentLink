import PDFKit
import AVFoundation
import AudioToolbox
import Flutter
import QuickLook
import SafariServices
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var soundIds: [String: SystemSoundID] = [:]
  private var notifyChannel: FlutterMethodChannel?
  private var pendingConversationId: String?
  private var routeListenerReady = false

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    if handleIncomingURL(url) {
      return true
    }
    return super.application(app, open: url, options: options)
  }

  @discardableResult
  func handleIncomingURL(_ url: URL) -> Bool {
    guard let scheme = url.scheme?.lowercased(), scheme == "agentlink" else {
      return false
    }
    if url.host?.lowercased() == "conversation" {
      let rawId = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
      if let decoded = rawId.removingPercentEncoding, !decoded.isEmpty {
        dispatchOpenConversation(decoded)
        return true
      }
    }
    return false
  }

  private func dispatchOpenConversation(_ conversationId: String) {
    guard !conversationId.isEmpty else { return }
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      if self.routeListenerReady, let channel = self.notifyChannel {
        channel.invokeMethod("onOpenConversation", arguments: [
          "conversationId": conversationId,
        ])
      } else {
        self.pendingConversationId = conversationId
      }
    }
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    let info = notification.request.content.userInfo
    let showInForeground = (info["presentInForeground"] as? Bool) ?? false
    let playSound = (info["playSound"] as? Bool) ?? true
    if showInForeground {
      var opts: UNNotificationPresentationOptions = [.banner, .list]
      if playSound { opts.insert(.sound) }
      completionHandler(opts)
    } else {
      completionHandler([])
    }
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let info = response.notification.request.content.userInfo
    if let conversationId = info["conversationId"] as? String, !conversationId.isEmpty {
      dispatchOpenConversation(conversationId)
    }
    completionHandler()
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.applicationRegistrar.messenger()
    FlutterMethodChannel(name: "agent_chat/library", binaryMessenger: messenger).setMethodCallHandler { call, reply in
      guard call.method == "pdf", let file = call.arguments as? FlutterStandardTypedData,
            file.data.count <= 10_000_000 else { reply(FlutterMethodNotImplemented); return }
      DispatchQueue.global(qos: .userInitiated).async {
        var result = ""
        if let doc = PDFDocument(data: file.data), !doc.isLocked, doc.pageCount <= 500 {
          for index in 0..<doc.pageCount {
            result += (doc.page(at: index)?.string ?? "") + "\n"
            if result.utf8.count > 500_000 { result = ""; break }
          }
        }
        let text = result
        DispatchQueue.main.async { reply(text) }
      }
    }

    engineBridge.applicationRegistrar.register(GlassFactory(), withId: "adaptive_ui/glass")
    FlutterMethodChannel(name: "adaptive_ui/platform", binaryMessenger: messenger).setMethodCallHandler { _, reply in
      var glass = false
      if #available(iOS 26.0, *) { glass = true }
      reply(["glass": glass, "opaque": UIAccessibility.isReduceTransparencyEnabled])
    }
    FlutterMethodChannel(name: "adaptive_ui/menu", binaryMessenger: messenger).setMethodCallHandler { call, reply in
      guard let labels = call.arguments as? [String], let cancel = labels.last,
            let host = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
              .first(where: { $0.activationState == .foregroundActive })?.windows.first(where: { $0.isKeyWindow })?.rootViewController,
            host.presentedViewController == nil else {
        reply(FlutterMethodNotImplemented)
        return
      }
      let menu = UIAlertController(title: nil, message: nil, preferredStyle: host.traitCollection.userInterfaceIdiom == .pad ? .alert : .actionSheet)
      for label in labels.dropLast() {
        menu.addAction(UIAlertAction(title: label, style: .default) { _ in reply(label) })
      }
      menu.addAction(UIAlertAction(title: cancel, style: .cancel) { _ in reply(nil) })
      host.present(menu, animated: true)
    }
    FlutterMethodChannel(name: "adaptive_ui/symbols", binaryMessenger: messenger).setMethodCallHandler { call, reply in
      guard call.method == "render", let args = call.arguments as? [Any], args.count == 2,
            let name = args[0] as? String, let size = args[1] as? Int, (1...256).contains(size),
            let symbol = UIImage(systemName: name, withConfiguration:
              UIImage.SymbolConfiguration(pointSize: CGFloat(size), weight: .medium)) else {
        reply(nil)
        return
      }
      let format = UIGraphicsImageRendererFormat()
      format.scale = 1
      let data = UIGraphicsImageRenderer(size: symbol.size, format: format).pngData { _ in
        symbol.withTintColor(.black, renderingMode: .alwaysOriginal).draw(at: .zero)
      }
      reply(FlutterStandardTypedData(bytes: data))
    }
    // Scope extra execution time to the queued archive write. No permanent
    // background mode and no assumption about the time iOS grants.
    FlutterMethodChannel(name: "agent_chat/search", binaryMessenger: messenger).setMethodCallHandler { call, reply in
      guard call.method == "aliases", let names = call.arguments as? [String] else {
        reply(FlutterMethodNotImplemented)
        return
      }
      DispatchQueue.global(qos: .userInitiated).async {
        let aliases = names.map { name -> String in
          let latin = (name.applyingTransform(.toLatin, reverse: false) ?? name)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "zh_CN"))
          let words = latin.split(separator: " ")
          return words.joined() + " " + String(words.compactMap { $0.first })
        }
        DispatchQueue.main.async { reply(aliases) }
      }
    }
    let archive = FlutterMethodChannel(name: "agent_chat/archive", binaryMessenger: messenger)
    var pending = [Int: UIBackgroundTaskIdentifier]()
    var counter = 0
    func finish(_ token: Int) {
      if let task = pending.removeValue(forKey: token) {
        UIApplication.shared.endBackgroundTask(task)
      }
    }
    archive.setMethodCallHandler { call, result in
      switch call.method {
      case "begin":
        counter += 1
        let token = counter
        let task = UIApplication.shared.beginBackgroundTask(withName: "Save chat archive") {
          finish(token)
        }
        if task == .invalid { result(nil); return }
        pending[token] = task
        result(token)
      case "end":
        if let token = call.arguments as? Int { finish(token) }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    let previewChannel = FlutterMethodChannel(
      name: "agent_chat/content_preview",
      binaryMessenger: messenger
    )
    previewChannel.setMethodCallHandler { [weak self] call, result in
      self?.handleContentPreview(call, result: result)
    }

    // 1. Notifications bridge
    let notifyChannel = FlutterMethodChannel(
      name: "agent_chat/notifications",
      binaryMessenger: messenger
    )
    self.notifyChannel = notifyChannel
    notifyChannel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "showNotification":
        guard let args = call.arguments as? [String: Any] else {
          result(nil)
          return
        }
        let id = (args["id"] as? String) ?? UUID().uuidString
        let title = (args["title"] as? String) ?? "AgentLink"
        let body = (args["body"] as? String) ?? ""
        let conversationId = (args["conversationId"] as? String) ?? ""
        let threadId = (args["threadId"] as? String) ?? conversationId
        let eventType = (args["eventType"] as? String) ?? "completed"
        let playSound = (args["playSound"] as? Bool) ?? true
        let interruption = (args["interruptionLevel"] as? String) ?? "active"
        let presentInForeground = (args["presentInForeground"] as? Bool) ?? false

        UNUserNotificationCenter.current().getNotificationSettings { settings in
          let allowed: Bool
          switch settings.authorizationStatus {
          case .authorized, .provisional, .ephemeral:
            allowed = true
          default:
            allowed = false
          }
          guard allowed else {
            DispatchQueue.main.async { result(nil) }
            return
          }
          let content = UNMutableNotificationContent()
          content.title = title
          content.body = body
          if playSound {
            content.sound = .default
          }
          if !threadId.isEmpty {
            content.threadIdentifier = threadId
          }
          content.userInfo = [
            "conversationId": conversationId,
            "eventType": eventType,
            "presentInForeground": presentInForeground,
            "playSound": playSound,
          ]
          if #available(iOS 15.0, *) {
            content.interruptionLevel =
              interruption == "timeSensitive" ? .timeSensitive : .active
          }
          let request = UNNotificationRequest(
            identifier: id,
            content: content,
            trigger: nil
          )
          UNUserNotificationCenter.current().add(request) { _ in
            DispatchQueue.main.async { result(nil) }
          }
        }
      case "cancelByConversation":
        let args = call.arguments as? [String: Any]
        let conversationId = (args?["conversationId"] as? String) ?? ""
        guard !conversationId.isEmpty else {
          result(nil)
          return
        }
        let center = UNUserNotificationCenter.current()
        center.getDeliveredNotifications { delivered in
          let ids = delivered
            .filter {
              $0.request.content.threadIdentifier == conversationId ||
              ($0.request.content.userInfo["conversationId"] as? String) == conversationId
            }
            .map { $0.request.identifier }
          if !ids.isEmpty {
            center.removeDeliveredNotifications(withIdentifiers: ids)
          }
          let remaining = max(0, delivered.count - ids.count)
          DispatchQueue.main.async {
            if #available(iOS 16.0, *) {
              center.setBadgeCount(remaining)
            } else {
              UIApplication.shared.applicationIconBadgeNumber = remaining
            }
          }
        }
        center.getPendingNotificationRequests { pending in
          let ids = pending
            .filter {
              $0.content.threadIdentifier == conversationId ||
              ($0.content.userInfo["conversationId"] as? String) == conversationId
            }
            .map { $0.identifier }
          if !ids.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: ids)
          }
        }
        result(nil)
      case "clearAll":
        let center = UNUserNotificationCenter.current()
        center.removeAllDeliveredNotifications()
        center.removeAllPendingNotificationRequests()
        DispatchQueue.main.async {
          if #available(iOS 16.0, *) {
            center.setBadgeCount(0)
          } else {
            UIApplication.shared.applicationIconBadgeNumber = 0
          }
        }
        result(nil)
      case "consumeInitialRoute":
        self?.routeListenerReady = true
        let pending = self?.pendingConversationId
        self?.pendingConversationId = nil
        result(pending)
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    // 1b. Live Activity / Dynamic Island bridge (iOS 16.1+)
    let liveActivityChannel = FlutterMethodChannel(
      name: "agent_chat/live_activity",
      binaryMessenger: messenger
    )
    liveActivityChannel.setMethodCallHandler { call, result in
      switch call.method {
      case "isSupported":
        result(LiveActivityManager.shared.isSupported())
      case "startOrUpdate":
        guard let args = call.arguments as? [String: Any] else {
          result(false)
          return
        }
        LiveActivityManager.shared.startOrUpdate(args: args) { ok in
          result(ok)
        }
      case "end":
        let args = call.arguments as? [String: Any]
        LiveActivityManager.shared.end(args: args) { ok in
          result(ok)
        }
      case "reconcile":
        let args = call.arguments as? [String: Any]
        let hasRunning = (args?["hasRunningTasks"] as? Bool) ?? false
        LiveActivityManager.shared.reconcile(hasRunningTasks: hasRunning) {
          result(nil)
        }
      case "previewSample":
        guard let args = call.arguments as? [String: Any] else {
          result(false)
          return
        }
        LiveActivityManager.shared.previewSample(args: args) { ok in
          result(ok)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    // 2. Feel (Haptics & micro-sounds) bridge
    let feelChannel = FlutterMethodChannel(
      name: "agent_chat/feel",
      binaryMessenger: messenger
    )
    feelChannel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "probe":
        result(["haptics": true, "sounds": true, "fineMotor": true])
      case "haptic":
        let args = call.arguments as? [String: Any]
        let kind = (args?["kind"] as? String) ?? "tap"
        self?.playHaptic(kind: kind)
        result(nil)
      case "sound":
        let args = call.arguments as? [String: Any]
        if let cue = args?["cue"] as? String {
          self?.playSound(cue: cue)
        }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    // 3. System Permissions bridge
    let permChannel = FlutterMethodChannel(
      name: "agent_chat/permissions",
      binaryMessenger: messenger
    )
    permChannel.setMethodCallHandler { call, result in
      switch call.method {
      case "checkAll":
        UNUserNotificationCenter.current().getNotificationSettings { settings in
          let notifStatus: String
          switch settings.authorizationStatus {
          case .authorized, .provisional, .ephemeral:
            notifStatus = "granted"
          case .denied:
            notifStatus = "permanentlyDenied"
          default:
            notifStatus = "denied"
          }
          let micStatus: String
          switch AVAudioSession.sharedInstance().recordPermission {
          case .granted:
            micStatus = "granted"
          case .denied:
            micStatus = "permanentlyDenied"
          default:
            micStatus = "denied"
          }
          let liveStatus = LiveActivityManager.shared.authorizationStatusString()
          DispatchQueue.main.async {
            result([
              "notifications": notifStatus,
              "liveActivities": liveStatus,
              "microphone": micStatus,
            ])
          }
        }
      case "requestPermission":
        let args = call.arguments as? [String: Any]
        let kind = (args?["kind"] as? String) ?? ""
        if kind == "notifications" {
          UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            DispatchQueue.main.async {
              result(granted ? "granted" : "permanentlyDenied")
            }
          }
        } else if kind == "microphone",
                  Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") != nil {
          AVAudioSession.sharedInstance().requestRecordPermission { granted in
            DispatchQueue.main.async {
              result(granted ? "granted" : "permanentlyDenied")
            }
          }
        } else {
          result("unknown")
        }
      case "openAppSettings":
        if let url = URL(string: UIApplication.openSettingsURLString) {
          DispatchQueue.main.async {
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
          }
        }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func handleContentPreview(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    switch call.method {
    case "openWeb":
      guard let raw = args?["url"] as? String, let url = URL(string: raw),
            let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
            let host = url.host, !host.isEmpty, url.user == nil, url.password == nil else {
        result(false)
        return
      }
      if args?["external"] as? Bool == true {
        UIApplication.shared.open(url, options: [:], completionHandler: { result($0) })
        return
      }
      guard let presenter = previewPresenter() else {
        result(false)
        return
      }
      let browser = SFSafariViewController(url: url)
      browser.modalPresentationStyle = UIDevice.current.userInterfaceIdiom == .pad
        ? .formSheet : .pageSheet
      presenter.present(browser, animated: true) { result(true) }
    case "openFile":
      guard let path = args?["path"] as? String, let presenter = previewPresenter(),
            let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
      else {
        result(false)
        return
      }
      let url = URL(fileURLWithPath: path).resolvingSymlinksInPath()
      let parent = url.deletingLastPathComponent()
      guard parent.deletingLastPathComponent().path == cache.resolvingSymlinksInPath().path,
            parent.lastPathComponent.hasPrefix("agentlink-preview-"),
            QLPreviewController.canPreview(url as NSURL) else {
        result(false)
        return
      }
      let preview = ReadOnlyFilePreview(url: url, completion: result)
      let navigation = UINavigationController(rootViewController: preview)
      navigation.modalPresentationStyle = .fullScreen
      navigation.presentationController?.delegate = preview
      presenter.present(navigation, animated: true)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func previewPresenter() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    var current = scenes.first(where: { $0.activationState == .foregroundActive })?
      .windows.first(where: { $0.isKeyWindow })?.rootViewController
    while let presented = current?.presentedViewController, !presented.isBeingDismissed {
      current = presented
    }
    guard let current, !current.isBeingDismissed, !current.isBeingPresented else { return nil }
    return current
  }

  private func playHaptic(kind: String) {
    DispatchQueue.main.async {
      switch kind {
      case "success":
        UINotificationFeedbackGenerator().notificationOccurred(.success)
      case "approval", "question":
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
      case "error", "toolFail":
        UINotificationFeedbackGenerator().notificationOccurred(.error)
      case "streamWords", "streamCode", "tick":
        UISelectionFeedbackGenerator().selectionChanged()
      case "press", "send", "toolDone":
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
      default:
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
      }
    }
  }

  private func playSound(cue: String) {
    if let sid = soundIds[cue] {
      AudioServicesPlaySystemSound(sid)
      return
    }
    let key = FlutterDartProject.lookupKey(forAsset: "assets/sounds/\(cue).wav")
    if let path = Bundle.main.path(forResource: key, ofType: nil) {
      let url = URL(fileURLWithPath: path) as CFURL
      var sid: SystemSoundID = 0
      if AudioServicesCreateSystemSoundID(url, &sid) == kAudioServicesNoError {
        soundIds[cue] = sid
        AudioServicesPlaySystemSound(sid)
      }
    }
  }
}

private final class ReadOnlyFilePreview: QLPreviewController, QLPreviewControllerDataSource,
    QLPreviewControllerDelegate, UIAdaptivePresentationControllerDelegate {
  private let item: NSURL
  private var completion: FlutterResult?

  init(url: URL, completion: @escaping FlutterResult) {
    self.item = url as NSURL
    self.completion = completion
    super.init(nibName: nil, bundle: nil)
    dataSource = self
    delegate = self
  }

  required init?(coder: NSCoder) { nil }

  override func viewDidLoad() {
    super.viewDidLoad()
    let back = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(edgeBack(_:)))
    back.edges = .left
    view.addGestureRecognizer(back)
    navigationItem.leftBarButtonItem = UIBarButtonItem(
      barButtonSystemItem: .done, target: self, action: #selector(closePreview)
    )
  }

  @objc private func edgeBack(_ pan: UIScreenEdgePanGestureRecognizer) {
    guard pan.state == .ended else { return }
    let distance = pan.translation(in: view).x
    if distance > min(view.bounds.width * 0.3, 140) ||
        (distance > 30 && pan.velocity(in: view).x > 600) {
      closePreview()
    }
  }

  @objc private func closePreview() {
    dismiss(animated: true) { self.finish() }
  }

  private func finish() {
    let callback = completion
    completion = nil
    callback?(true)
  }

  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    finish()
  }

  func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }

  func previewController(_ controller: QLPreviewController, previewItemAt index: Int)
    -> QLPreviewItem {
    item
  }

  func previewController(_ controller: QLPreviewController, editingModeFor previewItem: QLPreviewItem)
    -> QLPreviewItemEditingMode {
    .disabled
  }
}

private final class GlassFactory: NSObject, FlutterPlatformViewFactory {
  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol { FlutterStandardMessageCodec.sharedInstance() }
  func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
    GlassSurface(frame, dark: args as? Bool ?? false)
  }
}
private final class GlassSurface: NSObject, FlutterPlatformView {
  private let surface = UIVisualEffectView()
  init(_ frame: CGRect, dark: Bool) {
    super.init()
    surface.frame = frame
    surface.overrideUserInterfaceStyle = dark ? .dark : .light
    surface.isUserInteractionEnabled = false
    if #available(iOS 26.0, *) {
      surface.effect = UIGlassEffect()
    } else {
      surface.effect = UIBlurEffect(style: .systemMaterial)
    }
  }
  func view() -> UIView { surface }
}
