#!/bin/bash
# RustDesk VM tren GitHub Actions — bot erima dispatch qua workflow rustdesk.yml.
# Het MINUTES phut thi job ket thuc -> VM tu huy. May that (noi bot chay) khong lien quan.
set -u
export DEBIAN_FRONTEND=noninteractive
export XDG_RUNTIME_DIR=/tmp/xdg-ru
mkdir -p "$XDG_RUNTIME_DIR"; chmod 700 "$XDG_RUNTIME_DIR" 2>/dev/null || true
rd_log() { echo "[rd] $*"; }
rd_oidc() {
  [ -n "$ACTIONS_ID_TOKEN_REQUEST_TOKEN" ] || return 1
  local u="$ACTIONS_ID_TOKEN_REQUEST_URL"
  case "$u" in
    *\?*) u="$u&audience=mizbo-vm" ;;
    *)    u="$u?audience=mizbo-vm" ;;
  esac
  curl -fsS --max-time 20 -H "Authorization: Bearer $ACTIONS_ID_TOKEN_REQUEST_TOKEN" "$u" | python3 -c "import json,sys;print(json.load(sys.stdin).get('value',''))" 2>/dev/null
}
rd_cb() {
  local tk
  tk=$(rd_oidc) || true
  [ -n "$CALLBACK" ] && [ -n "$tk" ] || return 0
  curl -fsS --max-time 20 -X POST "$CALLBACK" -H "Authorization: Bearer $tk" -H "Content-Type: application/json" -d "$1" >/dev/null 2>&1 || true
}
rd_fail() {
  rd_log "LOI: $1"
  rd_cb "{"job":"$JOB","event":"error","msg":$(python3 -c "import json,sys;print(json.dumps(sys.argv[1][:200]))" "$1")}"
  exit 1
}
JOB=${JOB:-unknown}
MINUTES=${MINUTES:-60}
CALLBACK=${CALLBACK:-}

rd_log "cai desktop ao (xvfb/openbox)..."
sudo apt-get update -y -qq >/dev/null 2>&1 || true
sudo apt-get install -y -qq --no-install-recommends xvfb x11-xserver-utils dbus-x11 openbox xterm python3 curl ca-certificates >/dev/null 2>&1 || rd_fail "apt cai desktop that bai"
rd_log "tai RustDesk ban moi nhat..."
TAGURL=$(curl -fsSL -o /dev/null -w "%{url_effective}" --max-time 30 https://github.com/rustdesk/rustdesk/releases/latest || true)
TAG=$(printf "%s" "$TAGURL" | grep -oE "tag/[^/?#]+" | head -1 | cut -d/ -f2)
[ -n "$TAG" ] || rd_fail "khong xac dinh duoc phien ban RustDesk tu GitHub Releases"
DEB="https://github.com/rustdesk/rustdesk/releases/download/$TAG/rustdesk-$TAG-x86_64.deb"
rd_log "tai $DEB"
curl -fsSL --max-time 300 -o /tmp/rd.deb "$DEB" || rd_fail "tai rustdesk deb that bai"
sudo apt-get install -y -qq /tmp/rd.deb >/dev/null 2>&1 || { sudo dpkg -i /tmp/rd.deb >/dev/null 2>&1 || rd_fail "dpkg cai rustdesk that bai"; sudo apt-get install -f -y -qq >/dev/null 2>&1 || true; }
command -v rustdesk >/dev/null 2>&1 || rd_fail "rustdesk khong ton tai sau khi cai"

rd_log "khoi dong desktop ao..."
mkdir -p /tmp/.X11-unix; chmod 1777 /tmp/.X11-unix 2>/dev/null || true
Xvfb :0 -screen 0 1600x900x24 -nolisten tcp >/dev/null 2>&1 &
sleep 3
DISPLAY=:0 openbox >/dev/null 2>&1 &
sleep 1
rd_log "dat mat khau + khoi dong RustDesk..."
sudo systemctl disable --now rustdesk >/dev/null 2>&1 || true
pkill -x rustdesk >/dev/null 2>&1 || true
sleep 1
PASS=$(tr -dc "A-Za-z0-9" </dev/urandom | head -c 12)
DISPLAY=:0 rustdesk --password "$PASS" >/dev/null 2>&1 || true
DISPLAY=:0 rustdesk --service >/dev/null 2>&1 &
sleep 8
ID=""
for i in 1 2 3 4 5 6; do
  ID=$(rustdesk --get-id 2>/dev/null | grep -oE "[0-9]{9,}" | head -1)
  [ -n "$ID" ] && break
  sleep 5
done
[ -n "$ID" ] || rd_fail "chua lay duoc RustDesk ID — xem log cac buoc tren Actions"
rd_log "RD_ID=$ID RD_PASS=$PASS"
rd_cb "{"job":"$JOB","event":"rd","id":"$ID","pass":"$PASS"}"
rd_log "VM song toi khong qua $MINUTES phut (het gio job ket thuc, VM tu huy)..."
END=$(( $(date +%s) + MINUTES * 60 ))
while [ "$(date +%s)" -lt "$END" ]; do sleep 240; done
rd_cb "{"job":"$JOB","event":"done"}" || true
rd_log "het gio — VM tu huy."
