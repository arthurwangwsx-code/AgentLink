import SwiftUI
import WidgetKit

@main
struct AgentLinkLiveActivityBundle: WidgetBundle {
  var body: some Widget {
    if #available(iOS 16.1, *) {
      AgentTaskLiveActivityWidget()
    }
  }
}
