$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$resident = Join-Path $root 'sidecars\saturn-resident\pet-resident.ps1'
$dataRoot = Join-Path $PSScriptRoot ('.tmp-card-model-' + [Guid]::NewGuid().ToString('N'))
$eventsDir = Join-Path $dataRoot 'events'

function Assert-True([bool]$Condition, [string]$Message) {
  if (-not $Condition) { throw $Message }
}

function Write-Event([string]$Name, [string]$SessionId, [string]$State, [long]$TimestampMs, [int]$HostPid, [int]$TerminalPid, [string]$TerminalKey, [string]$Event = 'PreInvocation', [string]$Reason = 'test') {
  $record = [ordered]@{
    version = 1
    source = 'antigravity'
    event = $Event
    state = $State
    reason = $Reason
    conversationKey = $SessionId
    hookParentPid = $HostPid
    hostPid = $HostPid
    terminalPid = $TerminalPid
    terminalKey = $TerminalKey
    timestampMs = $TimestampMs
  }
  $record | ConvertTo-Json -Compress | Set-Content -LiteralPath (Join-Path $eventsDir $Name) -Encoding UTF8
}

try {
  New-Item -ItemType Directory -Force -Path $eventsDir | Out-Null
  $now = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
  $a = 'aaaaaaaaaaaaaaaaaaaa'; $b = 'bbbbbbbbbbbbbbbbbbbb'
  $c = 'cccccccccccccccccccc'; $d = 'dddddddddddddddddddd'

  Write-Event '0000000000001-1-a.json' $a 'working' ($now - 5000) 101 9001 '1111111111'
  Write-Event '0000000000005-9-a.json' $a 'done' ($now - 1000) 105 9001 '5555555555'
  Write-Event '0000000000004-1-b.json' $b 'attention' ($now - 2000) 104 9001 '4444444444'
  Write-Event '0000000000003-1-c.json' $c 'working' ($now - 3000) 103 9001 '3333333333'
  Write-Event '0000000000002-1-d.json' $d 'working' ($now - 4000) 102 9001 '2222222222' 'Stop' 'background-active'

  $dismissDir = Join-Path $dataRoot 'dismissed'
  $namesDir = Join-Path $dataRoot 'names'
  New-Item -ItemType Directory -Force -Path $dismissDir, $namesDir | Out-Null
  Set-Content -LiteralPath (Join-Path $dismissDir ($b + '.dismiss')) -Value '0000000000004-1-b.json' -Encoding UTF8
  Set-Content -LiteralPath (Join-Path $namesDir ($c + '.name')) -Value 'Backend constellation' -Encoding UTF8

  $raw = & powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File $resident -CardModelTest -DataRoot $dataRoot
  Assert-True ($LASTEXITCODE -eq 0) "card model test path failed: $raw"
  $parsed = (($raw -join [Environment]::NewLine) | ConvertFrom-Json)
  $model = @()
  foreach ($item in $parsed) { $model += $item }
  Assert-True ($model.Count -eq 4) 'events were not grouped into four conversations'
  Assert-True ($model[0].sessionId -eq $a -and $model[0].state -eq 'done') 'latest event did not win within conversation A'
  Assert-True ($model[0].hostPid -eq 105 -and $model[0].terminalKey -eq '5555555555') 'conversation A target did not follow its latest event'
  $bm = $model | Where-Object { $_.sessionId -eq $b }
  Assert-True ($bm.dismissed -eq $true) 'per-card dismissal did not bind to the current event'
  $cm = $model | Where-Object { $_.sessionId -eq $c }
  Assert-True ($cm.title -eq 'Backend constellation') 'per-card rename was not restored'
  $dm = $model | Where-Object { $_.sessionId -eq $d }
  Assert-True ($dm.state -eq 'done') 'legacy background-active Stop event did not settle to done'
  Assert-True (($model | Select-Object -ExpandProperty terminalKey | Select-Object -Unique).Count -eq 4) 'terminal targets collapsed across conversations'
  Write-Output 'Antigravity Saturn card model verification passed.'
} finally {
  if (Test-Path -LiteralPath $dataRoot) { Remove-Item -LiteralPath $dataRoot -Recurse -Force }
}
