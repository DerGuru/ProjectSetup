<#
.SYNOPSIS
  Step 4 of the weekly report: validates all reports and publishes them to the project wiki.

.DESCRIPTION
  Uses the latest run folder unless -RunDir is given.
  Validates every report in output\ (headings, order, known work item IDs, row counts) and writes summary.json.
  Only if all reports are valid the pages are created or updated:
    <WikiRoot>                  overview (Project-State.md)
    <WikiRoot>/<Workstream>     one page per workstream
    <WikiRoot>/<AgendaPageName>   agenda of the governance meeting (Governance-Meeting.md)
  Default WikiRoot is WikiRoot of Configuration.md (productive). -Test uses WikiTestRoot.
  -ValidateOnly validates and writes summary.json but publishes nothing.

.EXAMPLE
  .\4-Publish.ps1            # productive: WikiRoot
  .\4-Publish.ps1 -Test      # test page: WikiTestRoot
  .\4-Publish.ps1 -ValidateOnly
#>
param(
  [string]$RunDir = '',
  [string]$WikiRoot = '',
  [switch]$Test,
  [switch]$ValidateOnly,
  [string]$Workstream = ''
)
. "$PSScriptRoot\WeeklyReport.Common.ps1"
$RunDir = Resolve-RunDir $RunDir
if ($Test) { $WikiRoot = $Cfg.WikiTestRoot } elseif (-not $WikiRoot) { $WikiRoot = $Cfg.WikiRoot }
Write-Host "Run folder: $RunDir"

Write-Host '== Validation'
$results = @(Get-AllResults $RunDir $Workstream)
Write-ValidationSummary $RunDir $results
$failed = @($results | Where-Object { $_.Problems.Count -gt 0 })
if ($failed) { throw "Nothing published: $($failed.Count) report(s) have problems (see above). Recreate them from their prompt files and run this step again." }
if ($ValidateOnly) { Write-Host 'All reports are valid (-ValidateOnly: nothing published).'; return }
if ($Workstream) { throw 'Publishing a single workstream is not supported (the overview is required). Run without -Workstream.' }

Write-Host "== Publish to wiki root $WikiRoot"
Publish-WikiPages $results $WikiRoot
Write-Host "Done. Overview: $(Get-WikiUrl $WikiRoot)"
