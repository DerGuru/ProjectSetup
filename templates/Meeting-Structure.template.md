# {{ProjectName}} – Meeting Structure and Escalation

Governance model for steering the {{WorkstreamCount}} workstreams up to the {{SteeringCommitteeName}}. It is aligned with the automated status reporting (status card, boards, weekly report – see the [User Guide](./User-Guide.md)).

---

## Guiding principle

> **Status is collected asynchronously and in detail (status card per workstream channel). The core meetings handle only blockers, escalations, cross-workstream topics and decisions – no status round.**

Because the weekly status per workstream (RAG, progress, open Risks, Blockers and Decisions, cross-workstream tags) is detailed enough to get an overview **in advance**, the meeting does not spend time on status reports. Escalation happens **by exception, not by status**.

---

## Weekly rhythm

| When | Event |
|---|---|
| **{{StatusCardDay}} {{StatusCardTime}}** | The status card is posted automatically into the {{WorkstreamCount}} workstream channels |
| until **{{StatusDeadlineDay}} {{StatusDeadlineTime}}** | Workstream leads answer the card – **deadline** |
| before the meeting | The weekly report is generated and published in the wiki ([{{WikiRoot}}]({{WikiRoot}})), including a **draft agenda** of the {{GovernanceMeetingName}}. **PM/PL** review it, **prioritize** and **timebox** the agenda |
| before the meeting | Core members read the status and the agenda |
| **{{GovernanceMeetingDay}} {{GovernanceMeetingTime}} ({{TimeZoneLabel}}), {{GovernanceMeetingMinutes}} min** | **{{GovernanceMeetingName}}**: only blockers, cross-workstream topics and decisions (core team **or** {{SteeringCommitteeShortName}}) |

The topics are **already captured in the status** – they do not come up for the first time in the meeting. Decisions that need the {{SteeringCommitteeShortName}} are sharpened as a proposal; if the next {{SteeringCommitteeShortName}} is too far away and the topic is **critical**, the ad-hoc path applies (see escalation SLA).

---

<!-- IF VARIANT1 -->
## Structure: workstream leads in the {{GovernanceMeetingName}}

Three levels. The **{{GovernanceMeetingName}} includes all workstream leads directly**; only blockers and escalations are discussed – everything else is in the detailed asynchronous status.

| Level | Body | Participants | Cadence | Purpose | Decides on |
|---|---|---|---|---|---|
| 1 | **Workstream** | Workstream lead + members | weekly / as needed | Work packages, operational delivery | Workstream scope within the design principles |
| 2 | **{{GovernanceMeetingName}}** | PM, project lead, **all workstream leads** | weekly, {{GovernanceMeetingMinutes}} min | **Only blockers, escalations, cross-workstream topics** – status is read in advance | Everything within the project mandate |
| 3 | **{{SteeringCommitteeName}}** | Sponsor, steering members, project lead, PM (report) | {{SteeringCommitteeCadence}} | Strategic decisions, milestone approvals | Mandate, scope, budget, resources |

```mermaid
flowchart TB
    WS["Level 1: Workstream lead<br/>solves within the workstream scope"] -->|"not solvable / blocker / cross-workstream"| CT["Level 2: {{GovernanceMeetingName}}<br/>workstream leads + PM/PL<br/>blockers and escalations only"]
    CT -->|"outside the mandate: scope/budget/resources"| SC["Level 3: {{SteeringCommitteeName}}"]
    CT -.->|"critical: go-live risk"| SC
```

**Why it stays lean with many participants:**

- The detailed asynchronous status replaces the status round completely – whoever is green says nothing.
- **Only** workstreams with an open blocker, escalation or cross-workstream need speak.
- Attendance is mandatory (shared awareness), **speaking time** is by exception.

**Honest trade-off:** many leads in the room need strict moderation. If the meeting slides back into status reports, it gets slow – the discipline of the asynchronous status is the precondition. Standard for the status: **detailed enough for a complete overview without follow-up questions.** If this discipline cannot be ensured, cluster the workstreams into domains (GovernanceVariant 2 in the configuration): the structure then protects where discipline is missing.
<!-- END VARIANT1 -->
<!-- IF VARIANT2 -->
## Structure: domains with domain leads

Four levels. A **domain level** pre-filters cross-workstream topics; the {{GovernanceMeetingName}} sees {{DomainCount}} domain leads instead of {{WorkstreamCount}} workstream leads.

| Level | Body | Participants | Cadence | Purpose | Decides on |
|---|---|---|---|---|---|
| 1 | **Workstream** | Workstream lead + members | weekly / as needed | Work packages | Workstream scope within the design principles |
| 2 | **Domain sync** ({{DomainCount}} domains) | Domain lead + workstream leads of the domain | weekly, 30-45 min | Dependencies *within* the domain | Cross-workstream topics within the domain |
| 3 | **{{GovernanceMeetingName}}** | PM, project lead, domain leads | weekly, {{GovernanceMeetingMinutes}} min | Cross-domain topics, bundled escalations | Everything within the project mandate |
| 4 | **{{SteeringCommitteeName}}** | Sponsor, steering members, project lead, PM | {{SteeringCommitteeCadence}} | Strategic decisions | Mandate, scope, budget |

### Domains

{{DomainTable}}

```mermaid
flowchart TB
    WS2["Level 1: Workstream lead"] -->|"not solvable / cross-workstream"| DOM["Level 2: Domain sync<br/>domain lead solves within the domain"]
    DOM -->|"cross-domain / open > {{EscalationBusinessDays}} working days"| CT2["Level 3: {{GovernanceMeetingName}}<br/>PM + domain leads"]
    CT2 -->|"outside the mandate"| SC2["Level 4: {{SteeringCommitteeName}}"]
    CT2 -.->|"critical"| SC2
```

**Trade-off:** the domain level replaces discipline with structure – more robust, but it costs one level and the nomination of domain leads.
<!-- END VARIANT2 -->

---

## Workstreams

{{WorkstreamTable}}

---

## Decision rights per level (delegation matrix)

**Basic rule (subsidiarity):** decisions are taken at the **lowest competent level**. Only what exceeds the mandate of a level moves up. These rules are binding – they make the escalation logic unambiguous.

| Level | Decides **on its own** | Escalates (examples) |
|---|---|---|
| **Workstream** (lead + members) | Decisions within the workstream **according to the design principles**; involvement of project members/experts | Everything **outside the design principles** or with effect on other workstreams → core team |
| **Core team** ({{GovernanceMeetingName}}, with the project lead) | **Operational** decisions **across workstreams**; work allocation across workstreams; project organization; ad-hoc firefighting | Scope, timeline, budget; processes outside the design principles → {{SteeringCommitteeShortName}} |
| **{{SteeringCommitteeName}}** (incl. sponsor and project lead) | **Strategic** decisions **within the project**: goals, scope changes **within the mandate**, timeline adjustments, budget **within the total budget**, staffing, implementation decisions | Everything **beyond the project mandate**{{ExecutiveEscalation}} |
<!-- IF EXECUTIVE -->| **{{ExecutiveBoardName}}** | Executive steering **across projects**: project mandate, total budget commitment, prioritization across projects, resource commitment | – (top level) |
<!-- END EXECUTIVE -->

The qualitative limits ("according to the design principles", "within the mandate", "within the total budget") can be backed by concrete budget or effort thresholds between workstream and core team and between core team and {{SteeringCommitteeShortName}}. Agree them with the sponsor and document them here.

### Design principles and "major decisions"

**Design principles** are the basic guard rails of the solution design – a shared decision frame that ensures simplification, standardization and consistent design. At workstream level: **decide within the design principles yourself.**

**A major decision triggers escalation.** A decision that **changes or violates** the design principles or introduces **unbalanced complexity** is a *major decision*: it is never local to a workstream, needs an estimate of the total cost and moves up (core team → {{SteeringCommitteeShortName}}{{ExecutiveArrow}}). Typical examples: deviating from standard processes of the target system, keeping a customized legacy component, any new customization.

**Balanced vs. unbalanced complexity:** complexity that creates **more simplification than it costs** is balanced; everything else is unbalanced and therefore a major decision. "Potentially balanced" counts as unbalanced until the benefit is realized.

---

## Escalation logic – by exception

Tool: the Risk, Blocker and Decision work items with RAG and Escalated field ({{EscalationLevelsText}}). Only **Red** and decision-relevant **Amber** move up; Green stays visible at its level.

### Triggers for escalation to the next level

- The decision is outside the mandate of the current level (budget, scope or resource limit).
- The decision is a **major decision** → **always** escalate, including a total cost estimate.
- A blocker or cross-workstream conflict is **not solved within {{EscalationBusinessDays}} working days** at its level.
- A risk endangers a **milestone, go-live, budget or scope**.

### Escalation SLA

| Severity | Meaning | Path |
|---|---|---|
| Normal | endangers a work package | next regular level |
| High | endangers timeline, budget or scope | core team within **1 week** |
| Critical | go-live or mandate risk | **ad-hoc {{SteeringCommitteeShortName}}** or decision by circulation |

---

## Link to the status reporting

The meetings spend **no** time on status – it comes from the automation:

| Source (automatic) | Shows up as | Meeting level |
|---|---|---|
| Workstream status **Red** | Overall RAG Red, section "Critical escalations" of the agenda | {{GovernanceMeetingName}} → {{SteeringCommitteeShortName}} if needed |
| Persona of another workstream on an item | Notification in that workstream's channel, section 3 of the agenda | {{GovernanceMeetingName}} |
| Open Decision | Section 4 of the agenda (with due date) | depending on the level |
| Item without state change for {{AgingAmberDays}} / {{AgingRedDays}} days | Amber / red card on the board | workstream / {{GovernanceMeetingName}} |
| Status text without content ("soft green") | Section 1 of the agenda | {{GovernanceMeetingName}} checks |

---

## Agenda template – {{GovernanceMeetingName}} ({{GovernanceMeetingMinutes}} min)

Strictly by exception, **no status round**. The weekly report generates a **draft agenda** in the wiki; **PM/PL review, prioritize and timebox it** before the meeting.

1. **Overall status** – only the aggregated status (worst-of: one Red → Red).
2. **Critical escalations** – Red items or milestone risks. Per item: state of play → decision needed → owner → date.
3. **Blockers and cross-workstream topics** – only workstreams with an open blocker or cross-workstream need speak.
4. **Decisions** – work through the open decisions; sharpen what goes to the {{SteeringCommitteeShortName}}.
5. **Housekeeping: stale items** – owners update or close offline; only objections are discussed.
6. **{{SteeringCommitteeShortName}} preparation and wrap-up** – 1-3 decision points + recap of actions.

**Principle:** attend for awareness, **speak only if affected**.

---

## Agenda template – {{SteeringCommitteeName}} ({{SteeringCommitteeCadence}})

1. **RAG and milestone trend** (worst-of, one slide)
2. **Decisions** (only what is outside the project mandate)
3. **Top risks / critical blockers** (Red only)
4. **Resource and scope conflicts**
5. **Milestone approvals**

No status show – the {{SteeringCommitteeShortName}} gets **decisions**.

---

## Roles

| Role | Person |
|---|---|
| Sponsor | {{ProjectSponsor}} |
| Project lead (PL) | {{ProjectLead}} |
| Project manager (PM) | {{ProjectManager}} |
