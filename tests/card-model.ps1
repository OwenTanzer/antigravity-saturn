$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$resident = Join-Path $root 'sidecars\saturn-resident\pet-resident.ps1'
$dataRoot = Join-Path $PSScriptRoot ('.tmp-card-model-' + [Guid]::NewGuid().ToString('N'))
$eventsDir = Join-Path $dataRoot 'events'

function Assert-True([bool]$Condition, [string]$Message) {
  if (-not $Condition) { throw $Message }
}

function Write-Event([string]$Name, [string]$SourceKind, [string]$ConversationKey, [string]$State, [long]$TimestampMs, [int]$HostPid, [int]$TerminalPid, [string]$TerminalKey, [string]$Event = 'PreInvocation', [string]$Reason = 'test', [bool]$Legacy = $false) {
  $record = [ordered]@{
    version = 1
    source = 'antigravity'
    sourceKind = $SourceKind
    event = $Event
    state = $State
    reason = $Reason
    conversationKey = $ConversationKey
    hookParentPid = $HostPid
    hostPid = $HostPid
    terminalPid = $TerminalPid
    terminalKey = $TerminalKey
    timestampMs = $TimestampMs
  }
  if ($Legacy) { [void]$record.Remove('sourceKind') }
  $record | ConvertTo-Json -Compress | Set-Content -LiteralPath (Join-Path $eventsDir $Name) -Encoding UTF8
}

try {
  New-Item -ItemType Directory -Force -Path $eventsDir | Out-Null
  $now = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
  $a = 'aaaaaaaaaaaaaaaaaaaa'; $b = 'bbbbbbbbbbbbbbbbbbbb'
  $c = 'cccccccccccccccccccc'; $d = 'dddddddddddddddddddd'
  $e = 'eeeeeeeeeeeeeeeeeeee'
  $desktopA = 'antigravity-desktop--' + $a
  $desktopB = 'antigravity-desktop--' + $b
  $cliA = 'antigravity-cli--' + $a

  Write-Event '0000000000000-1-legacy-cli-a.json' 'antigravity-cli' $a 'working' ($now - 6000) 100 9001 '0000000000' 'PreInvocation' 'legacy' $true
  Write-Event '0000000000000-1-legacy-desktop-b.json' 'antigravity-desktop' $b 'working' ($now - 6000) 100 0 '' 'PreInvocation' 'legacy' $true
  Write-Event '0000000000001-1-desktop-a.json' 'antigravity-desktop' $a 'working' ($now - 5000) 101 0 ''
  Write-Event '0000000000008-9-desktop-a.json' 'antigravity-desktop' $a 'done' ($now - 1000) 105 0 '' 'Stop' 'execution-stopped'
  Write-Event '0000000000009-3-desktop-a.json' 'antigravity-desktop' $a 'working' ($now - 500) 106 0 '' 'PostToolUse' 'tool-finished'
  Write-Event '0000000000006-1-desktop-b.json' 'antigravity-desktop' $b 'attention' ($now - 2000) 104 0 ''
  Write-Event '0000000000007-1-cli-a.json' 'antigravity-cli' $a 'working' ($now - 1500) 203 9001 '7777777777'
  Write-Event '0000000000005-1-cli-c.json' 'antigravity-cli' $c 'working' ($now - 2500) 202 9001 '5555555555' 'Stop' 'background-active'
  Write-Event '0000000000004-1-cli-d.json' 'antigravity-cli' $d 'attention' ($now - 3000) 201 9001 '4444444444'
  Write-Event '0000000000003-1-cli-e.json' 'antigravity-cli' $e 'working' ($now - 1800001) 200 9001 '3333333333'

  $dismissDir = Join-Path $dataRoot 'dismissed'
  $namesDir = Join-Path $dataRoot 'names'
  New-Item -ItemType Directory -Force -Path $dismissDir, $namesDir | Out-Null
  Set-Content -LiteralPath (Join-Path $dismissDir ($b + '.dismiss')) -Value '0000000000006-1-desktop-b.json' -Encoding UTF8
  Set-Content -LiteralPath (Join-Path $namesDir ($a + '.name')) -Value 'Backend constellation' -Encoding UTF8
  Set-Content -LiteralPath (Join-Path $dataRoot 'card-collapsed.flag') -Value '1' -Encoding UTF8

  $raw = & powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File $resident -CardModelTest -DataRoot $dataRoot
  Assert-True ($LASTEXITCODE -eq 0) "card model test path failed: $raw"
  $parsed = (($raw -join [Environment]::NewLine) | ConvertFrom-Json)
  $model = @($parsed.sessions)
  $cards = @($parsed.cards)
  Assert-True ($model.Count -eq 6) 'mixed events were not grouped into six source-aware conversations'
  $desktopSessions = @($model | Where-Object { $_.sourceKind -eq 'antigravity-desktop' })
  Assert-True ($desktopSessions.Count -eq 2) 'two simultaneous desktop conversations did not remain independent'
  Assert-True (($model | Select-Object -ExpandProperty sessionId | Select-Object -Unique).Count -eq 6) 'composite card identities collided'
  Assert-True (@($model | Where-Object { $_.conversationKey -eq $a }).Count -eq 2) 'legacy CLI event created a duplicate generic card'
  Assert-True (@($model | Where-Object { $_.conversationKey -eq $b }).Count -eq 1) 'legacy desktop event created a duplicate generic card'
  $desktopAModel = $model | Where-Object { $_.sessionId -eq $desktopA }
  Assert-True ($desktopAModel.state -eq 'done' -and $desktopAModel.hostPid -eq 105) 'late cleanup event overwrote the settled desktop state'
  Assert-True ($desktopAModel.title -eq 'Antigravity Desktop [aaaa]') 'desktop default title is incorrect'
  Assert-True ($desktopAModel.terminalPid -eq 0 -and -not $desktopAModel.terminalKey) 'desktop card retained a terminal target'
  $cliAModel = $model | Where-Object { $_.sessionId -eq $cliA }
  Assert-True ($cliAModel.title -eq 'Backend constellation') 'legacy per-card rename was not restored on the reconciled CLI card'
  Assert-True ($cliAModel.focusRoute -eq 'exact-terminal-tab') 'CLI card did not retain exact-tab routing'
  Assert-True ($desktopAModel.focusRoute -eq 'desktop-app') 'desktop card did not route to the Antigravity app'
  $desktopBModel = $model | Where-Object { $_.sessionId -eq $desktopB }
  Assert-True ($desktopBModel.dismissed -eq $true) 'legacy per-card dismissal was not restored on the reconciled desktop card'
  $expired = $model | Where-Object { $_.conversationKey -eq $e }
  Assert-True ($expired.state -eq 'idle') 'freshness TTL did not expire the old mixed-source card'
  $cliModels = @($model | Where-Object { $_.sourceKind -eq 'antigravity-cli' })
  Assert-True (($cliModels | Select-Object -ExpandProperty terminalKey | Select-Object -Unique).Count -eq 4) 'CLI terminal targets collapsed across conversations'
  $cliCModel = $model | Where-Object { $_.conversationKey -eq $c }
  Assert-True ($cliCModel.title -eq 'Antigravity CLI [cccc]') 'CLI default title is incorrect'
  Assert-True ($cliCModel.state -eq 'done') 'legacy background-active Stop event did not settle to done'
  Assert-True ($cards.Count -eq 3) 'three-card display limit changed'
  Assert-True ($parsed.overflowCount -eq 1) 'mixed-source overflow count is incorrect'
  Assert-True ($cards[0].conversationKey -eq $d -and $cards[0].state -eq 'attention') 'mixed-source priority ordering is incorrect'
  Assert-True ($parsed.collapsed -eq $true) 'mixed-source collapse state was not restored'
  Assert-True ($parsed.cliFallbackSessionId -eq $cliA) 'Saturn did not choose the freshest active CLI fallback'
  Assert-True ($desktopAModel.sourceTreatment -ne $cliAModel.sourceTreatment) 'desktop and CLI cards are not visually distinguished'

  Write-Event '0000000000010-1-desktop-a.json' 'antigravity-desktop' $a 'working' ($now - 250) 107 0 '' 'PreInvocation' 'model-started'
  $resumedRaw = & powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File $resident -CardModelTest -DataRoot $dataRoot
  Assert-True ($LASTEXITCODE -eq 0) "resumed card model test path failed: $resumedRaw"
  $resumed = (($resumedRaw -join [Environment]::NewLine) | ConvertFrom-Json)
  $resumedDesktopA = @($resumed.sessions) | Where-Object { $_.sessionId -eq $desktopA }
  Assert-True ($resumedDesktopA.state -eq 'working' -and $resumedDesktopA.hostPid -eq 107) 'new invocation did not supersede the settled desktop state'
  Write-Output 'Antigravity Saturn card model verification passed.'
} finally {
  if (Test-Path -LiteralPath $dataRoot) { Remove-Item -LiteralPath $dataRoot -Recurse -Force }
}
