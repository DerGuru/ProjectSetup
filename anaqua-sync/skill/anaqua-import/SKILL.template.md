---
name: anaqua-import
description: Imports the Anaqua Project Tracker XML export (OneDrive sync of the SharePoint list) of {{ProjectName}} into Azure DevOps as work items of type "{{AnaquaItemType}}" (create new, update changed, post new comments). Use when the user says {{TriggerPhrasesQuoted}}, or asks to bring the Anaqua Project Tracker export into Azure DevOps.
---

# Anaqua Project Tracker import ({{ProjectName}})

Mirror the daily export `{{AnaquaExportFileName}}` of the Anaqua SharePoint list "Project Tracker" into Azure DevOps (`{{Project}}`) as work items of type `{{AnaquaItemType}}`. The default is the real run (`-Apply`). Do a dry run only if the user asks for it ("dry run", "test run", "check only", "nur prüfen"): then stop after step 2.

Do not ask questions during the run. Work through all steps and report at the end. Answer in {{ChatLanguage}}.

## Rules

- The script `{{ScriptDir}}/Import-Anaqua.ps1` does everything (no AI part): it finds the export in the local OneDrive sync, copies it to `{{ScriptDir}}/runs/<date>/` and writes the work items. Do not call the Azure DevOps API yourself and do not edit work items by hand.
- The SharePoint URL cannot be read directly (login required, HTTP 403). Always use the local OneDrive sync copy (the script finds it).
- Run the commands from the workspace root with PowerShell 7 (`pwsh -NoProfile -File "{{ScriptDir}}/Import-Anaqua.ps1"`). No Python is needed.
- Do not change the script's mapping or rules during the run (see Background). Report unmapped streams instead.

## Steps

1. Check the Azure login: `az account get-access-token --tenant {{DevOpsTenantId}} --resource 499b84ac-1321-427f-aa17-267ca6975798 --query expiresOn -o tsv`. If this fails, stop and tell the user to run `az login --tenant {{DevOpsTenantId}}`.
2. Dry run: `pwsh -NoProfile -File "{{ScriptDir}}/Import-Anaqua.ps1"`. The first lines show the export file, its export date and the item count; if the script says the export was not found, stop and report that the OneDrive sync of the SharePoint library is missing. If the export is not from today, continue but mention it in the answer. Note the number of creates (`+`), updates (`~`) and warnings (`!`). Stop on `ERR` lines and report them.
3. Apply: the same command with `-Apply`. Show only `ERR` lines and the summary line.
4. Verify: run the dry run again. It must report all items as unchanged (no `+`/`~` lines). If not, report the remaining lines.
5. Final answer in {{ChatLanguage}}: a short table (created, updated, unchanged), the new/updated items with ID and title if there are fewer than 15 (otherwise only the numbers), the items with warnings (unknown `ProjectStream`/`Status`/`Priority`, with their IDs) and the export date. Do not repeat the whole log.

## Background

- Match key: `Custom.AQID` = Anaqua `<UniqueID>` (e.g. `TRKR-1`). Items not in the export are left alone.
- Anaqua is master for its fields (title, description, due date, priority, status, assignee, item type), but only when the item changed in Anaqua (`<Modified>` differs from `Custom.AQModified`), so manual edits in DevOps survive until the next Anaqua change.
- `System.State` is derived from the Anaqua status only when that status changed: New -> New, In progress -> Active, Closed -> Closed. DevOps keeps only these three states; the original status stays in `Custom.AQStatus`.
- Comments are checked on every import; only lines that are not yet in the Discussion are posted.
- Area path: the Anaqua `ProjectStream` is mapped to a workstream (table "Anaqua stream" in section 10 of `Configuration.md`; a stream with the name of a workstream maps by itself). Unknown streams go to the project root and are reported as warnings. A new mapping is a change in `Configuration.md` and needs the user's decision.
- Details, requirements and troubleshooting: `{{ScriptDir}}/README.md`.
