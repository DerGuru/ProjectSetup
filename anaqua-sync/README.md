# Anaqua Sync

Mirrors the Anaqua **Project Tracker** (SharePoint list of the Anaqua project team, daily XML export) into Azure DevOps as work items of the type **`Anaqua Item`** (name: `AnaquaItemType`). It is independent of the status reporting: no wiki page is written, only work items. The module is optional: set `AnaquaSyncEnabled` to `Yes` in section 10 of [Configuration.md](../Configuration.md).

You start it in GitHub Copilot Chat with one sentence from `AnaquaTriggerPhrases`, for example **`Anaqua Import`**.

The SharePoint list itself needs a login that scripts do not have. The daily export file (`AnaquaExportFileName`) is therefore read from the **local OneDrive sync** of the SharePoint library.

## How it works

One script, no AI part. It finds the export in the OneDrive sync, copies it to `runs\<date>\` (traceability), compares it with the existing work items and writes only real differences.

| Rule | Behavior |
|---|---|
| Match key | `Custom.AQID` = Anaqua `<UniqueID>` (e.g. `TRKR-1`). Not found: a work item is created. Found: it is updated. |
| Update | Anaqua is master for title, description, due date, priority, assignee, item type and status, **but only if the item changed in Anaqua** (`<Modified>` differs from `Custom.AQModified`). Manual edits in DevOps survive until the next Anaqua change. |
| State | Derived from the Anaqua status only when that status changed: `New...` -> New, `In progress...` -> Active, `Closed...` -> Closed. The original text stays in `Custom.AQStatus`. New items are created as New and moved to the target state in a second revision. |
| Comments | Checked on every import. Only lines that are not yet in the Discussion are posted, so an append-style Anaqua comment field never re-posts its history. |
| Area path | The Anaqua field "Project stream" is mapped to a workstream (table "Anaqua stream" in section 10 of `Configuration.md`; a stream with the same name as a workstream maps by itself; an empty workstream = project root). Unknown streams go to the project root and are reported with `!`. |
| Missing items | Work items that are not in the export are left untouched. |
| Dry run | Without `-Apply` nothing is written; the output shows what would happen (`+` create, `~` update, `!` warning). |

## Requirements

| Requirement | Check |
|---|---|
| VS Code with GitHub Copilot Chat (agent mode, agent skills available) | `Chat: Open Customizations` shows the skill after the installation |
| PowerShell 7 (`pwsh`) | `pwsh -v` |
| Azure CLI (`az`), logged in for the Azure DevOps tenant | `az login --tenant <DevOpsTenantId>` |
| Contribute on the work items of the project (create/edit work items, add Discussion comments) | The installer checks that the type is readable |
| The work item type **`Anaqua Item`** with the fields `AQID`, `AQStatus`, `AQAssignedTo`, `AQItemType`, `AQModified` (plus the built-in Description, Due Date, Priority) in the project process | Created in phase 3 by `python "./Setup Project/scripts/devops/provision_devops.py" --apply --anaqua` (needs edit rights on the process; runs automatically with all stages if `AnaquaSyncEnabled` is Yes) |
| OneDrive sync of the SharePoint library with the export (folder `AnaquaExportSubPath`) | In SharePoint open the library and choose **Sync**; the file appears below `%USERPROFILE%\<AnaquaSyncFolderFilter>\<library>\<sub path>` |

PowerShell 7 and the Azure CLI can be installed without administrator rights: see [../prompts/01-Prerequisites.md](../prompts/01-Prerequisites.md). Python is only needed for the one-time creation of the work item type, not for the sync.

## Installation

1. Set `AnaquaSyncEnabled` to `Yes` in [Configuration.md](../Configuration.md), section 10, and enter the stream mapping.
2. Create the work item type (once, by someone with edit rights on the process): `python "./Setup Project/scripts/devops/provision_devops.py" --anaqua` (dry run), then with `--apply`.
3. Run the installer from the workspace root:

   ```powershell
   pwsh -NoProfile -File "./Setup Project/anaqua-sync/Install.ps1"
   ```

   It checks the prerequisites and then
   - renders `skill\anaqua-import\SKILL.template.md` into `.github\skills\anaqua-import\SKILL.md`,
   - writes the section "Anaqua Import" into `.github\copilot-instructions.md`,
   - adds `anaqua-sync/runs/` and the generated folder to `.gitignore` (the export contains names and must not be committed).

   Lines marked `[todo]` in the output need an action; run the installer again afterwards. It is safe to run it repeatedly and after every change of `Configuration.md`.
4. Start a new chat in VS Code (agent mode). The skill should be listed under `Chat: Open Customizations` > Skills and as `/anaqua-import`.

To remove it again: `pwsh -NoProfile -File "./Setup Project/anaqua-sync/Install.ps1" -Uninstall`.

## Usage

| Input | Result |
|---|---|
| `<trigger phrase> - check only` (for example `Anaqua Import nur prüfen`) | Dry run: shows what would be created or updated, writes nothing (use this for the first run) |
| `<trigger phrase>` (for example `Anaqua Import`) | Imports: creates and updates the work items, then checks with a second dry run that everything is unchanged |
| `/anaqua-import` | Same as above, explicit skill call |

The agent runs without questions and answers at the end with a table (created / updated / unchanged), the affected items and the warnings. VS Code asks once for approval of terminal commands.

## Running the script by hand

From the workspace root:

```powershell
$a = "./Setup Project/anaqua-sync"
pwsh -NoProfile -File "$a/Import-Anaqua.ps1"                              # dry run
pwsh -NoProfile -File "$a/Import-Anaqua.ps1" -Apply                       # write
pwsh -NoProfile -File "$a/Import-Anaqua.ps1" -XmlPath C:\temp\export.xml -Apply   # other export file
```

The result of the dry run and of the run is the console output. The used export file is kept in `runs\<date>\`.

## Files

| File | Purpose |
|---|---|
| `Install.ps1` | Installs the skill and the instructions hint, checks the prerequisites |
| `Import-Anaqua.ps1` | Finds the export, compares it with Azure DevOps and creates/updates the work items |
| `skill\anaqua-import\SKILL.template.md` | Procedure of the chat agent (template; `Install.ps1` renders it) |
| `runs\<date>\` | Copy of the export that was used (not in Git) |

## Changing things

- **Stream -> workstream mapping, type name, export location, trigger phrases:** section 10 of `Configuration.md`, then run `Install.ps1` again.
- **Priority mapping** (High=1, Medium=2, Low=3): `$PriorityMap` in `Import-Anaqua.ps1`. **State mapping** (prefix of the Anaqua status): `Get-State`.
- **Type, fields, form layout, Stories board:** `provision_devops.py --anaqua`.

## Troubleshooting

| Problem | Cause / action |
|---|---|
| "Azure login missing" | `az login --tenant <DevOpsTenantId>` |
| "AnaquaSyncEnabled is No" | Set it to `Yes` in section 10 of `Configuration.md` |
| "... not found in the OneDrive sync" | Sync the library (see Requirements), check `AnaquaSyncFolderFilter`/`AnaquaExportSubPath`/`AnaquaExportFileName`, or pass `-XmlPath`. Wait until OneDrive has downloaded the file (no cloud icon). |
| "The export is not from today" | The daily extract did not run yet or the sync is behind. The import still works with the older data. |
| `! TRKR-n: unknown ProjectStream '...' -> project root` | The stream has no mapping. The item is created at the project root; add the stream to the mapping table and run again (the area path of existing items is only updated if the item changes in Anaqua). |
| `! TRKR-n: n ADO items with this AQID -> skipped` | The same `AQID` exists several times (copied work item). Delete or fix the duplicate; the item is skipped until then. |
| `WIQL ERR` / `workitemsbatch ERR` / `create ERR 4xx` | The type or one of its fields is missing in the process, or the account lacks permissions. Run the installer and look at the `[todo]` lines. |
| `! #id: comments GET ERR` | The Discussion could not be read; the comment is skipped (no duplicates) and posted at the next run. |
| A manual change in DevOps is overwritten | It is overwritten only when the item changed in Anaqua afterwards (`Modified` is newer than `AQModified`). |

## Data handling

The export contains names and free text of the project team. It is copied to `runs\` on the local computer (not in Git) and written to Azure DevOps work items of the project. No data is sent to an AI model by the script; the chat agent only sees the script output (IDs, titles, counts).
