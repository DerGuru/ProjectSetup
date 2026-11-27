r"""
provision_teams.py - Microsoft Teams side of the project setup, idempotent.

Steps (in this order; all by default, or only the ones given as flags):
  team       find the team (TeamMode Existing) or create it (TeamMode Create) and add the owners
  channels   one standard channel per workstream (+ test channel)
  members    add the members of the workstream mail groups to the team (add only, never removes)
  tabs       Azure DevOps tabs per workstream channel (Workpackages, Risks, Blockers, Decisions, Status)
             + AdditionalChannelTabs; falls back to website tabs if the Azure DevOps app tab cannot be created
Writes generated/teams-ids.json (team, General channel, channel IDs) for the flow builder and the documents.

Teams tags cannot be managed with the Azure CLI login (Graph scope TeamworkTag.* is missing); the script lists
the tags to create by hand. The group sync flow keeps their members up to date.

Tokens: Microsoft Graph and Azure DevOps via `az account get-access-token` (your own login).
Without --apply: dry run (read only).

Usage:
  python "Setup Project/scripts/teams/provision_teams.py"            # dry run
  python "Setup Project/scripts/teams/provision_teams.py" --apply
  python "Setup Project/scripts/teams/provision_teams.py" --apply --members
"""
import os
import sys
import time
import urllib.parse
import uuid

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "common"))
from project_config import (load_config, graph_client, devops_client, GRAPH, ok, q, generated_path, read_json, write_json)  # noqa: E402

STEPS = ["team", "channels", "members", "tabs"]
CFG = load_config()
T = CFG["teams"]
D = CFG["devops"]
APPLY = "--apply" in sys.argv
G = graph_client(CFG)
DEV = devops_client(CFG)
IDS_PATH = generated_path(CFG, "teams-ids.json")
VSTS_APP = "com.microsoft.teamspace.tab.vsts"
WEB_APP = "com.microsoft.teamspace.tab.web"


def say(sym, msg):
    print(f"  {sym} {msg}")


def res(st, r):
    return "ok" if ok(st) else f"ERR {st}: {str(r)[:400]}"


# ---------------------------------------------------------------- team
def find_team():
    if T["teamGroupId"]:
        st, g = G.call("GET", f"{GRAPH}/groups/{T['teamGroupId']}?$select=id,displayName,resourceProvisioningOptions")
        if st != 200:
            raise SystemExit(f"TeamGroupId {T['teamGroupId']} not readable ({st}): {g}")
        return g
    flt = urllib.parse.quote(f"displayName eq '{T['teamName'].replace(chr(39), chr(39) * 2)}'")
    hits = G.list_all(f"{GRAPH}/groups?$filter={flt}&$select=id,displayName,resourceProvisioningOptions")
    hits = [h for h in hits if "Team" in (h.get("resourceProvisioningOptions") or [])]
    if len(hits) > 1:
        raise SystemExit(f"{len(hits)} teams named '{T['teamName']}'. Set TeamGroupId in Configuration.md.")
    return hits[0] if hits else None


def user_id(mail):
    st, u = G.call("GET", f"{GRAPH}/users/{q(mail)}?$select=id,displayName")
    return u["id"] if st == 200 else None


def step_team(ids):
    print("\n=== team ===")
    team = find_team()
    if team:
        say("=", f"{team['displayName']} ({team['id']})")
    elif T["mode"] == "Existing":
        raise SystemExit(f"Team '{T['teamName']}' not found. Check TeamName/TeamGroupId or set TeamMode to Create.")
    elif not APPLY:
        say("-", f"team '{T['teamName']}' would be created")
        return None
    else:
        body = {"template@odata.bind": f"{GRAPH}/teamsTemplates('standard')", "displayName": T["teamName"],
                "description": T["description"], "visibility": "Private"}
        st, txt, hdr = G.call("POST", f"{GRAPH}/teams", body, raw=True)
        if st != 202:
            raise SystemExit(f"Creating the team failed ({st}): {txt[:500]}")
        loc = hdr.get("Location") or hdr.get("location") or ""
        for _ in range(30):
            time.sleep(5)
            st, op = G.call("GET", f"{GRAPH}{loc}" if loc.startswith("/") else loc)
            if st == 200 and op.get("status") in ("succeeded", "failed"):
                break
        team = find_team()
        if not team:
            raise SystemExit("The team was requested but is not visible yet. Run the script again in a few minutes.")
        say("+", f"team {team['displayName']} ({team['id']})")
    ids["teamGroupId"] = team["id"]
    st, ch = G.call("GET", f"{GRAPH}/teams/{team['id']}/primaryChannel")
    if st == 200:
        ids["generalChannelId"] = ch["id"]
    owners = {o["id"] for o in G.list_all(f"{GRAPH}/groups/{team['id']}/owners?$select=id")}
    for mail in T["owners"]:
        uid = user_id(mail)
        if not uid:
            say("!", f"owner {mail} not found")
        elif uid in owners:
            say("=", f"owner {mail}")
        elif not APPLY:
            say("-", f"owner {mail} would be added")
        else:
            st, r = G.call("POST", f"{GRAPH}/groups/{team['id']}/owners/$ref", {"@odata.id": f"{GRAPH}/directoryObjects/{uid}"})
            G.call("POST", f"{GRAPH}/groups/{team['id']}/members/$ref", {"@odata.id": f"{GRAPH}/directoryObjects/{uid}"})
            say("+" if ok(st) else "!", f"owner {mail} " + res(st, r))
    return team["id"]


# ---------------------------------------------------------------- channels
def wanted_channels():
    out = [(w["areaName"], w["channelName"], f"Workstream {w['displayName']}") for w in CFG["workstreams"]]
    if T["testChannelName"]:
        out.append(("__test__", T["testChannelName"], "Tests and demos of the status card"))
    return out


def step_channels(team_id, ids):
    print("\n=== channels ===")
    have = {c["displayName"].lower(): c["id"] for c in G.list_all(f"{GRAPH}/teams/{team_id}/channels?$select=id,displayName")}
    chan = ids.setdefault("channels", {})
    for key, name, desc in wanted_channels():
        cid = have.get(name.lower())
        if cid:
            say("=", f"{name}")
        elif not APPLY:
            say("-", f"channel '{name}' would be created")
            continue
        else:
            st, r = G.call("POST", f"{GRAPH}/teams/{team_id}/channels", {"displayName": name, "description": desc, "membershipType": "standard"})
            say("+" if ok(st) else "!", f"channel {name} " + res(st, r))
            if not ok(st):
                continue
            cid = r["id"]
        if key == "__test__":
            ids["testChannelId"] = cid
        else:
            chan[key] = cid


# ---------------------------------------------------------------- members
def excluded(user):
    upn = (user.get("userPrincipalName") or "").lower()
    if not upn or user.get("userType") == "Guest":
        return True
    return any(p in upn for p in T["excludedUpnPatterns"])


def group_by_mail(mail):
    flt = urllib.parse.quote(f"mail eq '{mail}'")
    hits = G.list_all(f"{GRAPH}/groups?$filter={flt}&$select=id,displayName")
    return hits[0] if hits else None


def step_members(team_id, ids):
    print("\n=== members (mail groups -> team, add only) ===")
    groups = [(w, w["mailGroup"]) for w in CFG["workstreams"] if w["mailGroup"]]
    if not groups:
        say("=", "no mail groups configured")
        return
    in_team = {m["id"] for m in G.list_all(f"{GRAPH}/groups/{team_id}/members?$select=id")}
    in_team |= {o["id"] for o in G.list_all(f"{GRAPH}/groups/{team_id}/owners?$select=id")}
    gids = ids.setdefault("mailGroups", {})
    to_add = {}
    for w, mail in groups:
        g = group_by_mail(mail)
        if not g:
            say("!", f"{w['areaName']}: group {mail} not found")
            continue
        gids[w["areaName"]] = g["id"]
        users = [u for u in G.list_all(f"{GRAPH}/groups/{g['id']}/transitiveMembers/microsoft.graph.user?$select=id,displayName,userPrincipalName,userType")]
        add = [u for u in users if not excluded(u) and u["id"] not in in_team]
        for u in add:
            to_add[u["id"]] = u["displayName"]
        say("=" if not add else "-", f"{w['areaName']}: {len(users)} users, {len(add)} to add")
    if not to_add or not APPLY:
        return
    for uid, name in to_add.items():
        st, r = G.call("POST", f"{GRAPH}/groups/{team_id}/members/$ref", {"@odata.id": f"{GRAPH}/directoryObjects/{uid}"})
        say("+" if ok(st) else "!", f"{name} " + res(st, r))
    print("  Note: members added through the group can take some hours to show up in the Teams client.")


# ---------------------------------------------------------------- tabs
def devops_context():
    st, p = DEV.call("GET", f"{D['organizationUrl']}/_apis/projects/{q(D['project'])}")
    if st != 200:
        raise SystemExit(f"Azure DevOps project not readable ({st}). Run: az login --tenant {D['tenantId']}")
    st, t = DEV.call("GET", f"{D['organizationUrl']}/_apis/projects/{q(D['project'])}/teams?$top=500")
    teams = {x["name"]: x["id"] for x in t["value"]} if st == 200 else {}
    devops_ids = read_json(generated_path(CFG, "devops-ids.json"), {}) or {}
    return p["id"], teams, devops_ids.get("workstreamStatusItems", {})


def vsts_config(url):
    org = D["organizationUrl"]
    return {"entityId": str(uuid.uuid4()),
            "contentUrl": f"{org}/_integrationredirect/authenticationRedirect?&replyto={urllib.parse.quote(url + '?embedded=true', safe='')}",
            "websiteUrl": url + "?embedded=false"}


def step_tabs(team_id, ids):
    print("\n=== tabs ===")
    if not T["createChannelTabs"] and not T["additionalChannelTabs"]:
        say("=", "disabled in Configuration.md")
        return
    project_id, dev_teams, status_items = devops_context()
    org = D["organizationUrl"]
    if T["createChannelTabs"]:
        flt = urllib.parse.quote(f"teamsApp/id eq '{VSTS_APP}'")
        st, apps = G.call("GET", f"{GRAPH}/teams/{team_id}/installedApps?$expand=teamsApp&$filter={flt}")
        if st == 200 and not apps.get("value"):
            if APPLY:
                st, r = G.call("POST", f"{GRAPH}/teams/{team_id}/installedApps", {"teamsApp@odata.bind": f"{GRAPH}/appCatalogs/teamsApps/{VSTS_APP}"})
                say("+" if ok(st) else "!", "Azure DevOps app in the team " + (res(st, r) if ok(st) else f"could not be installed ({st}); website tabs are used instead"))
            else:
                say("-", "Azure DevOps app not installed in the team")
    for w in CFG["workstreams"]:
        cid = ids.get("channels", {}).get(w["areaName"])
        if not cid:
            say("!", f"{w['areaName']}: channel missing (step channels)")
            continue
        tid = dev_teams.get(w["areaName"])
        wanted = []
        if T["createChannelTabs"]:
            if not tid:
                say("!", f"{w['areaName']}: Azure DevOps team missing (run provision_devops.py)")
            else:
                base = f"{org}/{project_id}/_boards/board/t/{tid}"
                wanted += [("Workpackages", f"{base}/Stories"), ("Risks", f"{base}/Risks"), ("Blockers", f"{base}/Blockers"), ("Decisions", f"{base}/Decisions")]
            if status_items.get(w["areaName"]):
                wanted.append(("Status", f"{org}/{project_id}/_workitems/edit/{status_items[w['areaName']]}"))
            else:
                say("!", f"{w['areaName']}: status item unknown (run provision_devops.py --wsitems)")
        extra = [(x["name"], x["url"]) for x in T["additionalChannelTabs"]]
        have = {t["displayName"].lower() for t in G.list_all(f"{GRAPH}/teams/{team_id}/channels/{q(cid)}/tabs?$select=displayName")}
        missing = [(n, u, n not in [e[0] for e in extra]) for n, u in wanted + extra if n.lower() not in have]
        if not missing:
            say("=", f"{w['areaName']}: {len(wanted) + len(extra)} tabs")
            continue
        if not APPLY:
            say("-", f"{w['areaName']}: tabs missing {[m[0] for m in missing]}")
            continue
        for name, url, is_devops in missing:
            if is_devops:
                body = {"displayName": name, "teamsApp@odata.bind": f"{GRAPH}/appCatalogs/teamsApps/{VSTS_APP}", "configuration": vsts_config(url)}
                st, r = G.call("POST", f"{GRAPH}/teams/{team_id}/channels/{q(cid)}/tabs", body)
                if ok(st):
                    say("+", f"{w['areaName']}: {name}")
                    continue
                say("!", f"{w['areaName']}: {name} as Azure DevOps tab failed ({st}), using a website tab")
                url = url + "?embedded=false"
            body = {"displayName": name, "teamsApp@odata.bind": f"{GRAPH}/appCatalogs/teamsApps/{WEB_APP}",
                    "configuration": {"entityId": str(uuid.uuid4()), "contentUrl": url, "websiteUrl": url}}
            st, r = G.call("POST", f"{GRAPH}/teams/{team_id}/channels/{q(cid)}/tabs", body)
            say("+" if ok(st) else "!", f"{w['areaName']}: {name} (website) " + res(st, r))


# ---------------------------------------------------------------- main
def main():
    print(f"Mode: {'APPLY (writes)' if APPLY else 'DRY RUN (read only)'}  |  team '{T['teamName']}' ({T['mode']})")
    chosen = [s for s in STEPS if f"--{s}" in sys.argv] or STEPS
    ids = read_json(IDS_PATH, {}) or {}
    team_id = step_team(ids)
    if not team_id:
        print("\nDry run: the remaining steps need the team. Nothing was changed.")
        return
    if "channels" in chosen or "tabs" in chosen:
        step_channels(team_id, ids)
    if "members" in chosen:
        step_members(team_id, ids)
    if "tabs" in chosen:
        step_tabs(team_id, ids)
    write_json(IDS_PATH, ids)
    if T["createWorkstreamTags"]:
        print("\n=== tags (manual) ===")
        print("  Create these tags once in Teams (team > ... > Manage team > Tags), one member is enough;")
        print("  the group sync flow adds the other members of the mail group:")
        for w in CFG["workstreams"]:
            print(f"    - {w['areaName']}" + (f"  (members of {w['mailGroup']})" if w["mailGroup"] else "  (no mail group: maintain by hand)"))
    print(f"\nIDs written: {IDS_PATH}")
    print("Done." + ("" if APPLY else " Dry run: nothing was changed. Run again with --apply."))


if __name__ == "__main__":
    main()
