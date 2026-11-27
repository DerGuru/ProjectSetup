<#
.SYNOPSIS
  Step 3 of the weekly report: checks the workstream reports and prepares the prompt file for the overview.

.DESCRIPTION
  Uses the latest run folder unless -RunDir is given.
  Every workstream report (output\<Workstream>.md) is validated against its input JSON. If one has problems the
  script stops and lists them: recreate those reports from their prompt files and run this step again.
  Then the short summary per workstream is taken from the reports (no AI), overview-with-summaries.json is written
  and the prompt files prompts\Project-State.prompt.md (overview) and prompts\Governance-Meeting.prompt.md
  (agenda of the governance meeting) are created.

  Next: the agent writes output\Project-State.md and output\Governance-Meeting.md, then .\4-Publish.ps1

.EXAMPLE
  .\3-Overview.ps1
#>
param([string]$RunDir = '')
. "$PSScriptRoot\WeeklyReport.Common.ps1"
$RunDir = Resolve-RunDir $RunDir
Write-Host "Run folder: $RunDir"

$bad = @()
foreach ($f in (Get-WsFiles $RunDir)) {
  $slug = $f.BaseName -replace '^ws-', ''
  $r = Read-Result $RunDir $slug $f.FullName $script:WsHeadings
  if ($r.Problems.Count) { $bad += "$slug`: $($r.Problems -join '; ')" }
}
if ($bad) { $bad | ForEach-Object { Write-Warning $_ }; throw 'Recreate the workstream reports listed above from their prompt files, then run this step again.' }
Write-Host 'Workstream reports: ok'

$ovPath = Write-OverviewInput $RunDir
$pp = Write-ChatPrompt $RunDir 'Project-State' (Get-Prompt 'Overview prompt') $ovPath (Join-Path $RunDir 'output\Project-State.md')
Write-Host "Prompt file (overview): $pp"
$ap = Write-ChatPrompt $RunDir $script:AgendaName (Get-Prompt 'Governance agenda prompt') $ovPath (Join-Path $RunDir "output\$($script:AgendaName).md")
Write-Host "Prompt file (governance meeting agenda): $ap"
Write-Host 'Next: write the overview report and the agenda, then run .\4-Publish.ps1'
