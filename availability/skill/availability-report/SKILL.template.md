---
name: availability-report
description: Creates the availability page of {{ProjectName}} (weekly table of the full-day absences of the invitees of the meeting series "{{AvailabilitySeries}}") from the classic Outlook and publishes it to the Azure DevOps project wiki (page {{AvailabilityWikiPage}}). Use when the user says {{TriggerPhrasesQuoted}}, or asks to update the absences/availability page in the wiki.
---

# Availability report ({{ProjectName}})

Read the free/busy status of the invitees of the meeting series "{{AvailabilitySeries}}" and of the organizer (owner of the Outlook account) from the classic Outlook and publish it to the wiki `{{WikiName}}`: `{{AvailabilityWikiPage}}` (weekly table with the full-day absences of the next {{AvailabilityMonths}} months, including the number of absent people at the Monday meeting, plus a table with the public holidays). The default is the real run. Use the test page only if the user asks for a test ("test", "test run", "Test", "Testlauf"): then add `-Test` to the last script (`2-Publish.ps1`); the page goes to `{{AvailabilityWikiTestPage}}`.

Do not ask questions during the run. Work through all steps and report at the end. Answer in {{ChatLanguage}}.

## Rules

- The scripts do everything (no AI part): they read Outlook, build and validate the page and write the wiki. Do not call Outlook, Microsoft Graph or the wiki yourself and do not edit the generated page.
- Nothing is changed in the mailbox and no mail content is read. Only the series, its invitees and their free/busy status are read.
- Run the scripts from the workspace root with PowerShell 7 (`pwsh -NoProfile -File "{{ScriptDir}}/<script>"`). Script 2 uses the run folder of script 1 automatically; no parameters are needed.

## Steps

1. Check the Azure login: `az account get-access-token --tenant {{DevOpsTenantId}} --resource 499b84ac-1321-427f-aa17-267ca6975798 --query expiresOn -o tsv`. If this fails, stop and tell the user to run `az login --tenant {{DevOpsTenantId}}`.
2. Collect: `pwsh -NoProfile -File "{{ScriptDir}}/1-Collect.ps1"`. It starts the classic Outlook in the background if needed and writes `input/availability.json` into a new run folder. If it fails because Outlook or the account is missing, stop and report the message.
3. Publish: `pwsh -NoProfile -File "{{ScriptDir}}/2-Publish.ps1"` (add `-Test` for a test run). It builds the page, validates it and writes the wiki page. If it lists problems, run step 2 and 3 once more; if problems remain, nothing is published: report the problems instead.
4. Final answer in {{ChatLanguage}}: a short table with the meetings (date, number of absent invitees, names), the invitees without a readable calendar (if any), the link to the page printed by `2-Publish.ps1` and the note whether the page was created or updated. Do not repeat the weekly table.

## Background

- Period: today + {{AvailabilityMonths}} months (`-Months`, `-From` of `1-Collect.ps1`). Series, account, page, period, regions of the people and trigger phrases: section 9 of `Configuration.md` (run `Install.ps1` again after a change).
- A day is a full-day absence with at least 8 hours "Away" between 06:00 and 24:00. Only full days are in the weekly table; the row "Meeting" counts everybody who is "Away" during the meeting time, including partial days.
- Saturdays and Sundays are absent for everybody and not shown in the weekly table (five characters per week, Monday to Friday).
- Public holidays (regions DE-RP, DE-BB, US-NJ; NONE = no holidays) are calculated by the script and count as full-day absences of the people of that region. The region of each person (and the default region) is defined in section 9 of `Configuration.md`. The holidays are listed in the table "Public holidays" (sorted by date, column "Applies to").
- Details and rules: `{{ScriptDir}}/README.md`.
- Results of a run: `{{ScriptDir}}/runs/<date>/` (`input/`, `output/`, `summary.json`).
