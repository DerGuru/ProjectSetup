# {{ProjectName}} – Status Reporting User Guide

A practical, non-technical guide to the weekly status process of {{ProjectName}}. Hand it to everyone who joins a workstream. The governance and meeting model is described in [Meeting Structure and Escalation](./Meeting-Structure-and-Escalation.md).

---

## 1. The short version

- Your workstream has its own **Teams channel** in the team "{{TeamName}}" and its own area in **Azure DevOps**.
- Every **{{StatusCardDay}} at {{StatusCardTime}}** a status card is posted into your channel. Fill it in by **{{StatusDeadlineDay}} {{StatusDeadlineTime}}** – that is the whole weekly reporting duty.
- Anytime during the week, log a new **Risk**, **Blocker** or **Decision** the moment it comes up, using the tabs in your channel.
- Everything you enter feeds the boards, the dashboards, the weekly report in the wiki and the {{GovernanceMeetingName}} – you never send a separate status mail or fill out a report elsewhere.

---

## 2. Your workstream's Teams channel

Each workstream channel has these tabs:

| Tab | What it shows | What you do there |
|---|---|---|
| **Workpackages** | Your backlog board (User Stories) | Track and update task/story progress |
| **Risks** | Board of your workstream's `Risk` items | Open, move or create a Risk |
| **Blockers** | Board of your workstream's `Blocker` items | Open, move or create a Blocker |
| **Decisions** | Board of your workstream's `Decision` items | Open, move or create a Decision |
| **Status** | Your workstream's living **Workstream Status** item | Edit RAG and narrative by hand outside the weekly card, if needed |

Every board is scoped to your own workstream – you never see other workstreams' items mixed in, and every new item you create there automatically lands in the right area.

---

## 3. The weekly status card ({{StatusCardDay}}, {{StatusCardTime}})

A card is posted automatically into your channel. You fill in the fields directly in Teams and click **Submit status**.

**What is on the card:**

1. **Overall status** – a required Green / Amber / Red choice (see §5). Pre-filled with last week's answer.
2. **Progress / narrative** – a required free text, pre-filled with your last text, so you refresh it instead of starting from scratch. This text is the most important input of the weekly report: write facts, dates, names, open questions and what you need from others.
3. **Open Risks, Blockers & Decisions** – one block per item of your workstream that is currently active ({{CardStatesText}}): title, current state and, for Decisions, the due date. Each block has an optional **"New status"** dropdown – use it only if the state changed this week. If nothing is open, you see "No open Risks/Blockers/Decisions 🎉".
4. **Submit status** button.

When you submit:

- Your RAG and narrative are written into your workstream's `Workstream Status` work item.
- Every item where you picked a new status is updated in Azure DevOps immediately.
- A short confirmation appears in the channel.

The card waits {{StatusCardTimeoutDays}} day(s) for an answer. Workstreams without an answer are listed in the team's General channel.

You do not have to wait for the card: the **Status** tab opens your `Workstream Status` item at any time (field "{{RagFieldName}}" and Description). Risks, Blockers and Decisions can be updated on their boards at any time (§4).

---

## 4. Reporting a new Risk, Blocker or Decision

Do not wait for the weekly card – log these the moment they come up:

1. Open the matching tab in your channel (**Risks**, **Blockers** or **Decisions**).
2. Use the board's **New item** / **+** action.
3. Enter a clear **Title** and add the item. Open it.
4. Fill in the **Description** in as much detail as someone outside your workstream needs to understand it without asking you:
   - **What** is it about?
   - **Why** does it matter?
   - **What** is the expected outcome?
   - **Who or what** is affected?

   Severity/priority, assignee or due date can be added now or later.
5. Save. A new item is moved to its first working state automatically within a minute. It shows up on your board, on next week's status card and on your workstream dashboard.

Direct links that open the "new item" form with your workstream already filled in: [Deep Links](./Deep-Links.md).

| Type | Use it for |
|---|---|
| **Risk** | Something that *might* happen and would hurt the workstream if it did |
| **Blocker** | Something that *is* stopping progress right now |
| **Decision** | Something that needs a call from someone (workstream lead, core team or {{SteeringCommitteeShortName}}) before work can continue |

Items that stay in a working state for a long time change color on the board: **amber after {{AgingAmberDays}} days**, **red after {{AgingRedDays}} days** without a state change.

---

## 5. Understanding RAG

| Status | Meaning |
|---|---|
| 🟢 **Green** | On track, nothing to flag |
| 🟡 **Amber** | At risk / needs attention – worth a heads-up, not yet a fire |
| 🔴 **Red** | Blocked, or the workstream's goal is at risk |

The overall project status is **worst-of**: if one workstream is Red, the project is Red until it is resolved.

---

## 6. My item affects another workstream – what do I do?

Open the item in Azure DevOps and use the **Personas** picker in the form ("Personas affected"). Pick every other workstream the item touches. That is the whole mechanism – it works the same way for every work item type.

**You do not need to tell the other workstream yourself.** As soon as an item carries another workstream's Persona, that workstream's channel gets a notification – on every later update as well, while the Persona stays on the item.

---

## 7. Weekly rhythm at a glance

| When | What happens |
|---|---|
| **{{StatusCardDay}} {{StatusCardTime}}** | Status card posted in all workstream channels |
| until **{{StatusDeadlineDay}} {{StatusDeadlineTime}}** | You fill in your card |
| before the {{GovernanceMeetingName}} | The weekly report is published in the wiki ([{{WikiRoot}}]({{WikiRoot}})), including a draft agenda. PM/PL review it, prioritize and timebox the agenda |
| **{{GovernanceMeetingDay}} {{GovernanceMeetingTime}}** | {{GovernanceMeetingName}} – only blockers, cross-workstream topics and decisions, no status round |

---

## 8. FAQ

**I did not get a card.** Check the normal message feed of your channel (the card is a regular message). If it is missing, contact the core team; the flow may be switched off.

**I answered the card but changed my mind.** Open the **Status** tab and edit the item by hand – same effect as answering the card.

**An item is not listed on the card.** Only active items are listed ({{CardStatesText}}). Resolved or closed items are not.

**I picked the wrong "new status".** Open the item on its board and correct the state; the card only writes the state you explicitly picked.

**We got notified again about the same cross-workstream item.** By design (§6): the notification fires on every update while the Persona stays on the item.

**Who do I ask for help?** The core team: {{CoreTeamContacts}}.
