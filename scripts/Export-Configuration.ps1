<#
.SYNOPSIS
  Validates Configuration.md and writes generated\project.config.json (the input of the Python scripts).

.DESCRIPTION
  Lists every problem of the configuration. Exit code 0 = valid, 1 = invalid.
  The Python scripts call this script themselves before they start, so the JSON is always current.

.PARAMETER Path
  Configuration file. Default: <Setup Project>\Configuration.md or the environment variable PROJECT_SETUP_CONFIG.

.PARAMETER Quiet
  Prints only problems.

.EXAMPLE
  pwsh -NoProfile -File "./Setup Project/scripts/Export-Configuration.ps1"
#>
param([string]$Path = '', [switch]$Quiet)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\ProjectConfig.ps1"

$cfg = Get-ProjectConfig $Path
foreach ($w in $cfg.warnings) { Write-Warning $w }
if ($cfg.errors.Count) {
  Write-Host "Configuration.md has $($cfg.errors.Count) problem(s):" -ForegroundColor Red
  $cfg.errors | ForEach-Object { Write-Host "  - $_" -ForegroundColor Red }
  Write-Host "File: $($cfg.configPath)"
  exit 1
}
New-Item -ItemType Directory -Force $cfg.generatedDir | Out-Null
$out = Join-Path $cfg.generatedDir 'project.config.json'
$json = $cfg | Select-Object * -ExcludeProperty errors, warnings | ConvertTo-Json -Depth 10
[IO.File]::WriteAllText($out, $json, [Text.UTF8Encoding]::new($false))
if (-not $Quiet) {
  Write-Host "Configuration is valid: $($cfg.project.name) ($($cfg.project.shortName))" -ForegroundColor Green
  Write-Host "  Azure DevOps : $($cfg.devops.url) (tenant $($cfg.devops.tenantId), process '$($cfg.devops.processName)')"
  Write-Host "  Workstreams  : $(@($cfg.workstreams).Count) - $((@($cfg.workstreams) | ForEach-Object { $_.areaName }) -join ', ')"
  Write-Host "  Teams        : $($cfg.teams.mode) team '$($cfg.teams.teamName)' (tenant $($cfg.teams.tenantId))"
  Write-Host "  Status card  : $($cfg.statusReporting.cardDay) $($cfg.statusReporting.cardTime) ($($cfg.statusReporting.flowTimeZone))"
  Write-Host "  Governance   : variant $($cfg.meetings.variant), $($cfg.meetings.governanceMeetingName) $($cfg.meetings.governanceMeetingDay) $($cfg.meetings.governanceMeetingTime)"
  Write-Host "  Weekly report: wiki $($cfg.devops.wikiName) $($cfg.weeklyReport.wikiRoot)"
  Write-Host "  Availability : $(if ($cfg.availability.enabled) { "enabled, series '$($cfg.availability.series)', page $($cfg.availability.wikiPage)" } else { 'off' })"
  Write-Host "  Anaqua sync  : $(if ($cfg.anaqua.enabled) { "enabled, type '$($cfg.anaqua.itemType)', $(@($cfg.anaqua.streamMap).Count) stream mapping(s)" } else { 'off' })"
  Write-Host "Written: $out"
}
exit 0
