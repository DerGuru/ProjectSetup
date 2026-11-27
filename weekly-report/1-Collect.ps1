<#
.SYNOPSIS
  Step 1 of the weekly report: collects the work items of the project from Azure DevOps and writes the
  pre-filtered JSON packages (one per workstream plus one overview) into a new run folder.

.DESCRIPTION
  Everything that can be calculated is calculated here (open/closed, new, updated, closed, stale, workstream
  assignment). The AI prompts in WeeklyReportPrompts.md only phrase summaries.
  Project, field names, open states, period and stale limit come from Configuration.md.

  Work items: the saved query QueryId of Configuration.md; otherwise the query "Everything" created by the setup
  (Shared Queries/<ProjectShortName>/Everything); otherwise all work items of the project.

  Authentication: Azure CLI. The token is requested for the tenant of the Azure DevOps organization
  (DevOpsTenantId). Run `az login --tenant <DevOpsTenantId>` first.

  Run folder (default runs\<today>; the following steps 2-4 use the latest run folder automatically):
    input\ws-<Workstream>.json   one file per workstream (area name of its Workstream Status item, spaces replaced by "-")
    input\overview.json          all items incl. items without workstream (project root), texts shortened
    input\run.json               run time, period and counts per file
  An existing run folder of the same day is reset (old prompts, reports and summaries are removed).

.EXAMPLE
  .\1-Collect.ps1
  .\1-Collect.ps1 -Now '2026-11-22T18:00:00Z'
#>
param(
  [string]$RunDir = '',
  [datetime]$Now = (Get-Date).ToUniversalTime(),
  [int]$PeriodDays = 0,
  [int]$StaleDays = 0,
  [int]$OverviewTextMax = 400,
  [string]$QueryId = ''
)
. "$PSScriptRoot\WeeklyReport.Common.ps1"
if (-not $PeriodDays) { $PeriodDays = $Cfg.PeriodDays }
if (-not $StaleDays) { $StaleDays = $Cfg.StaleDays }
if (-not $QueryId) { $QueryId = $Cfg.QueryId }
$Now = $Now.ToUniversalTime()
$api = "$ApiBase/_apis"
$headers = @{ Authorization = "Bearer $(Get-AdoToken)" }

function Get-Json([string]$url, [string]$method = 'Get', $body = $null) {
  for ($try = 1; $try -le 4; $try++) {
    try {
      $p = @{ Uri = $url; Headers = $headers; Method = $method }
      if ($body) { $p.Body = ($body | ConvertTo-Json -Depth 5); $p.ContentType = 'application/json' }
      return (Invoke-WebRequest @p).Content | ConvertFrom-Json -AsHashtable
    }
    catch {
      $code = [int]$_.Exception.Response.StatusCode
      if ($try -lt 4 -and ($code -eq 429 -or $code -ge 500)) { Start-Sleep -Seconds (2 * $try); continue }
      if ($code -eq 404) { return $null }
      throw "Request failed ($code): $url"
    }
  }
}

$start = $Now.AddDays(-$PeriodDays)
$staleLimit = $Now.AddDays(-$StaleDays)

# Open states per type (Configuration.md, section 8, column "Open")
$openStates = $Cfg.OpenStates
$closedGeneric = 'Closed', 'Removed', 'Done', 'Resolved', 'Completed'
$rdb = 'Risk', 'Decision', 'Blocker'
$statusType = 'Workstream Status'
$rag = $Cfg.RagField
$fields = "System.Id,System.WorkItemType,System.Title,System.State,System.AreaPath,System.AssignedTo,System.CreatedDate,System.ChangedDate,Microsoft.VSTS.Common.StateChangeDate,System.Description,System.CommentCount,$rag"

function Strip($s, [int]$max = 1500) {
  $s = [string]$s
  $s = $s -replace '<br\s*/?>|</p>|</div>|</li>', "`n" -replace '<[^>]+>', ''
  $s = [Net.WebUtility]::HtmlDecode($s).Trim()
  if ($s.Length -gt $max) { $s = $s.Substring(0, $max) + '...' }
  $s
}
function Dt($v) {
  if (-not $v) { return $null }
  if ($v -is [datetime]) { return $v.ToUniversalTime() }
  [DateTimeOffset]::Parse([string]$v, [Globalization.CultureInfo]::InvariantCulture).UtcDateTime
}
function Fmt($d) { if ($d) { $d.ToString('yyyy-MM-dd') } else { '' } }

# 1. Work item IDs (saved query -> "Everything" -> all items), fields in batches of 200
if (-not $QueryId) {
  $q = Get-Json "$api/wit/queries/$([uri]::EscapeDataString($Cfg.QueryPath).Replace('%2F', '/'))?api-version=7.1"
  if ($q) { $QueryId = $q.id }
}
if ($QueryId) {
  Write-Host "Loading query $QueryId ..."
  $res = Get-Json "$api/wit/wiql/${QueryId}?api-version=7.1"
  if (-not $res) { throw "Query $QueryId not found. Check QueryId in Configuration.md." }
}
else {
  Write-Host 'Loading all work items of the project (no saved query found) ...'
  $res = Get-Json "$api/wit/wiql?api-version=7.1" 'Post' @{ query = "SELECT [System.Id] FROM WorkItems WHERE [System.TeamProject] = @project AND [System.State] <> 'Removed' ORDER BY [System.Id]" }
}
$ids = @($res.workItems | ForEach-Object { $_.id })
if ($ids.Count -eq 0) { throw 'The query returned no work items.' }
Write-Host "  $($ids.Count) work items"
$raw = @()
for ($n = 0; $n -lt $ids.Count; $n += 200) {
  $batch = $ids[$n..([Math]::Min($n + 199, $ids.Count - 1))] -join ','
  $raw += (Get-Json "$api/wit/workitems?ids=$batch&fields=$fields&api-version=7.1").value
}

# 2. Classify
$items = foreach ($w in $raw) {
  $f = $w.fields; $type = $f['System.WorkItemType']; $state = $f['System.State']
  $isOpen = if ($openStates.ContainsKey($type)) { $state -in $openStates[$type] } else { $state -notin $closedGeneric }
  $area = ($f['System.AreaPath'] -replace '^[^\\]+\\?', '')
  [pscustomobject]@{
    id = [int]$w.id; type = $type; title = $f['System.Title']; workstream = $(if ($area) { ($area -split '\\')[0] } else { '' })
    state = $state; isOpen = $isOpen
    createdDate = Dt $f['System.CreatedDate']; changedDate = Dt $f['System.ChangedDate']; stateChangeDate = Dt $f['Microsoft.VSTS.Common.StateChangeDate']
    assignedTo = $f['System.AssignedTo'].displayName; description = (Strip $f['System.Description']); commentCount = [int]$f['System.CommentCount']
    rag = $f[$rag]
  }
}

# 3. Comments and substantive changes (no technical fields such as iteration, board, rank)
$keep = [ordered]@{ 'System.State' = 'State'; 'System.AssignedTo' = 'AssignedTo'; 'System.Title' = 'Title'; 'System.Description' = 'Description'
  'System.Tags' = 'Tags'; 'Microsoft.VSTS.Scheduling.DueDate' = 'DueDate'; $rag = 'RAG' }
function Get-Changes($id) {
  foreach ($u in (Get-Json "$api/wit/workitems/$id/updates?api-version=7.1").value) {
    $f = $u.fields; if (-not $f -or -not $f.ContainsKey('System.ChangedDate')) { continue }
    $when = Dt $f['System.ChangedDate'].newValue
    if ($when -lt $start) { continue }
    foreach ($k in $keep.Keys) {
      if (-not $f.ContainsKey($k)) { continue }
      $o = $f[$k].oldValue; $nv = $f[$k].newValue
      if ($k -eq 'System.AssignedTo') { $o = $o.displayName; $nv = $nv.displayName }
      if ($k -eq 'System.Description') { $o = Strip $o 200; $nv = Strip $nv 400 }
      "$($u.revisedBy.displayName) $(Fmt $when): $($keep[$k]): [$o] -> [$nv]"
    }
  }
}
function Get-Comments($id) {
  $c = Get-Json "$api/wit/workItems/$id/comments?api-version=7.1-preview.4"
  @($c.comments | ForEach-Object { [ordered]@{ date = (Fmt (Dt $_.createdDate)); author = $_.createdBy.displayName; text = (Strip $_.text 800) } })
}

Write-Host 'Loading comments and updates ...'
$extra = @{}
foreach ($i in $items) {
  if ($i.type -eq $statusType) { continue }
  $comments = if ($i.commentCount -gt 0 -and (($i.type -in $rdb) -or $i.changedDate -ge $start)) { Get-Comments $i.id } else { @() }
  $changes = if ($i.changedDate -ge $start) { @(Get-Changes $i.id) } else { @() }
  $extra[$i.id] = @{ comments = $comments; changes = $changes }
}

# 4. Packages
function Test-Substantive($i) {
  $e = $extra[$i.id]; $day = $start.ToString('yyyy-MM-dd')
  ($e.changes.Count -gt 0) -or (@($e.comments | Where-Object { $_.date -ge $day }).Count -gt 0)
}
function Out-Item($i, [int]$textMax = 1500, [switch]$NoDescription) {
  $e = $extra[$i.id]
  [ordered]@{
    id = $i.id; type = $i.type; title = $i.title; workstream = $(if ($i.workstream) { $i.workstream } else { 'no workstream' }); state = $i.state
    createdDate = Fmt $i.createdDate; changedDate = Fmt $i.changedDate; stateChangeDate = Fmt $i.stateChangeDate
    assignedTo = $i.assignedTo
    description = $(if ($NoDescription) { '' } else { Strip $i.description $textMax })
    comments = @($e.comments | ForEach-Object { [ordered]@{ date = $_.date; author = $_.author; text = (Strip $_.text ([Math]::Min($textMax, 800))) } })
    changes = $e.changes
  }
}
function Build-Package($list, [int]$textMax = 1500) {
  $list = @($list | Where-Object { $_.type -ne $statusType })
  $sel = { param($f, [switch]$NoDescription) , @($list | Where-Object $f | ForEach-Object { Out-Item $_ $textMax -NoDescription:$NoDescription }) }
  $tech = @($list | Where-Object { $_.changedDate -ge $start -and -not (Test-Substantive $_) } |
      ForEach-Object { [ordered]@{ id = $_.id; type = $_.type; title = $_.title; workstream = $(if ($_.workstream) { $_.workstream } else { 'no workstream' }) } })
  [ordered]@{
    newRisks         = & $sel { $_.type -eq 'Risk' -and $_.createdDate -ge $start }
    openRisks        = & $sel { $_.type -eq 'Risk' -and $_.isOpen }
    newDecisions     = & $sel { $_.type -eq 'Decision' -and $_.createdDate -ge $start }
    openDecisions    = & $sel { $_.type -eq 'Decision' -and $_.isOpen }
    newBlockers      = & $sel { $_.type -eq 'Blocker' -and $_.createdDate -ge $start }
    openBlockers     = & $sel { $_.type -eq 'Blocker' -and $_.isOpen }
    staleItems       = & $sel { $_.type -notin $rdb -and $_.isOpen -and $_.state -ne 'New' -and $_.changedDate -lt $staleLimit } -NoDescription
    updatedItems     = & $sel { $_.changedDate -ge $start -and (Test-Substantive $_) }
    technicalUpdates = $tech
    closedItems      = & $sel { -not $_.isOpen -and $_.stateChangeDate -ge $start }
  }
}

$RunDir = New-RunDir $RunDir
$OutDir = Join-Path $RunDir 'input'
New-Item -ItemType Directory -Force $OutDir | Out-Null
# A new collection invalidates everything derived from the old data
Get-ChildItem $OutDir -Filter 'ws-*.json' -ErrorAction SilentlyContinue | Remove-Item
foreach ($d in 'output', 'prompts') { Get-ChildItem (Join-Path $RunDir $d) -File -ErrorAction SilentlyContinue | Remove-Item }
foreach ($f in 'summary.json', 'overview-with-summaries.json') { Remove-Item (Join-Path $RunDir $f) -ErrorAction SilentlyContinue }
$local = $Now.ToLocalTime()
$common = [ordered]@{ reportDate = $local.ToString('yyyy-MM-dd'); periodStart = $start.ToLocalTime().ToString('yyyy-MM-dd') }
$counts = [ordered]@{}
function Write-Package($name, $pkg) {
  $pkg | ConvertTo-Json -Depth 8 | Set-Content (Join-Path $OutDir $name) -Encoding utf8
  $counts[$name] = [ordered]@{ sizeKB = [math]::Round((Get-Item (Join-Path $OutDir $name)).Length / 1kb, 1) }
  foreach ($k in 'newRisks', 'openRisks', 'newDecisions', 'openDecisions', 'newBlockers', 'openBlockers', 'staleItems', 'updatedItems', 'technicalUpdates', 'closedItems') { $counts[$name][$k] = @($pkg[$k]).Count }
}

$wsList = @()
foreach ($s in @($items | Where-Object { $_.type -eq $statusType -and $_.state -ne 'Closed' } | Sort-Object workstream)) {
  $name = $s.workstream
  if (-not $name) { Write-Warning "Workstream Status item #$($s.id) is not under a workstream area - ignored."; continue }
  $pkg = [ordered]@{ } + $common
  $pkg['workstream'] = $name; $pkg['rag'] = $s.rag; $pkg['statusDescription'] = $s.description
  (Build-Package ($items | Where-Object { $_.workstream -eq $name })).GetEnumerator() | ForEach-Object { $pkg[$_.Key] = $_.Value }
  Write-Package "ws-$($name -replace '\s+', '-').json" $pkg
  $wsList += [ordered]@{ name = $name; rag = $s.rag; statusDescription = $s.description; reportSummary = '' }
}
if (-not $wsList) { throw "No open 'Workstream Status' work items found. Run provision_devops.py --apply --wsitems." }
$ov = [ordered]@{ } + $common
$ov['workstreams'] = $wsList
# Overall RAG = worst RAG of all workstreams (Red before Amber before Green); computed here, not by the AI
$rank = @{ Red = 3; Amber = 2; Green = 1 }
$rated = @($wsList | Where-Object { $rank.ContainsKey([string]$_.rag) })
$worst = if ($rated) { ($rated | ForEach-Object { $rank[[string]$_.rag] } | Measure-Object -Maximum).Maximum } else { 0 }
$ov['overallRag'] = $(if ($worst) { ($rank.GetEnumerator() | Where-Object Value -eq $worst).Key } else { 'Unknown' })
$ov['overallRagDrivers'] = @($rated | Where-Object { $rank[[string]$_.rag] -eq $worst } | ForEach-Object { $_.name })
(Build-Package $items $OverviewTextMax).GetEnumerator() | ForEach-Object { $ov[$_.Key] = $_.Value }
Write-Package 'overview.json' $ov

[ordered]@{ generatedAtUtc = $Now.ToString('o'); periodDays = $PeriodDays; staleDays = $StaleDays; workItems = $items.Count; files = $counts } |
  ConvertTo-Json -Depth 6 | Set-Content (Join-Path $OutDir 'run.json') -Encoding utf8

Write-Host "Done. Run folder: $RunDir"
Write-Host 'Next: .\2-Prepare.ps1'
$counts.GetEnumerator() | ForEach-Object {
  $c = $_.Value
  '{0,-38} {1,6} KB  risks {2}/{3}  decisions {4}/{5}  blockers {6}/{7}  stale {8}  updated {9} (+{10} technical)  closed {11}' -f $_.Key, $c.sizeKB, $c.newRisks, $c.openRisks, $c.newDecisions, $c.openDecisions, $c.newBlockers, $c.openBlockers, $c.staleItems, $c.updatedItems, $c.technicalUpdates, $c.closedItems
}
