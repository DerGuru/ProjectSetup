# Phase 7 – Weekly report

Goal: the weekly report runs from GitHub Copilot Chat with one sentence and publishes the overview, one page per workstream and the governance meeting agenda to the wiki.

Details: [weekly-report/README.md](../weekly-report/README.md).

## Steps for the agent

1. Install: `pwsh -NoProfile -File "./Setup Project/weekly-report/Install.ps1"`. It checks the prerequisites, renders the skill into `.github/skills/weekly-report/SKILL.md`, writes the section "Weekly Report" into `.github/copilot-instructions.md` and extends `.gitignore`. Resolve every `[todo]` line and run it again until there is none.
2. Dry run without AI and without publishing: `pwsh -NoProfile -File "./Setup Project/weekly-report/Invoke-WeeklyReport.ps1" -Engine Template`. All pages must be "ok". This proves data access, classification and validation.
3. Tell the user to start a **new** chat in agent mode (the skill is loaded at chat start) and write the first trigger phrase plus "as a test", e.g. `create the weekly report as a test`. The pages go to `WikiTestRoot`.
4. After the user has reviewed the test pages: delete them in the wiki if not needed, and run the real report with the trigger phrase alone.
5. Agree on the timing with the user: the report should be created after `StatusDeadlineDay` `StatusDeadlineTime` and before the governance meeting, so that PM/PL can prepare the agenda.

## Notes

- The weekly report needs only PowerShell 7 and the Azure CLI – everybody who should be able to run it can, after `az login --tenant <DevOpsTenantId>` and with Contribute on the wiki.
- The work item data is processed by the AI model behind GitHub Copilot. Make sure this is covered by the data protection rules of the project.
