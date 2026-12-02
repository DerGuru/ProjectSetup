# Phase 9 – Anaqua sync (optional)

Goal: the daily export of the Anaqua "Project Tracker" is mirrored into Azure DevOps as work items of the type `Anaqua Item`; the import runs from GitHub Copilot Chat with one sentence.

Details: [anaqua-sync/README.md](../anaqua-sync/README.md). Skip this phase if `AnaquaSyncEnabled` is `No` (section 10 of `Configuration.md`) and the user does not want the module.

## Steps for the agent

1. Ask the user whether the Anaqua project tracker should be mirrored into Azure DevOps. If yes, collect the values of section 10 of `Configuration.md` **in one structured question**: the file name of the daily export and its folder inside the synced SharePoint library, and – after a first look at the export – the mapping of the Anaqua field "Project stream" to workstreams (area names of section 3; a stream with the name of a workstream maps by itself, others land in the project root). Write them into `Configuration.md`, set `AnaquaSyncEnabled` to `Yes` and run `pwsh -NoProfile -File "./Setup Project/scripts/Export-Configuration.ps1"` until it is valid. If no: leave it `No` and finish the phase.
2. The user needs the SharePoint library with the export **synced with OneDrive** (SharePoint > library > Sync). The SharePoint URL itself cannot be read by scripts (login required). Wait until the file exists locally; the installer checks it.
3. Work item type: with `AnaquaSyncEnabled` = `Yes` the phase 3 script creates the type `Anaqua Item`, the fields `AQID`, `AQStatus`, `AQAssignedTo`, `AQItemType`, `AQModified`, the form group "Anaqua" and the assignment to the Stories board. If phase 3 ran before the module was enabled, run the stage now: dry run `python "./Setup Project/scripts/devops/provision_devops.py" --anaqua`, summarize it, ask for the confirmation, then `--apply --anaqua`. This needs edit rights on the process (same as phase 3).
4. Install: `pwsh -NoProfile -File "./Setup Project/anaqua-sync/Install.ps1"`. It checks PowerShell 7, the Azure login, the work item type with its fields and the OneDrive sync, renders the skill into `.github/skills/anaqua-import/SKILL.md`, writes the section "Anaqua Import" into `.github/copilot-instructions.md` and extends `.gitignore`. Resolve every `[todo]` line and run it again until there is none.
5. Dry run (writes nothing): `pwsh -NoProfile -File "./Setup Project/anaqua-sync/Import-Anaqua.ps1"`. Show the user the number of items to create, the warnings (`! ... unknown ProjectStream`) and ask whether streams should be mapped (then change the table in `Configuration.md`, run `Install.ps1` and the dry run again).
6. After the user's confirmation run the import: `pwsh -NoProfile -File "./Setup Project/anaqua-sync/Import-Anaqua.ps1" -Apply`, then the dry run again – it must report all items as unchanged.
7. Tell the user to start a **new** chat in agent mode (the skill is loaded at chat start); from then on the trigger phrase (e.g. `Anaqua Import`) runs the whole import. Agree on the rhythm with the user (the export is created daily; typically the import runs before the weekly meeting).

## Notes

- Anaqua is master for its fields, but only when an item changed in Anaqua; manual edits in DevOps survive until then. Items missing from the export are never deleted.
- The export contains names and free text of the project team: it is kept in `anaqua-sync/runs/` (not in Git) and written to the work items of the project. No data goes to an AI model by the script.
- The module is independent of the status reporting (no wiki page, no flow). The items appear on the regular Stories boards of the workstream teams.
