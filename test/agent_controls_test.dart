import 'package:agent_chat_flutter/domain/agent_capabilities.dart';
import 'package:agent_chat_flutter/domain/agent_profile.dart';
import 'package:agent_chat_flutter/domain/host_profile.dart';
import 'package:agent_chat_flutter/state/connection_controller.dart';
import 'package:agent_chat_flutter/state/agent_controls.dart';
import 'package:agent_chat_flutter/ui/chat/model_effort_sheet.dart';
import 'package:agent_chat_flutter/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'Controls follow live capabilities without an agent-name branch',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final conn = ConnectionController();
      addTearDown(conn.dispose);
      expect(conn.controls, isEmpty);
      conn.verifiedHost = const HostProfile(
        'example.invalid',
        22,
        'test',
        'pin',
      );
      conn.selectAgent(const AgentProfile('Unlisted', '/bin/test', '/tmp'));
      conn.onCapabilitiesUpdated(
        const AgentCapabilities(
          models: [
            ModelOption(id: 'one', label: 'One'),
            ModelOption(id: 'two', label: 'Two'),
          ],
          currentModelId: 'one',
          modes: [ModeOption(id: 'safe', label: 'Safe')],
        ),
      );
      expect(conn.controls.map((s) => s.kind), [
        ControlKind.model,
        ControlKind.mode,
      ]);
      expect(conn.controls.last.enabled, isFalse);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () =>
                    showModelEffortSheet(context, connection: conn),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('effortSlider')), findsNothing);
      expect(find.text('Safe'), findsNothing);
      await tester.tap(find.text('One'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Two'));
      await tester.pumpAndSettle();
      expect(conn.currentCapabilities.currentModelId, 'two');
    },
  );
}
