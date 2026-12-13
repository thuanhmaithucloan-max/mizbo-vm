# Phien VM tam tren runner Windows. Het gio thi script ket thuc -> runner bi huy.
$ErrorActionPreference = 'Continue'
$pass = 'Mz' + (-join ((48..57) + (97..122) | Get-Random -Count 10 | ForEach-Object { [char]$_ })) + '!A9'
Write-Output "::add-mask::$pass"
$minutes = [int]$env:MINUTES
$end = (Get-Date).AddMinutes($minutes)
function Say { python vm/send.py "job=$env:JOB" @args }

if ($env:MODE -eq 'command') {
  $r = python vm/send.py "job=$env:JOB" event=fetch | ConvertFrom-Json
  $out = Join-Path $env:RUNNER_TEMP 'out.txt'
  $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes([string]$r.cmd))
  $p = Start-Process powershell -ArgumentList '-NoProfile', '-EncodedCommand', $enc -RedirectStandardOutput $out -RedirectStandardError "$out.err" -PassThru -NoNewWindow
  if (-not $p.WaitForExit($minutes * 60000)) { $p.Kill() }
  Get-Content "$out.err" -ErrorAction SilentlyContinue | Add-Content $out
  Say event=result "exit=$($p.ExitCode)" "output=@$out"
  exit 0
}

$work = $env:RUNNER_TEMP
$url = ''; $user = ''

if ($env:MODE -eq 'terminal') {
  Invoke-WebRequest 'https://github.com/tsl0922/ttyd/releases/latest/download/ttyd.win32.exe' -OutFile "$work\ttyd.exe"
  Invoke-WebRequest 'https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-windows-amd64.exe' -OutFile "$work\cloudflared.exe"
  Start-Process "$work\ttyd.exe" -ArgumentList '-p', '7681', '-i', '127.0.0.1', '-c', "mizbo:$pass", '-W', 'powershell.exe' -RedirectStandardOutput "$work\ttyd.log" -RedirectStandardError "$work\ttyd.err" -NoNewWindow
  Start-Process "$work\cloudflared.exe" -ArgumentList 'tunnel', '--url', 'http://127.0.0.1:7681', '--no-autoupdate' -RedirectStandardOutput "$work\cf.out" -RedirectStandardError "$work\cf.log" -NoNewWindow
  for ($i = 0; $i -lt 45 -and -not $url; $i++) {
    Start-Sleep 2
    $m = Select-String -Path "$work\cf.log" -Pattern 'https://[a-z0-9-]+\.trycloudflare\.com' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($m) { $url = $m.Matches[0].Value }
  }
  $user = 'mizbo'
} else {
  # Giao dien Windows: Remote Desktop, mo cong TCP ra ngoai bang bore.pub (khong can tai khoan)
  Set-ItemProperty 'HKLM:\System\CurrentControlSet\Control\Terminal Server' -Name fDenyTSConnections -Value 0
  Enable-NetFirewallRule -DisplayGroup 'Remote Desktop'
  net user mizbo $pass /add | Out-Null
  net localgroup administrators mizbo /add | Out-Null
  net localgroup 'Remote Desktop Users' mizbo /add | Out-Null
  $rel = Invoke-RestMethod 'https://api.github.com/repos/ekzhang/bore/releases/latest'
  $asset = $rel.assets | Where-Object { $_.name -like '*x86_64-pc-windows-msvc.zip' } | Select-Object -First 1
  Invoke-WebRequest $asset.browser_download_url -OutFile "$work\bore.zip"
  Expand-Archive "$work\bore.zip" -DestinationPath $work -Force
  Start-Process "$work\bore.exe" -ArgumentList 'local', '3389', '--to', 'bore.pub' -RedirectStandardOutput "$work\bore.log" -RedirectStandardError "$work\bore.err" -NoNewWindow
  for ($i = 0; $i -lt 30 -and -not $url; $i++) {
    Start-Sleep 2
    $m = Select-String -Path "$work\bore.log" -Pattern 'bore\.pub:\d+' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($m) { $url = $m.Matches[0].Value }
  }
  $user = 'mizbo'
}

if (-not $url) { Say event=error 'msg=khong mo duoc tunnel'; exit 1 }
Say event=ready "url=$url" "user=$user" "pass=$pass"
while ((Get-Date) -lt $end) { Start-Sleep 20 }
Say event=done
