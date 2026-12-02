# Phase 1 – Prerequisites

Goal: every tool the setup needs is installed and the person running the setup is logged in with sufficient rights.

## Tools

| Tool | Needed for | Check |
|---|---|---|
| VS Code with GitHub Copilot Chat (agent mode) | master prompt, weekly report, availability report, Anaqua import | `Chat: Open Customizations` is available |
| PowerShell 7 (`pwsh`) 7.2+ | configuration parser, weekly report, availability report, Anaqua import | `pwsh -NoProfile -Command '$PSVersionTable.PSVersion.ToString()'` |
| Azure CLI (`az`) | every token (no PAT, no secret) | `az version` |
| Python 3.10+ | provisioning scripts (only for the person running the setup; the weekly report, the availability report and the Anaqua import do not need it) | `python --version` |
| Classic Outlook (optional) | availability report only (COM interface; the new Outlook has none) | `Test-Path 'Registry::HKEY_CLASSES_ROOT\Outlook.Application'` |
| OneDrive sync of the Anaqua SharePoint library (optional) | Anaqua import only | the export file exists below `%USERPROFILE%\Anaqua*` |

Windows 11 only contains Windows PowerShell 5.1; PowerShell 7 runs side by side with it.

## Prompt for the agent (install without administrator rights)

````markdown
Install the prerequisites of the project setup on this computer. Work on your own, do not ask questions unless you are blocked.

RULES
- No administrator rights. Never start an elevated shell, never accept a UAC prompt. If a step needs elevation, use the ZIP/user-scope way below.
- Install only into the user profile (below %LOCALAPPDATA%\Programs) and change only the USER path (`[Environment]::SetEnvironmentVariable('Path', ..., 'User')`), never the machine path. Add a folder only if it is not already in the path. Also add it to `$env:Path` of the current session so that you can test.
- Skip what is already installed in a sufficient version (PowerShell 7.2+, any current Azure CLI, Python 3.10+).
- Use `Invoke-WebRequest -UseBasicParsing`. If a download fails because of a proxy (HTTP 407 or connection errors), retry with `-Proxy ([System.Net.WebRequest]::GetSystemWebProxy().GetProxy('https://aka.ms')) -ProxyUseDefaultCredentials`.
- Delete the downloaded files from the temp folder at the end.

STEPS
1. Check what exists: `pwsh -NoProfile -Command '$PSVersionTable.PSVersion.ToString()'`, `az version`, `python --version`, `winget --version`.
2. PowerShell 7 (only if missing or older than 7.2):
   a. Try `winget install --id Microsoft.PowerShell --source winget --scope user --accept-package-agreements --accept-source-agreements`. If it asks for elevation, fails, or `pwsh` is still not found, continue with b.
   b. ZIP: read the latest release tag from `https://api.github.com/repos/PowerShell/PowerShell/releases/latest` (`tag_name`, e.g. `v7.5.4`), download `https://github.com/PowerShell/PowerShell/releases/download/<tag_name>/PowerShell-<version without v>-win-x64.zip`, `Unblock-File`, extract to `$env:LOCALAPPDATA\Programs\PowerShell\7` (remove older content first) and add that folder to the user path.
3. Azure CLI (only if missing): download `https://aka.ms/installazurecliwindowszipx64`, `Unblock-File`, extract to `$env:LOCALAPPDATA\Programs\AzureCLI` (remove older content first), add the folder that contains `az.cmd` to the user path.
4. Python (only if missing or older than 3.10, and only if this computer runs the provisioning): try `winget install --id Python.Python.3.12 --source winget --scope user --accept-package-agreements --accept-source-agreements`. If that fails, tell the user to install Python from https://www.python.org/downloads/ with "Install for current user only".
5. Verify all versions again. Do NOT run `az login` yourself (it needs the user in the browser).

FINAL ANSWER
- Table: component, version before, version after, installed to, way used.
- What the user still has to do: close and reopen VS Code once (the user path is read at start), then continue with phase 2.
````

## Login

The tokens of all scripts come from `az account get-access-token`. Log in to **both** tenants if Azure DevOps and Microsoft 365 are different tenants (`DevOpsTenantId`, `M365TenantId`):

```powershell
az login --tenant <DevOpsTenantId>
az login --tenant <M365TenantId>      # only if different
```

`az login` keeps the tokens of every tenant you logged in to; the scripts request the right tenant themselves.

## Rights of the person running the setup

| Area | Needed right | Used by |
|---|---|---|
| Azure DevOps organization | **Project Collection Administrator** (or: edit process, create fields, install extensions) | `provision_devops.py` stages process, extension, types, states, fields, rules, layout, boards |
| Azure DevOps project | **Project Administrator** | areas, teams, team settings, queries, dashboards, wiki |
| Microsoft 365 / Teams | Owner of the team (or allowed to create teams) | `provision_teams.py` |
| Entra ID | Read users and groups; add members to the team's group | `provision_teams.py --members` |
| Power Platform | Maker in the environment `PowerPlatformEnvironment`; its DLP policy must allow Microsoft Teams, Azure DevOps, Office 365 Groups (and Office 365 Outlook for access request mails) in the same group | `deploy_flows.py` |
| Licenses | The Azure DevOps connector is a **premium** connector: the flow owner needs a Power Automate premium license | flows |

Workstream members need an Azure DevOps access level that allows editing work items and boards (Basic, or Stakeholder with limitations) and Contribute on the wiki only if they publish the weekly report.
