#!/usr/bin/env bash
# Phien VM tam tren runner cua GitHub. Het gio thi script ket thuc -> runner bi huy.
set -u
export DEBIAN_FRONTEND=noninteractive
PASS=$(openssl rand -hex 6)
echo "::add-mask::$PASS"
W="$HOME/vmwork"; mkdir -p "$W"
LIM=$((MINUTES * 60))
END=$(( $(date +%s) + LIM ))
export CALLBACK
say() { python3 vm/send.py "job=$JOB" "$@" || true; }

if [ "$VM_OS" = "kali" ] || [ "$VM_OS" = "debian" ]; then
  if [ "$VM_OS" = "kali" ]; then IMG=kalilinux/kali-rolling; else IMG=debian:stable; fi
  docker run -d --name box --net=host --privileged "$IMG" sleep infinity >/dev/null 2>&1 || { say event=error "msg=khong chay duoc container $IMG"; exit 1; }
  run() { timeout "$LIM" docker exec -e DEBIAN_FRONTEND=noninteractive box bash -lc "$*"; }
  run "apt-get update -qq && apt-get install -y -qq curl nano net-tools iputils-ping git python3 procps" >"$W/prep.log" 2>&1
  SHELLCMD="docker exec -it box bash -l"
else
  run() { timeout "$LIM" sudo -H bash -lc "$*"; }
  SHELLCMD="bash -l"
fi

if [ "$MODE" = "command" ]; then
  CMD=$(python3 vm/send.py "job=$JOB" event=fetch | python3 -c 'import sys,json;print(json.load(sys.stdin).get("cmd",""))')
  run "$CMD" >"$W/out.txt" 2>&1
  CODE=$?
  say event=result "exit=$CODE" "output=@$W/out.txt"
  exit 0
fi

curl -fsSL -o ttyd https://github.com/tsl0922/ttyd/releases/latest/download/ttyd.x86_64 && chmod +x ttyd
curl -fsSL -o cloudflared https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64 && chmod +x cloudflared

if [ "$MODE" = "terminal" ]; then
  PORT=7681; QUERY=""; USERNAME=mizbo
  nohup ./ttyd -p 7681 -i 127.0.0.1 -c "mizbo:$PASS" -W $SHELLCMD >"$W/ttyd.log" 2>&1 &
else
  PORT=6080; USERNAME=""
  QUERY="/vnc.html?autoconnect=1&resize=scale&password=$PASS"
  run "apt-get update -qq && apt-get install -y -qq xfce4 xfce4-terminal dbus-x11 tigervnc-standalone-server tigervnc-common novnc websockify" >"$W/desk.log" 2>&1
  run "mkdir -p /root/.vnc && printf '%s' '$PASS' | vncpasswd -f > /root/.vnc/passwd && chmod 600 /root/.vnc/passwd && printf '#!/bin/sh\nexec startxfce4\n' > /root/.vnc/xstartup && chmod +x /root/.vnc/xstartup && vncserver :1 -geometry 1280x720 -localhost yes" >>"$W/desk.log" 2>&1
  ( run "websockify --web /usr/share/novnc 6080 localhost:5901" >"$W/ws.log" 2>&1 & )
  sleep 5
fi

nohup ./cloudflared tunnel --url "http://127.0.0.1:$PORT" --no-autoupdate >"$W/cf.log" 2>&1 &
URL=""
for i in $(seq 1 45); do
  URL=$(grep -oE 'https://[a-z0-9-]+\.trycloudflare\.com' "$W/cf.log" | head -1)
  [ -n "$URL" ] && break
  sleep 2
done
if [ -z "$URL" ]; then say event=error "msg=khong mo duoc tunnel"; exit 1; fi

say event=ready "url=$URL$QUERY" "user=$USERNAME" "pass=$PASS"
while [ "$(date +%s)" -lt "$END" ]; do sleep 20; done
say event=done
