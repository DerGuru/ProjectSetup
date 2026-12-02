# Phase 2 – Configuration

Goal: `Configuration.md` is complete and valid; `generated/project.config.json` exists.

## Steps for the agent

1. Read `Setup Project/Configuration.md` completely and `Setup Project/examples/Configuration.example.md` as a reference.
2. Run `pwsh -NoProfile -File "./Setup Project/scripts/Export-Configuration.ps1"`.
3. If it lists problems or required values are empty: ask the user for the missing values **in one structured question** (not one by one). Ask at least for:
   - project name and short name (explain: prefix of custom fields, must be unique in the Azure DevOps organization),
   - Azure DevOps project URL and tenant ID (how to find it: Organization settings > Microsoft Entra),
   - the list of workstreams (area name, display name, lead, lead email, mail group),
   - the Teams team (create a new one or use an existing one, name),
   - day/time of the status card and of the governance meeting, names of the meeting bodies, governance variant (1 or 2; with domains for 2),
   - whether the mail group sync and the access request mail are wanted,
   - whether the optional modules are wanted: the **availability report** (needs the classic Outlook; section 9) and the **Anaqua sync** (needs the OneDrive-synced Anaqua export; section 10). Only note the decision here (`AvailabilityEnabled`/`AnaquaSyncEnabled`); the details are collected in phases 8 and 9. If the Anaqua sync is wanted, set `AnaquaSyncEnabled` to `Yes` now, so that phase 3 creates the work item type.
   Offer the defaults of the configuration and propose a short name and slugs yourself.
4. Write the answers into the **Value** column / the table rows of `Configuration.md`. Do not change headings, table headers or parameter names. Remove the placeholder rows (`<Workstream 1>` ...) once real rows exist.
5. Run the export again until it reports "Configuration is valid". Show its summary to the user.
6. Point out decisions that are hard to change later and get an explicit confirmation:
   - `ProjectShortName` (custom field reference names cannot be renamed),
   - the area names (area, team, channel and Persona tag are linked by name),
   - the state model (section 8) if the user changed it.
7. Process check (read only): after `az login --tenant <DevOpsTenantId>` run `python "./Setup Project/scripts/devops/provision_devops.py" --process`. Expected: "inherited", "used by 1 project(s)". If the project still uses the system process or a shared process, and the custom process has not been ordered yet, run `python "./Setup Project/scripts/docs/render_docs.py"` and give the user the filled-in order mail `generated/docs/Order-Custom-Process.md` (template: `templates/Order-Custom-Process.template.md`); stop before phase 3 until the process is in place.

## Notes

- The tenant IDs are GUIDs. If Azure DevOps is connected to another tenant than Microsoft 365, both are needed.
- `TeamMode = Existing` is the safe choice if the team already exists; the setup only adds channels and tabs.
- Changing the configuration later is possible: run the phases again (all scripts are idempotent). Renaming workstreams is not automated.
