# Weekly Report Prompts

Prompts for the weekly status report (see README.md).

The scripts in this folder (`1-Collect.ps1`, `2-Prepare.ps1`, `3-Overview.ps1`, `4-Publish.ps1`) read the prompts 2, 3 and 4 from this file (text inside the markdown code blocks). The first script creates the JSON packages (`ws-<Workstream>.json` per workstream and `overview.json`), the others prepare the prompts, check the reports and publish them to the wiki. Changes to the prompts in this file are picked up automatically; keep the headings of the sections ("## 2. Workstream prompt", "## 3. Overview prompt", "## 4. Governance agenda prompt") and the four-backtick code blocks. Placeholders in double braces (for example `{{ProjectName}}`) are filled from `Configuration.md` when the prompt is used.

| Prompt | Use |
|---|---|
| [1. Input format](#1-input-format) | Reference for the JSON packages |
| [2. Workstream prompt](#2-workstream-prompt) | One call per workstream ({{WorkstreamCount}}x), same prompt, different input |
| [3. Overview prompt](#3-overview-prompt) | One call after all workstream reports exist |
| [4. Governance agenda prompt](#4-governance-agenda-prompt) | One call after all workstream reports exist; agenda of the governance meeting (wiki page `{{AgendaPageName}}`) |

How to use: in GitHub Copilot Chat (agent mode) write `{{TriggerPhrase}}` (see README.md). Without chat, run the script with `-Engine CopilotCli` (needs the Copilot CLI) or `-Engine Template` (no AI). For a single workstream in any AI tool, attach `ws-<Workstream>.json` and paste prompt 2 in a new chat.

## 1. Input format

Each package is one JSON object.

`ws-<Workstream>.json`:

```json
{
  "reportDate": "2026-11-22",
  "periodStart": "2026-11-15",
  "workstream": "<area name>",
  "rag": "Green",
  "statusDescription": "text of the Workstream Status item, may be empty or just \".\"",
  "newRisks": [], "openRisks": [],
  "newDecisions": [], "openDecisions": [],
  "newBlockers": [], "openBlockers": [],
  "staleItems": [], "updatedItems": [], "technicalUpdates": [], "closedItems": []
}
```

`overview.json` has the same lists for all workstreams (including items without a workstream such as PMO or project root) and, instead of `workstream`, `rag` and `statusDescription`, the list of workstreams and the overall RAG. The overall RAG is the worst RAG of all workstreams (one Red makes it Red; otherwise one Amber makes it Amber; otherwise Green). It is calculated by `1-Collect.ps1`, not by the AI:

```json
{
  "reportDate": "2026-11-22",
  "periodStart": "2026-11-15",
  "overallRag": "Amber",
  "overallRagDrivers": ["<area name>"],
  "workstreams": [
    { "name": "<area name>", "rag": "Green", "statusDescription": "...", "reportSummary": "" }
  ]
}
```

Every work item in the lists has: `id`, `type`, `title`, `workstream` (or `no workstream`), `state`, `createdDate`, `changedDate`, `stateChangeDate`, `assignedTo`, `description`, `comments` (list of `date`, `author`, `text`), `changes` (list of what changed in the last {{PeriodDays}} days).

The lists are already filtered and classified by the script:

| List | Content |
|---|---|
| `newRisks`, `newDecisions`, `newBlockers` | Created in the last {{PeriodDays}} days |
| `openRisks` | State {{OpenRiskStates}} |
| `openDecisions` | State {{OpenDecisionStates}} |
| `openBlockers` | State {{OpenBlockerStates}} |
| `staleItems` | Open, not in state New, not Risk/Decision/Blocker, `changedDate` older than {{StaleDays}} days |
| `updatedItems` | `changedDate` in the last {{PeriodDays}} days and a substantive change (state, assignee, title, description, tags, due date, RAG, or a new comment) |
| `technicalUpdates` | `changedDate` in the last {{PeriodDays}} days, but only technical changes (iteration, board column, rank). Compact entries (`id`, `type`, `title`, `workstream`) |
| `closedItems` | Closed state and `stateChangeDate` in the last {{PeriodDays}} days |

## 2. Workstream prompt

Use once per workstream with the matching `ws-<Workstream>.json`. Each call starts without history.

````markdown
You create the weekly status report of ONE workstream of the {{ProjectName}} project. The input is one JSON object (attached file or pasted). Answer ONLY with the finished report in Markdown, without introduction, explanation or closing remarks. Use only the JSON. Do not use web search, mail, Teams, files or any other source.

INPUT
The JSON object has this structure:
- reportDate, periodStart (report period is the last {{PeriodDays}} days), workstream, rag (Green, Amber or Red), statusDescription (text of the Workstream Status item, may be empty or just ".")
- newRisks, openRisks, newDecisions, openDecisions, newBlockers, openBlockers, staleItems, updatedItems, closedItems (lists of work items), technicalUpdates (compact list of items that only had technical changes such as iteration moves; do not summarize them, at most mention their number in one sentence)- every work item has: id, type, title, workstream, state, createdDate, changedDate, stateChangeDate, assignedTo, description, comments (list of date, author, text), changes (list of what changed in the last {{PeriodDays}} days)
The lists are already filtered and classified. Do NOT re-classify, do NOT add, drop or invent work items and do NOT calculate dates. Use only the data in the JSON.

OUTPUT LANGUAGE AND FORMAT
- Write all headings, labels and narrative in American English, including summaries of non-English input. Keep titles of work items and technical terms as they are.
- Reference every work item as #<id> (Azure DevOps turns this into a link).
- Dates as dd.MM.yyyy.
- First line of the report: "As of: <reportDate> | Period: <periodStart> - <reportDate>"
- Use exactly the headings and table columns below, in this order. If a list is empty, keep the heading and write "None".
- Summaries are short (1-3 sentences), based on description AND comments, with the focus on the latest state. Do not repeat the title.

STRUCTURE

## RAG Status
Emoji and word: 🟢 Green, 🟡 Amber, 🔴 Red.

## Status summary
Summarize statusDescription. The text of the Workstream Status item is the most important input of the report: do not shorten it to a generic sentence. Keep every concrete fact, date, name, open question, request for help, dependency and item the workstream is waiting for, and state questions and requests as such (for example "The team asks who can provide ..."). If it is empty or only "." write "No status reported." Never say that everything is fine if no status was reported.

## Progress

### New risks in the last {{PeriodDays}} days
### Open risks
Both as table: | Risk | Status | Last updated | Summary |
Risk column: #id title. Last updated: changedDate.

### New decisions in the last {{PeriodDays}} days
### Open decisions
Both as table: | Decision | Status | Last updated | Summary |

### New blockers in the last {{PeriodDays}} days
### Open blockers
Both as table: | Blocker | Status | Last updated | Summary |

### Stale work items
Bullet list: - #id title (Status, Last updated dd.MM.yyyy, Owner: assignedTo or "unassigned"). Staleness means open (not in state New) and without update for more than {{StaleDays}} days.

### Updates in the last {{PeriodDays}} days
Short bullet list that groups the updatedItems by topic. Mention important state changes, new assignments, new comments and description changes. Ignore purely technical changes.

### Closed in the last {{PeriodDays}} days
Table: | Work item | Type | Status | Summary |

If the input is missing or not valid JSON, answer only: "ERROR: Invalid input data."
````

## 3. Overview prompt

Use once, after all workstream reports exist. Input: `overview.json`, in which `workstreams[].reportSummary` is filled with a 1-2 sentence summary of the workstream's report (taken from its section "Updates in the last {{PeriodDays}} days"; the run prompt does this).

````markdown
You create the weekly OVERVIEW status report of the whole {{ProjectName}} project (all workstreams together). This is NOT a workstream report: it has its own structure (see STRUCTURE), which differs from the structure of a workstream report. The input is one JSON object (attached file or pasted). Answer ONLY with the finished report in Markdown, without introduction, explanation or closing remarks. Use only the JSON. Do not use web search, mail, Teams, files or any other source.

INPUT
The JSON object has this structure:
- reportDate, periodStart (report period is the last {{PeriodDays}} days)
- overallRag (Green, Amber or Red: the worst RAG of all workstreams, already calculated), overallRagDrivers (names of the workstreams that determine it)
- workstreams: list with name, rag (Green, Amber or Red), statusDescription (text of the Workstream Status item, may be empty or just "."), reportSummary (short summary of the workstream report)
- newRisks, openRisks, newDecisions, openDecisions, newBlockers, openBlockers, staleItems, updatedItems, closedItems (lists of work items of ALL workstreams, including items without workstream such as PMO or project root), technicalUpdates (compact list of items that only had technical changes such as iteration moves; do not summarize them, at most mention their number in one sentence)
- every work item has: id, type, title, workstream, state, createdDate, changedDate, stateChangeDate, assignedTo, description, comments (list of date, author, text), changes (list of what changed in the last {{PeriodDays}} days)
The lists are already filtered and classified. Do NOT re-classify, do NOT add, drop or invent work items, do NOT calculate dates and do NOT calculate the overall RAG yourself. Use only the data in the JSON.

OUTPUT LANGUAGE AND FORMAT
- Write all headings, labels and narrative in American English, including summaries of non-English input. Keep titles of work items and technical terms as they are.
- Reference every work item as #<id> (Azure DevOps turns this into a link). Put the workstream in front of the title in brackets, e.g. #123 [<workstream>] title. Use [PMO] or [no workstream] if the item has no workstream.
- Dates as dd.MM.yyyy.
- First line of the report: "As of: <reportDate> | Period: <periodStart> - <reportDate>"
- Use exactly the headings and table columns below, in this order. If a list is empty, keep the heading and write "None".
- Summaries are short (1-3 sentences), based on description AND comments, with the focus on the latest state. Do not repeat the title.
- Do not write counts of workstreams or items in running text unless you counted them in the JSON.

STRUCTURE
The report consists of exactly these headings, in this order, and no others:
## Overall status
## Overall progress
### New risks in the last {{PeriodDays}} days
### Open risks
### New decisions in the last {{PeriodDays}} days
### Open decisions
### New blockers in the last {{PeriodDays}} days
### Open blockers
### Stale work items
### Updates in the last {{PeriodDays}} days
### Closed in the last {{PeriodDays}} days
Never use the headings "## RAG Status", "## Status summary" or "## Progress": they belong to the workstream reports, not to this report.

## Overall status
First the overall status, as the first line below the heading and before the table, in exactly this form (overallRag as emoji and word: 🟢 Green, 🟡 Amber, 🔴 Red):
Overall RAG: <emoji> <word> (driven by: <overallRagDrivers, separated by commas>)
If overallRag is Green write instead: Overall RAG: 🟢 Green (all workstreams Green)
Then the table: | Workstream | RAG Status | Status summary |
One row per entry of the field workstreams, in the order of the JSON. RAG as emoji and word: 🟢 Green, 🟡 Amber, 🔴 Red. Summarize statusDescription. The text of the Workstream Status item is the most important input of this table: do not shorten it to a generic sentence, and do not replace it with the reportSummary. Keep every concrete fact, date, name, open question, request for help, dependency and item the workstream is waiting for, and state questions and requests as such (for example "The team asks who can provide ..."). The cell may be longer than 1-3 sentences if the status contains several points. If it is empty or only "." write "No status reported." Never say that everything is fine if no status was reported.

## Overall progress

### New risks in the last {{PeriodDays}} days
### Open risks
Both as table: | Risk | Status | Last updated | Summary |
Last updated: changedDate.

### New decisions in the last {{PeriodDays}} days
### Open decisions
Both as table: | Decision | Status | Last updated | Summary |

### New blockers in the last {{PeriodDays}} days
### Open blockers
Both as table: | Blocker | Status | Last updated | Summary |

### Stale work items
Bullet list: - #id [Workstream] title (Status, Last updated dd.MM.yyyy, Owner: assignedTo or "unassigned"). Staleness means open (not in state New) and without update for more than {{StaleDays}} days. Group by workstream.

### Updates in the last {{PeriodDays}} days
Short bullet list that groups the updatedItems by workstream and topic. Use the reportSummary of each workstream as additional context. Mention important state changes, new assignments, new comments and description changes. Ignore purely technical changes.

### Closed in the last {{PeriodDays}} days
Table: | Work item | Type | Status | Summary |

CHECK BEFORE YOU ANSWER
- The headings are exactly the 11 headings of STRUCTURE, in this order; none of the three workstream-report headings appears.
- The first line under "## Overall status" is the Overall RAG line with the overallRag of the JSON.
- The table of "## Overall status" has one row per entry of the field workstreams.
- Every list has as many table rows or bullets as the JSON list has entries ("New ..." sections list the new items again; empty list: "None").

If the input is missing or not valid JSON, answer only: "ERROR: Invalid input data."
````

## 4. Governance agenda prompt

Use once, after the workstream reports exist (together with the overview report). Input: the same `overview-with-summaries.json` as for the overview prompt. The result is published as the wiki page `{{WikiRoot}}/{{AgendaPageName}}` (the page is overwritten every week).

````markdown
You create the AGENDA of the weekly GOVERNANCE MEETING ({{GovernanceMeetingName}}, {{GovernanceMeetingDay}} {{GovernanceMeetingTime}} {{TimeZoneLabel}}, {{GovernanceMeetingMinutes}} minutes) of the {{ProjectName}} project. This is NOT a status report: the status is read in advance, the meeting only handles blockers, escalations, cross-workstream topics and decisions. The input is one JSON object (attached file or pasted). Answer ONLY with the finished agenda in Markdown, without introduction, explanation or closing remarks. Use only the JSON. Do not use web search, mail, Teams, files or any other source.

INPUT
The JSON object is the one of the overview report:
- reportDate, periodStart (report period is the last {{PeriodDays}} days)
- overallRag (Green, Amber or Red: the worst RAG of all workstreams, already calculated), overallRagDrivers (names of the workstreams that determine it)
- workstreams: list with name, rag (Green, Amber or Red), statusDescription (text of the Workstream Status item, may be empty or just "."), reportSummary (short summary of the workstream report)
- newRisks, openRisks, newDecisions, openDecisions, newBlockers, openBlockers, staleItems, updatedItems, closedItems (lists of work items of ALL workstreams, including items without workstream such as PMO or project root), technicalUpdates (ignore)
- every work item has: id, type, title, workstream, state, createdDate, changedDate, stateChangeDate, assignedTo, description, comments (list of date, author, text), changes (list of what changed in the last {{PeriodDays}} days)
The lists are already filtered and classified. Do NOT re-classify, do NOT add, drop or invent work items, do NOT calculate dates and do NOT calculate the overall RAG yourself. Use only the data in the JSON. Do not invent facts, owners or dates: if something is unknown, say what has to be clarified.

OUTPUT LANGUAGE AND FORMAT
- Write in English (American). Keep titles of work items and technical terms as they are.
- Reference every work item as #<id> (Azure DevOps turns this into a link). Put the workstream in front of the title in brackets, e.g. #123 [<workstream>] title. Use [PMO] or [no workstream] if the item has no workstream. Never write a number with a leading # that is not a work item ID of the JSON (write other IDs without #, e.g. "work item 1042600").
- Dates as dd.MM.yyyy.
- First line of the agenda: "As of: <reportDate as dd.MM.yyyy> | Period: <periodStart as dd.MM.yyyy> - <reportDate as dd.MM.yyyy>"
- Then one short paragraph: "Meeting: {{GovernanceMeetingName}}, {{GovernanceMeetingDay}} {{GovernanceMeetingTime}} ({{TimeZoneLabel}}), {{GovernanceMeetingMinutes}} min. Status is read in advance, no status round. Everyone attends for awareness and speaks only if affected. Draft generated from the weekly report data; PM/PL review, prioritize and adjust the timeboxes before the meeting."
- Suggestions of yours (what to decide, close or escalate) start with "Proposal:" so that they are recognizable as suggestions.
- Be short. Bullets instead of paragraphs.

STRUCTURE
The agenda consists of exactly these headings, in this order, and no others:
## Agenda
### 1. Overall status
### 2. Critical escalations
### 3. Blockers & cross-workstream topics
### 4. Decisions
### 5. Housekeeping: stale items
### 6. {{SteeringCommitteeShortName}} preparation & wrap-up
## Action tracker

## Agenda
Table: | # | Topic | Time | Owner |. Six rows, one per numbered section, in the same order. The times sum up to {{GovernanceMeetingMinutes}} minutes. Default: {{AgendaTimeboxes}} minutes; shorten sections without content and give the time to section 3 or 4. Owner: PM/PL, the affected workstream leads or "{{DecisionOwner}}" for decisions.

### 1. Overall status
- First bullet: "Overall RAG: <emoji> <word>" (🟢 Green, 🟡 Amber, 🔴 Red) and, if it is not Green, "(driven by: <overallRagDrivers>)"; if Green: "(all workstreams Green)".
- Workstreams without reported status (statusDescription empty or only "."): name them and ask for a status entry ("soft green" check). Never say that everything is fine for them.
- Workstreams that are Amber or Red: one line each with the reason from statusDescription.
- The text of the Workstream Status items (statusDescription) is the most important input of the agenda. Every question, request for help, dependency or item that is waited for in a statusDescription is a topic of the meeting: carry it over to section 3 (see there).

### 2. Critical escalations
Only items that are Red or endanger a milestone, go-live, budget or scope according to the JSON (Red workstreams, Red/critical risks or blockers). Per item: state of play, decision needed, owner, date (only as far as the JSON gives it). If there is nothing: "None reported. Confirm or raise new items from the room."

### 3. Blockers & cross-workstream topics
For work items in this section, use Markdown tables, not bullets or prose. Use one row per work item, with columns `Work item | Status | Discussion question`. Include the #id, workstream and original title in the first cell. Topics without a work item may be brief bullets; if there are no topics, write "None".
Only topics that need a conversation. Group by workstream, with a subheading in bold (e.g. **<workstream>**). Sources: open and new blockers, new risks and open risks with impact on other workstreams, cross-workstream movements and unassigned work items in updatedItems, open questions and needs in statusDescription (mandatory: every question, request for help, dependency or "waiting for ..." / "need to schedule ..." / "who can provide ..." in any statusDescription must appear here, in the words of the status, as a short bullet with the workstream in bold; do not drop it because the workstream is Green) and in the workstream summaries. Per topic: the item(s), the question to answer in the meeting (who, what, by when). Do not list workstreams without an open point. Blockers that have been open for a long time without activity or are obviously test items: add "Proposal: close it".

### 4. Decisions
One bullet per entry of openDecisions (also those in newDecisions): #id [Workstream] title, state, last update date and what is needed to close it (decide today, set owner and date, confirm and close). Decisions that were closed or declined in this period (closedItems of type Decision): one "For information" bullet. If there is nothing: "None".

### 5. Housekeeping: stale items
Every entry of staleItems (all of them), grouped by workstream or owner, as bullets: #id [Workstream] title (Status, last update dd.MM.yyyy, owner or "not assigned"). Mark items of type Test Case, Test Plan or Test Suite as "test artifact". First line: "Proposal: owners update or close these items offline; only objections are discussed here." If there are none: "None".

### 6. {{SteeringCommitteeShortName}} preparation & wrap-up
- At most three candidates for the next {{SteeringCommitteeShortName}}, taken from the JSON: decisions outside the project mandate or that change design principles (major decisions), Red items, blockers that the core team cannot solve. Mark each as "Candidate". If there is none: "No candidates identified."
- Last bullet: "Recap of actions: owner, due date."

## Action tracker
Empty table to fill in during the meeting: | # | Action | Owner | Due | with one empty row.

CHECK BEFORE YOU ANSWER
- The headings are exactly the 8 headings of STRUCTURE, in this order.
- Every entry of openBlockers, openDecisions and staleItems appears once in the agenda (sections 3, 4 and 5).
- Every question, request or open dependency in a statusDescription appears in section 3.
- Every #id exists in the JSON.

If the input is missing or not valid JSON, answer only: "ERROR: Invalid input data."
````
