#pwsh
# Work Louder Creator Micro 2: JSON-RPC over the vendor HID collection (works over USB or Bluetooth).
param([string]$Action = 'call', [string]$Method = 'sys.version', [string]$ParamsJson = '{}', [string]$Out = '')
function Open-Board {
  foreach ($d in (Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | ? { $_.InstanceId -match '303A.*8298' -and $_.Class -eq 'HIDClass' -and $_.Status -eq 'OK' })) {
    $dev = '\\?\' + ($d.InstanceId -replace '\\','#') + '#{4d1e55b2-f16f-11cf-88cb-001111000030}'
    try {
      $hd = [System.IO.File]::OpenHandle($dev, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::ReadWrite, [IO.FileOptions]::Asynchronous)
      $fs = [System.IO.FileStream]::new($hd, [IO.FileAccess]::ReadWrite, 0, $true)
      $script:fs = $fs; $script:nextId = 100
      if ((Invoke-Rpc 'sys.version' '{}' 1500) -match 'version') { return $true }
      $fs.Dispose()
    } catch {}
  }
  $false
}
function Invoke-Rpc([string]$m, [string]$p, [int]$timeoutMs = 4000) {
  $id = ++$script:nextId
  $bytes = [Text.Encoding]::UTF8.GetBytes("`r`n" + '{"method":"' + $m + '","params":' + $p + ',"id":' + $id + '}' + "`r`n")
  for ($o = 0; $o -lt $bytes.Length; $o += 61) { $n = [Math]::Min(61, $bytes.Length - $o); $pkt = [byte[]]::new(64); $pkt[0]=6; $pkt[1]=2; $pkt[2]=$n; [Array]::Copy($bytes,$o,$pkt,3,$n); $script:fs.Write($pkt,0,64) }
  $rx = [Collections.Generic.List[byte]]::new(); $buf = [byte[]]::new(64); $sw = [Diagnostics.Stopwatch]::StartNew()
  while ($sw.ElapsedMilliseconds -lt $timeoutMs) {
    $task = $script:fs.ReadAsync($buf, 0, 64); if (-not $task.Wait($timeoutMs)) { break }
    if ($buf[1] -eq 2 -and $buf[2] -gt 0) { $rx.AddRange([byte[]]$buf[3..(2+$buf[2])]) }
    $txt = [Text.Encoding]::UTF8.GetString($rx.ToArray()); $parts = $txt -split "[`r`n]+"
    if ($txt -notmatch "[`r`n]$") { $parts = $parts[0..($parts.Count - 2)] }
    foreach ($line in $parts) { if ($line -match ('"id"\s*:\s*' + $id + '\b')) { return $line } }
  }
  ''
}
if (-not (Open-Board)) { 'board not found'; exit 2 }
switch ($Action) {
  'call' { Invoke-Rpc $Method $ParamsJson }
  'push' {
    $file = $Method; $data = [IO.File]::ReadAllBytes($Out)
    $null = Invoke-Rpc 'fs.delete' ('{"file":"' + $file + '"}')
    for ($o = 0; $o -lt $data.Length; $o += 3072) {
      $n = [Math]::Min(3072, $data.Length - $o); $last = ($o + 3072 -ge $data.Length).ToString().ToLower()
      $b64 = [Convert]::ToBase64String($data, $o, $n)
      $r = Invoke-Rpc 'fs.writebin' ('{"file":"' + $file + '","data":"' + $b64 + '","append":true,"completed":' + $last + ',"offset":' + $o + '}') 15000
      "chunk at $o ($n bytes): $r"
    }
    $sha = ([BitConverter]::ToString([Security.Cryptography.SHA1]::Create().ComputeHash($data)) -replace '-','').ToLower()
    "expected sha1 $sha"; "device list: " + (Invoke-Rpc 'fs.list' '{"checksum":true}')
  }
  'pull' {
    $file = $Method; $data = [Collections.Generic.List[byte]]::new(); $off = 0; $total = 1
    while ($off -lt $total) {
      $r = Invoke-Rpc 'fs.readbin' ('{"file":"' + $file + '","offset":' + $off + ',"len":1024}') | ConvertFrom-Json
      if (-not $r.result) { "read error at $off : $($r | ConvertTo-Json -Compress)"; exit 3 }
      $chunk = [Convert]::FromBase64String($r.result.data); $total = $r.result.total_size
      if ($chunk.Length -eq 0) { break }; $data.AddRange($chunk); $off += $chunk.Length
    }
    [IO.File]::WriteAllBytes($Out, $data.ToArray()); "pulled $file : $($data.Count) of $total bytes -> $Out"
  }
}
$script:fs.Dispose()
