import '../domain/host_profile.dart';
import 'chat_transport.dart';
import 'ssh/ssh_transport.dart';

class TransportRegistry {
  final Map<TransportKind, ChatTransport> _transports;

  TransportRegistry({Map<TransportKind, ChatTransport>? transports})
    : _transports = transports ?? {TransportKind.ssh: SshTransport()};

  ChatTransport resolve(TransportKind kind) {
    final transport = _transports[kind];
    if (transport == null) {
      throw UnsupportedError('Transport not registered: ${kind.wireName}');
    }
    return transport;
  }

  Future<void> disconnectAll() async {
    for (final transport in _transports.values) {
      await transport.disconnectAll();
    }
  }
}
