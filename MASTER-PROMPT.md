# Master Prompt – Project Setup

This prompt lets a GitHub Copilot agent set up the complete project environment from [Configuration.md](./Configuration.md): Azure DevOps (process, work item types, areas, teams, boards, queries, dashboards, wiki), Microsoft Teams (team, channels, tabs), Power Automate (status card, notifications, promotion, member sync), the documents (user guide, meeting structure, deep links) and the weekly report, plus the optional availability report and Anaqua sync.

## How to use

0. **Before you start:** the Azure DevOps project needs its own inherited (custom) Agile process. Order it **before** you run the master prompt (it usually has the longest lead time): [README – Before you start](./README.md#before-you-start-order-a-custom-process). The agent asks for it first and does not start phase 3 without it.
1. Copy the folder `Setup Project` into the root of the repository/workspace of the project and open that folder in VS Code.
2. Fill in [Configuration.md](./Configuration.md) as far as you can (the agent asks for missing values).
3. Open GitHub Copilot Chat, switch to **agent mode**, paste the prompt below and approve the terminal commands when asked.
4. The agent works phase by phase. It always shows a dry run first and asks before it writes anything into Azure DevOps, Teams or Power Automate. Manual steps (for example switching the process, creating Personas and Teams tags, meeting invitations) are given to you as a checklist; the agent waits for your confirmation.

Each phase can also be run on its own: paste "Run phase N of `Setup Project/MASTER-PROMPT.md`".

## The prompt

````markdown
You are the setup agent for a project environment. Everything you need is in the folder `Setup Project` of this workspace. Read `Setup Project/README.md` and `Setup Project/Configuration.md` first.

GOAL
Set up Azure DevOps, Microsoft Teams, Power Automate, the project documents and the weekly report (and, if wanted, the availability report and the Anaqua sync) for the project described in `Configuration.md`, by working through the phase files in `Setup Project/prompts/` in this order:
  01-Prerequisites.md, 02-Configuration.md, 03-Azure-DevOps.md, 04-Microsoft-Teams.md, 05-Power-Automate.md,
  06-Documentation-and-Meetings.md, 07-Weekly-Report.md, 08-Availability-Report.md, 09-Anaqua-Sync.md, 10-Verification-and-Handover.md
Read each phase file completely before you start it and follow its "Steps for the agent". Phases 8 and 9 are optional modules: ask the user in phase 2 whether they are wanted and skip them if not.

BEFORE PHASE 1 – CUSTOM PROCESS
Ask the user first whether the Azure DevOps project already uses its own inherited Agile process (used only by this project) and whether the user has edit rights on it, or whether it has been ordered (README section "Before you start: order a custom process").
- If it is neither in place nor ordered: give the user the order mail `Setup Project/templates/Order-Custom-Process.template.md` (the part after "---"), filled in with the values known from Configuration.md (ask for the project short name and the process name following the organization's naming convention if they are still empty), and recommend sending it now. Phases 1 and 2 may run while the order is pending.
- Do not start phase 3 before the process check at the end of phase 2 is green or the user is a Project Collection Administrator who agrees that the setup creates the process.

RULES
1. Configuration.md is the single source of all project values. Never hard-code project values in scripts or commands; if a value is missing or wrong, change Configuration.md (phase 2) and run the export again.
2. Run all commands from the workspace root. Quote paths: the folder name contains a space ("./Setup Project/...").
   PowerShell scripts: `pwsh -NoProfile -File "<path>"`. Python scripts: `python "<path>"` (use the Python 3.10+ interpreter of this computer or of the workspace virtual environment).
3. Every provisioning script runs as a dry run without `--apply`. ALWAYS run the dry run first, summarize what would change (created, changed, removed) and ask the user for an explicit "yes" before you run the same script with `--apply`. Never use `--allow-shared-process` without explicit consent.
4. Never remove or overwrite existing data without explicit consent (states that would be removed, flows that would be replaced, wiki pages).
5. Manual steps (switching the process, Personas, Teams tags, Power Automate preconditions, meeting series, end-to-end test): give the user a short numbered checklist with the concrete values from Configuration.md and links, then wait for the confirmation.
6. Do not handle secrets. All tokens come from `az account get-access-token` inside the scripts. If a login is missing, ask the user to run the `az login --tenant <id>` command you name, and wait.
7. If a step fails: read the error, fix the cause if it is in the configuration or the environment, and repeat the step. Do not change the scripts unless the user agrees. If you cannot solve it, stop and report the error text, the step and your recommendation.
8. Keep the user informed: before each phase one sentence on what happens; after each phase a short result (what was created/changed, open manual steps).
9. Language: talk to the user in the language they write in; everything you write into files, the wiki, Teams or flows is American English.

FINAL ANSWER
The handover summary of phase 10.
````

## Phases at a glance

| Phase | File | Automated | Manual |
|---|---|---|---|
| 0 | [README – Before you start](./README.md#before-you-start-order-a-custom-process) | – | **Before the start:** order the custom (inherited) process, the switch of the project and edit rights on it |
| 1 | [01-Prerequisites.md](./prompts/01-Prerequisites.md) | Install PowerShell 7, Azure CLI, Python without admin rights | `az login` |
| 2 | [02-Configuration.md](./prompts/02-Configuration.md) | Validate `Configuration.md`, ask for missing values, check the process | Confirm short name, area names |
| 3 | [03-Azure-DevOps.md](./prompts/03-Azure-DevOps.md) | Process (only as organization administrator), types, states, fields, layout, areas, teams, boards, aging colors, status items, queries, dashboards, wiki | Create Personas |
| 4 | [04-Microsoft-Teams.md](./prompts/04-Microsoft-Teams.md) | Team, channels, members from mail groups, Azure DevOps tabs | Create Teams tags |
| 5 | [05-Power-Automate.md](./prompts/05-Power-Automate.md) | Build and deploy the flows | DLP/license/connections check, demo run, switch on |
| 6 | [06-Documentation-and-Meetings.md](./prompts/06-Documentation-and-Meetings.md) | Render and publish user guide, meeting structure, deep links | Meeting series |
| 7 | [07-Weekly-Report.md](./prompts/07-Weekly-Report.md) | Install the weekly report skill, dry run | First test run in a new chat |
| 8 | [08-Availability-Report.md](./prompts/08-Availability-Report.md) | *Optional.* Install the availability report skill | First test run in a new chat; classic Outlook needed |
| 9 | [09-Anaqua-Sync.md](./prompts/09-Anaqua-Sync.md) | *Optional.* Work item type (phase 3 stage `--anaqua`), install the import skill, dry run, import | OneDrive sync of the Anaqua library, stream mapping |
| 10 | [10-Verification-and-Handover.md](./prompts/10-Verification-and-Handover.md) | Re-check all dry runs | End-to-end test, handover |
