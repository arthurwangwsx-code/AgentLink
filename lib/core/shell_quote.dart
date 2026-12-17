import 'errors.dart';

final RegExp controlCharsPattern = RegExp(r'[\x00-\x1f\x7f]');

String shellQuote(String value) => "'${value.replaceAll("'", "'\\''")}'";

bool isValidAbsolutePosixPath(String value) =>
    value.startsWith('/') &&
    value.length < 1024 &&
    !controlCharsPattern.hasMatch(value);

void assertSafeShellArgs(List<String> args) {
  if (args.any((arg) => arg.length > 1024 || controlCharsPattern.hasMatch(arg))) {
    throw const LinkIssue('invalidAgent');
  }
}

String buildExecCommand(String cwd, String executable, List<String> args) {
  if (!isValidAbsolutePosixPath(executable) || !isValidAbsolutePosixPath(cwd)) {
    throw const LinkIssue('invalidAgent');
  }
  assertSafeShellArgs(args);
  final commandParts = [executable, ...args].map(shellQuote).join(' ');
  return 'cd ${shellQuote(cwd)} && exec $commandParts';
}
