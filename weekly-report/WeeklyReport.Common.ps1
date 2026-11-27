# Shared helpers of the weekly report scripts. Not started directly: every script dot-sources it
#   . "$PSScriptRoot\WeeklyReport.Common.ps1"
# All project values come from Configuration.md (via ..\scripts\ProjectConfig.ps1).
# Run folder layout (runs\<date>\): input\ (JSON), prompts\, output\ (Markdown), overview-with-summaries.json, summary.json

$ErrorActionPreference = 'Stop'
$OutputEncoding = [Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)

. (Join-Path (Split-Path $PSScriptRoot -Parent) 'scripts\ProjectConfig.ps1')

$script:WrRoot = $PSScriptRoot
$script:PromptFile = Join-Path $PSScriptRoot 'WeeklyReportPrompts.md'
$script:Project = Get-ValidProjectConfig
$script:Tokens = Get-ConfigTokens $script:Project

function Get-StateList([string]$type, [string]$flag) { @($script:Project.stateModel.$type | Where-Object { $_.$flag } | ForEach-Object { $_.name }) }

$script:Cfg = @{
  Organization = $script:Project.devops.organization
  Project      = $script:Project.devops.project
  ProjectUrl   = $script:Project.devops.url
  WikiName     = $script:Project.devops.wikiName
  TenantId     = $script:Project.devops.tenantId
  QueryId      = $script:Project.weeklyReport.queryId
  QueryPath    = $script:Project.devops.everythingQuery
  RagField     = $script:Project.devops.fields.rag.ref
  PeriodDays   = [int]$script:Project.weeklyReport.periodDays
  StaleDays    = [int]$script:Project.weeklyReport.staleDays
  WikiRoot     = $script:Project.weeklyReport.wikiRoot
  WikiTestRoot = $script:Project.weeklyReport.wikiTestRoot
  OpenStates   = @{ Risk = (Get-StateList 'Risk' 'open'); Decision = (Get-StateList 'Decision' 'open'); Blocker = (Get-StateList 'Blocker' 'open') }
}
$script:ApiBase = "https://dev.azure.com/$($script:Cfg.Organization)/$([uri]::EscapeDataString($script:Cfg.Project))"

# Additional tokens of the prompts
$m = [int]$script:Project.meetings.governanceMeetingMinutes
$tb = @(5, 5, 25, 15, 5, 5) | ForEach-Object { [Math]::Max(5, [Math]::Round($_ * $m / 60 / 5) * 5) }
$tb[2] += $m - ($tb | Measure-Object -Sum).Sum
$script:Tokens['AgendaTimeboxes'] = $tb -join ', '
$script:Tokens['OpenRiskStates'] = $script:Cfg.OpenStates.Risk -join ', '
$script:Tokens['OpenDecisionStates'] = $script:Cfg.OpenStates.Decision -join ', '
$script:Tokens['OpenBlockerStates'] = $script:Cfg.OpenStates.Blocker -join ', '
$script:Tokens['TriggerPhrase'] = @($script:Project.weeklyReport.triggerPhrases)[0]

# ---------- Run folder ----------
function New-RunDir([string]$RunDir) {
  if (-not $RunDir) { $RunDir = Join-Path $script:WrRoot ('runs\' + (Get-Date).ToString('yyyy-MM-dd')) }
  New-Item -ItemType Directory -Force $RunDir | Out-Null
  (Resolve-Path $RunDir).Path
}
function Resolve-RunDir([string]$RunDir) {
  if ($RunDir) { if (-not (Test-Path $RunDir)) { throw "Run folder not found: $RunDir" }; return (Resolve-Path $RunDir).Path }
  $latest = Get-ChildItem (Join-Path $script:WrRoot 'runs') -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending | Select-Object -First 1
  if (-not $latest) { throw 'No run found. Run 1-Collect.ps1 first.' }
  if (-not (Test-Path (Join-Path $latest.FullName 'input\overview.json'))) { throw "Run $($latest.FullName) has no input. Run 1-Collect.ps1 first." }
  $latest.FullName
}

# ---------- Azure DevOps ----------
function Get-AdoToken {
  $t = az account get-access-token --tenant $script:Cfg.TenantId --resource 499b84ac-1321-427f-aa17-267ca6975798 --query accessToken -o tsv 2>$null
  if (-not $t) { throw "No Azure DevOps token. Run: az login --tenant $($script:Cfg.TenantId)" }
  $t
}

# ---------- Prompts (single source: WeeklyReportPrompts.md, placeholders from Configuration.md) ----------
function Get-Prompt([string]$sectionTitle) {
  $text = Get-Content $script:PromptFile -Raw -Encoding utf8
  $m = [regex]::Match($text, ('(?ms)^## \d+\. ' + [regex]::Escape($sectionTitle) + '\b.*?^`{4}markdown\r?\n(.*?)\r?\n^`{4}\s*$'))
  if (-not $m.Success) { throw "Prompt '$sectionTitle' not found in $($script:PromptFile)" }
  Expand-ConfigTokens $m.Groups[1].Value $script:Tokens
}

# ---------- Validation ----------
$n = $script:Cfg.PeriodDays
$script:UpdatesHeading = "### Updates in the last $n days"
$script:WsHeadings = '## RAG Status', '## Status summary', '## Progress', "### New risks in the last $n days", '### Open risks',
"### New decisions in the last $n days", '### Open decisions', "### New blockers in the last $n days", '### Open blockers', '### Stale work items',
$script:UpdatesHeading, "### Closed in the last $n days"
$script:OvHeadings = @('## Overall status', '## Overall progress') + $script:WsHeadings[3..11]
# Agenda of the governance meeting: output\Governance-Meeting.md is published as the wiki page <AgendaPageName>
$script:AgendaName = 'Governance-Meeting'
$script:AgendaWikiPage = $script:Project.weeklyReport.agendaPageName
$script:AgendaHeadings = '## Agenda', '### 1. Overall status', '### 2. Critical escalations', '### 3. Blockers & cross-workstream topics', '### 4. Decisions',
'### 5. Housekeeping: stale items', "### 6. $($script:Project.meetings.steeringCommitteeShortName) preparation & wrap-up", '## Action tracker'
$script:CountMap = [ordered]@{
  "### New risks in the last $n days" = 'newRisks'; '### Open risks' = 'openRisks'; "### New decisions in the last $n days" = 'newDecisions'
  '### Open decisions' = 'openDecisions'; "### New blockers in the last $n days" = 'newBlockers'; '### Open blockers' = 'openBlockers'
  '### Stale work items' = 'staleItems'; "### Closed in the last $n days" = 'closedItems'
}
function Get-Section([string[]]$lines, [string]$heading) {
  $i = [array]::IndexOf($lines, $heading); if ($i -lt 0) { return @() }
  $out = @(); for ($j = $i + 1; $j -lt $lines.Count; $j++) { if ($lines[$j] -match '^#{2,3} ') { break }; $out += $lines[$j] }
  $out
}
function Remove-Fence([string]$t) {
  $t = $t.Trim()
  if ($t -match '^```(?:markdown|md)?\r?\n') { $t = $t -replace '^```(?:markdown|md)?\r?\n', ''; $t = $t -replace '\r?\n```\s*$', '' }
  $t.Trim()
}
function Test-Report([string]$md, $pkg, [string[]]$headings, [switch]$Agenda) {
  $problems = @()
  $lines = @($md -split '\r?\n' | ForEach-Object { $_.TrimEnd() })
  if ($md -match '^\s*ERROR') { return @('Model answered with ERROR') }
  $first = $lines | Where-Object { $_ } | Select-Object -First 1
  if (-not $first -or $first -notmatch '^As of:') { $problems += 'First line must start with "As of:"' }
  $last = -1
  foreach ($h in $headings) {
    $idx = [array]::IndexOf($lines, $h)
    if ($idx -lt 0) { $problems += "Missing heading: $h" } elseif ($idx -lt $last) { $problems += "Heading out of order: $h" } else { $last = $idx }
  }
  if (-not $Agenda -and $pkg.PSObject.Properties.Name -contains 'overallRag') {
    # Overview only: no workstream-report headings, and the first line under "## Overall status" is the overall RAG computed by 1-Collect.ps1
    foreach ($bad in '## RAG Status', '## Status summary', '## Progress') { if ($lines -contains $bad) { $problems += "Workstream-report heading in the overview: $bad" } }
    $firstInSection = Get-Section $lines '## Overall status' | Where-Object { $_.Trim() } | Select-Object -First 1
    $word = @{ Green = '🟢 Green'; Amber = '🟡 Amber'; Red = '🔴 Red' }[[string]$pkg.overallRag]
    if ($word) {
      if (-not $firstInSection -or $firstInSection -notmatch '^Overall RAG:\s*(🟢|🟡|🔴)\s*(Green|Amber|Red)') { $problems += 'The first line under "## Overall status" must be "Overall RAG: <emoji> <word>"' }
      elseif ($firstInSection -notmatch ('^Overall RAG:\s*' + [regex]::Escape($word))) { $problems += "Overall RAG must be $word (worst RAG of the workstreams)" }
    }
    $nWs = @($pkg.workstreams).Count
    if ($md -match 'All (\d+) workstreams' -and [int]$Matches[1] -ne $nWs) { $problems += "Wrong workstream count in the text: $($Matches[1]) (input has $nWs)" }
  }
  $allIds = @{}
  if ($Agenda) {
    $outsideTable = Get-Section $lines '### 3. Blockers & cross-workstream topics' | Where-Object { $_ -match '#\d+\b' -and $_ -notmatch '^\s*\|.*\|\s*$' }
    if ($outsideTable) { $problems += 'Governance agenda section 3: put work items in Markdown table rows.' }
  }
  foreach ($k in 'newRisks', 'openRisks', 'newDecisions', 'openDecisions', 'newBlockers', 'openBlockers', 'staleItems', 'updatedItems', 'technicalUpdates', 'closedItems') { foreach ($i in @($pkg.$k)) { $allIds[[int]$i.id] = 1 } }
  $unknown = [regex]::Matches($md, '(?<![\w&])#(\d{2,8})\b') | ForEach-Object { [int]$_.Groups[1].Value } | Where-Object { -not $allIds.ContainsKey($_) } | Sort-Object -Unique
  if ($unknown) { $problems += "IDs not in the input: $($unknown -join ', ')" }
  foreach ($h in $script:CountMap.Keys) {
    if ($lines -notcontains $h) { continue }
    $expected = @($pkg.($script:CountMap[$h])).Count
    $rows = @(Get-Section $lines $h | Where-Object { $_ -match '^\s*(\|\s*\[?#\d+|[-*]\s+\[?#\d+)' }).Count
    if ($rows -ne $expected) { $problems += "$h has $rows entries, input has $expected" }
  }
  $problems
}

# ---------- Run folder content ----------
function Get-WsFiles([string]$RunDir, [string]$Workstream = '') {
  @(Get-ChildItem (Join-Path $RunDir 'input') -Filter 'ws-*.json' | Where-Object { -not $Workstream -or $_.BaseName -eq "ws-$($Workstream -replace '\s+', '-')" })
}
function Read-Result([string]$RunDir, [string]$name, [string]$jsonPath, [string[]]$headings, [switch]$Agenda) {
  $p = Join-Path $RunDir "output\$name.md"
  if (-not (Test-Path $p)) { return [pscustomobject]@{ Name = $name; Markdown = ''; Problems = @("Output file missing: $p") } }
  $md = Remove-Fence (Get-Content $p -Raw -Encoding utf8)
  $pkg = Get-Content $jsonPath -Raw -Encoding utf8 | ConvertFrom-Json
  [pscustomobject]@{ Name = $name; Markdown = $md; Problems = @(Test-Report $md $pkg $headings -Agenda:$Agenda) }
}
function Write-ChatPrompt([string]$RunDir, [string]$name, [string]$template, [string]$jsonPath, [string]$outPath) {
  $dir = Join-Path $RunDir 'prompts'; New-Item -ItemType Directory -Force $dir | Out-Null
  $text = "$template`n`n---`nINPUT FILE: $((Resolve-Path $jsonPath).Path)`nRead the complete file. It is the JSON input described above.`nOUTPUT FILE: $outPath`nWrite only the finished report (UTF-8, no code fence) into the OUTPUT FILE and answer in the chat only with `"done`". Do not change the input file. Do not use any other source."
  $p = Join-Path $dir "$name.prompt.md"
  Set-Content $p $text -Encoding utf8
  $p
}
function Write-OverviewInput([string]$RunDir) {
  # Short summary per workstream: the section "Updates in the last N days" of its report (no AI)
  $ov = Get-Content (Join-Path $RunDir 'input\overview.json') -Raw -Encoding utf8 | ConvertFrom-Json
  foreach ($w in $ov.workstreams) {
    $p = Join-Path $RunDir ('output\' + ($w.name -replace '\s+', '-') + '.md')
    if (Test-Path $p) {
      $sec = (@(Get-Section @(Get-Content $p -Encoding utf8) $script:UpdatesHeading | Where-Object { $_.Trim() }) -join ' ') -replace '\s+', ' '
      $w.reportSummary = $sec.Substring(0, [Math]::Min(500, $sec.Length))
    }
  }
  $path = Join-Path $RunDir 'overview-with-summaries.json'
  $ov | ConvertTo-Json -Depth 10 | Set-Content $path -Encoding utf8
  $path
}
function Get-AllResults([string]$RunDir, [string]$Workstream = '') {
  $results = @()
  foreach ($f in (Get-WsFiles $RunDir $Workstream)) { $slug = $f.BaseName -replace '^ws-', ''; $results += Read-Result $RunDir $slug $f.FullName $script:WsHeadings }
  if (-not $Workstream) {
    $ovPath = Join-Path $RunDir 'overview-with-summaries.json'; if (-not (Test-Path $ovPath)) { $ovPath = Join-Path $RunDir 'input\overview.json' }
    $results += Read-Result $RunDir 'Project-State' $ovPath $script:OvHeadings
    $results += Read-Result $RunDir $script:AgendaName $ovPath $script:AgendaHeadings -Agenda
  }
  $results
}

# ---------- Wiki ----------
function Publish-WikiPage([string]$path, [string]$content, $headers) {
  $base = "$($script:ApiBase)/_apis/wiki/wikis/$([uri]::EscapeDataString($script:Cfg.WikiName))/pages"
  $url = "${base}?path=$([uri]::EscapeDataString($path))&api-version=7.1"
  $etag = $null
  try { $r = Invoke-WebRequest -Uri $url -Headers $headers; $etag = $r.Headers['ETag'] | Select-Object -First 1 }
  catch { if ([int]$_.Exception.Response.StatusCode -ne 404) { throw } }
  $h = $headers.Clone(); if ($etag) { $h['If-Match'] = $etag }
  $null = Invoke-RestMethod -Uri $url -Headers $h -Method Put -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes((@{ content = $content } | ConvertTo-Json)))
  Write-Host "   $path ($(if ($etag) { 'updated' } else { 'created' }))"
}
function Publish-WikiPages($results, [string]$WikiRoot) {
  $headers = @{ Authorization = "Bearer $(Get-AdoToken)" }
  $overview = $results | Where-Object Name -eq 'Project-State'
  if (-not $overview) { throw 'No overview page to publish.' }
  Publish-WikiPage $WikiRoot $overview.Markdown $headers
  foreach ($r in $results | Where-Object Name -ne 'Project-State') {
    $page = if ($r.Name -eq $script:AgendaName) { $script:AgendaWikiPage } else { $r.Name }
    Publish-WikiPage "$WikiRoot/$page" $r.Markdown $headers
  }
}
function Get-WikiUrl([string]$path) {
  "$($script:ApiBase)/_wiki/wikis/$([uri]::EscapeDataString($script:Cfg.WikiName))?pagePath=$([uri]::EscapeDataString($path))"
}
function Write-ValidationSummary([string]$RunDir, $results) {
  $results | ForEach-Object { '{0,-34} {1}' -f $_.Name, $(if ($_.Problems.Count) { 'PROBLEMS: ' + ($_.Problems -join '; ') } else { 'ok' }) }
  $results | ForEach-Object { [ordered]@{ page = $_.Name; ok = ($_.Problems.Count -eq 0); problems = $_.Problems } } | ConvertTo-Json -Depth 4 | Set-Content (Join-Path $RunDir 'summary.json') -Encoding utf8
}
