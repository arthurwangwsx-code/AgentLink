import ActivityKit
import SwiftUI
import WidgetKit

@available(iOS 16.1, *)
struct AgentTaskLiveActivityWidget: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: AgentTaskActivityAttributes.self) { context in
      LockScreenTaskBanner(state: context.state)
        .widgetURL(deepLinkURL(for: context.state.conversationId))
        .activityBackgroundTint(Color.black.opacity(0.82))
        .activitySystemActionForegroundColor(Color.white)
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          HStack(spacing: 6) {
            Image(systemName: phaseSymbol(context.state.phase))
              .font(.system(size: 15, weight: .semibold))
              .foregroundColor(phaseColor(context.state.phase))
            Text(phaseLabel(context.state.phase))
              .font(.caption.weight(.semibold))
              .foregroundColor(phaseColor(context.state.phase))
              .lineLimit(1)
          }
          .padding(.leading, 4)
        }
        DynamicIslandExpandedRegion(.trailing) {
          HStack(spacing: 6) {
            if context.state.activeCount > 1 {
              Text("\(context.state.activeCount)")
                .font(.caption2.weight(.bold))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.white.opacity(0.16), in: Capsule())
            }
            if isActivePhase(context.state.phase) {
              Text(context.state.startedAt, style: .timer)
                .font(.caption.monospacedDigit().weight(.medium))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.trailing)
                .frame(minWidth: 38, alignment: .trailing)
            }
          }
          .padding(.trailing, 4)
        }
        DynamicIslandExpandedRegion(.bottom) {
          VStack(alignment: .leading, spacing: 4) {
            Text(context.state.title)
              .font(.subheadline.weight(.semibold))
              .foregroundColor(.white)
              .lineLimit(1)
            HStack(spacing: 6) {
              if !context.state.detail.isEmpty {
                Text(context.state.detail)
                  .font(.caption)
                  .foregroundColor(.secondary)
                  .lineLimit(1)
              }
              Spacer(minLength: 4)
              if context.state.attentionCount > 0 {
                Label("\(context.state.attentionCount)", systemImage: "exclamationmark.circle.fill")
                  .font(.caption2.weight(.semibold))
                  .foregroundColor(.orange)
              }
            }
          }
          .padding(.horizontal, 4)
          .padding(.top, 2)
        }
      } compactLeading: {
        Image(systemName: phaseSymbol(context.state.phase))
          .font(.system(size: 13, weight: .semibold))
          .foregroundColor(phaseColor(context.state.phase))
      } compactTrailing: {
        if context.state.attentionCount > 0 {
          HStack(spacing: 2) {
            Image(systemName: "exclamationmark.triangle.fill")
              .font(.system(size: 10, weight: .bold))
            Text("\(context.state.attentionCount)")
              .font(.caption2.monospacedDigit().weight(.bold))
          }
          .foregroundColor(.orange)
        } else if isActivePhase(context.state.phase) {
          Text(context.state.startedAt, style: .timer)
            .font(.caption2.monospacedDigit().weight(.semibold))
            .foregroundColor(.white)
            .frame(maxWidth: 44)
        } else {
          Image(systemName: context.state.phase == "failed" ? "xmark" : "checkmark")
            .font(.system(size: 11, weight: .bold))
            .foregroundColor(phaseColor(context.state.phase))
        }
      } minimal: {
        Image(systemName: phaseSymbol(context.state.phase))
          .font(.system(size: 12, weight: .semibold))
          .foregroundColor(phaseColor(context.state.phase))
      }
      .widgetURL(deepLinkURL(for: context.state.conversationId))
      .keylineTint(phaseColor(context.state.phase))
    }
  }
}

@available(iOS 16.1, *)
private struct LockScreenTaskBanner: View {
  let state: AgentTaskActivityAttributes.ContentState

  var body: some View {
    HStack(spacing: 12) {
      ZStack {
        Circle()
          .fill(phaseColor(state.phase).opacity(0.2))
          .frame(width: 38, height: 38)
        Image(systemName: phaseSymbol(state.phase))
          .font(.system(size: 17, weight: .semibold))
          .foregroundColor(phaseColor(state.phase))
      }
      VStack(alignment: .leading, spacing: 3) {
        HStack(spacing: 6) {
          Text(state.title)
            .font(.subheadline.weight(.semibold))
            .foregroundColor(.white)
            .lineLimit(1)
          if state.activeCount > 1 {
            Text("\(state.activeCount) tasks")
              .font(.caption2.weight(.semibold))
              .foregroundColor(.white.opacity(0.85))
              .padding(.horizontal, 6)
              .padding(.vertical, 2)
              .background(Color.white.opacity(0.14), in: Capsule())
          }
        }
        HStack(spacing: 6) {
          Text(phaseLabel(state.phase))
            .font(.caption.weight(.semibold))
            .foregroundColor(phaseColor(state.phase))
          if !state.detail.isEmpty {
            Text("·")
              .font(.caption)
              .foregroundColor(.secondary)
            Text(state.detail)
              .font(.caption)
              .foregroundColor(.white.opacity(0.75))
              .lineLimit(1)
          }
        }
      }
      Spacer(minLength: 6)
      if isActivePhase(state.phase) {
        Text(state.startedAt, style: .timer)
          .font(.callout.monospacedDigit().weight(.semibold))
          .foregroundColor(.white.opacity(0.92))
          .multilineTextAlignment(.trailing)
          .frame(minWidth: 46, alignment: .trailing)
      } else {
        Image(systemName: phaseSymbol(state.phase))
          .font(.body.weight(.semibold))
          .foregroundColor(phaseColor(state.phase))
      }
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 14)
  }
}

private func isActivePhase(_ phase: String) -> Bool {
  phase != "completed" && phase != "failed"
}

private func phaseSymbol(_ phase: String) -> String {
  switch phase {
  case "waitingApproval":
    return "hand.raised.fill"
  case "waitingInput":
    return "questionmark.bubble.fill"
  case "tool":
    return "wrench.and.screwdriver.fill"
  case "completed":
    return "checkmark.circle.fill"
  case "failed":
    return "exclamationmark.triangle.fill"
  default:
    return "sparkles"
  }
}

private func phaseColor(_ phase: String) -> Color {
  switch phase {
  case "waitingApproval", "waitingInput":
    return .orange
  case "completed":
    return .green
  case "failed":
    return .red
  case "tool":
    return .cyan
  default:
    return Color(red: 0.44, green: 0.65, blue: 1.0)
  }
}

private func phaseLabel(_ phase: String) -> String {
  switch phase {
  case "waitingApproval":
    return "Approval"
  case "waitingInput":
    return "Input"
  case "tool":
    return "Tool"
  case "completed":
    return "Done"
  case "failed":
    return "Error"
  default:
    return "Running"
  }
}

private func deepLinkURL(for conversationId: String) -> URL? {
  let encoded = conversationId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? conversationId
  return URL(string: "agentlink://conversation/\(encoded)")
}
