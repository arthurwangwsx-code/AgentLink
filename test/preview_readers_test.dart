import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:agent_chat_flutter/domain/content_reference.dart';
import 'package:agent_chat_flutter/domain/host_profile.dart';
import 'package:agent_chat_flutter/remote/preview_file_reader.dart';
import 'package:agent_chat_flutter/remote/remote_fs_service.dart';
import 'package:agent_chat_flutter/remote/preview_web_reader.dart';
import 'package:agent_chat_flutter/transport/chat_transport.dart';
import 'package:flutter_test/flutter_test.dart';

const _host = HostProfile('fixture.test', 22, 'fixture', 'SHA256:fixture');
const _credential = AuthCredential.none();

class _LocalFixtureTransport extends Fake implements ChatTransport {
  @override
  Future<TransportChannel> openCommand(
    HostProfile host,
    AuthCredential credential,
    String command,
  ) async {
    expect(host, same(_host));
    return _ProcessChannel(await Process.start('/bin/sh', ['-c', command]));
  }
}

class _ProcessChannel implements TransportChannel {
  _ProcessChannel(this.process) {
    done = process.exitCode.then((value) => exitCode = value);
  }

  final Process process;

  @override
  int? exitCode;

  @override
  late final Future<void> done;

  @override
  Stream<Uint8List> get stdout => process.stdout.map(Uint8List.fromList);

  @override
  Stream<Uint8List> get stderr => process.stderr.map(Uint8List.fromList);

  @override
  void write(Uint8List data) => process.stdin.add(data);

  @override
  Future<void> closeStdin() => process.stdin.close();

  @override
  Future<void> close() async {
    process.kill();
    await done;
  }
}

void main() {
  test('directory paging, nested search and missing directory errors', () async {
    final dir=await Directory.systemTemp.createTemp('agentlink-list-');
    addTearDown(()=>dir.delete(recursive:true));
    final sub=await Directory('${dir.path}/sub').create();
    for(var i=0;i<501;i++){File('${sub.path}/$i.md').createSync();}
    const fs=RemoteFsService();
    final pages=await fs.pages(_LocalFixtureTransport(),_host,_credential,sub.path).toList();
    expect(pages.map((p)=>p.length),[500,1]);
    final hits=await fs.pages(_LocalFixtureTransport(),_host,_credential,dir.path,query:'500.md').expand((p)=>p).toList();
    expect(hits.single.path,'${sub.path}/500.md');
    await expectLater(fs.listDirectory(_LocalFixtureTransport(),_host,_credential,'${dir.path}/missing'),throwsStateError);
  });

  test('export reads beyond preview cap and blocks protected targets', () async {
    final dir = await Directory.systemTemp.createTemp('agentlink-export-');
    addTearDown(() => dir.delete(recursive: true));
    final data = Uint8List(600000)..last = 99;
    final file = await File("${dir.path}/a ' 文件.bin").writeAsBytes(data);
    Future<ProcessResult> read(String path) => Process.run('/bin/sh',
        ['-c', PreviewFileReader.exportCommand(path, 'download')],
        stdoutEncoding: null);
    final result = await read(file.path);
    expect(result.exitCode, 0);
    expect(result.stdout, data);
    final protected = await File('${dir.path}/.env').writeAsString('fixture');
    expect((await read(protected.path)).exitCode, 23);
  });

  test('remote file reader allows UTF-8 inside the workspace and refuses an outside symlink', () async {
    final temp = await Directory.systemTemp.createTemp('agentlink-fixture-');
    addTearDown(() => temp.delete(recursive: true));
    final workspace = await Directory('${temp.path}/work').create();
    final inside = await File('${workspace.path}/a 文.md')
        .writeAsString('fixture text');
    final outside = await File('${temp.path}/outside.txt')
        .writeAsString('outside');
    final link = await Link('${workspace.path}/link.txt').create(outside.path);

    Future<PreviewFile> open(String path, {bool chatFile = false}) => const PreviewFileReader().read(
      transport: _LocalFixtureTransport(),
      host: _host,
      credential: _credential,
      root: chatFile ? path : workspace.path,
      path: path,
      cancellation: PreviewCancellation(),
    );

    expect((await open(outside.path, chatFile: true)).text, 'outside');
    final file = await open(inside.path);
    expect(file.text, 'fixture text');
    expect(file.kind, PreviewFileKind.markdown);
    await expectLater(
      open(link.path),
      throwsA(
        isA<PreviewFileException>().having(
          (e) => e.failure,
          'failure',
          PreviewFailure.outsideWorkspace,
        ),
      ),
    );
  });

  test('the host page reads bounded text and never follows a redirect or loads a subresource', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final requests = <String>[];
    server.listen((request) async {
      requests.add(request.uri.path);
      if (request.uri.path == '/redirect') {
        await request.response.redirect(Uri(path: '/hidden'));
        return;
      }
      request.response.headers.contentType = ContentType.html;
      request.response.write(
        '<h1>Fixture</h1><script>unsafe()</script>'
        '<p>Visible &amp; read-only</p><img src="/hidden">',
      );
      await request.response.close();
    });

    Future<String> open(String path) => const PreviewWebReader().read(
      transport: _LocalFixtureTransport(),
      host: _host,
      credential: _credential,
      reference: ContentReference.parse(
        'http://localhost:${server.port}/$path',
      ) as WebReference,
      cancellation: PreviewCancellation(),
    );

    expect(await open('index'), 'Fixture\nVisible & read-only');
    await expectLater(open('redirect'), throwsA(isA<PreviewFileException>()));
    expect(requests, ['/index', '/redirect']);
  });
}
