# Phase 10 – Verification and handover

Goal: the whole setup works end to end, and the project knows what was created and what is maintained by whom.

## Steps for the agent

1. Run all dry runs again and confirm that nothing is missing:
   - `python "./Setup Project/scripts/devops/provision_devops.py"`
   - `python "./Setup Project/scripts/teams/provision_teams.py"`
   - `python "./Setup Project/scripts/powerautomate/deploy_flows.py"` (0 differences for every deployed flow)
   - if the optional modules are enabled: `pwsh -NoProfile -File "./Setup Project/availability/Install.ps1"` and `pwsh -NoProfile -File "./Setup Project/anaqua-sync/Install.ps1"` (no `[todo]` lines), and the dry run `pwsh -NoProfile -File "./Setup Project/anaqua-sync/Import-Anaqua.ps1"` (all items unchanged).
2. Ask the user to do the end-to-end test (give the steps with concrete names and links from the configuration and `generated/docs/Deep-Links.md`):
   1. In the channel of workstream A: tab **Risks** > new Risk "Setup test – please delete", add the Persona of workstream B, save.
   2. Within ~2 minutes: the Risk is in its promote state (e.g. Mitigating); the channel of workstream B has a notification.
   3. The Risk appears in the dashboard of workstream A and in "Open Risks (All Workstreams)".
   4. Optional: run the DEMO status flow and answer the card in the test channel.
   5. Close or delete the test Risk afterwards.
3. Write the handover summary into the chat (in the chat language of the configuration) as tables:
   - What was created (Azure DevOps: process, types, fields, areas, teams, queries, dashboards, wiki pages; Teams: team, channels, tabs; Power Automate: flows with state and owner; documents).
   - Manual steps done and still open (Personas, Teams tags, meeting series, flow switch-on).
   - Ownership: who owns the flows and connections (if this person leaves, the flows stop – plan a second owner or a service account), who runs the weekly report, the availability report (needs the classic Outlook of the organizer) and the Anaqua import (needs the OneDrive sync), who maintains the configuration.
   - How to change things later: edit `Configuration.md`, run the affected phase again (all scripts are idempotent); new workstream = new row + phases 3-7 (+ phase 9 if Anaqua streams map to it).
4. Offer to commit the changed files (`Configuration.md`, `.github/...`, `.gitignore`) to Git; `generated/`, `weekly-report/runs/`, `availability/runs/` and `anaqua-sync/runs/` are not committed.
