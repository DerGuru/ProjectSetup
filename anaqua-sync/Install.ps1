<#
.SYNOPSIS
  Installs the Anaqua sync into the workspace (agent skill + hint in the Copilot instructions) and checks the prerequisites.

.DESCRIPTION
  - checks PowerShell 7, Configuration.md, the Azure CLI, the Azure login, the work item type and its AQ fields in Azure DevOps and the OneDrive sync of the Anaqua export
  - renders skill\anaqua-import\SKILL.template.md with the values of Configuration.md into
    <WorkspaceRoot>\.github\skills\anaqua-import\SKILL.md
  - adds the section "## Anaqua Import" to <WorkspaceRoot>\.github\copilot-instructions.md (if missing, or updates it)
  - adds the runs folder and the generated folder to <WorkspaceRoot>\.gitignore (if missing)
  Nothing is installed if AnaquaSyncEnabled is No (section 10 of Configuration.md).
  The script can be run again at any time (it only changes what is missing or outdated). Run it again after
  changing Configuration.md.

.PARAMETER WorkspaceRoot
  The folder that is opened in VS Code and contains the "Setup Project" folder. Default: the parent of "Setup Project".

.PARAMETER Uninstall
  Removes the skill and the hint from the Copilot instructions again.

.EXAMPLE
  pwsh -NoProfile -File "./Setup Project/anaqua-sync/Install.ps1"
#>
param(
  [string]$WorkspaceRoot = (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent),
  [switch]$Uninstall
)
$ErrorActionPreference = 'Stop'
$skillTarget = Join-Path $WorkspaceRoot '.github\skills\anaqua-import\SKILL.md'
$instructions = Join-Path $WorkspaceRoot '.github\copilot-instructions.md'
$gitignore = Join-Path $WorkspaceRoot '.gitignore'
function Ok($m) { Write-Host "  [ok]   $m" -ForegroundColor Green }
function Warn($m) { Write-Host "  [todo] $m" -ForegroundColor Yellow }
function Remove-Section([string]$text) { [regex]::Replace($text, '(?ms)\r?\n## Anaqua Import\r?\n.*?(?=\r?\n## |\z)', '') }

if ($Uninstall) {
  if (Test-Path (Split-Path $skillTarget)) { Remove-Item (Split-Path $skillTarget) -Recurse -Force; Ok 'Skill removed' }
  if (Test-Path $instructions) {
    $t = Get-Content $instructions -Raw -Encoding utf8
    $n = Remove-Section $t
    if ($n -ne $t) { Set-Content $instructions $n.TrimEnd() -Encoding utf8; Ok 'Hint removed from copilot-instructions.md' }
  }
  return
}

Write-Host "Installing the Anaqua sync from $PSScriptRoot into $WorkspaceRoot"
Write-Host '1. Prerequisites'
if ($PSVersionTable.PSVersion.Major -ge 7) { Ok "PowerShell $($PSVersionTable.PSVersion)" } else { Warn "PowerShell 7 is required (found $($PSVersionTable.PSVersion)). See prompts/01-Prerequisites.md"; return }
. (Join-Path (Split-Path $PSScriptRoot -Parent) 'scripts\ProjectConfig.ps1')
$cfg = Get-ProjectConfig
if ($cfg.errors.Count) { Warn "Configuration.md has $($cfg.errors.Count) problem(s); run scripts\Export-Configuration.ps1 and fix them first."; $cfg.errors | ForEach-Object { Write-Host "         - $_" }; return }
Ok "Configuration.md: $($cfg.project.name)"
if (-not $cfg.anaqua.enabled) { Write-Host '  AnaquaSyncEnabled is No in Configuration.md (section 10) - nothing installed.'; return }
$tenant = $cfg.devops.tenantId
$itemType = $cfg.anaqua.itemType
if (-not (Get-Command az -ErrorAction SilentlyContinue)) { Warn 'Azure CLI not found. See prompts/01-Prerequisites.md' }
else {
  $token = az account get-access-token --tenant $tenant --resource 499b84ac-1321-427f-aa17-267ca6975798 --query accessToken -o tsv 2>$null
  if (-not $token) { Warn "Not logged in for the Azure DevOps tenant. Run: az login --tenant $tenant" }
  else {
    Ok 'Azure login for the Azure DevOps tenant'
    try {
      $url = "https://dev.azure.com/$($cfg.devops.organization)/$([uri]::EscapeDataString($cfg.devops.project))/_apis/wit/workitemtypes/$([uri]::EscapeDataString($itemType))?`$expand=fields&api-version=7.1"
      $resp = Invoke-WebRequest -Uri $url -Headers @{ Authorization = "Bearer $token" }
      $t = $resp.Content | ConvertFrom-Json -AsHashtable
      $have = @($t.fields | ForEach-Object { $_.referenceName -replace '^Custom\.', '' })
      $missing = 'AQID', 'AQStatus', 'AQAssignedTo', 'AQItemType', 'AQModified' | Where-Object { $_ -notin $have }
      if ($missing) { Warn "Work item type '$itemType' lacks the fields: $($missing -join ', '). Run provision_devops.py --apply --anaqua." } else { Ok "Work item type '$itemType' with the AQ fields exists" }
    }
    catch { Warn "Work item type '$itemType' not readable ($($_.Exception.Message)). Create it with: python `"./Setup Project/scripts/devops/provision_devops.py`" --apply --anaqua (needs edit rights on the process); the account also needs access to the project." }
  }
}
$hit = Get-ChildItem -Path $env:USERPROFILE -Directory -Filter $cfg.anaqua.syncFolderFilter -ErrorAction SilentlyContinue |
  ForEach-Object { Get-ChildItem -Path $_.FullName -Directory -ErrorAction SilentlyContinue } |
  ForEach-Object { Join-Path $_.FullName "$($cfg.anaqua.exportSubPath)\$($cfg.anaqua.exportFileName)" } |
  Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if ($hit) { Ok "Anaqua export found in the OneDrive sync ($((Get-Item -LiteralPath $hit).LastWriteTime.ToString('yyyy-MM-dd HH:mm')))" }
else { Warn "Anaqua export not found below '$env:USERPROFILE\$($cfg.anaqua.syncFolderFilter)'. In SharePoint open the library of the Anaqua project and choose Sync (folder $($cfg.anaqua.exportSubPath)), or pass -XmlPath to Import-Anaqua.ps1." }
foreach ($f in 'Import-Anaqua.ps1', 'skill\anaqua-import\SKILL.template.md') {
  if (-not (Test-Path (Join-Path $PSScriptRoot $f))) { Warn "Missing file: $f" }
}

Write-Host '2. Skill and Copilot instructions'
$rel = [IO.Path]::GetRelativePath($WorkspaceRoot, $PSScriptRoot).Replace('\', '/')
$tokens = Get-ConfigTokens $cfg
$phrases = @($cfg.anaqua.triggerPhrases)
$tokens['TriggerPhrasesQuoted'] = ($phrases | ForEach-Object { "`"$_`"" }) -join ', '
$tokens['ScriptDir'] = "./$rel"
$src = Expand-ConfigTokens (Get-Content (Join-Path $PSScriptRoot 'skill\anaqua-import\SKILL.template.md') -Raw -Encoding utf8) $tokens
New-Item -ItemType Directory -Force (Split-Path $skillTarget) | Out-Null
$dstText = if (Test-Path $skillTarget) { Get-Content $skillTarget -Raw -Encoding utf8 } else { '' }
$norm = { param($s) ($s -replace "`r`n", "`n").TrimEnd() }
if ((& $norm $src) -ne (& $norm $dstText)) { Set-Content $skillTarget $src -Encoding utf8; Ok "Skill written: $skillTarget" } else { Ok 'Skill already up to date' }

$snippet = @"

## Anaqua Import
- When I write $($tokens['TriggerPhrasesQuoted']), read ``.github/skills/anaqua-import/SKILL.md`` and run the whole procedure without questions. The result are the created or updated ``$itemType`` work items in Azure DevOps.
"@
New-Item -ItemType Directory -Force (Split-Path $instructions) | Out-Null
$cur = if (Test-Path $instructions) { Get-Content $instructions -Raw -Encoding utf8 } else { "# Copilot Instructions`n" }
$new = (Remove-Section $cur).TrimEnd() + "`n" + $snippet
if ((& $norm $new) -ne (& $norm $cur)) { Set-Content $instructions $new -Encoding utf8; Ok 'Section "Anaqua Import" written to copilot-instructions.md' } else { Ok 'Hint in copilot-instructions.md already up to date' }

Write-Host '3. Git'
$gi = if (Test-Path $gitignore) { Get-Content $gitignore -Raw -Encoding utf8 } else { '' }
$setupRel = [IO.Path]::GetRelativePath($WorkspaceRoot, (Split-Path $PSScriptRoot -Parent)).Replace('\', '/')
foreach ($line in "$rel/runs/", "$setupRel/generated/") {
  if ($gi -notmatch [regex]::Escape($line)) { $gi = $(if ($gi.Trim()) { $gi.TrimEnd() + "`n" } else { '' }) + "$line`n"; Set-Content $gitignore $gi -Encoding utf8 -NoNewline; Ok "Added $line to .gitignore" } else { Ok ".gitignore contains $line" }
}

Write-Host ''
Write-Host 'Done. Open the workspace folder in VS Code, start a new chat in agent mode and write:'
Write-Host "  $($phrases[0]) - check only    (dry run, nothing is written)"
Write-Host "  $($phrases[0])                 (creates and updates the work items)"
