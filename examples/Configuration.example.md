# Project Configuration (example)

Filled-in example for a fictitious project. Copy the values you need into [../Configuration.md](../Configuration.md); do not use this file for a real project.

How to fill it in:

- Only edit the **Value** column of the parameter tables and the rows of the list tables. Do not rename headings, table headers or parameter names; the parser relies on them.
- Leave a value empty to use the default named in the description. Values in angle brackets (`<...>`) are placeholders and are rejected by the validation.
- Lists inside one cell are separated by semicolons (`;`), because names may contain commas.
- Days are English weekday names (`Monday` ... `Sunday`), times are `HH:mm` (24 h).
- Check your entries with `pwsh -NoProfile -File "./Setup Project/scripts/Export-Configuration.ps1"`. It lists every problem and writes `generated/project.config.json`, which the Python scripts use.

A completely filled-in example is in this file.

## 1. Project

| Parameter | Value | Description |
|---|---|---|
| ProjectName | Contoso ERP Migration | **Required.** Human-readable project name, used in reports, prompts, dashboards and documents. Example: `Contoso ERP Migration` |
| ProjectShortName | CERP | **Required.** 2-16 letters/digits, starting with a letter. Prefix for custom field reference names (`Custom.<ShortName>RAG`), the shared query folder, dashboards, board rules and flow names. Custom fields are organization-wide in Azure DevOps, so the prefix must be unique in the organization. Example: `CERP` |
| ProjectDescription | Migration of the Contoso ERP landscape to the cloud. | Optional. One sentence that describes the project (used in the user guide). |

## 2. Azure DevOps

| Parameter | Value | Description |
|---|---|---|
| ProjectUrl | https://dev.azure.com/contoso/ERPMigration | **Required.** URL of the existing Azure DevOps project, `https://dev.azure.com/<organization>/<project>`. Organization and project name are derived from it. |
| DevOpsTenantId | 11111111-2222-3333-4444-555555555555 | **Required.** Microsoft Entra tenant ID (GUID) of the Azure DevOps organization. Used for `az login --tenant` and for every token. Find it under Organization settings > Microsoft Entra. |
| ProcessName |  | Optional, default `<ProjectShortName> Agile`. Name of the inherited process (based on **Agile**) that the project uses or will use – follow the naming convention of your organization, for example `AGILE – <project>`, and use the same name in the order mail ([templates/Order-Custom-Process.template.md](../templates/Order-Custom-Process.template.md)). The setup only changes this process; it must not be shared with other projects. |
| RootTeamName |  | Optional, default `<project> Team` (the default team that Azure DevOps creates with the project). It gets the bundled boards and the overall dashboard. |
| WikiName |  | Optional, default `<project>.wiki` (the project wiki). |
| HideEpicsAndFeatures | Yes | `Yes` or `No`. Hides the Epic and Feature backlog levels on all team boards, so that only Stories, Risks, Blockers and Decisions are visible. |
| InstallPersonasExtension | Yes | `Yes` or `No`. Installs the free Marketplace extension "Personas" (cross-workstream tagging). Needs Project Collection Administrator rights; otherwise install it by hand. |

## 3. Workstreams

One row per workstream. A workstream gets an area path, an Azure DevOps team, a Teams channel, a living "Workstream Status" work item, queries and a dashboard.

- **Area name** (required): name of the area path and of the Azure DevOps team. Not allowed: `\ / $ ? * : " & > < # % | +` and leading/trailing spaces. Changing it later means renaming area, team and channel by hand.
- **Display name**: label on the status card and in documents (default: area name). May contain `&` and `,`.
- **Slug**: lowercase identifier for files and URLs (default: derived from the area name).
- **Lead**, **Lead email**: workstream lead (documents and agenda).
- **Mail group**: optional mail address of an Entra/M365 group whose members belong to the workstream. Used to add members to the Teams team and to tag them.
- **Channel name**: Teams channel (default: display name, invalid characters removed).
- **Domain**: only for governance variant 2 (see section 6), name of the domain cluster.

| Area name | Display name | Slug | Lead | Lead email | Mail group | Channel name | Domain |
|---|---|---|---|---|---|---|---|
| Finance | Finance & Controlling |  | Fiona Finance | fiona.finance@contoso.com | erp-finance@contoso.com |  | Core Processes |
| Procurement |  |  | Paul Purchase | paul.purchase@contoso.com | erp-procurement@contoso.com |  | Core Processes |
| Sales and Distribution | Sales & Distribution | sales | Sue Sales | sue.sales@contoso.com | erp-sales@contoso.com |  | Core Processes |
| Data Migration |  |  | Dana Data | dana.data@contoso.com | erp-data@contoso.com |  | Enabling |
| Change and Communication | Change & Communication |  | Chris Change | chris.change@contoso.com |  |  | Enabling |

## 4. Microsoft Teams

| Parameter | Value | Description |
|---|---|---|
| M365TenantId | 66666666-7777-8888-9999-000000000000 | Optional, default = `DevOpsTenantId`. Tenant of Microsoft Teams / Microsoft 365. Often different from the Azure DevOps tenant (for example when Azure DevOps is connected to a separate tenant). |
| TeamMode | Create | `Create` (the setup creates a new team) or `Existing` (use an existing team). |
| TeamName | ERP Migration | **Required.** Display name of the Teams team. With `Existing`, the team is looked up by this name unless `TeamGroupId` is set. |
| TeamGroupId |  | Optional. Object ID of the team's Microsoft 365 group. Avoids the lookup by name. |
| TeamDescription |  | Optional. Description for a new team. |
| TeamOwners | pat.lead@contoso.com; max.manager@contoso.com | Optional, only for `Create`: additional owners (emails, `;`-separated). The person who runs the setup becomes owner automatically. |
| TestChannelName | 00-TEST | Optional. Channel for tests and demos of the status card. Empty = no test channel. |
| CreateChannelTabs | Yes | `Yes` or `No`. Adds Azure DevOps tabs to every workstream channel: Workpackages (Stories board), Risks, Blockers, Decisions (boards of the workstream team) and Status (the workstream's status item). |
| AdditionalChannelTabs |  | Optional. Website tabs added to every workstream channel, `;`-separated, each as `Name -> URL`. Example: `Partner portal -> https://partner.example.com/project` |
| CreateWorkstreamTags | Yes | `Yes` or `No`. One Teams tag per workstream (name = area name) whose members are the members of the workstream's mail group. Tags have to be created once by hand (Graph does not allow it with the Azure CLI login); the group sync flow keeps their members up to date. |
| SyncMailGroupsToTeam | Yes | `Yes` or `No`. Builds the flow that adds new members of the workstream mail groups to the team every 10 minutes. |
| ExcludedUpnPatterns | #ext#; @partner.contoso.com | Optional. Users whose user principal name contains one of these texts (`;`-separated, case-insensitive) are not added to the team (guests, external accounts). Example: `#ext#; @external.contoso.com` |
| AccessRequestRecipients | service-desk@erp-vendor.example | Optional. Emails (`;`-separated). If set, the group sync flow sends a mail with the list of new team members to these addresses, for example to request access to a partner system. Empty = no mail. |
| AccessRequestResourceName | ERP vendor project portal | Optional. Name of the system the access is requested for (mail text). |
| AccessRequestResourceUrl | https://portal.erp-vendor.example/contoso | Optional. Link to that system (mail text). |

## 5. Status reporting and Power Automate

| Parameter | Value | Description |
|---|---|---|
| StatusCardDay | Thursday | Day on which the status card is posted into every workstream channel. |
| StatusCardTime | 17:00 | Time of the status card. |
| StatusDeadlineDay | Friday | Deadline for answering the card (documents). |
| StatusDeadlineTime | 18:00 | Deadline time (documents). |
| FlowTimeZone | W. Europe Standard Time | Windows time zone name for the flow schedule, for example `W. Europe Standard Time`, `Eastern Standard Time`, `UTC`. |
| TimeZoneLabel | CE(S)T | Short label of the time zone in documents and agendas. |
| StatusCardTimeoutDays | 3 | Days the card waits for an answer. Unanswered workstreams are listed in the General channel. |
| AgingAmberDays | 10 | A Risk/Blocker/Decision in an active state turns amber on the board after this many days without a state change. |
| AgingRedDays | 20 | ... and red after this many days. Must be greater than `AgingAmberDays`. |
| EscalationLevels | No; ProjectCore; SteerCo | Values of the "Escalated" field on Blockers and Decisions. The first value is the default. |
| NotifyOnCreateWorkItemTypes | User Story | Work item types for which the "new work item" cross-workstream notification fires (`;`-separated). Empty = all types. Risks, Blockers and Decisions are covered by the update notification, because the promotion flow updates them right after creation. |
| PowerPlatformEnvironment |  | Optional, default `Default-<M365TenantId>`. Power Platform environment (ID) in which the flows run. Its DLP policy must allow Microsoft Teams, Azure DevOps, Office 365 Groups and, for access request mails, Office 365 Outlook. |
| FlowNamePrefix |  | Optional, default `<ProjectShortName>`. Prefix of the flow names. |

## 6. Meeting structure and escalation

| Parameter | Value | Description |
|---|---|---|
| GovernanceVariant | 2 | `1` = the governance meeting includes all workstream leads directly (recommended up to about 12 workstreams). `2` = workstreams are clustered into domains with domain leads (see table below). |
| GovernanceMeetingName | Core Jour Fixe | Name of the weekly governance meeting of the core team. |
| GovernanceMeetingDay | Monday | Day of the governance meeting. |
| GovernanceMeetingTime | 13:30 | Start time. |
| GovernanceMeetingMinutes | 60 | Duration in minutes (the agenda timeboxes add up to this value). |
| SteeringCommitteeName | Steering Committee | Name of the steering committee. |
| SteeringCommitteeShortName | SteerCo | Short name used in agendas. |
| SteeringCommitteeCadence | monthly + ad hoc | Cadence of the steering committee. |
| ExecutiveBoardName | Contoso IT Leadership Team | Optional. Body above the steering committee (cross-project executive steering). Empty = the steering committee is the top level. |
| ProjectSponsor | Sam Sponsor | Optional. Name of the sponsor. |
| ProjectLead | Pat Lead | Optional. Name of the project lead (PL). |
| ProjectManager | Max Manager | Optional. Name of the project manager (PM). |
| DecisionOwner | PM/PL, Pat Lead | Optional, default `PM/PL`. Owner named in the agenda for decisions. |
| EscalationBusinessDays | 5 | A blocker that is not solved within this many working days is escalated to the next level. |

Domains (only for `GovernanceVariant` = `2`; leave the placeholder row for variant 1, it is ignored). **Workstreams** = area names, `;`-separated.

| Domain | Domain lead | Workstreams |
|---|---|---|
| Core Processes | Fiona Finance | Finance; Procurement; Sales and Distribution |
| Enabling | Dana Data | Data Migration; Change and Communication |

## 7. Weekly report

| Parameter | Value | Description |
|---|---|---|
| WikiRoot | /Project-State | Wiki page of the overview. Workstream pages and the governance agenda are sub pages. |
| WikiTestRoot | /Project-State-Test | Wiki page used for test runs. |
| AgendaPageName | Governance Meeting | Name of the sub page with the agenda of the governance meeting (overwritten every week). |
| HandbookRoot | /Project-Handbook | Wiki page under which the generated user guide, meeting structure and deep links are published. |
| PeriodDays | 7 | Reporting period in days ("new", "updated", "closed"). |
| StaleDays | 14 | An open work item without change for more than this many days is "stale". |
| QueryId |  | Optional. ID of a saved query that returns all work items of the report. Default: the query "Everything" created by the setup (`Shared Queries/<ProjectShortName>/Everything`); if that does not exist either, all work items of the project except removed ones. |
| ChatLanguage | English | Language of the agent's final answer in the chat. Reports and wiki pages are always in American English. |
| TriggerPhrases | create the weekly report; weekly report; update project state | Sentences that start the weekly report in GitHub Copilot Chat. |

## 8. Advanced: work item state model

Change this table only if you know why: it defines the states of the custom work item types and how reports, the status card, the board aging rules and the promotion flow treat them. Each type needs exactly one `Proposed` state named `New` and exactly one `Completed` state.

- **Category**: Azure DevOps state category (`Proposed`, `InProgress`, `Resolved`, `Completed`). Outcomes (for example Mitigated, Declined) are `Resolved` states, because a type can have only one `Completed` state.
- **Open**: `Yes` = counts as open in the weekly report (semantically open, independent of the category; for example a Blocker with a Workaround is still open).
- **Active**: `Yes` = actively worked on: listed on the weekly status card, in the "Open ..." dashboard queries and colored by the aging rules (aging applies to `InProgress` states only).
- **Promote**: `Yes` = a new item of this type is moved to this state right after creation (at most one per type, must be `InProgress`).
- **Color**: hex color of the state (without `#`).

| Work item type | State | Category | Open | Active | Promote | Color |
|---|---|---|---|---|---|---|
| Risk | New | Proposed | Yes | Yes | No | b2b2b2 |
| Risk | Mitigating | InProgress | Yes | Yes | Yes | 5688e0 |
| Risk | Accepted | InProgress | Yes | Yes | No | 5688e0 |
| Risk | Mitigated | Resolved | No | No | No | 339947 |
| Risk | Occurred | Resolved | Yes | No | No | db552c |
| Risk | Closed | Completed | No | No | No | 555555 |
| Blocker | New | Proposed | Yes | Yes | No | b2b2b2 |
| Blocker | Resolving | InProgress | Yes | Yes | Yes | 5688e0 |
| Blocker | Resolved | Resolved | No | No | No | 339947 |
| Blocker | Workaround | Resolved | Yes | No | No | fbbc3d |
| Blocker | Closed | Completed | No | No | No | 339933 |
| Decision | New | Proposed | Yes | Yes | No | b2b2b2 |
| Decision | InDiscussion | InProgress | Yes | Yes | Yes | 007acc |
| Decision | Accepted | Resolved | No | No | No | 60af49 |
| Decision | Declined | Resolved | No | No | No | ff9d00 |
| Decision | Closed | Completed | No | No | No | 555555 |
| Workstream Status | New | Proposed | No | No | No | b2b2b2 |
| Workstream Status | Active | InProgress | Yes | No | No | 007acc |
| Workstream Status | Closed | Completed | No | No | No | 339933 |

## 9. Optional: availability report

Shows the full-day absences of the invitees of a recurring meeting series in a wiki page (weekly table, public holidays). Needs the **classic Outlook** (COM) on the computer that runs it. Set `AvailabilityEnabled` to `Yes` to use it; details: [availability/README.md](../availability/README.md).

| Parameter | Value | Description |
|---|---|---|
| AvailabilityEnabled | Yes | `Yes` or `No`. `No` = the module is not installed and not checked. |
| AvailabilityAccount | pat.manager@contoso.com | **Required if enabled.** Email address of the organizer of the meeting series (owner of the Outlook account). |
| AvailabilitySeries | | Optional, default `GovernanceMeetingName`. Start of the subject of the recurring meeting series whose invitees are shown. Use a longer text if several series start with the same words. |
| AvailabilityWikiPage | /Availability | Wiki page that is written (a test run writes `<page>-Test`). |
| AvailabilityMonths | 3 | Number of months from today that are shown. |
| AvailabilityDefaultRegion | DE-RP | Public-holiday region of everybody who is not in the table below. `DE-RP` (Rheinland-Pfalz), `DE-BB` (Brandenburg), `US-NJ` (State of New Jersey) or `NONE` (no holidays). |
| AvailabilityTriggerPhrases | create the availability report; update availability; update absences | Sentences that start the report in GitHub Copilot Chat. |

People with a region other than the default (display name as in Outlook).

| Person | Region |
|---|---|
| Jordan Example | US-NJ |
| Sam Sample | DE-BB |

## 10. Optional: Anaqua sync

Mirrors the daily XML export of a SharePoint list ("Project Tracker" of the Anaqua project team) into Azure DevOps work items of the type `Anaqua Item`. The export is read from the **local OneDrive sync** of the SharePoint library. Set `AnaquaSyncEnabled` to `Yes` to use it; details: [anaqua-sync/README.md](../anaqua-sync/README.md).

| Parameter | Value | Description |
|---|---|---|
| AnaquaSyncEnabled | Yes | `Yes` or `No`. `Yes` also creates the work item type `Anaqua Item` with its fields in phase 3 (`provision_devops.py --anaqua`) and installs the import skill. |
| AnaquaItemType | Anaqua Item | Optional. Name of the work item type. |
| AnaquaExportFileName | Project_Tracker_Export.xml | Optional. File name of the daily export in the synced library. |
| AnaquaExportSubPath | Project Tracker daily extract | Optional. Folder of the export file inside the synced library (relative path, `\` separated). |
| AnaquaSyncFolderFilter | Anaqua* | Optional. Name pattern of the OneDrive folder in the user profile that contains the synced library (`%USERPROFILE%\<pattern>\<library>\<sub path>`). |
| AnaquaTriggerPhrases | Anaqua Import; Anaqua Tracker importieren; Project Tracker importieren | Sentences that start the import in GitHub Copilot Chat. |

Mapping of the Anaqua field "Project stream" to a workstream (area name of section 3). A stream with the same name as a workstream maps by itself; an empty workstream = project root. Unmapped streams land in the project root and are reported by the import.

| Anaqua stream | Workstream |
|---|---|
| Change Management | Change and Communication |
