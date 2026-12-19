import Foundation

#if canImport(ActivityKit)
import ActivityKit

@available(iOS 16.1, *)
public struct AgentTaskActivityAttributes: ActivityAttributes {
  public struct ContentState: Codable, Hashable {
    public var conversationId: String
    public var title: String
    public var phase: String
    public var detail: String
    public var startedAt: Date
    public var activeCount: Int
    public var attentionCount: Int
    public var updatedAt: Date

    public init(
      conversationId: String,
      title: String,
      phase: String,
      detail: String,
      startedAt: Date,
      activeCount: Int,
      attentionCount: Int,
      updatedAt: Date
    ) {
      self.conversationId = conversationId
      self.title = title
      self.phase = phase
      self.detail = detail
      self.startedAt = startedAt
      self.activeCount = activeCount
      self.attentionCount = attentionCount
      self.updatedAt = updatedAt
    }
  }

  public var activityGroupId: String

  public init(activityGroupId: String = "agentlink-primary") {
    self.activityGroupId = activityGroupId
  }
}
#endif
