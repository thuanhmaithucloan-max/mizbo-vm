# Gui su kien ve bot, xac thuc bang token OIDC cua GitHub (khong can secret).
import os, sys, json, urllib.request

UA = 'mizbo-vm/1.0'

def token():
    u = os.environ['ACTIONS_ID_TOKEN_REQUEST_URL'] + '&audience=mizbo-vm'
    r = urllib.request.Request(u, headers={'Authorization': 'bearer ' + os.environ['ACTIONS_ID_TOKEN_REQUEST_TOKEN'], 'User-Agent': UA})
    return json.load(urllib.request.urlopen(r, timeout=30))['value']

data = {}
for a in sys.argv[1:]:
    k, v = a.split('=', 1)
    if v.startswith('@'):
        try:
            v = open(v[1:], errors='replace').read()[-20000:]
        except Exception as e:
            v = 'khong doc duoc file: ' + str(e)
    data[k] = v

req = urllib.request.Request(os.environ['CALLBACK'], data=json.dumps(data).encode(),
    headers={'Authorization': 'Bearer ' + token(), 'Content-Type': 'application/json', 'User-Agent': UA}, method='POST')
print(urllib.request.urlopen(req, timeout=30).read().decode())
