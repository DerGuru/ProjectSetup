# Phase 4 – Microsoft Teams

Goal: one Teams team with one channel per workstream (+ test channel), the members of the workstream mail groups in the team, Azure DevOps tabs in every workstream channel and one tag per workstream.

Script: `Setup Project/scripts/teams/provision_teams.py` (idempotent; dry run without `--apply`). Needs phase 3 (Azure DevOps teams and status items are used for the tabs).

## Steps for the agent

1. Check the Graph login: `az account get-access-token --tenant <M365TenantId> --resource https://graph.microsoft.com --query expiresOn -o tsv`. If it fails, ask the user to run `az login --tenant <M365TenantId>`.
2. Dry run: `python "./Setup Project/scripts/teams/provision_teams.py"`. Summarize: team found or to be created, channels to create, members to add per mail group, tabs to add.
3. Ask for the confirmation, then `python "./Setup Project/scripts/teams/provision_teams.py" --apply`.
   - A new team needs up to a few minutes to provision. If the script says the team is not visible yet, wait two minutes and run it again.
   - If the Azure DevOps app tab cannot be created (the app is blocked in the tenant), the script falls back to website tabs. Report it.
4. Run the dry run again: every step must report `=`.
5. Manual step: Teams tags. The Azure CLI login has no permission for tags. Show the user the tag list (printed by the script, also in `generated/docs/Personas-and-Tags.md`): create each tag once in Teams (team > ... > Manage team > Tags) with at least one member. The group sync flow (phase 5) adds the remaining members of the mail group. Wait for the confirmation (or skip if `CreateWorkstreamTags = No`).
6. Report the channel list and the file `generated/teams-ids.json`.

## Notes

- Members are added through the Microsoft 365 group of the team. It can take some hours until they see the team in the Teams client; the group sync flow (Teams connector) is faster.
- The script never removes members, channels or tabs.
- Guests and accounts matching `ExcludedUpnPatterns` are skipped.
- Private channels are not used: the status card and the notifications are posted by the flow bot into standard channels.
