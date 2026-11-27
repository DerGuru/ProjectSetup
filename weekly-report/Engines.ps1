# AI engines for Invoke-WeeklyReport.ps1 (the chat flow does not use them: there the Copilot Chat agent writes the reports).
#   Template    no AI: deterministic report from the JSON (offline fallback, also for tests)
#   CopilotCli  GitHub Copilot CLI, the prompt is piped in (needs `copilot` installed and `copilot login`)

function Invoke-CopilotCli([string]$prompt, [string]$Model = '') {
  if (-not (Get-Command copilot -ErrorAction SilentlyContinue)) { throw 'GitHub Copilot CLI not found. Install it and run `copilot login`, or use -Engine Template.' }
  $cliArgs = @('-s', '--no-ask-user', '--no-auto-update'); if ($Model) { $cliArgs += "--model=$Model" }
  $out = $prompt | & copilot @cliArgs 2>&1
  if ($LASTEXITCODE -ne 0) { throw "copilot exited with code $LASTEXITCODE`n$($out -join "`n")" }
  Remove-Fence ($out -join "`n")
}

function Cell([string]$s, [int]$max = 220) { $s = ($s -replace '\s+', ' ').Trim(); if ($s.Length -gt $max) { $s = $s.Substring(0, $max) + '...' }; $s -replace '\|', '\|' }
function Item-Summary($i) {
  $s = Cell $i.description 160
  $c = @($i.comments) | Select-Object -Last 1
  if ($c) { $s = (($s + ' | Latest comment (' + $c.author + '): ' + (Cell $c.text 120)).Trim(' |')) }
  if (-not $s) { $s = '-' }; $s
}
function Date-De([string]$d) { if ($d -match '^(\d{4})-(\d{2})-(\d{2})$') { "$($Matches[3]).$($Matches[2]).$($Matches[1])" } else { $d } }
function Rag-Text([string]$r) { switch ($r) { 'Green' { '🟢 Green' } 'Amber' { '🟡 Amber' } 'Red' { '🔴 Red' } default { "$r" } } }
function Table-Rdb($list, [string]$col, [bool]$withWs) {
  if (@($list).Count -eq 0) { return 'None' }
  $rows = @("| $col | Status | Last updated | Summary |", '|---|---|---|---|')
  foreach ($i in $list) { $ws = if ($withWs) { " [$($i.workstream)]" } else { '' }; $rows += "| #$($i.id)$ws $(Cell $i.title 120) | $($i.state) | $(Date-De $i.changedDate) | $(Item-Summary $i) |" }
  $rows -join "`n"
}
function New-TemplateReport($pkg, [bool]$overview) {
  $withWs = $overview
  $L = [Collections.Generic.List[string]]::new()
  $L.Add("As of: $($pkg.reportDate) | Period: $($pkg.periodStart) - $($pkg.reportDate)"); $L.Add('')
  if ($overview) {
    $L.Add('## Overall status'); $L.Add('')
    $gw = switch ([string]$pkg.overallRag) { 'Green' { '🟢 Green' } 'Amber' { '🟡 Amber' } 'Red' { '🔴 Red' } default { '' } }
    if ($gw) { $why = if ($pkg.overallRag -eq 'Green') { 'all workstreams Green' } else { 'driven by: ' + (@($pkg.overallRagDrivers) -join ', ') }; $L.Add("Overall RAG: $gw ($why)"); $L.Add('') }
    $L.Add('| Workstream | RAG Status | Status summary |'); $L.Add('|---|---|---|')
    foreach ($w in $pkg.workstreams) { $d = if (-not $w.statusDescription -or $w.statusDescription.Trim() -eq '.') { 'No status reported.' } else { Cell $w.statusDescription 300 }; $L.Add("| $($w.name) | $(Rag-Text $w.rag) | $d |") }
    $L.Add(''); $L.Add('## Overall progress')
  }
  else {
    $L.Add('## RAG Status'); $L.Add((Rag-Text $pkg.rag)); $L.Add('')
    $L.Add('## Status summary'); $L.Add($(if (-not $pkg.statusDescription -or $pkg.statusDescription.Trim() -eq '.') { 'No status reported.' } else { Cell $pkg.statusDescription 600 })); $L.Add('')
    $L.Add('## Progress')
  }
  $L.Add('')
  $L.Add("### New risks in the last $($Cfg.PeriodDays) days"); $L.Add((Table-Rdb $pkg.newRisks 'Risk' $withWs)); $L.Add('')
  $L.Add('### Open risks'); $L.Add((Table-Rdb $pkg.openRisks 'Risk' $withWs)); $L.Add('')
  $L.Add("### New decisions in the last $($Cfg.PeriodDays) days"); $L.Add((Table-Rdb $pkg.newDecisions 'Decision' $withWs)); $L.Add('')
  $L.Add('### Open decisions'); $L.Add((Table-Rdb $pkg.openDecisions 'Decision' $withWs)); $L.Add('')
  $L.Add("### New blockers in the last $($Cfg.PeriodDays) days"); $L.Add((Table-Rdb $pkg.newBlockers 'Blocker' $withWs)); $L.Add('')
  $L.Add('### Open blockers'); $L.Add((Table-Rdb $pkg.openBlockers 'Blocker' $withWs)); $L.Add('')
  $L.Add('### Stale work items')
  if (@($pkg.staleItems).Count -eq 0) { $L.Add('None') } else { foreach ($i in $pkg.staleItems) { $ws = if ($withWs) { " [$($i.workstream)]" } else { '' }; $who = if ($i.assignedTo) { $i.assignedTo } else { 'unassigned' }; $L.Add("- #$($i.id)$ws $(Cell $i.title 120) ($($i.state), Last updated $(Date-De $i.changedDate), Owner: $who)") } }
  $L.Add(''); $L.Add($script:UpdatesHeading)
  if (@($pkg.updatedItems).Count -eq 0) { $L.Add('None') } else { foreach ($i in $pkg.updatedItems) { $ws = if ($withWs) { " [$($i.workstream)]" } else { '' }; $ch = @($i.changes) | Select-Object -First 1; $L.Add("- #$($i.id)$ws $(Cell $i.title 100): $($i.state)$(if ($ch) { ' - ' + (Cell $ch 140) })") } }
  $L.Add(''); $L.Add("### Closed in the last $($Cfg.PeriodDays) days")
  if (@($pkg.closedItems).Count -eq 0) { $L.Add('None') } else {
    $L.Add('| Work item | Type | Status | Summary |'); $L.Add('|---|---|---|---|')
    foreach ($i in $pkg.closedItems) { $ws = if ($withWs) { " [$($i.workstream)]" } else { '' }; $L.Add("| #$($i.id)$ws $(Cell $i.title 120) | $($i.type) | $($i.state) | $(Item-Summary $i) |") }
  }
  $L -join "`n"
}

function New-TemplateAgenda($pkg) {
  # Deterministic agenda without AI: lists the open items per section, no proposals
  function Item-Line($i) { "- #$($i.id) [$(if ($i.workstream) { $i.workstream } else { 'no workstream' })] $(Cell $i.title 120) ($($i.state), last update $(Date-De $i.changedDate))" }
  function Item-Lines($list) { if (@($list).Count -eq 0) { 'None' } else { (@($list) | ForEach-Object { Item-Line $_ }) -join "`n" } }
  $noStatus = @($pkg.workstreams | Where-Object { -not $_.statusDescription -or $_.statusDescription.Trim() -eq '.' } | ForEach-Object { $_.name })
  $L = [Collections.Generic.List[string]]::new()
  $L.Add("As of: $(Date-De $pkg.reportDate) | Period: $(Date-De $pkg.periodStart) - $(Date-De $pkg.reportDate)"); $L.Add('')
  $L.Add((Expand-ConfigTokens 'Meeting: {{GovernanceMeetingName}}, {{GovernanceMeetingDay}} {{GovernanceMeetingTime}} ({{TimeZoneLabel}}), {{GovernanceMeetingMinutes}} min. Status is read in advance, no status round. Everyone attends for awareness and speaks only if affected. Draft generated from the weekly report data; PM/PL review, prioritize and adjust the timeboxes before the meeting.' $script:Tokens)); $L.Add('')
  $L.Add('## Agenda'); $L.Add('')
  $L.Add('| # | Topic | Time | Owner |'); $L.Add('|---|---|---|---|')
  $tb = $script:Tokens.AgendaTimeboxes -split ',\s*'; $sc = $script:Tokens.SteeringCommitteeShortName
  $L.Add("| 1 | Overall status | $($tb[0]) min | PM/PL |"); $L.Add("| 2 | Critical escalations | $($tb[1]) min | PM/PL |")
  $L.Add("| 3 | Blockers & cross-workstream topics | $($tb[2]) min | affected workstream leads |"); $L.Add("| 4 | Decisions | $($tb[3]) min | $($script:Tokens.DecisionOwner) |")
  $L.Add("| 5 | Housekeeping: stale items | $($tb[4]) min | PM/PL |"); $L.Add("| 6 | $sc preparation & wrap-up | $($tb[5]) min | PM/PL |"); $L.Add('')
  $L.Add('### 1. Overall status')
  $L.Add("- Overall RAG: $(Rag-Text $pkg.overallRag)$(if ($pkg.overallRag -ne 'Green') { ' (driven by: ' + (@($pkg.overallRagDrivers) -join ', ') + ')' } else { ' (all workstreams Green)' })")
  if ($noStatus) { $L.Add("- No status reported: $($noStatus -join ', ')") }
  $L.Add(''); $L.Add('### 2. Critical escalations')
  $L.Add($(if ($pkg.overallRag -eq 'Red') { "- Red workstreams: $(@($pkg.overallRagDrivers) -join ', ')" } else { 'None reported. Confirm or raise new items from the room.' }))
  $L.Add(''); $L.Add('### 3. Blockers & cross-workstream topics')
  $topics = @($pkg.openBlockers) + @($pkg.newRisks)
  if ($topics.Count) {
    $L.Add('| Work item | Status | Discussion question |'); $L.Add('|---|---|---|')
    foreach ($i in $topics) {
      $question = if ($i.type -eq 'Blocker') { 'What would unblock this item, and who can help?' } else { 'Does this risk need action across workstreams?' }
      $L.Add("| #$($i.id) [$(Cell $i.workstream)] $(Cell $i.title) | $(Cell $i.state) | $question |")
    }
  } else { $L.Add('None') }
  $asks = @($pkg.workstreams | Where-Object { $_.statusDescription -match '\?|waiting|need to|who can' })
  foreach ($w in $asks) { $L.Add("- **$($w.name)** (status text): $(Cell $w.statusDescription 400)") }
  $L.Add(''); $L.Add('### 4. Decisions'); $L.Add((Item-Lines $pkg.openDecisions))
  $L.Add(''); $L.Add('### 5. Housekeeping: stale items'); $L.Add((Item-Lines $pkg.staleItems))
  $L.Add(''); $L.Add("### 6. $sc preparation & wrap-up"); $L.Add("- Candidates for the next $($sc): to be defined by PM/PL."); $L.Add('- Recap of actions: owner, due date.')
  $L.Add(''); $L.Add('## Action tracker'); $L.Add(''); $L.Add('| # | Action | Owner | Due |'); $L.Add('|---|---|---|---|'); $L.Add('|   |   |   |   |')
  $L -join "`n"
}
