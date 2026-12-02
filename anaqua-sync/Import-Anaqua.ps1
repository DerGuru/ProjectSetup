<#
.SYNOPSIS
  Imports the Anaqua "Project Tracker" XML export into Azure DevOps as work items of the configured type (default "Anaqua Item").

.DESCRIPTION
  All project values (organization, project, tenant, workstreams, item type, export location, stream mapping)
  come from Configuration.md (sections 2, 3 and 10).
  Match key: Custom.AQID (= Anaqua <UniqueID>, e.g. TRKR-1).
  Update rule: Anaqua is master for its fields, but only when the item changed in Anaqua
  (<Modified> != Custom.AQModified) -> manual ADO edits survive until the next Anaqua change.
  System.State is re-derived from AQStatus only when AQStatus itself changed.
  Comments are checked on every import; only lines not yet in the Discussion are posted.
  Items missing from the export are left alone.
  The export is read from the local OneDrive sync of the Anaqua SharePoint library (the SharePoint URL itself needs a login).
  The file that was used is copied to runs\<date>\ for traceability.
  Needs PowerShell 7 and Azure CLI (az login --tenant <DevOpsTenantId>). No PAT, no Python.

.PARAMETER XmlPath
  The export file. Default: found automatically in the OneDrive sync (see Find-Export).

.PARAMETER Apply
  Write to Azure DevOps. Without it the script is a dry run.

.EXAMPLE
  pwsh -NoProfile -File "./Setup Project/anaqua-sync/Import-Anaqua.ps1"            # dry run
  pwsh -NoProfile -File "./Setup Project/anaqua-sync/Import-Anaqua.ps1" -Apply     # real run
#>
param(
  [string]$XmlPath,
  [switch]$Apply
)
$ErrorActionPreference = 'Stop'
$OutputEncoding = [Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = $OutputEncoding

. (Join-Path (Split-Path $PSScriptRoot -Parent) 'scripts\ProjectConfig.ps1')
$cfg = Get-ValidProjectConfig
if (-not $cfg.anaqua.enabled) { throw 'AnaquaSyncEnabled is No in Configuration.md (section 10). Set it to Yes first.' }

$Organization = $cfg.devops.organization
$Project = $cfg.devops.project
$TenantId = $cfg.devops.tenantId
$Org = $cfg.devops.organizationUrl
$Type = $cfg.anaqua.itemType
$ExportName = $cfg.anaqua.exportFileName
$ExportSubPath = $cfg.anaqua.exportSubPath
$Workstreams = @($cfg.workstreams | ForEach-Object { $_.areaName })
# ProjectStream (Anaqua) -> workstream (area name); an empty target = project root. Names equal to a workstream map by themselves.
$StreamToWs = @{}
foreach ($m in $cfg.anaqua.streamMap) { $StreamToWs[$m.stream] = $m.workstream }
$PriorityMap = @{ high = 1; medium = 2; low = 3 }
$SyncFields = 'System.Title', 'System.AreaPath', 'System.Description', 'Custom.AQID', 'Custom.AQStatus', 'Custom.AQAssignedTo',
  'Custom.AQItemType', 'Custom.AQModified', 'Microsoft.VSTS.Scheduling.DueDate', 'Microsoft.VSTS.Common.Priority'
$PatchType = 'application/json-patch+json'

# The OneDrive sync folder is "<profile>\<tenant name>\<library name>"; the library name can differ per user, so search for it.
function Find-Export {
  $hit = Get-ChildItem -Path $env:USERPROFILE -Directory -Filter $cfg.anaqua.syncFolderFilter -ErrorAction SilentlyContinue |
    ForEach-Object { Get-ChildItem -Path $_.FullName -Directory -ErrorAction SilentlyContinue } |
    ForEach-Object { Join-Path $_.FullName "$ExportSubPath\$ExportName" } |
    Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
  if (-not $hit) { throw "$ExportName not found in the OneDrive sync below '$env:USERPROFILE\$($cfg.anaqua.syncFolderFilter)'. Sync the SharePoint library (folder $ExportSubPath) or pass -XmlPath." }
  $hit
}

$token = az account get-access-token --tenant $TenantId --resource 499b84ac-1321-427f-aa17-267ca6975798 --query accessToken -o tsv 2>$null
if (-not $token) { throw "Azure login missing. Run: az login --tenant $TenantId" }

function Invoke-Ado([string]$Method, [string]$Url, $Body = $null, [string]$ContentType = 'application/json', [string]$ApiVersion = '7.1') {
  $sep = if ($Url.Contains('?')) { '&' } else { '?' }
  $p = @{ Uri = "$Url${sep}api-version=$ApiVersion"; Method = $Method; Headers = @{ Authorization = "Bearer $token"; Accept = 'application/json' }
          SkipHttpErrorCheck = $true; TimeoutSec = 60 }
  if ($null -ne $Body) {
    $p.Body = [Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $Body -Depth 10 -Compress))
    $p.ContentType = "$ContentType; charset=utf-8"
  }
  try { $r = Invoke-WebRequest @p } catch { return [pscustomobject]@{ Status = -1; Body = $_.Exception.Message } }
  $parsed = if ($r.Content) { try { $r.Content | ConvertFrom-Json -AsHashtable } catch { $r.Content } } else { $null }
  [pscustomobject]@{ Status = [int]$r.StatusCode; Body = $parsed }
}

function Get-State([string]$aqStatus) {
  $s = $aqStatus.Trim().ToLowerInvariant()
  if ($s.StartsWith('new')) { 'New' } elseif ($s.StartsWith('in progress')) { 'Active' } elseif ($s.StartsWith('closed')) { 'Closed' } else { $null }
}

function Get-Area([string]$stream) {
  if ($StreamToWs.ContainsKey($stream)) {
    $ws = $StreamToWs[$stream]
    return [pscustomobject]@{ Path = $(if ($ws) { "$Project\$ws" } else { $Project }); Known = $true }
  }
  $ws = $Workstreams | Where-Object { $_ -ieq $stream } | Select-Object -First 1
  if ($ws) { [pscustomobject]@{ Path = "$Project\$ws"; Known = $true } } else { [pscustomobject]@{ Path = $Project; Known = $false } }
}

function ConvertTo-Html([string]$text) {
  $t = $text.Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;').Replace('"', '&quot;').Replace("'", '&#x27;')
  $t -replace "\r?\n", '<br>'
}

function Get-Norm([string]$s) {
  $t = [Net.WebUtility]::HtmlDecode(($s -replace '<[^>]+>', ' '))
  ($t -replace '\s+', ' ').Trim()
}

function Read-Export([string]$path) {
  $keys = 'UniqueID', 'ItemType', 'ProjectStream', 'Title', 'Description', 'AssignedTo', 'Status', 'Priority', 'DueDate', 'Comments', 'Modified', 'ModifiedBy'
  $xml = [xml](Get-Content -LiteralPath $path -Raw -Encoding utf8)
  foreach ($node in $xml.DocumentElement.SelectNodes('Item')) {
    $o = [ordered]@{}
    foreach ($k in $keys) { $o[$k] = "$($node.$k)".Trim() }
    [pscustomobject]$o
  }
}

function Get-Desired($it) {
  $prio = $PriorityMap[$it.Priority.ToLowerInvariant()]
  [ordered]@{
    'System.Title'                      = $it.Title
    'System.AreaPath'                   = (Get-Area $it.ProjectStream).Path
    'System.Description'                = ConvertTo-Html $it.Description
    'Custom.AQID'                       = $it.UniqueID
    'Custom.AQStatus'                   = $it.Status
    'Custom.AQAssignedTo'               = $it.AssignedTo
    'Custom.AQItemType'                 = $it.ItemType
    'Custom.AQModified'                 = $it.Modified
    'Microsoft.VSTS.Scheduling.DueDate' = $(if ($it.DueDate) { "$($it.DueDate)T12:00:00Z" } else { '' })
    'Microsoft.VSTS.Common.Priority'    = $prio   # $null = leave untouched
  }
}

function Test-Same([string]$ref, $cur, $want) {
  switch ($ref) {
    'System.Description' { return (Get-Norm "$cur") -eq (Get-Norm "$want") }
    'Microsoft.VSTS.Scheduling.DueDate' { return ("$cur" -replace '^(.{0,10}).*$', '$1') -eq ("$want" -replace '^(.{0,10}).*$', '$1') }
    'Microsoft.VSTS.Common.Priority' { return $cur -eq $want }
    default { return "$cur" -eq "$want" }
  }
}

function Get-CommentHtml($it, [string]$text) {
  "<p><b>Anaqua comment</b> ($(ConvertTo-Html $it.Modified), $(ConvertTo-Html $it.ModifiedBy))</p><p>$(ConvertTo-Html $text)</p>"
}

function Get-NewCommentLines([int]$id, [string]$text) {
  $r = Invoke-Ado GET "$Org/$Project/_apis/wit/workItems/$id/comments?`$top=200" -ApiVersion '7.1-preview.4'
  if ($r.Status -ne 200) { Write-Host "    ! #${id}: comments GET ERR $($r.Status) -> comment skipped to avoid duplicates"; return @() }
  $posted = (@($r.Body.comments) | ForEach-Object { Get-Norm "$($_.text)" }) -join ' '
  # line-level delta: an append-style Anaqua field must not re-post its history
  @($text -split "\r?\n" | Where-Object { $_.Trim() -and -not $posted.Contains((Get-Norm (ConvertTo-Html $_))) })
}

function Get-ExistingItems {
  $q = @{ query = "SELECT [System.Id] FROM WorkItems WHERE [System.TeamProject] = @project AND [System.WorkItemType] = '$Type'" }
  $r = Invoke-Ado POST "$Org/$Project/_apis/wit/wiql" $q
  if ($r.Status -ne 200) { throw "WIQL ERR $($r.Status): $($r.Body)" }
  $ids = @($r.Body.workItems | ForEach-Object { $_.id })
  $byAqid = @{}
  for ($i = 0; $i -lt $ids.Count; $i += 200) {
    $chunk = $ids[$i..([Math]::Min($i + 199, $ids.Count - 1))]
    $b = Invoke-Ado POST "$Org/$Project/_apis/wit/workitemsbatch" @{ ids = $chunk; fields = @($SyncFields + 'System.State') }
    if ($b.Status -ne 200) { throw "workitemsbatch ERR $($b.Status): $($b.Body)" }
    foreach ($w in $b.Body.value) {
      $key = $w.fields['Custom.AQID']
      if (-not $key) { continue }
      if (-not $byAqid.ContainsKey($key)) { $byAqid[$key] = [Collections.Generic.List[object]]::new() }
      $byAqid[$key].Add($w)
    }
  }
  $byAqid
}

function Send-Write([string]$Method, [string]$Url, $ops, [string]$label) {
  if (-not $Apply) { return $null }
  $r = Invoke-Ado $Method $Url $ops $PatchType
  if ($r.Status -notin 200, 201) { Write-Host "    ! $label ERR $($r.Status): $($r.Body)"; return $null }
  Start-Sleep -Milliseconds 300
  $r.Body
}

function New-AnaquaItem($it, $want) {
  $ops = [Collections.Generic.List[object]]::new()
  foreach ($e in $want.GetEnumerator()) {
    if ($null -ne $e.Value -and $e.Value -ne '') { $ops.Add(@{ op = 'add'; path = "/fields/$($e.Key)"; value = $e.Value }) }
  }
  if ($it.Comments) { $ops.Add(@{ op = 'add'; path = '/fields/System.History'; value = (Get-CommentHtml $it $it.Comments) }) }
  $target = Get-State $it.Status
  $shown = if ($target) { $target } else { 'New' }
  Write-Host "  + $($it.UniqueID): create '$($it.Title)' -> $($want['System.AreaPath']) (State $shown)"
  $r = Send-Write POST "$Org/$Project/_apis/wit/workitems/`$$([uri]::EscapeDataString($Type))" $ops 'create'
  # New is the only valid initial state -> transition in a second revision
  if ($r -and $target -and $target -ne 'New') {
    $null = Send-Write PATCH "$Org/$Project/_apis/wit/workitems/$($r.id)" @(@{ op = 'add'; path = '/fields/System.State'; value = $target }) "#$($r.id) state"
  }
  if ($r) { Write-Host "    -> #$($r.id)" }
}

function Update-AnaquaItem($it, $want, $w) {
  $cur = $w.fields
  $ops = [Collections.Generic.List[object]]::new()
  $changes = [Collections.Generic.List[string]]::new()
  if ($cur['Custom.AQModified'] -ne $it.Modified) {
    foreach ($e in $want.GetEnumerator()) {
      if ($null -eq $e.Value -or (Test-Same $e.Key $cur[$e.Key] $e.Value)) { continue }
      $ops.Add($(if ($e.Value -eq '') { @{ op = 'remove'; path = "/fields/$($e.Key)" } } else { @{ op = 'add'; path = "/fields/$($e.Key)"; value = $e.Value } }))
      $changes.Add($e.Key.Split('.')[-1])
    }
    if ("$($cur['Custom.AQStatus'])" -ne $it.Status) {
      $target = Get-State $it.Status
      if (-not $target) { Write-Host "    ! $($it.UniqueID): unknown AQStatus '$($it.Status)' -> State untouched" }
      elseif ($target -ne $cur['System.State']) {
        $ops.Add(@{ op = 'add'; path = '/fields/System.State'; value = $target })
        $changes.Add("State->$target")
      }
    }
  }
  $newLines = if ($it.Comments) { @(Get-NewCommentLines $w.id $it.Comments) } else { @() }
  if ($newLines.Count) {
    $ops.Add(@{ op = 'add'; path = '/fields/System.History'; value = (Get-CommentHtml $it ($newLines -join "`n")) })
    $changes.Add("comment (+$($newLines.Count) line(s))")
  }
  if (-not $ops.Count) { return $false }
  Write-Host "  ~ $($it.UniqueID) (#$($w.id)): $($changes -join ', ')"
  $null = Send-Write PATCH "$Org/$Project/_apis/wit/workitems/$($w.id)" $ops "#$($w.id)"
  $true
}

if (-not $XmlPath) { $XmlPath = Find-Export }
if (-not (Test-Path -LiteralPath $XmlPath)) { throw "Export file not found: $XmlPath" }
$runDir = Join-Path $PSScriptRoot "runs\$(Get-Date -Format 'yyyy-MM-dd')"
New-Item -ItemType Directory -Force $runDir | Out-Null
$usedCopy = Join-Path $runDir $ExportName
Copy-Item -LiteralPath $XmlPath -Destination $usedCopy -Force
$root = ([xml](Get-Content -LiteralPath $usedCopy -Raw -Encoding utf8)).DocumentElement
Write-Host "Export: $XmlPath"
Write-Host "Exported on $($root.GetAttribute('exported')), count $($root.GetAttribute('count')), file time $((Get-Item -LiteralPath $XmlPath).LastWriteTime.ToString('yyyy-MM-dd HH:mm'))"
if ($root.GetAttribute('exported') -ne (Get-Date -Format 'yyyy-MM-dd')) { Write-Host '  ! The export is not from today (the daily extract may not have run yet).' }

$items = @(Read-Export $usedCopy)
Write-Host "Mode: $(if ($Apply) { 'APPLY (writes!)' } else { 'DRY-RUN' }) - $($items.Count) items in export`n"
$byAqid = Get-ExistingItems
$seen = [Collections.Generic.HashSet[string]]::new()
$unchanged = 0
foreach ($it in $items) {
  $aqid = $it.UniqueID
  if (-not $aqid -or -not $seen.Add($aqid)) {
    Write-Host "  ! skipped: $(if (-not $aqid) { 'missing' } else { 'duplicate' }) UniqueID ('$($it.Title)')"
    continue
  }
  if (-not (Get-Area $it.ProjectStream).Known) { Write-Host "  ! ${aqid}: unknown ProjectStream '$($it.ProjectStream)' -> project root" }
  if ($it.Status -and -not (Get-State $it.Status)) { Write-Host "  ! ${aqid}: unknown Status '$($it.Status)'" }
  if ($it.Priority -and -not $PriorityMap.ContainsKey($it.Priority.ToLowerInvariant())) { Write-Host "  ! ${aqid}: unknown Priority '$($it.Priority)' -> not mapped" }
  $found = @(if ($byAqid.ContainsKey($aqid)) { $byAqid[$aqid] })
  if ($found.Count -gt 1) { Write-Host "  ! ${aqid}: $($found.Count) ADO items with this AQID ($(($found | ForEach-Object { $_.id }) -join ', ')) -> skipped" }
  elseif ($found.Count -eq 1) { if (-not (Update-AnaquaItem $it (Get-Desired $it) $found[0])) { $unchanged++ } }
  else { New-AnaquaItem $it (Get-Desired $it) }
}
$orphans = @($byAqid.Keys | Where-Object { -not $seen.Contains($_) })
Write-Host "`n$unchanged unchanged, $($orphans.Count) ADO items not in this export (untouched)"
