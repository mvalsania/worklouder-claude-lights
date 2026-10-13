#pwsh
# Work Louder lights helper: mirrors the top 5 Claude Code sessions (needs input > working > completed)
# onto the 5 agent keys of layer 1, glows the ring amber while anything needs input, and opens
# row N of the background-sessions list (left arrow) when agent key N is pressed.
# Paths are Windows paths to the files feeder.py uses; start.sh passes them in.
param([Parameter(Mandatory)][string]$SlotsFile, [Parameter(Mandatory)][string]$PressedFile)
Add-Type -AssemblyName System.Windows.Forms
$colors = @{ needs_input = 16756736; working = 2981881; completed = 51283 }
$rank = @{ needs_input = 0; working = 1; completed = 2 }

function Open-Board {
  foreach ($d in (Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | ? { $_.InstanceId -match '303A.*8298' -and $_.Class -eq 'HIDClass' -and $_.Status -eq 'OK' })) {
    $dev = '\\?\' + ($d.InstanceId -replace '\\','#') + '#{4d1e55b2-f16f-11cf-88cb-001111000030}'
    try {
      $hd = [System.IO.File]::OpenHandle($dev, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::ReadWrite, [IO.FileOptions]::Asynchronous)
      $script:fs = [System.IO.FileStream]::new($hd, [IO.FileAccess]::ReadWrite, 0, $true)
      $script:rx = [Collections.Generic.List[byte]]::new(); $script:buf = [byte[]]::new(64); $script:readTask = $null
      $script:nextId = 100; $script:events = [Collections.Generic.Queue[object]]::new()
      if ((Invoke-Rpc 'sys.version' '{}' 1500) -match 'version') { return $true }
      $script:fs.Dispose()
    } catch {}
  }
  $false
}
# Reads whatever reports have arrived (waiting up to $waitMs for the first) and returns complete lines.
function Read-Lines([int]$waitMs) {
  $lines = @()
  while ($true) {
    if (-not $script:readTask) { $script:readTask = $script:fs.ReadAsync($script:buf, 0, 64) }
    if (-not $script:readTask.Wait($waitMs)) { break }
    $null = $script:readTask.Result; $b = $script:buf; $script:readTask = $null; $waitMs = 0
    if ($b[1] -eq 2 -and $b[2] -gt 0) { $script:rx.AddRange([byte[]]$b[3..(2 + $b[2])]) }
    while ($true) {
      $i = $script:rx.FindIndex([Predicate[byte]]{ param($x) $x -eq 10 -or $x -eq 13 })
      if ($i -lt 0) { break }
      $line = [Text.Encoding]::UTF8.GetString($script:rx.GetRange(0, $i).ToArray()); $script:rx.RemoveRange(0, $i + 1)
      if ($line.Trim()) { $lines += $line }
    }
  }
  $lines
}
function Invoke-Rpc([string]$m, [string]$p, [int]$timeoutMs = 4000) {
  $id = ++$script:nextId
  $bytes = [Text.Encoding]::UTF8.GetBytes("`r`n" + '{"method":"' + $m + '","params":' + $p + ',"id":' + $id + '}' + "`r`n")
  for ($o = 0; $o -lt $bytes.Length; $o += 61) { $n = [Math]::Min(61, $bytes.Length - $o); $pkt = [byte[]]::new(64); $pkt[0]=6; $pkt[1]=2; $pkt[2]=$n; [Array]::Copy($bytes,$o,$pkt,3,$n); $script:fs.Write($pkt,0,64) }
  $sw = [Diagnostics.Stopwatch]::StartNew()
  while ($sw.ElapsedMilliseconds -lt $timeoutMs) {
    foreach ($line in (Read-Lines 200)) {
      if ($line -match ('"id"\s*:\s*' + $id + '\b')) { return $line }
      if ($line -match '"m"\s*:') { $script:events.Enqueue($line) }
    }
  }
  ''
}
# Reads slots.json, written by feeder.py on the WSL side (top 5 rows of the left-arrow list).
function Get-Slots {
  try { $script:slots = @(Get-Content -LiteralPath $SlotsFile -Raw -ErrorAction Stop | ConvertFrom-Json) } catch {}
  $script:slots
}
function Get-Payload($slots) {
  $amber = [bool]($slots | ? { $_.state -eq 'needs_input' })
  $entries = for ($i = 0; $i -lt 5; $i++) {
    if ($i -lt $slots.Count) { '{"id":' + $i + ',"c":' + $colors[$slots[$i].state] + ',"b":1,"e":' + $(if ($slots[$i].state -eq 'needs_input') { '4,"s":0.7' } elseif ($slots[$i].unreviewed) { '4,"s":0.25' } else { '1' }) + ',"sa":' + ([int]($amber -and $i -eq 0)) + '}' }
    else { '{"id":' + $i + ',"c":0,"b":0,"e":0,"sa":0}' }
  }
  @{ threads = '[' + ($entries -join ',') + ']'; amber = $amber }
}
# Agent key N (0-based): open the list, Home (lands on the first group header), then step down past
# every session and group header above row N, and open it. Headers count as rows; the list wraps.
function Open-Row([int]$n) {
  if ($n -ge $script:slots.Count) { return }
  $groups = @($script:slots[0..$n] | % { $_.state } | Select-Object -Unique).Count
  [System.Windows.Forms.SendKeys]::SendWait('{LEFT}'); Start-Sleep -Milliseconds $script:waitOpen
  [System.Windows.Forms.SendKeys]::SendWait('{HOME}'); Start-Sleep -Milliseconds $script:waitStep
  for ($i = 0; $i -lt $n + $groups; $i++) { [System.Windows.Forms.SendKeys]::SendWait('{DOWN}'); Start-Sleep -Milliseconds $script:waitStep }
  [System.Windows.Forms.SendKeys]::SendWait('{ENTER}')
}
function Handle-Events {
  foreach ($line in (Read-Lines 0)) { if ($line -match '"m"\s*:') { $script:events.Enqueue($line) } }
  while ($script:events.Count) {
    $e = $script:events.Dequeue()
    if ($e -match '"k"\s*:\s*"AG(\d\d)"' ) { $k = [int]$Matches[1]
      if ($e -match '"act"\s*:\s*1') { "$(Get-Date -Format T) key $($k + 1) pressed -> $($script:slots[$k].name)"
        if ($k -lt $script:slots.Count) { Add-Content -LiteralPath $PressedFile -Value $script:slots[$k].sid }
        Open-Row $k } }
  }
}
$script:waitOpen = 200; $script:waitStep = 40  # ms after left arrow / between later keys
"lights helper started $(Get-Date -Format s)"
$last = ''; $lastSent = [DateTime]::MinValue; $connected = $false
while ($true) {
  try {
    if (-not $connected) { $connected = Open-Board; if (-not $connected) { Start-Sleep 5; continue }; "connected $(Get-Date -Format s)"; $last = '' }
    $p = Get-Payload (Get-Slots)
    if ($p.threads -ne $last -or ((Get-Date) - $lastSent).TotalSeconds -gt 20) {
      if (-not $p.amber) { $null = Invoke-Rpc 'v.oai.rgbcfg' '{"ambient":{"e":0,"b":0,"s":0,"m":1,"c":0},"keys":{"e":1,"b":0.15,"s":0,"m":1,"c":16777215}}' 2000 }
      $r = Invoke-Rpc 'v.oai.thstatus' $p.threads 2000
      if (-not $r) { throw 'no reply' }
      if ($p.threads -ne $last) { "$(Get-Date -Format T) $($p.threads)" }
      $last = $p.threads; $lastSent = Get-Date
    }
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($sw.ElapsedMilliseconds -lt 150) { Handle-Events; Start-Sleep -Milliseconds 30 }
  } catch { "lost board ($_), reconnecting"; try { $script:fs.Dispose() } catch {}; $connected = $false }
}
