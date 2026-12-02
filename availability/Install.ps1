<#
.SYNOPSIS
  Installs the availability report into the workspace (agent skill + hint in the Copilot instructions) and checks the prerequisites.

.DESCRIPTION
  - does nothing if AvailabilityEnabled is No in Configuration.md (except -Uninstall)
  - checks PowerShell 7, Configuration.md, the classic Outlook (COM), the Azure CLI, the Azure login and the access to the project wiki
  - renders skill\availability-report\SKILL.template.md with the values of Configuration.md into
    <WorkspaceRoot>\.github\skills\availability-report\SKILL.md
  - adds the section "## Availability Report" to <WorkspaceRoot>\.github\copilot-instructions.md (if missing, or updates it)
  - adds the runs folder and the generated folder to <WorkspaceRoot>\.gitignore (if missing)
  The script can be run again at any time (it only changes what is missing or outdated). Run it again after
  changing Configuration.md.

.PARAMETER WorkspaceRoot
  The folder that is opened in VS Code and contains the "Setup Project" folder. Default: the parent of "Setup Project".

.PARAMETER Uninstall
  Removes the skill and the hint from the Copilot instructions again.

.EXAMPLE
  pwsh -NoProfile -File "./Setup Project/availability/Install.ps1"
#>
param(
  [string]$WorkspaceRoot = (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent),
  [switch]$Uninstall
)
$ErrorActionPreference = 'Stop'
$skillTarget = Join-Path $WorkspaceRoot '.github\skills\availability-report\SKILL.md'
$instructions = Join-Path $WorkspaceRoot '.github\copilot-instructions.md'
$gitignore = Join-Path $WorkspaceRoot '.gitignore'
function Ok($m) { Write-Host "  [ok]   $m" -ForegroundColor Green }
function Warn($m) { Write-Host "  [todo] $m" -ForegroundColor Yellow }
function Remove-Section([string]$text) { [regex]::Replace($text, '(?ms)\r?\n## Availability Report\r?\n.*?(?=\r?\n## |\z)', '') }

if ($Uninstall) {
  if (Test-Path (Split-Path $skillTarget)) { Remove-Item (Split-Path $skillTarget) -Recurse -Force; Ok 'Skill removed' }
  if (Test-Path $instructions) {
    $t = Get-Content $instructions -Raw -Encoding utf8
    $n = Remove-Section $t
    if ($n -ne $t) { Set-Content $instructions $n.TrimEnd() -Encoding utf8; Ok 'Hint removed from copilot-instructions.md' }
  }
  return
}

Write-Host "Installing the availability report from $PSScriptRoot into $WorkspaceRoot"
Write-Host '1. Prerequisites'
if ($PSVersionTable.PSVersion.Major -ge 7) { Ok "PowerShell $($PSVersionTable.PSVersion)" } else { Warn "PowerShell 7 is required (found $($PSVersionTable.PSVersion)). See prompts/01-Prerequisites.md"; return }
. (Join-Path (Split-Path $PSScriptRoot -Parent) 'scripts\ProjectConfig.ps1')
$cfg = Get-ProjectConfig
if ($cfg.errors.Count) { Warn "Configuration.md has $($cfg.errors.Count) problem(s); run scripts\Export-Configuration.ps1 and fix them first."; $cfg.errors | ForEach-Object { Write-Host "         - $_" }; return }
if (-not $cfg.availability.enabled) { Write-Host '  AvailabilityEnabled is No in Configuration.md - nothing installed (set it to Yes in section 9 to use the availability report).'; return }
Ok "Configuration.md: $($cfg.project.name), series '$($cfg.availability.series)', account $($cfg.availability.account), $(@($cfg.availability.personRegions).Count) person(s) with a holiday region"
$tenant = $cfg.devops.tenantId
$page = $cfg.availability.wikiPage
if (Test-Path 'Registry::HKEY_CLASSES_ROOT\Outlook.Application') { Ok 'Classic Outlook (COM) is installed' } else { Warn 'Classic Outlook (Outlook.Application) not found. The new Outlook has no COM interface and cannot be used.' }
if (-not (Get-Command az -ErrorAction SilentlyContinue)) { Warn 'Azure CLI not found. See prompts/01-Prerequisites.md' }
else {
  $token = az account get-access-token --tenant $tenant --resource 499b84ac-1321-427f-aa17-267ca6975798 --query accessToken -o tsv 2>$null
  if (-not $token) { Warn "Not logged in for the Azure DevOps tenant. Run: az login --tenant $tenant" }
  else {
    Ok 'Azure login for the Azure DevOps tenant'
    try {
      $url = "https://dev.azure.com/$($cfg.devops.organization)/$([uri]::EscapeDataString($cfg.devops.project))/_apis/wiki/wikis/$([uri]::EscapeDataString($cfg.devops.wikiName))/pages?path=$([uri]::EscapeDataString($page))&api-version=7.1"
      $null = Invoke-WebRequest -Uri $url -Headers @{ Authorization = "Bearer $token" }
      Ok "Wiki page $page is readable"
    }
    catch { Warn "Wiki page $page not reachable ($($_.Exception.Message)). Check the project permissions; the page is created if it does not exist." }
  }
}
foreach ($f in '1-Collect.ps1', '2-Publish.ps1', 'Availability.Common.ps1', 'skill\availability-report\SKILL.template.md') {
  if (-not (Test-Path (Join-Path $PSScriptRoot $f))) { Warn "Missing file: $f" }
}

Write-Host '2. Skill and Copilot instructions'
$rel = [IO.Path]::GetRelativePath($WorkspaceRoot, $PSScriptRoot).Replace('\', '/')
$tokens = Get-ConfigTokens $cfg
$phrases = @($cfg.availability.triggerPhrases)
$tokens['TriggerPhrasesQuoted'] = ($phrases | ForEach-Object { "`"$_`"" }) -join ', '
$tokens['ScriptDir'] = "./$rel"
$tokens['AvailabilityMonths'] = [string]$cfg.availability.months
$src = Expand-ConfigTokens (Get-Content (Join-Path $PSScriptRoot 'skill\availability-report\SKILL.template.md') -Raw -Encoding utf8) $tokens
New-Item -ItemType Directory -Force (Split-Path $skillTarget) | Out-Null
$dstText = if (Test-Path $skillTarget) { Get-Content $skillTarget -Raw -Encoding utf8 } else { '' }
$norm = { param($s) ($s -replace "`r`n", "`n").TrimEnd() }
if ((& $norm $src) -ne (& $norm $dstText)) { Set-Content $skillTarget $src -Encoding utf8; Ok "Skill written: $skillTarget" } else { Ok 'Skill already up to date' }

$snippet = @"

## Availability Report
- When I write $($tokens['TriggerPhrasesQuoted']), read ``.github/skills/availability-report/SKILL.md`` and run the whole procedure without questions. The result is the updated wiki page $page.
"@
New-Item -ItemType Directory -Force (Split-Path $instructions) | Out-Null
$cur = if (Test-Path $instructions) { Get-Content $instructions -Raw -Encoding utf8 } else { "# Copilot Instructions`n" }
$new = (Remove-Section $cur).TrimEnd() + "`n" + $snippet
if ((& $norm $new) -ne (& $norm $cur)) { Set-Content $instructions $new -Encoding utf8; Ok 'Section "Availability Report" written to copilot-instructions.md' } else { Ok 'Hint in copilot-instructions.md already up to date' }

Write-Host '3. Git'
$gi = if (Test-Path $gitignore) { Get-Content $gitignore -Raw -Encoding utf8 } else { '' }
$setupRel = [IO.Path]::GetRelativePath($WorkspaceRoot, (Split-Path $PSScriptRoot -Parent)).Replace('\', '/')
foreach ($line in "$rel/runs/", "$setupRel/generated/") {
  if ($gi -notmatch [regex]::Escape($line)) { $gi = $(if ($gi.Trim()) { $gi.TrimEnd() + "`n" } else { '' }) + "$line`n"; Set-Content $gitignore $gi -Encoding utf8 -NoNewline; Ok "Added $line to .gitignore" } else { Ok ".gitignore contains $line" }
}

Write-Host ''
Write-Host 'Done. Open the workspace folder in VS Code, start a new chat in agent mode and write:'
Write-Host "  $($phrases[0]) as a test    (publishes to $page-Test)"
Write-Host "  $($phrases[0])              (publishes to $page)"
