# Phase 8 – Availability report (optional)

Goal: the availability page (weekly table of the full-day absences of the invitees of the governance meeting series, plus public holidays) is created from GitHub Copilot Chat with one sentence and published to the wiki.

Details: [availability/README.md](../availability/README.md). Skip this phase if `AvailabilityEnabled` is `No` (section 9 of `Configuration.md`) and the user does not want the module.

## Steps for the agent

1. Ask the user whether the availability report is wanted. It needs the **classic Outlook** (COM interface, not the new Outlook) on the computer that runs it, because Microsoft Graph is not available. If yes: collect the values of section 9 of `Configuration.md` **in one structured question** – the email address of the organizer (Outlook account), the start of the subject of the recurring meeting series (default: the governance meeting name), the wiki page (default `/Availability`), the number of months, the default public-holiday region (`DE-RP`, `DE-BB`, `US-NJ` or `NONE`) and the people with another region – write them into `Configuration.md`, set `AvailabilityEnabled` to `Yes` and run `pwsh -NoProfile -File "./Setup Project/scripts/Export-Configuration.ps1"` until it is valid. If no: leave it `No` and finish the phase.
2. Install: `pwsh -NoProfile -File "./Setup Project/availability/Install.ps1"`. It checks the prerequisites (PowerShell 7, classic Outlook, Azure login, wiki access), renders the skill into `.github/skills/availability-report/SKILL.md`, writes the section "Availability Report" into `.github/copilot-instructions.md` and extends `.gitignore`. Resolve every `[todo]` line and run it again until there is none.
3. Tell the user to start a **new** chat in agent mode (the skill is loaded at chat start) and write the first trigger phrase plus "as a test", e.g. `create the availability report as a test`. The page goes to `<AvailabilityWikiPage>-Test`.
4. After the user has reviewed the test page: delete it in the wiki if not needed, and run the real report with the trigger phrase alone.

## Notes

- Only the series, its invitees and their free/busy status are read; nothing is changed in the mailbox and no mail content is read. Names and absence times are stored in `availability/runs/` (not in Git) and in the wiki page.
- Public holidays are calculated for the regions `DE-RP`, `DE-BB` and `US-NJ`. Other regions need an extension of `Get-PublicHolidays` in `availability/Availability.Common.ps1`.
- The report is a snapshot of the free/busy data of the moment; run it again after absences have changed (for example before the governance meeting).
