# Phase 3 – Azure DevOps

Goal: the project uses its own inherited Agile process with the work item types Risk, Blocker, Decision and Workstream Status; one area, team, status item, query set and dashboard per workstream; the project wiki with its root pages; the Personas extension and one Persona per workstream.

Script: `Setup Project/scripts/devops/provision_devops.py` (idempotent; dry run without `--apply`). Run it from the workspace root with Python 3.10+ (`python` or the path of your virtual environment).

## Steps for the agent

1. Check the login: `az account get-access-token --tenant <DevOpsTenantId> --resource 499b84ac-1321-427f-aa17-267ca6975798 --query expiresOn -o tsv`. If it fails, ask the user to run `az login --tenant <DevOpsTenantId>` and wait.
2. Dry run: `python "./Setup Project/scripts/devops/provision_devops.py"`. Summarize the result for the user: process (name, inherited or system, used by how many projects), and per stage what is missing (`-`) or would change.
3. **Stop conditions** – report them and wait for the user:
   - The project uses a **system process**: if the user is an organization administrator, run `python ... --apply --process` (creates the inherited process `ProcessName`), then the user switches the project to it by hand (the script prints the path in Organization settings). Otherwise the process has to be **ordered** from the organization administrators / DevOps team: run `python "./Setup Project/scripts/docs/render_docs.py"` and give the user the filled-in mail `generated/docs/Order-Custom-Process.md` (template: `templates/Order-Custom-Process.template.md`). Wait for the confirmation and run the dry run again.
   - The user lacks the rights to edit the process or to create fields (errors 401/403 in the stages types/states/fields): the same request (edit rights on the process, field creation) applies – or the process owner runs this phase.
   - The inherited process is **used by other projects**: every change would affect them too. Recommend a separate inherited process; continue only with explicit consent (`--allow-shared-process`).
   - The project already has states, fields or queries that the dry run would **remove or change** (stage `states` prints "remove ..."): show them and get explicit consent. Removing a state of a type with existing items leaves these items in an invalid state.
4. Ask the user for the confirmation to write, then run `python "./Setup Project/scripts/devops/provision_devops.py" --apply`. It runs all stages in a safe order. If single stages fail (permission errors), report them with the error text; stages can be repeated individually, e.g. `--apply --boards --boardcols`.
5. Run the dry run again: every stage must report `=` only (except the wiki handbook page, which is created by phase 6).
6. Manual step: Personas. Run `python "./Setup Project/scripts/docs/render_docs.py"` and show the user the table of `generated/docs/Personas-and-Tags.md` (section Personas). The user creates one Persona per workstream under Boards > Personas (Tag = exact area name, Category Workstream, visible for all teams). Wait for the confirmation.
7. Report: links to the project, the boards of one workstream team and the dashboard of the root team.

## What gets created

| Stage | Result |
|---|---|
| process / extension | inherited Agile process; Personas extension |
| areas / teams | one area and one team per workstream; each team sees only its area (incl. sub areas); the root team sees all |
| types / states | Risk, Blocker, Decision, Workstream Status with the state model of section 8 of the configuration |
| fields / decisionfields / ragicon | `<Prefix> RAG` (required on Workstream Status), `<Prefix> Risk Probability`, `<Prefix> Escalated`, `<Prefix> Decided On/By`, `<Prefix> RAG Icon` (mirrors the RAG as 🟢🟡🔴 via rules) |
| builtins / layout | Description, Severity/Priority, Assigned To, Target Date; form groups "Impact" and "Status" |
| boards / iterations / rootscope / govboards / noepics / boardcols | backlog levels Risks, Blockers, Decisions on every team; Epics/Features hidden (optional); board columns = states |
| agingstyles | cards turn amber/red after `AgingAmberDays`/`AgingRedDays` in an active state |
| wsitems | one "Workstream Status" item per workstream (RAG Green, Active) |
| queries / aggqueries | `Shared Queries/<Prefix>/<Workstream>/...`, project-wide lists and "Everything" (input of the weekly report) |
| dashboards | `<Prefix> Status` per workstream team, `<Prefix> Team Status` on the root team |
| wiki | project wiki, root pages of the weekly report and the handbook |
| anaqua | only if `AnaquaSyncEnabled` is `Yes`: work item type `Anaqua Item` (name `AnaquaItemType`) with the fields `AQID`, `AQStatus`, `AQAssignedTo`, `AQItemType`, `AQModified`, form group "Anaqua", assignment to the Stories board with columns New/Active/Closed (used by phase 9) |

Known limits (see `docs/Architecture.md`): at most 5 portfolio backlog levels per process (Epics, Features + the 3 above); a process rule cannot set the state on the web form's create path (therefore the promotion flow in phase 5); board columns are not updated automatically when states are added later (stage `boardcols`).
