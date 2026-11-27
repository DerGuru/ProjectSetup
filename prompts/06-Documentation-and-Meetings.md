# Phase 6 – Documentation and meeting structure

Goal: the project has its user guide, meeting structure, deep links and Persona/tag list in the wiki, and the meeting series exist.

## Steps for the agent

1. Render: `python "./Setup Project/scripts/docs/render_docs.py"`. Files in `generated/docs/`:
   - `User-Guide.md` – for every workstream member (status card, new Risk/Blocker/Decision, RAG, cross-workstream, weekly rhythm, FAQ)
   - `Meeting-Structure-and-Escalation.md` – governance variant of the configuration, delegation matrix, escalation logic and SLA, agenda templates
   - `Deep-Links.md` – boards, dashboards, status items and "new item" links per workstream
   - `Personas-and-Tags.md` – the Personas and Teams tags to create by hand
2. Show the user the meeting structure (variant, levels, delegation matrix) and ask whether the texts fit. Wording changes belong in `Setup Project/templates/*.template.md` (keep the `{{...}}` placeholders and `<!-- IF ... -->` blocks) or in `Configuration.md`; render again afterwards.
3. Publish after the confirmation: `python "./Setup Project/scripts/docs/render_docs.py" --publish` (pages below `HandbookRoot`).
4. Manual steps for the user (give them as a checklist with the values of the configuration):
   - Recurring meeting **`GovernanceMeetingName`**, `GovernanceMeetingDay` `GovernanceMeetingTime` (`GovernanceMeetingMinutes` min), participants per variant (variant 1: PM, PL, all workstream leads; variant 2: PM, PL, domain leads), agenda link: the wiki page `<WikiRoot>/<AgendaPageName>`.
   - Variant 2 only: one recurring **domain sync** per domain (30-45 min, before the governance meeting).
   - **`SteeringCommitteeName`** series (`SteeringCommitteeCadence`).
   - Post the user guide link in the General channel (and pin it), or add it as a website tab.
   Offer to draft the invitation texts (purpose, rules "by exception", agenda link) in English.
