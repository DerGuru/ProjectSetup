# Phase 5 – Power Automate

Goal: the flows run in the Power Platform environment `PowerPlatformEnvironment`:

| Flow | Purpose |
|---|---|
| `<Prefix> Workstream Status` | Every `StatusCardDay` `StatusCardTime`: status card into every workstream channel; writes RAG, narrative and new states back; lists unanswered workstreams in General |
| `<Prefix> Promote New Risk Blocker Decision` | Moves a new Risk/Blocker/Decision to its "Promote" state |
| `<Prefix>-NotifyOnNewWorkItem` / `-NotifyOnUpdatedWorkItem` | Cross-workstream notification into the channel of every workstream whose Persona tag is on the item |
| `<Prefix> Sync WS Groups to Team` (optional) | Every 10 minutes: mail group members → team, tags, optional access request mail |

Details and the designer fallback: [docs/Power-Automate-Flows.md](../docs/Power-Automate-Flows.md).

## Steps for the agent

1. Preconditions (ask the user, they cannot be checked by script):
   - The DLP policy of the environment allows Microsoft Teams, Azure DevOps, Office 365 Groups (and Office 365 Outlook if `AccessRequestRecipients` is set) together (same data group, "Business").
   - The user has a Power Automate premium license (the Azure DevOps connector is premium).
   - Connections exist in the environment (Power Automate > Connections): Microsoft Teams, Azure DevOps, Office 365 Groups, Office 365 Outlook. The Azure DevOps connection must be signed in with an account that can edit the work items.
2. Build: `python "./Setup Project/scripts/powerautomate/build_flows.py"`. It reads the IDs from phases 3 and 4 (or looks them up).
3. Dry run of the deployment: `python "./Setup Project/scripts/powerautomate/deploy_flows.py"`. Report per flow: create or update, number of differences, missing connections. Use `--connection <api>=<name>` if a specific connection must be used.
4. Ask for the confirmation, then `python "./Setup Project/scripts/powerautomate/deploy_flows.py" --apply`. New flows are created switched **off**.
5. Demo test (recommended before switching on): `build_flows.py --demo <slug>` builds `<Prefix> Workstream Status (DEMO)` that uses the real data of one workstream but posts into the test channel. Deploy it with `deploy_flows.py --apply --only WorkstreamStatus-DEMO`, then the user runs it once in Power Automate (Run) and answers the card in the test channel. Check that the status item was updated.
6. Switch on: `deploy_flows.py --apply --enable` (or switch them on in Power Automate). Then test the notification and the promotion: create a Risk in one workstream with the Persona of another workstream → within ~2 minutes the Risk is in its promote state and the other workstream's channel has a message.
7. If `deploy_flows.py` cannot create a flow (environment policy), fall back:
   - `WorkstreamStatus` and `SyncWSGroupsToTeam`: import `generated/flows/<Stem>/<Stem>.zip` via Power Automate > My flows > Import > Import package (Legacy), bind the connections, then switch the flow on.
   - `Notify*` and `Promote*` (native Azure DevOps trigger, ZIP import does not work): build them in the designer following docs/Power-Automate-Flows.md; the exact values are in `generated/flows/<Stem>/flow.json`.

## Notes

- Re-deploying replaces the whole definition of a flow with the same name (a backup of the previous one is written to `generated/flows/backup/`). Changes made by hand in the designer are overwritten – make them in the scripts or the configuration instead.
- The status flow cannot be saved in the new designer (its card template is intentionally not valid JSON); change it only through `build_flows.py`.
