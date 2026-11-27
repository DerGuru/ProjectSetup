# Weekly Report

Creates the weekly status report of the project from Azure DevOps and publishes it to the project wiki. All project values (organization, project, wiki, field names, states, period, meeting data) come from [Configuration.md](../Configuration.md).

| Wiki page | Content |
|---|---|
| `<WikiRoot>` (default `/Project-State`) | Overview of all workstreams with the overall RAG |
| `<WikiRoot>/<Workstream>` | One page per workstream |
| `<WikiRoot>/<AgendaPageName>` (default `Governance Meeting`) | Draft agenda of the weekly governance meeting (overwritten every week) |

You start it in GitHub Copilot Chat (agent mode) with one of the `TriggerPhrases` of the configuration, by default **`create the weekly report`**. Add "as a test" to publish to `<WikiTestRoot>` instead.

All published pages use American English. The text of the "Workstream Status" items is the most important input: it is reproduced with its facts, dates, names and questions, and every question, request for help or open dependency becomes a topic in section 3 of the agenda.

## How it works

| Step | Script | What it does | AI |
|---|---|---|---|
| 1 | `1-Collect.ps1` | Reads the work items (query `QueryId`, otherwise `Shared Queries/<ProjectShortName>/Everything`, otherwise all items), loads fields, comments and updates, classifies open/closed, new, updated, closed, stale and writes one JSON package per workstream plus one for the overview into a new run folder | no |
| 2 | `2-Prepare.ps1` | One prompt file per workstream (prompt from `WeeklyReportPrompts.md` + input + output path) | no |
| - | Copilot Chat agent | Writes one report per workstream | yes |
| 3 | `3-Overview.ps1` | Checks the workstream reports, takes their short summaries and writes the prompt files for the overview and the agenda | no |
| - | Copilot Chat agent | Writes the overview and the agenda | yes |
| 4 | `4-Publish.ps1` | Checks all reports (headings, order, only known work item IDs, row counts equal the data) and publishes them; nothing is published if a check fails | no |

Rules (all from `Configuration.md`):

- **Open / closed**: column "Open" of the state model (section 8), not the state category. Example: a Blocker in "Workaround" is still open. Other types: closed = Closed, Removed, Done, Resolved, Completed.
- **New**: created within `PeriodDays`. **Updated**: changed within `PeriodDays` with a substantive change (state, assignee, title, description, tags, due date, RAG or a new comment). **Closed**: not open and state changed within `PeriodDays`.
- **Stale**: open, not in state New, not a Risk/Decision/Blocker, unchanged for more than `StaleDays`.
- **Workstream** = first level of the area path. Items without a workstream area appear only in the overview.
- **Overall RAG** = worst RAG of all workstreams, calculated by the script, not by the AI.

## Installation

Prerequisites: PowerShell 7, Azure CLI, read access to the work items and Contribute on the project wiki (see [prompts/01-Prerequisites.md](../prompts/01-Prerequisites.md)). Python is not needed for the weekly report.

```powershell
az login --tenant <DevOpsTenantId>
pwsh -NoProfile -File "./Setup Project/weekly-report/Install.ps1"
```

The installer checks the prerequisites and the configuration, renders the agent skill from `skill/weekly-report/SKILL.template.md` into `.github/skills/weekly-report/SKILL.md`, writes the section "Weekly Report" into `.github/copilot-instructions.md` and adds the `runs/` and `generated/` folders to `.gitignore`. Lines marked `[todo]` need an action. Run it again after every change of `Configuration.md`. Remove it with `-Uninstall`.

## Usage

| Input in the chat (agent mode) | Result |
|---|---|
| `create the weekly report as a test` | Pages are written to `<WikiTestRoot>` (use this for the first runs) |
| `create the weekly report` | Pages are written to `<WikiRoot>` |
| `/weekly-report` | Same, explicit skill call |

The agent runs without questions and answers with a table (per page: open risks, decisions, blockers, stale items, closed items, validation) and the link to the overview page.

### Running the steps by hand

```powershell
$wr = "./Setup Project/weekly-report"
pwsh -NoProfile -File "$wr/1-Collect.ps1"                 # new run folder runs/<date>
pwsh -NoProfile -File "$wr/2-Prepare.ps1"                 # prompt files; -Workstream "<area name>" for one
# ... create the reports into runs/<date>/output/<Workstream>.md (chat agent or any AI tool)
pwsh -NoProfile -File "$wr/3-Overview.ps1"
# ... create runs/<date>/output/Project-State.md and runs/<date>/output/Governance-Meeting.md
pwsh -NoProfile -File "$wr/4-Publish.ps1" -Test           # check and publish to WikiTestRoot
pwsh -NoProfile -File "$wr/4-Publish.ps1"                 # check and publish to WikiRoot
pwsh -NoProfile -File "$wr/4-Publish.ps1" -ValidateOnly   # only check
```

Without the chat agent:

```powershell
pwsh -NoProfile -File "$wr/Invoke-WeeklyReport.ps1" -Engine Template                   # dry run without AI, nothing published
pwsh -NoProfile -File "$wr/Invoke-WeeklyReport.ps1" -Engine CopilotCli -Publish -Test  # GitHub Copilot CLI as AI
```

## Files

| File | Purpose |
|---|---|
| `Install.ps1` | Checks the prerequisites, installs the skill and the instructions hint |
| `1-Collect.ps1` ... `4-Publish.ps1` | The four steps |
| `Invoke-WeeklyReport.ps1`, `Engines.ps1` | All steps in one go with the engine `Template` (no AI) or `CopilotCli` |
| `WeeklyReport.Common.ps1` | Shared functions (configuration, run folder, login, prompts, validation, wiki) |
| `WeeklyReportPrompts.md` | The prompts and the JSON format; `{{...}}` placeholders are filled from `Configuration.md` |
| `skill/weekly-report/SKILL.template.md` | Procedure of the chat agent (template; `Install.ps1` renders it) |
| `runs/<date>/` | Result of a run: `input/` (JSON), `prompts/`, `output/` (Markdown), `summary.json` (not in Git) |

## Changing things

- **Wording or structure of the reports**: edit `WeeklyReportPrompts.md` (keep the section headings and the four-backtick code blocks). If you change report headings, also change the heading lists in `WeeklyReport.Common.ps1` and the `Template` engine in `Engines.ps1`.
- **Rules, period, wiki pages, trigger phrases, meeting data**: `Configuration.md`, then run `Install.ps1` again.

## Troubleshooting

| Problem | Cause / action |
|---|---|
| "No Azure DevOps token" | `az login --tenant <DevOpsTenantId>` |
| "Configuration.md has problems" | Run `scripts/Export-Configuration.ps1` and fix the listed entries |
| The chat does not react to the sentence | Use `/weekly-report`; check `Chat: Open Customizations` > Skills; run `Install.ps1` again; start a new chat in agent mode |
| "No open 'Workstream Status' work items found" | Run `provision_devops.py --apply --wsitems` |
| "Nothing published: ... have problems" | The agent repairs twice. Otherwise read `runs/<date>/summary.json`, fix the report in `output/` and run `4-Publish.ps1` again |
| Wiki write fails with 401/403 | The account needs Contribute on the project wiki |

## Data handling

The work item data (titles, descriptions, comments, names) is processed by the AI model behind GitHub Copilot Chat. Make sure this is covered by your data protection rules before you use the tool on project data. The data is only stored in `runs/` on the local computer (not in Git) and in the wiki pages.
