import 'package:flutter/services.dart';
import 'package:agent_chat_flutter/state/chat_controller.dart';
import 'package:agent_chat_flutter/domain/host_profile.dart';
import 'package:agent_chat_flutter/main.dart';
import 'package:agent_chat_flutter/state/connection_controller.dart';
import 'package:agent_chat_flutter/ui/chat/chat_page.dart';
import 'package:agent_chat_flutter/ui/terminal/terminal_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _LaunchChat extends ChatController {
  _LaunchChat(ConnectionController connection) : super(connection: connection);
  @override
  Future<void> loadArchive({bool skipForQa = false}) async {}
}

class _LaunchConnection extends ConnectionController {
  @override
  Future<void> loadHosts() async {}
  static const host = HostProfile('fixture.invalid', 22, 'fixture', 'pin');
  bool resumed = false;

  @override
  Future<String?> resolveLaunchAutoReconnectHostKey({
    String? preferredHostKey,
  }) async => host.hostKey;

  @override
  Future<bool> autoReconnectHost(
    String hostKey, {
    bool resumeAgent = true,
    bool force = false,
  }) async {
    verifiedHost = host;
    resumed = resumeAgent && hostKey == host.hostKey;
    notifyListeners();
    return true;
  }
}

void main() {
  testWidgets('successful launch reconnect keeps chat in front', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    // Native notification plugins are not registered in widget tests.
    final messenger = tester.binding.defaultBinaryMessenger;
    for (final channel in const [
      MethodChannel('agent_chat/live_activity'),
      MethodChannel('agent_chat/notifications'),
    ]) {
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'isSupported' ? false : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    }
    final connection = _LaunchConnection();
    addTearDown(connection.dispose);
    final chat = _LaunchChat(connection);
    addTearDown(chat.dispose);
    await tester.pumpWidget(
      AgentChatApp(connectionController: connection, chatController: chat),
    );
    await tester.pumpAndSettle();
    expect(connection.resumed, isTrue);
    expect(find.byType(TerminalPage, skipOffstage: false), findsNothing);
    expect(find.byType(ChatPage), findsOneWidget);
  });
}
