# Availability Report

Shows the absences of the invitees of a recurring meeting series (for example the governance meeting) as a calendar table in the project wiki. All project values (account, meeting series, wiki page, period, holiday region of each person, trigger phrases) come from section 9 of [Configuration.md](../Configuration.md).

| Wiki page | Content |
|---|---|
| `<AvailabilityWikiPage>` (default `/Availability`) | Weekly table with the **full-day absences** of the next `AvailabilityMonths` months (one row per person, one column per calendar week, one character per workday, plus a row with the number of absent people at the Monday meeting) and a table with the public holidays |
| `<AvailabilityWikiPage>-Test` | Same page for test runs |

You start it in GitHub Copilot Chat (agent mode) with one of the `AvailabilityTriggerPhrases` of the configuration, by default **`create the availability report`**. Add "as a test" to publish to the test page.

Absence means: the calendar of the invitee shows the time as *Away* (out of office, also an all-day event marked as *Away*). The data comes from the **classic Outlook** (COM interface) because Microsoft Graph is not available. Nothing is changed in the mailbox and no mail content is read: only the series, its invitees and their free/busy status.

All published text uses American English. The Power Automate flow of the original project that produces the same page without a local computer is not part of this kit.

## How it works

Two scripts, no AI part (the page is built completely from the data). Step 2 finds the result of step 1 by itself (the latest folder in `runs/`).

| Step | Script | What it does |
|---|---|---|
| 1 | `1-Collect.ps1` | Starts the classic Outlook in the background if needed, reads the series, its invitees and their free/busy status (30-minute resolution) and writes `runs/<date>/input/availability.json` |
| 2 | `2-Publish.ps1` | Builds `output/Availability.md` from the data, validates it (headings, per person the number of ■ in the weekly table equals the absent workdays in the data, meeting and holiday table rows equal the data, data not older than 24 hours) and publishes it to the wiki; nothing is published if a check fails |

Rules for the weekly table:

- A day is a **full-day absence** with at least 8 hours *Away* between 06:00 and 24:00 (local time of the computer). Colleagues in other time zones with a working-day *Away* block (for example 14:00-23:00 CET) are therefore full days as well.
- Partial days are not in the weekly table. The numbers in the row "Meeting" count everybody who is *Away* at least partly during the meeting time, partial days included, and the public holidays of the home region.
- **Weekends (Saturday, Sunday) are absent** for everybody and are therefore not shown (the table has five characters per week, Monday to Friday: ■ absent, □ present, · outside the period). The first character is the Monday of the meeting; the row "Meeting" shows the number of absent people at the Monday meeting.
- **Public holidays count as full-day absences** of the people of the matching region (home region of each person), in the weekly table and in the numbers of the row "Meeting". The holidays themselves are listed in the table "Public holidays" (sorted by date, column "Applies to" with the regions). Only regions with at least one person are listed.
  - `DE-RP`: Rheinland-Pfalz (nationwide holidays plus Corpus Christi and All Saints Day).
  - `DE-BB`: Brandenburg (nationwide holidays plus Reformation Day; Easter Sunday and Whit Sunday are Sundays).
  - `US-NJ`: holidays of the State of New Jersey agencies ([nj.gov](https://www.nj.gov/nj/about/facts/holidays.shtml)), on the observed weekday.
  - `NONE`: no public holidays.

  The region of a person is set in the table "Person" of section 9 (matched by the display name in Outlook, not case-sensitive); everybody else gets `AvailabilityDefaultRegion`.
- The organizer (owner of the Outlook account, not in the invitee list) is included with the own calendar; `-ExcludeOrganizer` of `1-Collect.ps1` leaves them out.
- Invitees whose calendar is not readable are listed under the weekly table.

## Requirements

| Requirement | Check |
|---|---|
| VS Code with GitHub Copilot Chat (agent mode, agent skills available) | `Chat: Open Customizations` shows the skill after the installation |
| PowerShell 7 (`pwsh`) | `pwsh -v` |
| **Classic Outlook** with the mailbox of the organizer (`AvailabilityAccount`) in the profile; the new Outlook has no COM interface | `Test-Path 'Registry::HKEY_CLASSES_ROOT\Outlook.Application'` |
| Azure CLI (`az`), logged in for the Azure DevOps tenant | `az login --tenant <DevOpsTenantId>` |
| Access to the Azure DevOps project | Contribute on the project wiki |

PowerShell 7 and the Azure CLI can be installed without administrator rights: see [prompts/01-Prerequisites.md](../prompts/01-Prerequisites.md).

The free/busy status of other people is only readable if their calendar free/busy information is available to the organizer (normally the case inside a company). Otherwise the invitee is listed as "No free/busy data".

## Installation

Set `AvailabilityEnabled` to `Yes` in section 9 of `Configuration.md` and fill in `AvailabilityAccount` (and, if needed, the other values and the table "Person"). Then:

```powershell
az login --tenant <DevOpsTenantId>
pwsh -NoProfile -File "./Setup Project/availability/Install.ps1"
```

The installer checks the prerequisites and the configuration, renders the agent skill from `skill/availability-report/SKILL.template.md` into `.github/skills/availability-report/SKILL.md`, writes the section "Availability Report" into `.github/copilot-instructions.md` and adds the `runs/` and `generated/` folders to `.gitignore` (run data must not be committed). Lines marked `[todo]` need an action. Run it again after every change of `Configuration.md`; it is safe to run it repeatedly. If `AvailabilityEnabled` is `No`, it installs nothing. Remove it with `-Uninstall`.

Then start a new chat in VS Code (agent mode). The skill should be listed under `Chat: Open Customizations` > Skills and as `/availability-report`.

## Usage

| Input in the chat (agent mode) | Result |
|---|---|
| `create the availability report as a test` | Page is written to `<AvailabilityWikiPage>-Test` (use this for the first run) |
| `create the availability report` | Page is written to `<AvailabilityWikiPage>` (created or updated) |
| `/availability-report` | Same as above, explicit skill call |

The agent runs without questions and answers at the end with a table (meetings with the number and names of the absent invitees) and the link to the page. A run takes about a minute. VS Code asks once for approval of terminal commands.

### Running the steps by hand

```powershell
$av = "./Setup Project/availability"
pwsh -NoProfile -File "$av/1-Collect.ps1"                       # period from today
pwsh -NoProfile -File "$av/1-Collect.ps1" -Months 2 -From 2027-01-01
pwsh -NoProfile -File "$av/2-Publish.ps1" -ValidateOnly         # build and check only
pwsh -NoProfile -File "$av/2-Publish.ps1" -Test                 # publish to <AvailabilityWikiPage>-Test
pwsh -NoProfile -File "$av/2-Publish.ps1"                       # publish to <AvailabilityWikiPage>
```

`-RunDir <folder>` selects another run folder. If `AvailabilityEnabled` is `No`, the scripts stop with a message.

## Files

| File | Purpose |
|---|---|
| `Install.ps1` | Checks the prerequisites, installs the skill and the instructions hint |
| `1-Collect.ps1` | Step 1: reads Outlook, writes `input/availability.json` |
| `2-Publish.ps1` | Step 2: builds the page, validates it, publishes it to the wiki |
| `Availability.Common.ps1` | Shared functions (configuration, run folder, login, public holidays, page generation and validation, wiki) |
| `skill/availability-report/SKILL.template.md` | Procedure of the chat agent (template; `Install.ps1` renders it) |
| `runs/<date>/` | Result of a run: `input/` (JSON), `output/` (Markdown), `summary.json` (not in Git) |

## Changing things

- **Account, meeting series, wiki page, period, holiday region of each person, default region, trigger phrases:** section 9 of `Configuration.md`, then run `Install.ps1` again. For a single run you can use `-Months`, `-From`, `-Series` and `-Account` of `1-Collect.ps1`.
- **Definition of a full day:** `$script:FullDayMinutes` in `Availability.Common.ps1` (default 480 minutes).
- **Wording or layout of the page:** `New-AvailabilityMarkdown` in `Availability.Common.ps1`. If you change headings or the table, adjust `$script:PageHeadings` and `Test-AvailabilityPage`, otherwise the check fails.
- **Further holiday regions:** add the rules to `Get-PublicHolidays` and the name to `$script:RegionNames` in `Availability.Common.ps1`, and allow the region in `ProjectConfig.ps1` (`$availRegions`).

## Troubleshooting

| Problem | Cause / action |
|---|---|
| "AvailabilityEnabled is No ..." | Set `AvailabilityEnabled` to `Yes` in section 9 of `Configuration.md` and run `Install.ps1` |
| "Configuration.md has problems" | Run `scripts/Export-Configuration.ps1` and fix the listed entries |
| "No Azure DevOps token" | `az login --tenant <DevOpsTenantId>` |
| Error on `New-Object -ComObject Outlook.Application` | The classic Outlook is not installed (the new Outlook has no COM interface), or it runs with other privileges than the shell |
| "Account ... not found in the Outlook profile" | The mailbox is missing in the profile of the classic Outlook; start Outlook once and add the account, or correct `AvailabilityAccount` |
| "No recurring meeting series ... found" / "Series is ambiguous" | Check `AvailabilitySeries` (start of the subject); use a longer text if several series match |
| "Data is ... hours old" | Run `1-Collect.ps1` again |
| Invitee under "No free/busy data" | Free/busy information of this person is not available to the organizer |
| The chat does not react to the sentence | Use `/availability-report`; check `Chat: Open Customizations` > Skills; run `Install.ps1` again; start a new chat in agent mode |
| Wiki write fails with 401/403 | The account needs Contribute on the project wiki |
| Values of single days are wrong | Outlook returns only 29 days per free/busy call and the last day of every returned string is incomplete (only zeros). `1-Collect.ps1` reads the period in overlapping chunks and drops that last day. Keep this when you change the reading |
| A holiday or vacation day is missing | Outlook only knows what the person entered as *Away*. Public holidays are added by the report for the home region of each person (`DE-RP`, `DE-BB`, `US-NJ`); other regions or company-specific days are not covered. A person is assigned to a region by the display name in Outlook; check the spelling in the table "Person" |

## Data handling

Names of the invitees and their *Away* times are stored in `runs/` on the local computer (not in Git) and in the wiki page. No data is sent to an AI model by the scripts; the chat agent only sees the script output (counts and names in the final table).
