#!/bin/bash
# RustDesk VM tren GitHub Actions — ban 6 SECURE (mat khau do BOT gi, runner xin qua callback OIDC).
# Bot sinh pass truoc khi dispatch; runner xin lai qua event 'cred' → pass KHONG bao gio xuat hien
# trong log/input/artifact cua GitHub (repo public van an toan — nguoi la chi thay ID, khong vao duoc).
# VM song dung MINUTES phut (bot gui = 30) roi tu huy. May that (noi bot chay) khong lien quan.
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
  tk=$(rd_oidc) || return 1
  [ -n "$CALLBACK" ] || return 1
  curl -fsS --max-time 20 -X POST "$CALLBACK" -H "Authorization: Bearer $tk" -H "Content-Type: application/json" -d "$1" >/dev/null 2>&1
}
rd_cb_retry() { local i; for i in 1 2 3 4 5; do rd_cb "$1" && return 0; sleep 8; done; return 1; }
rd_cred() {
  local tk body
  tk=$(rd_oidc) || return 1
  [ -n "$CALLBACK" ] || return 1
  body=$(curl -fsS --max-time 20 -X POST "$CALLBACK" -H "Authorization: Bearer $tk" -H "Content-Type: application/json" -d "{\"job\":\"$JOB\",\"event\":\"cred\"}" 2>/dev/null) || return 1
  printf '%s' "$body" | python3 -c "import json,sys;print(json.load(sys.stdin).get('pass',''))" 2>/dev/null
}
rd_mask() { local s="$1"; [ -n "${PASS:-}" ] && s="${s//"$PASS"/***}"; printf "%s" "$s"; }
rd_fail() {
  rd_log "LOI: $(rd_mask "$1")"
  rd_cb_retry "{\"job\":\"$JOB\",\"event\":\"error\",\"msg\":$(python3 -c "import json,sys;print(json.dumps(sys.argv[1][:200]))" "$(rd_mask "$1")")}" || true
  exit 1
}
JOB=${JOB:-unknown}
MINUTES=${MINUTES:-30}
CALLBACK=${CALLBACK:-}

rd_log "xin mat khau tu bot qua callback OIDC (event cred — khong in mat khau ra log)..."
PASS=""
for i in 1 2 3 4 5 6; do
  PASS=$(rd_cred 2>/dev/null | tr -dc 'A-Za-z0-9')
  [ "${#PASS}" -ge 10 ] && break
  PASS=""
  sleep 10
done
[ "${#PASS}" -ge 10 ] || rd_fail "khong nhan duoc mat khau tu bot qua callback cred — huy VM de tranh pass loi"
rd_log "da nhan mat khau tu bot (khong in gia tri ra log)."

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

# ── DAT MAT KHAU CO KIEM TRA (fix "nhap dung pass ma bao sai") ──
# set → start daemon → config PHAI giu duoc hash pass (nguyen ven qua 2 lan doc lien tiep);
# hong thi set lai qua IPC (daemon la nguoi ghi config duy nhat) / restart — van hong thi
# FAIL THAT, khong bao gio tra "ready" voi pass rac nua.
RD_CFG="$HOME/.config/rustdesk"
RD_PWRE="(^|[[:space:]])password[[:space:]]*="
rd_pwhash() { grep -hE "$RD_PWRE" "$RD_CFG/RustDesk.toml" "$RD_CFG/RustDesk2.toml" 2>/dev/null | sort | md5sum | cut -d" " -f1; }
rd_pw_nonempty() { grep -hE "$RD_PWRE" "$RD_CFG/RustDesk.toml" "$RD_CFG/RustDesk2.toml" 2>/dev/null | grep -vE "[[:space:]]*=[[:space:]]*\"\"" | grep -q .; }
rd_pw_stable() { local a b; a=$(rd_pwhash); sleep 2; b=$(rd_pwhash); rd_pw_nonempty && [ -n "$a" ] && [ "$a" = "$b" ]; }
rd_stop_all() {
  sudo systemctl disable --now rustdesk >/dev/null 2>&1 || true
  sudo systemctl stop rustdesk >/dev/null 2>&1 || true
  sudo pkill -x rustdesk >/dev/null 2>&1 || pkill -x rustdesk >/dev/null 2>&1 || true
  sleep 1
}
rd_set_pw() {
  local out rc
  out=$(DISPLAY=:0 rustdesk --password "$PASS" 2>&1); rc=$?
  [ "$rc" -eq 0 ] || rd_log "canh bao: rustdesk --password ma loi $rc: $(rd_mask "$out")"
  return "$rc"
}
rd_stop_all
rd_set_pw || true
if pgrep -x rustdesk >/dev/null 2>&1; then
  rd_log "daemon tu khoi dong sau --password — cho 5s..."
  sleep 5
else
  rd_log "khoi dong RustDesk service..."
  DISPLAY=:0 rustdesk --service >/dev/null 2>&1 &
  sleep 8
fi
pwok=0
for a in 1 2 3 4; do
  if rd_pw_stable; then pwok=1; break; fi
  rd_log "lan $a: config chua giu duoc mat khau — set lai qua IPC (daemon dang chay)..."
  DISPLAY=:0 rustdesk --password "$PASS" >/dev/null 2>&1 || true
  sleep 5
  if rd_pw_stable; then pwok=1; break; fi
  rd_log "van chua OK — restart toan bo rustdesk roi set lai tu dau..."
  rd_stop_all
  rd_set_pw || true
  pgrep -x rustdesk >/dev/null 2>&1 || { DISPLAY=:0 rustdesk --service >/dev/null 2>&1 & sleep 8; }
done
[ "$pwok" = "1" ] || rd_fail "khong giu duoc mat khau trong config RustDesk — khong tra VM de tranh pass sai"
rd_log "mat khau da duoc xac nhan giu trong config (khong in gia tri)."

ID=""
for i in 1 2 3 4 5 6 7 8; do
  ID=$(rustdesk --get-id 2>/dev/null | grep -oE "[0-9]{9,}" | head -1)
  [ -n "$ID" ] && break
  sleep 5
done
[ -n "$ID" ] || rd_fail "chua lay duoc RustDesk ID — xem log cac buoc tren Actions"
rd_log "RD_ID=$ID"
rd_cb_retry "{\"job\":\"$JOB\",\"event\":\"rd\",\"id\":\"$ID\"}" || rd_log "WARN: khong gui duoc ID ve bot (ID khong co pass thi nguoi la van khong vao duoc VM)"
rd_log "VM song dung $MINUTES phut ke tu luc nay, het gio job ket thuc -> VM tu huy..."
END=$(( $(date +%s) + MINUTES * 60 ))
while [ "$(date +%s)" -lt "$END" ]; do sleep 240; done
rd_cb_retry "{\"job\":\"$JOB\",\"event\":\"done\"}" || true
rd_log "het gio — VM tu huy."
