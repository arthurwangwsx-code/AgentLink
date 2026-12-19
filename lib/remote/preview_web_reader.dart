import 'dart:convert';

import '../core/shell_quote.dart';
import '../domain/content_reference.dart';
import '../domain/host_profile.dart';
import '../transport/chat_transport.dart';
import 'preview_file_reader.dart';

class PreviewWebReader {
  const PreviewWebReader();

  static bool supports(WebReference reference) =>
      reference.isHostLoopback && reference.uri.scheme == 'http';

  Future<String> read({
    required ChatTransport transport,
    required HostProfile host,
    required AuthCredential credential,
    required WebReference reference,
    required PreviewCancellation cancellation,
  }) async {
    if (!supports(reference)) {
      throw const PreviewFileException(PreviewFailure.unsupported);
    }
    final uri = reference.uri;
    final address = uri.host == '::1'
        ? '::1'
        : uri.host.startsWith('127.')
        ? uri.host
        : '127.0.0.1';
    final target =
        '${uri.path.isEmpty ? '/' : uri.path}'
        '${uri.hasQuery ? '?${uri.query}' : ''}';
    final authority = uri.host == '::1'
        ? '[::1]:${uri.port}'
        : '${uri.host}:${uri.port}';
    final command =
        'python3 -I -c ${shellQuote(_get)} '
        '${shellQuote(address)} ${uri.port} '
        '${shellQuote(authority)} ${shellQuote(target)}';
    final result = await readPreviewCommand(
      transport: transport,
      host: host,
      credential: credential,
      command: command,
      maxBytes: 512 * 1024,
      cancellation: cancellation,
    );
    switch (result.exitCode) {
      case 0:
        return utf8.decode(result.bytes);
      case 24:
      case 127:
        throw const PreviewFileException(PreviewFailure.unsupported);
      case 25:
        throw const PreviewFileException(PreviewFailure.tooLarge);
      default:
        throw const PreviewFileException(PreviewFailure.unavailable);
    }
  }

  // No proxy, redirects, cookies, credentials, browser engine or local port.
  static const _get = r'''
import http.client, ipaddress, sys
from html.parser import HTMLParser

class Text(HTMLParser):
    ignored = {"script", "style", "template", "iframe", "svg", "noscript"}
    blocks = {"title", "p", "div", "section", "article", "pre", "br", "li",
              "h1", "h2", "h3", "h4", "h5", "h6", "tr"}
    void = {"br", "hr", "img", "input", "link", "meta", "source", "wbr",
            "area", "base", "col", "embed", "param", "track"}
    def __init__(self):
        super().__init__()
        self.skip = []
        self.parts = []
    def handle_starttag(self, tag, attrs):
        if tag not in self.void and (self.skip or tag in self.ignored):
            self.skip.append(tag)
        if not self.skip and tag in self.blocks:
            self.parts.append("\n")
    def handle_startendtag(self, tag, attrs):
        if not self.skip and tag in self.blocks:
            self.parts.append("\n")
    def handle_endtag(self, tag):
        if self.skip:
            if self.skip[-1] == tag:
                self.skip.pop()
        elif tag in self.blocks:
            self.parts.append("\n")
    def handle_data(self, text):
        if not self.skip:
            self.parts.append(text)

address, port, authority, path = sys.argv[1:]
if not ipaddress.ip_address(address).is_loopback or not path.startswith("/"):
    sys.exit(24)
connection = http.client.HTTPConnection(address, int(port), timeout=5)
limit = 512 * 1024
try:
    connection.request("GET", path, headers={"Host": authority, "Connection": "close",
                        "Accept": "text/html, text/plain, application/json"})
    with connection.getresponse() as response:
        if not 200 <= response.status < 300:
            sys.exit(24)
        data = response.read(limit + 1)
        if len(data) > limit:
            sys.exit(25)
        media = response.headers.get_content_type()
        if media not in {"text/html", "text/plain", "application/json"}:
            sys.exit(24)
        message = data.decode(response.headers.get_content_charset() or "utf-8", "replace")
        if media == "text/html":
            parser = Text()
            parser.feed(message)
            parser.close()
            message = "\n".join(line.strip() for line in "".join(parser.parts).splitlines() if line.strip())
        output = message.encode("utf-8")
        if len(output) > limit:
            sys.exit(25)
        sys.stdout.buffer.write(output)
except (OSError, ValueError, LookupError, http.client.HTTPException):
    sys.exit(26)
finally:
    connection.close()
''';
}
