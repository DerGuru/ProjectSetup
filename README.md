# Project Setup Package

A reusable package that sets up a complete, lightweight project steering environment on **Azure DevOps**, **Microsoft Teams** and **Power Automate**, plus a **weekly status report** written by GitHub Copilot and the matching **meeting structure**. All project-specific values (project URL, workstreams, Teams team, meeting times, ...) are kept in one file: [Configuration.md](./Configuration.md).

The package was extracted from a running project and generalized; the scripts reproduce that project's live setup exactly when they are given its configuration.

## What you get

| Area | Result |
|---|---|
| **Azure DevOps** | Inherited Agile process with the work item types **Risk**, **Blocker**, **Decision** and **Workstream Status** (own states, RAG field, escalation field, form layout); one **area + team** per workstream; **boards** for Risks/Blockers/Decisions on every team; **aging colors** on the boards; one living **status item** per workstream; **shared queries**; one **dashboard** per workstream and an aggregated dashboard; project **wiki** |
| **Microsoft Teams** | One team, one **channel per workstream** (+ test channel), **Azure DevOps tabs** in every channel (Workpackages, Risks, Blockers, Decisions, Status), members from the workstream **mail groups**, tag list |
| **Power Automate** | Weekly **status card** per channel (RAG, narrative, open items → written back to Azure DevOps); **promotion** of new items; **cross-workstream notifications** via Persona tags; optional **member sync** with tags and access request mail |
| **Status reporting** | **Weekly report** in GitHub Copilot Chat ("create the weekly report"): overview, one page per workstream and a draft **agenda of the governance meeting** in the wiki, with strict validation |
| **Availability** (optional) | **Availability report** in GitHub Copilot Chat ("create the availability report"): weekly table of the full-day absences of the governance meeting invitees (classic Outlook) with public holidays, published to the wiki |
| **Anaqua sync** (optional) | **Anaqua import** in GitHub Copilot Chat ("Anaqua Import"): the daily export of the Anaqua project tracker (OneDrive sync) becomes work items of the type `Anaqua Item` on the Stories boards |
| **Meeting structure** | Governance model (2 variants), delegation matrix, escalation logic and SLA, agenda templates – rendered for the project |
| **Documents** | User guide for workstream members, meeting structure, deep links, Persona/tag list – rendered and published to the wiki |

## Before you start: order a custom process

**Do this first – before you copy the package or start the master prompt.** The ordered process usually has the longest lead time of the whole setup, and phase 3 cannot run without it.

The setup adds work item types, states, fields, rules, form layouts and backlog levels. In Azure DevOps these belong to the **process**, not to the project, and they can only be changed in an **inherited (custom) process**. The setup therefore needs:

- an **inherited process based on Agile** (name = `ProcessName` of the configuration, default `<ProjectShortName> Agile`),
- that is **used only by this project** – every change to a shared process affects all projects that use it (`provision_devops.py` stops in that case),
- and that the project is **switched** to.

Decide the project short name (`ProjectShortName`, prefix of all custom fields) and the process name before you order, because both go into the request. Use the naming convention of your organization for processes, for example `AGILE – <project>`, and enter the same name as `ProcessName` in `Configuration.md`. In most organizations processes are managed centrally (organization administrators, a DevOps/DevSecOps team or a self-service portal), so **order** the process by mail. Only if you are a Project Collection Administrator yourself, you can skip the order: `provision_devops.py --apply --process` then creates the process and tells you where to switch the project.

**Mail template:** [templates/Order-Custom-Process.template.md](./templates/Order-Custom-Process.template.md) – based on a request that was sent and fulfilled for an earlier project. It asks to create the inherited process, assign the project to it and, optionally, for edit rights on the process, the custom fields with the project prefix and the Personas extension. Replace the `{{...}}` placeholders with the values of `Configuration.md` (or let `render_docs.py` do it: `generated/docs/Order-Custom-Process.md`) and the `<...>` placeholders with recipient, guideline link and your name.

Notes:

- If the project already uses an inherited process that is shared with other projects, ask for a **copy** for this project (or a new inherited process) instead of changing the shared one.
- If edit rights on the process cannot be granted, the person who owns the process runs phase 3 (`provision_devops.py`) – the dry run shows them exactly what will be changed.
- While you wait, you can already fill in [Configuration.md](./Configuration.md) and do phases 1 and 2. Other items with lead time are best requested at the same time: a Power Platform environment whose DLP policy allows the connectors, the Power Automate premium license, and – if team creation is restricted – the Teams team (see [Requirements](#requirements)).
- When the process is in place, check it: `python "./Setup Project/scripts/devops/provision_devops.py"` – the first lines must show the inherited process and "used by 1 project(s)". The master prompt does this check at the very beginning and stops if the process is missing.

## Quick start

1. Make sure the custom process is in place ([Before you start](#before-you-start-order-a-custom-process)).
2. Copy the folder `Setup Project` into the root of the project's repository and open it in VS Code with GitHub Copilot.
3. Fill in [Configuration.md](./Configuration.md) (example: [examples/Configuration.example.md](./examples/Configuration.example.md)).
4. Start a chat in **agent mode** and paste the prompt of [MASTER-PROMPT.md](./MASTER-PROMPT.md). The agent runs the ten phases, shows a dry run before every change and asks for your confirmation.

Without the agent, run the same commands yourself (from the workspace root):

```powershell
pwsh -NoProfile -File "./Setup Project/scripts/Export-Configuration.ps1"          # validate the configuration
az login --tenant <DevOpsTenantId>                                                 # (+ M365 tenant if different)
python "./Setup Project/scripts/devops/provision_devops.py"                        # dry run; then --apply
python "./Setup Project/scripts/teams/provision_teams.py"                          # dry run; then --apply
python "./Setup Project/scripts/powerautomate/build_flows.py"
python "./Setup Project/scripts/powerautomate/deploy_flows.py"                     # dry run; then --apply [--enable]
python "./Setup Project/scripts/docs/render_docs.py"                               # --publish to publish to the wiki
pwsh -NoProfile -File "./Setup Project/weekly-report/Install.ps1"
pwsh -NoProfile -File "./Setup Project/availability/Install.ps1"                  # optional (AvailabilityEnabled = Yes)
pwsh -NoProfile -File "./Setup Project/anaqua-sync/Install.ps1"                   # optional (AnaquaSyncEnabled = Yes)
```

## Requirements

| What | Details |
|---|---|
| Tools | VS Code + GitHub Copilot Chat (agent mode), PowerShell 7, Azure CLI, Python 3.10+ (provisioning only). Installation without admin rights: [prompts/01-Prerequisites.md](./prompts/01-Prerequisites.md) |
| Azure DevOps | An existing project that uses its **own inherited Agile process** (see [above](#before-you-start-order-a-custom-process)); edit rights on that process and permission to create fields (or Project Collection Administrator), Project Administrator rights on the project |
| Microsoft 365 | Rights to create the team or ownership of the existing team |
| Power Platform | An environment whose DLP policy allows Teams, Azure DevOps, Office 365 Groups (+ Outlook) together; Power Automate premium license for the flow owner (Azure DevOps connector) |
| Data protection | The weekly report sends work item data to the AI model behind GitHub Copilot – check that this is allowed for the project. The availability report and the Anaqua import do not send data to an AI model (only counts, names and IDs of the script output are visible to the chat agent) |
| Optional modules | Availability report: the **classic Outlook** (COM) with the organizer's mailbox. Anaqua sync: the SharePoint library with the daily export **synced with OneDrive**, and edit rights on the process to create the work item type (phase 3, stage `--anaqua`) |

No secrets are stored: every script gets its token from `az account get-access-token` with your own login.

## Manual steps that remain

| Step | Why manual |
|---|---|
| Order the custom (inherited) process, the switch of the project and edit rights on it – **before the start** (unless you are an organization administrator) | Processes are usually managed centrally; switching the process has no supported API |
| Create one Persona per workstream (Personas extension) | The extension has no public API |
| Create the Teams tags once | The Azure CLI login has no Graph permission for tags |
| Check DLP policy, license and connections; switch the flows on after a demo run | Organizational decision |
| Meeting series (governance meeting, steering committee, domain syncs) | Calendars of the participants |

## Folder structure

```
Setup Project/
├─ README.md                    this file
├─ MASTER-PROMPT.md             master prompt for the Copilot agent
├─ Configuration.md             all project parameters
├─ prompts/                     one prompt per phase (01-10)
├─ scripts/
│  ├─ ProjectConfig.ps1         parser + validation of Configuration.md
│  ├─ Export-Configuration.ps1  validation → generated/project.config.json
│  ├─ common/                   Python helpers (config, tokens, REST)
│  ├─ devops/                   provision_devops.py
│  ├─ teams/                    provision_teams.py
│  ├─ powerautomate/            build_flows.py, deploy_flows.py, card template
│  └─ docs/                     render_docs.py
├─ templates/                   user guide, meeting structure and order mail for the custom process
├─ weekly-report/               weekly report (scripts, prompts, skill template, README)
├─ availability/                optional: availability report (scripts, skill template, README)
├─ anaqua-sync/                 optional: Anaqua project tracker import (script, skill template, README)
├─ docs/                        architecture, design decisions, pitfalls, flow details
├─ examples/                    filled-in example configuration
└─ generated/                   output of the scripts (created on first run, not in Git)
```

## Changing the setup later

All scripts are idempotent. Change [Configuration.md](./Configuration.md) and run the affected phase again; the dry runs show the delta.

- **New workstream:** add a row, then run phases 3 (DevOps), 4 (Teams), 5 (flows: rebuild and deploy), 6 (documents) and 7 (`Install.ps1`). Create its Persona and Teams tag by hand. If the Anaqua sync maps a stream to it, add the row to the stream table (section 10) too.
- **Other times or names:** change the values, rebuild/deploy the flows, render the documents again, run `weekly-report/Install.ps1` (and, if enabled, `availability/Install.ps1` and `anaqua-sync/Install.ps1`) again.
- **Renaming a workstream** is not automated (area, team, channel, Persona and tag are linked by the name).
- **Removing** anything (workstreams, flows, fields) is never done by the scripts – do it by hand.

More background: [docs/Architecture.md](./docs/Architecture.md) and [docs/Power-Automate-Flows.md](./docs/Power-Automate-Flows.md).
