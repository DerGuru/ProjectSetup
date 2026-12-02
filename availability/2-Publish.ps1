<#
.SYNOPSIS
  Step 2 of the availability report: builds the wiki page from the collected data, validates it and publishes it.

.DESCRIPTION
  Uses the latest run folder unless -RunDir is given.
  Writes output\Availability.md (weekly table with the full-day absences and the numbers per meeting + table of the public holidays) and summary.json.
  Publishes only if the validation has no problems:
    <AvailabilityWikiPage>         productive page (default /Availability)
    <AvailabilityWikiPage>-Test    with -Test
  -ValidateOnly builds and validates but publishes nothing.

.EXAMPLE
  .\2-Publish.ps1            # productive page
  .\2-Publish.ps1 -Test      # test page
  .\2-Publish.ps1 -ValidateOnly
#>
param(
  [string]$RunDir = '',
  [string]$PagePath = '',
  [switch]$Test,
  [switch]$ValidateOnly
)
. "$PSScriptRoot\Availability.Common.ps1"
$RunDir = Resolve-RunDir $RunDir
if (-not $PagePath) { $PagePath = $script:Cfg.PagePath }
if ($Test) { $PagePath = $PagePath + '-Test' }
Write-Host "Run folder: $RunDir"

$data = Get-Content (Join-Path $RunDir 'input\availability.json') -Raw -Encoding utf8 | ConvertFrom-Json
$md = New-AvailabilityMarkdown $data
$outDir = Join-Path $RunDir 'output'
New-Item -ItemType Directory -Force $outDir | Out-Null
[IO.File]::WriteAllText((Join-Path $outDir 'Availability.md'), $md, [Text.UTF8Encoding]::new($false))

Write-Host '== Validation'
$problems = @(Test-AvailabilityPage $md $data)
[ordered]@{ page = $PagePath; ok = ($problems.Count -eq 0); problems = $problems } | ConvertTo-Json -Depth 4 | Set-Content (Join-Path $RunDir 'summary.json') -Encoding utf8
if ($problems.Count) { $problems | ForEach-Object { Write-Host "   PROBLEM: $_" }; throw "Nothing published: $($problems.Count) problem(s) (see above)." }
Write-Host '   ok'
if ($ValidateOnly) { Write-Host 'The page is valid (-ValidateOnly: nothing published).'; return }

Write-Host "== Publish to wiki page $PagePath"
Publish-WikiPage $PagePath $md
Write-Host "Done. Page: $(Get-WikiPageUrl $PagePath)"
