import AVFoundation
import AudioToolbox
import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var soundIds: [String: SystemSoundID] = [:]

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.applicationRegistrar.messenger()

    // 1. Notifications bridge
    let notifyChannel = FlutterMethodChannel(
      name: "agent_chat/notifications",
      binaryMessenger: messenger
    )
    notifyChannel.setMethodCallHandler { call, result in
      if call.method == "showNotification",
         let args = call.arguments as? [String: Any] {
        let title = (args["title"] as? String) ?? "Agent Chat"
        let body = (args["body"] as? String) ?? ""
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(
          identifier: UUID().uuidString,
          content: content,
          trigger: nil
        )
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
          if granted {
            UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
          }
        }
        result(nil)
      } else {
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
          DispatchQueue.main.async {
            result(["notifications": notifStatus, "microphone": micStatus])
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
