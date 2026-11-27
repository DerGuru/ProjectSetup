<#
.SYNOPSIS
  All-in-one run without the Copilot Chat agent: collect -> reports by an AI engine -> validate -> (optional) publish.

.DESCRIPTION
  Calls the step scripts in order:
    1-Collect.ps1   collect and pre-filter (no AI)
    (here)          one report per workstream, then the overview, written by the chosen engine; one retry on validation problems
    4-Publish.ps1   validate and publish (only with -Publish)
  The chat flow (skill "weekly-report") calls the step scripts 1-4 one by one instead and writes the reports itself.

  -Engine CopilotCli  GitHub Copilot CLI (needs `copilot` installed and `copilot login`)
  -Engine Template    no AI: deterministic report from the data (dry run, offline fallback)

.EXAMPLE
  .\Invoke-WeeklyReport.ps1 -Engine Template                 # dry run, nothing published
  .\Invoke-WeeklyReport.ps1 -Engine CopilotCli -Publish -Test
  .\Invoke-WeeklyReport.ps1 -Engine CopilotCli -Publish
#>
param(
  [ValidateSet('CopilotCli', 'Template')][string]$Engine = 'CopilotCli',
  [string]$Model = '',
  [switch]$Publish,
  [switch]$Test,
  [string]$WikiRoot = '',
  [string]$RunDir = ''
)
. "$PSScriptRoot\WeeklyReport.Common.ps1"
. "$PSScriptRoot\Engines.ps1"
$RunDir = New-RunDir $RunDir

Write-Host '== 1. Collect'
& "$PSScriptRoot\1-Collect.ps1" -RunDir $RunDir | Out-Host

function New-Report([string]$name, [string]$template, [string]$jsonPath, [string[]]$headings, [bool]$overview, [switch]$Agenda) {
  $json = Get-Content $jsonPath -Raw -Encoding utf8
  $pkg = $json | ConvertFrom-Json
  $prompt = "$template`n`nINPUT JSON:`n``````json`n$json`n``````"
  $gen = { param($p) if ($Engine -eq 'Template') { if ($Agenda) { New-TemplateAgenda $pkg } else { New-TemplateReport $pkg $overview } } else { Invoke-CopilotCli $p $Model } }
  $md = & $gen $prompt
  $problems = @(Test-Report $md $pkg $headings -Agenda:$Agenda)
  if ($problems.Count -gt 0 -and $Engine -ne 'Template') {
    Write-Warning "$name`: $($problems -join '; ') - retrying once"
    $md = & $gen ($prompt + "`n`nYour previous answer had these problems, fix them and answer again with the complete report only:`n- " + ($problems -join "`n- "))
  }
  Set-Content (Join-Path $RunDir "output\$name.md") $md -Encoding utf8
}

Write-Host "== 2. Reports (engine: $Engine)"
New-Item -ItemType Directory -Force (Join-Path $RunDir 'output') | Out-Null
$wsPrompt = Get-Prompt 'Workstream prompt'
foreach ($f in (Get-WsFiles $RunDir)) {
  $slug = $f.BaseName -replace '^ws-', ''
  Write-Host "   $slug"
  New-Report $slug $wsPrompt $f.FullName $script:WsHeadings $false
}
$ovPath = Write-OverviewInput $RunDir
Write-Host '   Project-State (overview)'
New-Report 'Project-State' (Get-Prompt 'Overview prompt') $ovPath $script:OvHeadings $true
Write-Host '   Governance Meeting (agenda)'
New-Report $script:AgendaName (Get-Prompt 'Governance agenda prompt') $ovPath $script:AgendaHeadings $true -Agenda

Write-Host '== 3. Validate' $(if ($Publish) { 'and publish' })
$args4 = @{ RunDir = $RunDir }
if ($WikiRoot) { $args4.WikiRoot = $WikiRoot }
if ($Test) { $args4.Test = $true }
if (-not $Publish) { $args4.ValidateOnly = $true }
& "$PSScriptRoot\4-Publish.ps1" @args4
