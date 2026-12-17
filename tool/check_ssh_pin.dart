import 'dart:io';

import 'package:agent_chat_flutter/link.dart';

Future<void> main(List<String> args) async {
  if (args.length != 3) {
    throw ArgumentError('Usage: check_ssh_pin host user trusted_fingerprint');
  }
  final target = HostTarget(args[0], 22, args[1]);
  try {
    await SshLink.check(target, null);
    throw StateError('An unpinned host was allowed.');
  } on LinkIssue catch (issue) {
    if (issue.stage != 'unverified' || issue.observed != args[2]) rethrow;
  }
  const wrong = 'SHA256:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA';
  try {
    await SshLink.check(target.pinned(wrong), null);
    throw StateError('A mismatched host was allowed.');
  } on LinkIssue catch (issue) {
    if (issue.stage != 'mismatch') rethrow;
  }
  stdout.writeln(
    'SSH trust preflight passed: fingerprint matched trusted input; wrong pin rejected. No login attempted.',
  );
}
