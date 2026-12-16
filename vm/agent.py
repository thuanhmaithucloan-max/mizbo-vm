import codecs, json, os, signal, subprocess, tempfile, time, urllib.request, urllib.error

JOB, CALLBACK = os.environ['JOB'], os.environ['CALLBACK']
OIDC_URL = os.environ.pop('ACTIONS_ID_TOKEN_REQUEST_URL')
OIDC_TOKEN = os.environ.pop('ACTIONS_ID_TOKEN_REQUEST_TOKEN')
ENV = dict(os.environ, DEBIAN_FRONTEND='noninteractive', HOME='/root', PIP_BREAK_SYSTEM_PACKAGES='1')
token, token_at = '', 0
procs = {}

def http(url, headers, data=None):
    req = urllib.request.Request(url, data=data, headers=headers)
    with urllib.request.urlopen(req, timeout=20) as r:
        return json.load(r)

def sync(results):
    global token, token_at
    if time.time() - token_at > 120:
        token = http(OIDC_URL + '&audience=mizbo-vm', {'Authorization': 'Bearer ' + OIDC_TOKEN})['value']
        token_at = time.time()
    body = json.dumps({'job': JOB, 'event': 'sync', 'results': results}).encode()
    try:
        return http(CALLBACK, {'Authorization': 'Bearer ' + token, 'Content-Type': 'application/json', 'User-Agent': 'mizbo-vm'}, body)
    except urllib.error.HTTPError as e:
        if e.code == 401: token_at = 0
        raise

def start(c):
    log = tempfile.NamedTemporaryFile(delete=False)
    p = subprocess.Popen(['bash', '-c', c['cmd']], stdin=subprocess.DEVNULL, stdout=log, stderr=log, env=ENV, cwd='/root', start_new_session=True)
    log.close()
    procs[c['id']] = {'p': p, 'f': open(log.name, 'rb'), 'dec': codecs.getincrementaldecoder('utf-8')('replace'), 'pending': ''}

def kill(i):
    if i in procs:
        try: os.killpg(procs[i]['p'].pid, signal.SIGKILL)
        except ProcessLookupError: pass

def collect():
    out = []
    for i, s in procs.items():
        code = s['p'].poll()
        size = os.fstat(s['f'].fileno()).st_size
        if size - s['f'].tell() > 200000:
            s['f'].seek(size - 32000)
            s['pending'] += '\n...(cat bot output)...\n'
        if len(s['pending']) < 32000:
            s['pending'] += s['dec'].decode(s['f'].read(32000))
        done = code is not None and s['f'].tell() >= os.fstat(s['f'].fileno()).st_size
        out.append({'id': i, 'out': s['pending'], 'done': done, 'exit': code if done else None})
    return out

subprocess.run('apt-get update -qq', shell=True, env=ENV)
last_ok = time.time()
while time.time() - last_ok < 180:
    results = collect()
    try:
        r = sync(results)
    except Exception as e:
        print('sync loi:', type(e).__name__, flush=True)
        time.sleep(3)
        continue
    last_ok = time.time()
    for x in results:
        procs[x['id']]['pending'] = ''
        if x['done']:
            procs.pop(x['id'])['f'].close()
    if r.get('stop'): break
    for c in r.get('cmds', []): start(c)
    for i in r.get('kill', []): kill(i)
    time.sleep(1 if procs else 2)
for i in list(procs): kill(i)
print('VM ket thuc')
