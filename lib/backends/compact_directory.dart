import '../core/errors.dart';
import '../domain/agent_profile.dart';

import '../core/shell_quote.dart';
import '../domain/agent_quota_target.dart';
import '../domain/extension_entry.dart';
import '../domain/host_profile.dart';
import '../transport/catalog_reads.dart';
import '../transport/chat_transport.dart';
import 'host_runtime.dart';

/// Restrict potentially very large catalogs to a disposable stdio server.
/// Icons, credentials, tool schemas and marketplace assets stay on the host.
Future<List<ExtensionEntry>> compactDirectory(
  ChatTransport transport,
  AgentQuotaTarget target,
  AuthCredential auth,
  CatalogKind kind,
  String? expectedIdentity, {
  bool preview = false,
}) async {
  final agent = target.agent;
  final host = target.host;
  final command = buildAgentExecCommand(
    cwd: agent.cwd,
    executable: agent.executable,
    args: [...normalizeProtocolArgs(agent.protocol, agent.args), 'app-server'],
    extraPath: host.extraPath,
    envVars: {...host.envVars, ...agent.envVars},
  );
  final operation = preview && kind == CatalogKind.apps ? 'preview' : kind.name;
  final raw = await HostRuntime.request(
    transport,
    host,
    auth,
    'exec python3 -I -c ${shellQuote(_filter)} $operation ${shellQuote(command)}',
    timeout: Duration(seconds: kind == CatalogKind.apps ? 96 : 48),
  );
  if (raw is! Map) throw const LinkIssue('protocol');
  if (kind == CatalogKind.apps &&
      (expectedIdentity == null || raw['identity'] != expectedIdentity)) {
    throw const LinkIssue('invalidAgent');
  }
  return parseCatalog(kind, raw, agent.cwd);
}

const _filter = r'''
import json,sys,subprocess,time,signal,hashlib
kind,cmd=sys.argv[1:]
preview=kind=='preview'
if preview: kind='apps'
method={'plugins':'plugin/installed','apps':'app/list','mcp':'mcpServerStatus/list'}[kind]
def stop(*args):
    raise TimeoutError()
signal.signal(signal.SIGALRM,stop)
signal.alarm(90 if kind=='apps' else 44)
p=subprocess.Popen(['/bin/sh','-c',cmd],stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.DEVNULL)
def send(**frame):
    p.stdin.write((json.dumps(frame)+'\n').encode())
    p.stdin.flush()
updates={}
def read(i):
    while True:
        line=p.stdout.readline(160*1024*1024)
        if not line.endswith(b'\n'):
            raise IOError()
        msg=json.loads(line)
        if msg.get('method')=='app/list/updated' and kind=='apps' and i>=2:
            for item in msg['params'].get('data') or []:
                if item.get('id'):
                    updates[item['id']]=item
            if preview and i==2 and updates:
                return dict(data=list(updates.values()))
            continue
        if msg.get('id')==i and 'method' not in msg:
            if i==2 and method=='plugin/installed' and (msg.get('error') or {}).get('code') in (-32601,-32600):
                send(id=30,method='plugin/list',params={})
                return read(30)
            return msg['result']
        if 'method' in msg and 'id' in msg:
            send(id=msg['id'],error=dict(code=-32601,message='unsupported'))
try:
    send(id=1,method='initialize',params=dict(clientInfo=dict(name='agentlink',version='1'),capabilities=dict(experimentalApi=True)))
    read(1)
    send(method='initialized')
    def identity(i):
        send(id=i,method='account/read',params=dict(refreshToken=False))
        account=read(i).get('account') or {}
        return hashlib.sha256(json.dumps([account.get('id'),account.get('email')],ensure_ascii=False,separators=(',',':')).encode()).hexdigest()
    owner=identity(40) if kind=='apps' else None
    rows=[]
    params={}
    for i in range(2,22):
        send(id=i,method=method,params=params)
        result=read(i)
        if kind=='plugins':
            for group in result['marketplaces']:
                for item in group['plugins']:
                    if item.get('installed'):
                        rows.append(dict(name=item.get('name'),installed=True,status='Enabled' if item.get('enabled') else 'Disabled'))
            break
        if kind=='apps':
            # Wait for the requested page. Never authorize from a notification alone.
            for item in result['data']:
                key=item.get('id')
                if key:
                    rows.append(item)
            if not result.get('nextCursor'): break
            params=dict(cursor=result['nextCursor'])
            continue
        for item in result['data']:
            rows.append({k:v[:300] if isinstance(v,str) else v for k,v in item.items() if k in ('name','id','isAccessible','isEnabled','description','authStatus') and isinstance(v,(str,bool))})
        if not result.get('nextCursor') or len(rows)>=1000: break
        params=dict(cursor=result['nextCursor'])
    if kind=='apps':
        if not preview and owner!=identity(41):
            raise ValueError('account changed')
        apps={item['id']:item for item in rows}
        for key,item in updates.items():
            if key not in apps:
                apps[key]=dict(item,isAccessible=False)
            else:
                for flag in ('isEnabled','isAccessible'):
                    if item.get(flag) is False:
                        apps[key][flag]=False
        rows=[{k:v[:180] if isinstance(v,str) and k!='id' else v for k,v in item.items() if k in ('name','id','isAccessible','isEnabled','description') and isinstance(v,(str,bool))} for item in apps.values()]
        rows.sort(key=lambda x:not (x.get('isEnabled') and x.get('isAccessible')))
    print(json.dumps(dict(marketplaces=[dict(plugins=rows)]) if kind=='plugins' else dict(data=rows,identity=owner)))
finally:
    signal.alarm(0)
    p.terminate()
    try:p.wait(timeout=2)
    except subprocess.TimeoutExpired:p.kill()
''';
