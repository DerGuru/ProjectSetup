# Architecture and Design Decisions

How the project setup works, why it is built this way, and the pitfalls that were found while building it the first time. Read this before you change scripts.

## 1. Guiding principles

- **Status by exception.** Status is collected asynchronously and in detail (weekly status card, living status items). Meetings handle only blockers, escalations, cross-workstream topics and decisions.
- **Native tools first.** Risks, Blockers and Decisions are native Azure DevOps work items with their own boards; no custom app, no database, no HTTP endpoint. Power Automate is used only where Azure DevOps cannot do it (Teams cards and notifications), and only with standard connectors (no HTTP action, which DLP policies usually block).
- **Two guided surfaces for everybody.** Workstream members use the work item form (opened from a board tab in their channel) and the boards. The weekly status is a card in Teams. Process administration (types, states, fields) stays with the core team and the scripts.
- **One configuration, idempotent scripts.** All project values live in `Configuration.md`. Every script can run again at any time; a dry run shows the delta.

## 2. Consistency chain

**Workstream = area path = Azure DevOps team = Teams channel = Persona tag = Teams tag.** They are linked by the **area name**. Each workstream team has its area as default area (including sub areas), so its boards, queries and dashboard show only its own items, and every item created there lands in the right workstream. The root team sees all workstream areas and gets the bundled boards and the aggregated dashboard.

## 3. Components

```mermaid
flowchart TB
  subgraph Teams["Microsoft Teams (one channel per workstream)"]
    CARD["Status card<br/>(weekly)"]
    TABS["Tabs: Workpackages, Risks,<br/>Blockers, Decisions, Status"]
    NOTE["Cross-workstream<br/>notifications"]
  end
  subgraph DevOps["Azure DevOps"]
    WIT["Risk / Blocker / Decision<br/>(boards per workstream team)"]
    WSS["Workstream Status<br/>(one living item per workstream)"]
    PERS["Personas extension<br/>(cross-workstream = tag)"]
    DASH["Dashboards (query lists)"]
    WIKI["Wiki: weekly report,<br/>handbook"]
  end
  subgraph Flows["Power Automate"]
    F1["Workstream Status"]
    F2["Promote new items"]
    F3["Notify on new/updated"]
    F4["Sync mail groups to team"]
  end
  REPORT["Weekly report<br/>(Copilot Chat skill + scripts)"]
  F1 --> CARD
  CARD -->|"RAG, narrative, states"| F1
  F1 --> WSS
  F1 --> WIT
  WIT --> F2
  F2 --> WIT
  WIT --> F3
  PERS --> F3
  F3 --> NOTE
  F4 --> Teams
  TABS --> WIT
  TABS --> WSS
  WIT --> DASH
  WSS --> DASH
  WIT --> REPORT
  WSS --> REPORT
  REPORT --> WIKI
```

| Data | Stored in | Maintained via |
|---|---|---|
| Risk, Blocker, Decision | Custom work item types | Board tab in the channel, deep links |
| Cross-workstream relation | Personas tag in `System.Tags` | Persona picker in the form |
| RAG + narrative per workstream | Work item "Workstream Status" (field `<Prefix> RAG`, Description) | Status card, Status tab |
| Lightweight tasks | User Story | Workpackages tab |
| Weekly report | Wiki pages below `WikiRoot` | Weekly report skill |
| Absences of the meeting invitees (optional) | Wiki page `AvailabilityWikiPage` | Availability report skill (classic Outlook) |
| Anaqua project tracker items (optional) | Work item type `Anaqua Item` on the Stories boards (`AQ*` fields) | Anaqua import skill (OneDrive-synced XML export) |
| Dashboards | Native dashboards with "Query Results" widgets | `provision_devops.py` |

## 4. Weekly rhythm

```mermaid
flowchart LR
  A["Status card<br/>(StatusCardDay/Time)"] --> B["Leads answer<br/>until the deadline"] --> C["Weekly report<br/>+ draft agenda in the wiki"] --> D["PM/PL prioritize<br/>and timebox"] --> E["Governance meeting<br/>(by exception)"]
```

## 5. Design decisions

| # | Decision | Why |
|---|---|---|
| 1 | Custom work item types instead of `Issue` + tags | Own states, boards, fields and queries per type; no tag conventions to police |
| 2 | Only **one Completed state** per type; outcomes (Mitigated, Declined, ...) are **Resolved** states | Azure DevOps allows exactly one Completed state per type |
| 3 | "Open" for the weekly report is a semantic list (state model column "Open"), not the state category | A Blocker in "Workaround" or a Risk that "Occurred" still needs attention |
| 4 | New items are promoted by a flow, not by a process rule | A rule that sets `System.State` on creation is rejected or ignored on the web form's create path (two variants tested); the flow runs within a minute |
| 5 | The status card lists "New" items too | Safety net in case the promotion flow has not run yet |
| 6 | Cross-workstream via the Personas extension (tags) | Native picker in the form, data stays in `System.Tags` even if the extension is removed; a multi-value field control was rejected |
| 7 | Notifications by two flows with native triggers (created/updated) | The Azure Boards Teams bot needs interactive, per-channel setup and app catalog permissions; a polling flow notified repeatedly |
| 8 | "New work item" notification only for selected types (default User Story) | Risks/Blockers/Decisions are updated by the promotion flow right after creation, so the update notification covers them – otherwise they would be notified twice |
| 9 | Aging colors by board style rules (`@today - N` on State Change Date) | No field and no daily flow needed; red rule before amber because "first matching rule wins" |
| 10 | RAG icon field mirrored by rules | The "Query Results" widget shows raw values only; the emoji makes the RAG visible on dashboards |
| 11 | Dashboards from shared queries with "Query Results" widgets | Live lists with click-through, no refresh job |
| 12 | Weekly report: scripts do all calculations, the AI only writes text; strict validation before publishing | Reproducible numbers; the AI cannot invent or drop items (IDs and row counts are checked) |
| 13 | Weekly report runs in Copilot Chat (skill) instead of a scheduled flow with Copilot Studio | No extra environment, DLP exception or license; the chat agent is available to every project member |
| 14 | Teams tabs are Azure DevOps app tabs | Boards are embedded in Teams; website tabs open an external browser |
| 15 | Members of workstream mail groups are synced by a flow every 10 minutes | Teams expands a group only once when it is added |
| 16 | Availability report reads the classic Outlook (COM) and is fully script-built, without an AI part; the page is validated against the data before it is published | Microsoft Graph is not available for scripts here; free/busy needs no mail content. Public holidays are calculated per region (`DE-RP`, `DE-BB`, `US-NJ`) |
| 17 | Anaqua tracker items become their own work item type `Anaqua Item` (match key `Custom.AQID`, no swimlane); Anaqua is master for its fields only when the item changed in Anaqua; the export is read from the local OneDrive sync | The SharePoint list needs a login that scripts do not have; manual edits in DevOps survive until the next Anaqua change; the type is not a portfolio backlog level (no slot is used) |

## 6. Pitfalls found while building (keep them in mind)

**Azure DevOps**

- At most **5 portfolio backlog levels** per process (`VS403199`): Epics + Features + Risks + Blockers + Decisions use all of them. Another type must share a level or live on the requirement (Stories) level.
- **Board columns are a snapshot.** They are generated when a team's board is first initialized and are not updated when states are added later → stage `boardcols`.
- A team without a valid **backlog iteration** makes the board API fail (`TF400497`) → stage `iterations` before `boardcols`.
- A field attached to a type is **not shown in the form** until a control is added to a layout group → stage `layout`.
- Custom fields are **organization-wide** → the `ProjectShortName` prefix; fields cannot be deleted without organization rights.
- The rule condition `whenWorkItemIsCreated` from the REST documentation is rejected by the live API; `when System.State = New` blocks creation; neither works on the web form (see decision 4).
- Process rules cannot set `System.Tags`.
- Board **style rules** are not documented in the REST reference (`rules` is an opaque object); the shape used by the scripts was taken from the browser.
- Dashboard grid: `columnSpan` at most 10; on the aggregated dashboard only two widget rows rendered reliably, therefore all lists share row 4.
- The server normalizes WIQL (lower-case keywords, spacing) – compare normalized.
- An Azure DevOps organization can be connected to another Entra tenant than Microsoft 365: always request tokens with `--tenant` (otherwise: 302 redirect to sign-in).

**Power Automate**

- `InitializeVariable` only at the top level, never inside loops, conditions or scopes.
- *Apply to each* runs **sequentially** unless concurrency is set; with "post card and wait" inside, every workstream would wait for the previous answer. Variables are global: no variables inside a parallel loop, use action outputs.
- WDL string literals use single quotes; backslash is not an escape character. Build JSON bodies as strings and escape dynamic values explicitly (backslash first, then quote, CR, LF). Area paths always contain a backslash.
- `select()` is not a WDL function; use the "Select" action.
- A placeholder for JSON objects in a template must not be quoted (`"items": [@@OPEN_ITEMS@@]`) – therefore the status flow cannot be saved in the new designer; change it only through `build_flows.py`.
- `\uXXXX` escapes are not interpreted at runtime; write the real UTF-8 character.
- Legacy ZIP import cannot bind native Azure DevOps **triggers** ("When a work item is created/updated"); deploy those flows through the management API (`deploy_flows.py`) or build them in the designer.
- An unanswered "post card and wait" ends as `TimedOut`; catch it with `runAfter` on the scope.
- Re-importing a legacy package creates a new flow; delete the old one first. `deploy_flows.py` updates in place instead.
- The Azure DevOps connector is premium (license of the flow owner). If the owner leaves, the flows stop – plan a second owner.

**Microsoft Graph with the Azure CLI login**

- Works: teams, channels, tabs, group members (`Group.ReadWrite.All`).
- Does not work: Teams tags and the Teams member API (scopes `TeamworkTag.*`, `TeamMember.*` are not in the Azure CLI token). Tags are created by hand once; the group sync flow (Teams connector) maintains their members.
- Members added through the Microsoft 365 group can take hours to appear in Teams; the Teams connector in the flow is faster.

## 7. Files

| Folder / file | Purpose |
|---|---|
| `Configuration.md` | All project values |
| `MASTER-PROMPT.md`, `prompts/` | Master prompt and one prompt per phase |
| `scripts/ProjectConfig.ps1`, `scripts/Export-Configuration.ps1` | Parser and validation of the configuration (single parser; writes `generated/project.config.json`) |
| `scripts/common/project_config.py` | Python helpers: configuration, Azure CLI tokens, REST client |
| `scripts/devops/provision_devops.py` | Azure DevOps provisioning |
| `scripts/teams/provision_teams.py` | Teams provisioning |
| `scripts/powerautomate/build_flows.py`, `deploy_flows.py`, `AdaptiveCard-WorkstreamStatus.template.json` | Flows |
| `scripts/docs/render_docs.py`, `templates/` | Documents |
| `weekly-report/` | Weekly report (scripts, prompts, skill template) |
| `availability/` | Optional: availability report (scripts, skill template; classic Outlook) |
| `anaqua-sync/` | Optional: import of the Anaqua project tracker export into work items (script, skill template) |
| `generated/` | Output of the scripts (not in Git): configuration JSON, IDs, flows, documents |
