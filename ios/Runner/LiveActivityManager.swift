import Foundation

#if canImport(ActivityKit)
import ActivityKit
#endif

/// Manages the single aggregated AgentLink Live Activity on iOS 16.1+, safely
/// degrading to no-op on older iOS versions or when Live Activities are disabled.
final class LiveActivityManager {
  static let shared = LiveActivityManager()
  private var previewTask: DispatchWorkItem?

  private init() {}

  func isSupported() -> Bool {
    #if canImport(ActivityKit)
    if #available(iOS 16.1, *) {
      return true
    }
    #endif
    return false
  }

  func authorizationStatusString() -> String {
    #if canImport(ActivityKit)
    if #available(iOS 16.1, *) {
      return ActivityAuthorizationInfo().areActivitiesEnabled ? "granted" : "denied"
    }
    #endif
    return "unsupported"
  }

  func startOrUpdate(args: [String: Any], completion: @escaping (Bool) -> Void) {
    #if canImport(ActivityKit)
    guard #available(iOS 16.1, *) else {
      completion(false)
      return
    }
    guard ActivityAuthorizationInfo().areActivitiesEnabled else {
      completion(false)
      return
    }
    guard let state = parseState(args) else {
      completion(false)
      return
    }
    previewTask?.cancel()
    previewTask = nil

    Task {
      let existing = Activity<AgentTaskActivityAttributes>.activities
      if let primary = existing.first {
        await updateActivity(primary, state: state)
        for extra in existing.dropFirst() {
          await endActivity(extra, finalState: nil, dismissAfterSeconds: 0)
        }
        DispatchQueue.main.async { completion(true) }
      } else {
        let ok = requestActivity(state: state)
        DispatchQueue.main.async { completion(ok) }
      }
    }
    #else
    completion(false)
    #endif
  }

  func end(args: [String: Any]?, completion: @escaping (Bool) -> Void) {
    #if canImport(ActivityKit)
    guard #available(iOS 16.1, *) else {
      completion(false)
      return
    }
    previewTask?.cancel()
    previewTask = nil
    let finalStateDict = args?["finalState"] as? [String: Any]
    let finalState = finalStateDict.flatMap { parseState($0) }
    let dismissAfterSeconds = args?["dismissAfterSeconds"] as? Int

    Task {
      let existing = Activity<AgentTaskActivityAttributes>.activities
      for activity in existing {
        await endActivity(
          activity,
          finalState: finalState,
          dismissAfterSeconds: dismissAfterSeconds
        )
      }
      DispatchQueue.main.async { completion(true) }
    }
    #else
    completion(false)
    #endif
  }

  func reconcile(hasRunningTasks: Bool, completion: @escaping () -> Void) {
    #if canImport(ActivityKit)
    guard #available(iOS 16.1, *) else {
      completion()
      return
    }
    if hasRunningTasks {
      completion()
      return
    }
    Task {
      let existing = Activity<AgentTaskActivityAttributes>.activities
      for activity in existing {
        await endActivity(activity, finalState: nil, dismissAfterSeconds: 0)
      }
      DispatchQueue.main.async { completion() }
    }
    #else
    completion()
    #endif
  }

  func previewSample(args: [String: Any], completion: @escaping (Bool) -> Void) {
    #if canImport(ActivityKit)
    guard #available(iOS 16.1, *) else {
      completion(false)
      return
    }
    let durationSec = max(3, min(30, (args["durationSec"] as? Int) ?? 10))
    startOrUpdate(args: args) { [weak self] started in
      guard started else {
        completion(false)
        return
      }
      let work = DispatchWorkItem { [weak self] in
        var finishedArgs = args
        finishedArgs["phase"] = "completed"
        finishedArgs["activeCount"] = 0
        finishedArgs["attentionCount"] = 0
        finishedArgs["updatedAtMs"] = Int(Date().timeIntervalSince1970 * 1000)
        self?.end(
          args: [
            "finalState": finishedArgs,
            "dismissAfterSeconds": 2,
          ],
          completion: { _ in }
        )
      }
      self?.previewTask?.cancel()
      self?.previewTask = work
      DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(durationSec), execute: work)
      completion(true)
    }
    #else
    completion(false)
    #endif
  }

  #if canImport(ActivityKit)
  @available(iOS 16.1, *)
  private func parseState(_ args: [String: Any]) -> AgentTaskActivityAttributes.ContentState? {
    let conversationId = (args["conversationId"] as? String) ?? ""
    let title = (args["title"] as? String) ?? "AgentLink"
    let phase = (args["phase"] as? String) ?? "running"
    let detail = (args["detail"] as? String) ?? ""
    let startedMs = (args["startedAtMs"] as? NSNumber)?.doubleValue
      ?? (Date().timeIntervalSince1970 * 1000)
    let updatedMs = (args["updatedAtMs"] as? NSNumber)?.doubleValue
      ?? (Date().timeIntervalSince1970 * 1000)
    let activeCount = (args["activeCount"] as? NSNumber)?.intValue ?? 1
    let attentionCount = (args["attentionCount"] as? NSNumber)?.intValue ?? 0

    return AgentTaskActivityAttributes.ContentState(
      conversationId: conversationId,
      title: title,
      phase: phase,
      detail: detail,
      startedAt: Date(timeIntervalSince1970: startedMs / 1000.0),
      activeCount: activeCount,
      attentionCount: attentionCount,
      updatedAt: Date(timeIntervalSince1970: updatedMs / 1000.0)
    )
  }

  @available(iOS 16.1, *)
  private func requestActivity(state: AgentTaskActivityAttributes.ContentState) -> Bool {
    let attributes = AgentTaskActivityAttributes(activityGroupId: "agentlink-primary")
    do {
      if #available(iOS 16.2, *) {
        let content = ActivityContent(state: state, staleDate: nil)
        _ = try Activity<AgentTaskActivityAttributes>.request(
          attributes: attributes,
          content: content,
          pushType: nil
        )
      } else {
        _ = try Activity<AgentTaskActivityAttributes>.request(
          attributes: attributes,
          contentState: state,
          pushType: nil
        )
      }
      return true
    } catch {
      return false
    }
  }

  @available(iOS 16.1, *)
  private func updateActivity(
    _ activity: Activity<AgentTaskActivityAttributes>,
    state: AgentTaskActivityAttributes.ContentState
  ) async {
    if #available(iOS 16.2, *) {
      let content = ActivityContent(state: state, staleDate: nil)
      await activity.update(content)
    } else {
      await activity.update(using: state)
    }
  }

  @available(iOS 16.1, *)
  private func endActivity(
    _ activity: Activity<AgentTaskActivityAttributes>,
    finalState: AgentTaskActivityAttributes.ContentState?,
    dismissAfterSeconds: Int?
  ) async {
    let policy: ActivityUIDismissalPolicy
    if let sec = dismissAfterSeconds {
      if sec <= 0 {
        policy = .immediate
      } else {
        policy = .after(Date().addingTimeInterval(TimeInterval(sec)))
      }
    } else {
      policy = .default
    }

    if #available(iOS 16.2, *) {
      if let finalState {
        let content = ActivityContent(state: finalState, staleDate: nil)
        await activity.end(content, dismissalPolicy: policy)
      } else {
        await activity.end(nil, dismissalPolicy: policy)
      }
    } else {
      await activity.end(using: finalState, dismissalPolicy: policy)
    }
  }
  #endif
}
