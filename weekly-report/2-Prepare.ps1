<#
.SYNOPSIS
  Step 2 of the weekly report: writes one prompt file per workstream for the Copilot Chat agent.

.DESCRIPTION
  Uses the latest run folder (created by 1-Collect.ps1) unless -RunDir is given.
  Each prompt file contains the workstream prompt (from WeeklyReportPrompts.md), the path of the input JSON
  and the path of the report file to write (output\<Workstream>.md).
  Reports and prompts of an earlier preparation in the same run folder are removed first.

  Next: the agent writes the reports, then .\3-Overview.ps1

.EXAMPLE
  .\2-Prepare.ps1
  .\2-Prepare.ps1 -Workstream "<area name>"
#>
param(
  [string]$RunDir = '',
  [string]$Workstream = ''
)
. "$PSScriptRoot\WeeklyReport.Common.ps1"
$RunDir = Resolve-RunDir $RunDir
Write-Host "Run folder: $RunDir"

Get-ChildItem (Join-Path $RunDir 'output') -Filter '*.md' -ErrorAction SilentlyContinue | Remove-Item
if (Test-Path (Join-Path $RunDir 'prompts')) { Get-ChildItem (Join-Path $RunDir 'prompts') -File | Remove-Item }

$wsPrompt = Get-Prompt 'Workstream prompt'
New-Item -ItemType Directory -Force (Join-Path $RunDir 'output') | Out-Null
$files = Get-WsFiles $RunDir $Workstream
if (-not $files) { throw 'No workstream input found.' }
Write-Host 'Prompt files (create one report per file, each on its own):'
foreach ($f in $files) {
  $slug = $f.BaseName -replace '^ws-', ''
  Write-Host "   $(Write-ChatPrompt $RunDir $slug $wsPrompt $f.FullName (Join-Path $RunDir "output\$slug.md"))"
}
Write-Host 'Next: write the reports, then run .\3-Overview.ps1'
