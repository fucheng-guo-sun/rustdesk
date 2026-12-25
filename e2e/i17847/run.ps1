# Issue #17847: View Camera against the installed service (its --server process runs as SYSTEM) with a virtual camera.
# before = the nightly build of master, after = the same files with librustdesk.dll of this PR.
$ErrorActionPreference = 'Stop'; $ProgressPreference = 'SilentlyContinue'
$out = "$PWD\out"; New-Item -ItemType Directory -Force $out | Out-Null
function Say($s) { Write-Output $s; Add-Content "$out\results.txt" $s }
$pf = "$env:ProgramFiles\RustDesk"
$sysRoot = 'C:\Windows\ServiceProfiles\LocalService\AppData\Roaming\RustDesk'
$env:RD_PW = 'Rd' + [guid]::NewGuid().ToString('N').Substring(0, 16)
Write-Output "::add-mask::$env:RD_PW"
$utf8 = New-Object System.Text.UTF8Encoding($false)
foreach ($cfg in "$sysRoot\config", "$env:APPDATA\RustDesk\config") {
  New-Item -ItemType Directory -Force $cfg | Out-Null
  [IO.File]::WriteAllText("$cfg\RustDesk.toml", "password = '$env:RD_PW'`n", $utf8)
  [IO.File]::WriteAllText("$cfg\RustDesk2.toml", "[options]`ndirect-server = 'Y'`ncustom-rendezvous-server = '127.0.0.1'`nverification-method = 'use-permanent-password'`napprove-mode = 'password'`nenable-camera = 'Y'`n", $utf8)
}
$o = Get-CimInstance Win32_OperatingSystem
Say "image $env:ImageOS $env:ImageVersion, $($o.Caption) $($o.Version)"

Remove-Item C:\vcam\stop -ErrorAction SilentlyContinue
$cam = Start-Process C:\vcam\start.exe -ArgumentList 'C:\vcam\stop', 'all' -PassThru -NoNewWindow -RedirectStandardOutput "$out\vcam.txt"
Start-Sleep 6
Say "virtual camera for all users: $(if ($cam.HasExited) { 'NOT RUNNING' } else { 'up' }) ($((Get-Content "$out\vcam.txt") -join '; '))"

$dumps = "$out\dumps"; New-Item -ItemType Directory -Force $dumps | Out-Null
$k = 'HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting\LocalDumps\rustdesk.exe'
New-Item -Force $k | Out-Null
Set-ItemProperty $k DumpFolder $dumps; Set-ItemProperty $k DumpType 1 -Type DWord; Set-ItemProperty $k DumpCount 5 -Type DWord

$p = Start-Process "$PWD\native\rustdesk.exe" -ArgumentList '--silent-install' -PassThru
if (-not $p.WaitForExit(240000)) { Say 'silent install still running after 240 s' }

function Server { Get-CimInstance Win32_Process -Filter "Name='rustdesk.exe'" | Where-Object { $_.CommandLine -match '--server' } | Select-Object -First 1 }
function WaitListen {
  $d = (Get-Date).AddSeconds(120)
  while ((Get-Date) -lt $d -and -not (Get-NetTCPConnection -LocalPort 21118 -State Listen -ErrorAction SilentlyContinue)) { Start-Sleep 2 }
  Start-Sleep 3
}
function StopAll {
  Stop-Service RustDesk -Force -ErrorAction SilentlyContinue
  Start-Sleep 2; Get-Process rustdesk -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue; Start-Sleep 3
}
$ErrorActionPreference = 'Continue'
$cdb = Get-ChildItem 'C:\Program Files (x86)\Windows Kits\10\Debuggers\x64\cdb.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
$env:_NT_SYMBOL_PATH = "srv*C:\sym*https://msdl.microsoft.com/download/symbols"
$script = @('sxd av', 'sxd eh', 'sxi ld', 'bu mfplat!MFShutdown ".echo ==MFSHUTDOWN; k 14; g"', 'bu RTWorkQ!CPlatform::FinalShutdown ".echo ==LAST-SHUTDOWN; k 24; g"',
            'sxe -c ".echo ==AV; k 30; g" av', 'g') -join "`n"
Set-Content C:\vcam\cdb.txt $script

function Case($variant, $label, $seconds, $more) {
  $before = (Server).ProcessId
  $j = python e2e\i17847\cam.py "$variant-$label" $seconds $out @more 2>&1 | Select-Object -Last 1
  Start-Sleep 3
  $after = (Server).ProcessId
  Say "$variant | $label | $j | --server $(if ($before -and $before -eq $after) { 'same process' } else { "DIED (pid $before -> $after)" })"
  if ($before -ne $after) { WaitListen }
}

foreach ($variant in 'before', 'after') {
  StopAll
  if ($variant -eq 'after') { Copy-Item built\librustdesk.dll "$pf\librustdesk.dll" -Force }
  Start-Service RustDesk; WaitListen
  $s = Server
  $who = (Invoke-CimMethod -InputObject $s -MethodName GetOwner).User
  Say "===== $variant : librustdesk.dll $((Get-FileHash "$pf\librustdesk.dll").Hash.Substring(0, 12)); --server runs as $who in session $($s.SessionId), this job is in session $((Get-Process -Id $PID).SessionId)"
  foreach ($i in 1..5) { Case $variant "camera-$i" 6 @() }
  Case $variant 'desktop' 5 @('desktop')
  Case $variant 'camera-after-desktop' 20 @()
  # Two viewers at once: the second closes while the first goes on.
  $a = Start-Job -ScriptBlock { param($d, $o, $v, $pw) Set-Location $d; $env:RD_PW = $pw; python e2e\i17847\cam.py "$v-two-a" 20 $o } -ArgumentList $PWD, $out, $variant, $env:RD_PW
  Start-Sleep 7
  Case $variant 'two-b' 5 @()
  $aj = Receive-Job $a -Wait | Select-Object -Last 1
  Say "$variant | two-a | $aj | --server pid $((Server).ProcessId)"
  # A real controller window.
  $ctl = Start-Process "$pf\rustdesk.exe" -ArgumentList '--view-camera', '127.0.0.1:21118', '--password', $env:RD_PW -PassThru
  Start-Sleep 25
  python e2e\i17847\shot.py "$out\$variant-window.png" 2>&1 | ForEach-Object { Say "$variant | RustDesk controller | $_" }
  Get-CimInstance Win32_Process -Filter "Name='rustdesk.exe'" | Where-Object { $_.CommandLine -notmatch '--server|--service|--tray|--cm' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
  Start-Sleep 4
  Case $variant 'after-the-window' 5 @()
  if ($cdb) {
    foreach ($n in 1, 2) {
      # The first pass loads the symbols, the second is the one to read.
      $d = Start-Process $cdb.FullName -ArgumentList '-pd', '-p', (Server).ProcessId, '-cf', 'C:\vcam\cdb.txt' -PassThru -NoNewWindow -RedirectStandardOutput "$out\trace-$variant-$n.txt" -RedirectStandardError "$out\trace-$variant-$n.err"
      Start-Sleep 25
      $env:LOGIN_TIMEOUT = '240'
      Case $variant "under-debugger-$n" 6 @()
      $env:LOGIN_TIMEOUT = '40'
      Start-Sleep 5; Stop-Process -Id $d.Id -Force -ErrorAction SilentlyContinue; Start-Sleep 3
    }
    $t = Get-Content "$out\trace-$variant-2.txt"
    $last = 0; $inside = 0; $cur = $false
    foreach ($l in $t) {
      if ($l -match '^==') { $cur = $l -match '^==LAST-SHUTDOWN'; if ($cur) { $last++ } }
      elseif ($cur -and $l -match 'FrameServerClient!FsProxy::Shutdown') { $inside++; $cur = $false }
    }
    Say "$variant | trace of --server | last Media Foundation shutdowns: $last, of them inside FrameServerClient!FsProxy::Shutdown: $inside | access violations: $(($t | Select-String '^==AV').Count)"
  }
}
# No camera at all: the login must not take the service down.
New-Item C:\vcam\stop -Force | Out-Null; Start-Sleep 5
Case 'after' 'no-camera' 4 @()
Say "crash dumps: $((Get-ChildItem $dumps -ErrorAction SilentlyContinue | ForEach-Object Name) -join ' ')"
Say "Application Error events: $((Get-WinEvent -FilterHashtable @{ LogName = 'Application'; ProviderName = 'Application Error' } -ErrorAction SilentlyContinue | Where-Object { $_.Message -match 'rustdesk' }).Count)"
Get-ChildItem "$sysRoot\log" -Recurse -File -Force -ErrorAction SilentlyContinue | ForEach-Object { Select-String -LiteralPath $_.FullName -Pattern 'camera|Camera' | Select-Object -Last 25 | ForEach-Object { $_.Line } } | Set-Content "$out\camera-log.txt"
exit 0
