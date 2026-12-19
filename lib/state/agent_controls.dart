import 'connection_controller.dart';

enum ControlKind { model, effort, mode, speed }

enum ControlAvailability { enabled, readOnly, unavailable }

typedef ControlOption = ({String id, String label, bool risky});
typedef ControlSetter = Future<void> Function(String id, {bool saveAsDefault});

class AgentControlSpec {
  final ControlKind kind;
  final String? value;
  final List<ControlOption> options;
  final ControlSetter setter;
  final bool available;
  AgentControlSpec(
    this.kind,
    this.value,
    this.options,
    this.setter, {
    this.available = true,
  });
  ControlAvailability get availability => !available
      ? ControlAvailability.unavailable
      : options.length < 2
      ? ControlAvailability.readOnly
      : ControlAvailability.enabled;
  String get label =>
      options.where((o) => o.id == value).firstOrNull?.label ?? value ?? '—';
  bool get enabled => availability == ControlAvailability.enabled;
  Future<void> applyControl(String id, {bool saveAsDefault = false}) async {
    if (!enabled || !options.any((o) => o.id == id)) return;
    await setter(id, saveAsDefault: saveAsDefault);
  }
}

abstract interface class AgentControlProvider {
  List<AgentControlSpec> get extraControls;
}

extension AgentControls on ConnectionController {
  List<AgentControlSpec> get controls {
    final c = currentCapabilities;
    final ready =
        selectedAgent != null &&
        verifiedHost != null &&
        isHostConnected(verifiedHost!.hostKey);
    final session = activeSession;
    return [
      if (c.models.isNotEmpty)
        AgentControlSpec(
          ControlKind.model,
          c.currentModel?.id,
          [for (final m in c.models) (id: m.id, label: m.label, risky: false)],
          setModel,
          available: ready,
        ),
      if (c.activeEfforts.isNotEmpty)
        AgentControlSpec(
          ControlKind.effort,
          c.currentEffortId,
          [
            for (final e in c.activeEfforts)
              (id: e.id, label: e.label, risky: false),
          ],
          setEffort,
          available: ready,
        ),
      if (c.modes.isNotEmpty)
        AgentControlSpec(
          ControlKind.mode,
          c.currentModeId,
          [
            for (final m in c.modes)
              (id: m.id, label: m.label, risky: m.isRisky),
          ],
          setMode,
          available: ready,
        ),
      if (session is AgentControlProvider)
        ...(session as AgentControlProvider).extraControls,
    ];
  }
}
