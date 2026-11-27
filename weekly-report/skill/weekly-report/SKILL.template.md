---
name: weekly-report
description: Creates the weekly status report of {{ProjectName}} and publishes it to the Azure DevOps project wiki (overview page {{WikiRoot}} plus one sub page per workstream and the governance meeting agenda). Use when the user says {{TriggerPhrasesQuoted}}, or asks to update the weekly status in the wiki.
---

# Weekly report ({{ProjectName}})

Run the whole weekly status report and publish it to the wiki `{{WikiName}}`: `{{WikiRoot}}` (overview), `{{WikiRoot}}/<Workstream>` (one page per workstream) and `{{WikiRoot}}/{{AgendaPageName}}` (agenda of the governance meeting, overwritten every week). The default is the real run. Use the test page only if the user asks for a test ("test", "test run", "Test", "Testlauf"): then add `-Test` to the last script (`4-Publish.ps1`); the pages go to `{{WikiTestRoot}}`.

Do not ask questions during the run. Work through all steps and report at the end. Answer in {{ChatLanguage}}.

## Rules

- You write the reports (the AI part). The scripts collect the data, validate the reports and write the wiki. Do not call Azure DevOps or the wiki yourself.
- Use only the input files named in the prompt files. No web search, no other sources, no changes to the JSON files.
- Create every workstream report on its own, without using anything from the other workstreams. If you can start sub-agents, use one per workstream; otherwise work through them one after the other.
- Write the report with the file tools into the OUTPUT FILE named in its prompt file (overwrite the whole file if it exists, UTF-8, no code fence). Do not paste reports into the chat.
- Run the scripts from the workspace root with PowerShell 7 (`pwsh -NoProfile -File "{{ScriptDir}}/<script>"`). The scripts 2-4 use the run folder of script 1 automatically; no parameters are needed.

## Steps

1. Check the Azure login: `az account get-access-token --tenant {{DevOpsTenantId}} --resource 499b84ac-1321-427f-aa17-267ca6975798 --query expiresOn -o tsv`. If this fails, stop and tell the user to run `az login --tenant {{DevOpsTenantId}}`.
2. Collect: `pwsh -NoProfile -File "{{ScriptDir}}/1-Collect.ps1"`. It reads Azure DevOps and writes the pre-filtered data into a new run folder.
3. Prepare: `pwsh -NoProfile -File "{{ScriptDir}}/2-Prepare.ps1"`. It prints one prompt file per workstream.
4. For each printed prompt file: read the prompt file completely, read the INPUT FILE named in it, create the report exactly as the prompt describes and write it to the OUTPUT FILE.
5. Overview: `pwsh -NoProfile -File "{{ScriptDir}}/3-Overview.ps1"`. It checks the workstream reports. If it lists problems, recreate the named reports from their prompt files with the problems in mind and run this step again. Repair at most twice. On success it prints the prompt files for the overview and the agenda.
6. Read the two prompt files it prints (`prompts\Project-State.prompt.md` and `prompts\Governance-Meeting.prompt.md` in the run folder) and the INPUT FILE named in each of them, create the overview report and the agenda of the governance meeting and write them to their OUTPUT FILES.
7. Publish: `pwsh -NoProfile -File "{{ScriptDir}}/4-Publish.ps1"` (add `-Test` for a test run). It validates all reports and writes the wiki pages. If it lists problems, recreate the affected reports (from their prompt files, with the problems in mind) and run this step again. Repair at most twice. If problems remain, nothing is published: report the problems instead.
8. Final answer in {{ChatLanguage}}: a short table with page, open risks, decisions, blockers, stale items, closed items and validation result (counts from the JSON files in the `input` folder of the run; for the agenda page only the validation result), then the link to the overview page printed by `4-Publish.ps1` and the note which pages were created or updated. Do not repeat the report content.

## Background

- Prompts for the reports: `{{ScriptDir}}/WeeklyReportPrompts.md` (the scripts read them and fill in the values of `Configuration.md`).
- Rules (open/closed states, stale, period): `{{ScriptDir}}/README.md` and section 8 of `Configuration.md`.
- Results of a run: `{{ScriptDir}}/runs/<date>/` (`input/`, `prompts/`, `output/`, `summary.json`).
