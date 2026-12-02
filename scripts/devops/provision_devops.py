r"""
provision_devops.py - provisions the Azure DevOps side of the project setup, idempotent.

Everything comes from Configuration.md (project URL, workstreams, field prefix, state model, aging days ...).
Token from `az account get-access-token` (your own login, no PAT).

Without --apply: dry run. Reads the project and prints what is missing; changes nothing.
With --apply: runs all stages in the order below, or only the stages given as flags.

Stages (in this order):
  process          check the process; if the project still uses a system process, create the inherited one
  extension        install the Personas extension (cross-workstream tagging), if enabled
  areas            one area path per workstream
  teams            one team per workstream, default area = its area (incl. sub areas)
  types            work item types Risk, Blocker, Decision, Workstream Status
  states           states of these types (state model of Configuration.md)
  fields           picklist fields RAG, Risk Probability, Escalated
  decisionfields   Decided On / Decided By on Decision
  ragicon          RAG icon field + rules (colored circle for dashboards)
  builtins         built-in fields (Description, Severity, Priority, Target Date, Assigned To)
  layout           form layout groups "Impact" / "Status"
  boards           backlog levels Risks / Blockers / Decisions
  iterations       backlog iteration for every team (boards need it)
  rootscope        root team sees all workstream areas (bundled boards)
  govboards        show the Risks/Blockers/Decisions boards on every team
  noepics          hide Epics/Features on every team (if enabled)
  boardcols        board columns = current states (all teams)
  anaqua           import type "Anaqua Item" (AQ fields, layout, Stories board mapping); only if AnaquaSyncEnabled = Yes
  agingstyles      card colors amber/red by days since the last state change
  wsitems          one living "Workstream Status" item per workstream
  queries          shared queries per workstream (open risks/blockers/decisions, status, completed stories)
  aggqueries       project-wide shared queries + "Everything" (input of the weekly report)
  dashboards       one status dashboard per workstream team + aggregated dashboard on the root team
  wiki             project wiki and the root pages of the weekly report and the handbook

Usage (from the workspace root):
  python "Setup Project/scripts/devops/provision_devops.py"                 # dry run
  python "Setup Project/scripts/devops/provision_devops.py" --apply         # everything
  python "Setup Project/scripts/devops/provision_devops.py" --apply --queries --dashboards
The stage anaqua belongs to the default run only when AnaquaSyncEnabled = Yes; with --anaqua it is requested explicitly
(skipped with a notice while the sync is disabled). The type name is AnaquaItemType.
Options: --allow-shared-process (continue although the process is used by other projects)
"""
import json
import os
import re
import sys
import time
import urllib.parse

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "common"))
from project_config import (load_config, devops_client, q, ok, state_names, generated_path, write_json, read_json)  # noqa: E402

STAGES = ["process", "extension", "areas", "teams", "types", "states", "fields", "decisionfields", "ragicon",
          "builtins", "layout", "boards", "iterations", "rootscope", "govboards", "noepics", "boardcols",
                    "anaqua", "agingstyles", "wsitems", "queries", "aggqueries", "dashboards", "wiki"]

CFG = load_config()
D = CFG["devops"]
ORG = D["organizationUrl"]
PROJECT = D["project"]
PURL = f"{ORG}/{urllib.parse.quote(PROJECT)}"
FP = CFG["project"]["shortName"]
F = {k: v["ref"] for k, v in D["fields"].items()}
FN = {k: v["name"] for k, v in D["fields"].items()}
WS = CFG["workstreams"]
WORKSTREAMS = [w["areaName"] for w in WS]
ROOT_TEAM = D["rootTeamName"]
QFOLDER = D["queryFolder"]
APPLY = "--apply" in sys.argv
API = devops_client(CFG)
AGILE_TYPE_ID = "adcc42ab-9882-485e-a3ed-7678f01f66bc"


def api(method, url, body=None, api_version="7.1", ctype="application/json", etag=None):
    headers = {"If-Match": etag} if etag else None
    return API.call(method, url, body, api_version=api_version, ctype=ctype, headers=headers)


def say(sym, msg):
    print(f"  {sym} {msg}")


def res(st, r):
    return "ok" if ok(st) else f"ERR {st}: {r}"


# ---------------------------------------------------------------- discovery
def discover():
    print(f"=== Discovery: {D['url']} ===")
    st, pr = api("GET", f"{ORG}/_apis/projects/{q(PROJECT)}?includeCapabilities=true")
    if st != 200:
        raise SystemExit(f"Project not readable ({st}). Check ProjectUrl and run: az login --tenant {D['tenantId']}\n{pr}")
    st, procs = api("GET", f"{ORG}/_apis/work/processes?$expand=projects")
    if st != 200:
        raise SystemExit(f"Reading processes failed ({st}): {procs}")
    ours = None
    for p in procs["value"]:
        names = [x["name"] for x in p.get("projects", [])]
        if PROJECT in names:
            ours = {"name": p["name"], "typeId": p["typeId"], "customizationType": p.get("customizationType"),
                    "parent": p.get("parentProcessTypeId"), "projects": names}
    if not ours:
        raise SystemExit("Process of the project not found.")
    ours["projectId"] = pr["id"]
    ours["all"] = procs["value"]
    print(f"Project id:   {pr['id']}")
    print(f"Process:      {ours['name']} ({ours['customizationType']}), used by {len(ours['projects'])} project(s): {', '.join(ours['projects'])}")
    return ours


def process_ready(info):
    if info["customizationType"] == "system":
        return False
    return True


# ---------------------------------------------------------------- stage: process
def stage_process(info):
    print("\n=== process ===")
    if info["customizationType"] != "system":
        if info["parent"] != AGILE_TYPE_ID:
            say("!", f"Process '{info['name']}' is not based on Agile. The setup assumes Agile (User Story); continue at your own risk.")
        if info["name"] != D["processName"]:
            say("=", f"Project uses the inherited process '{info['name']}' (configured name '{D['processName']}' is not needed).")
        else:
            say("=", f"Project uses the inherited process '{info['name']}'")
        if len(info["projects"]) > 1 and "--allow-shared-process" not in sys.argv:
            raise SystemExit(f"Stop: the process '{info['name']}' is used by {len(info['projects'])} projects; every change would affect all "
                             "of them. Give this project its own inherited process, or run with --allow-shared-process.")
        return True
    if info["typeId"] != AGILE_TYPE_ID:
        raise SystemExit(f"The project uses the system process '{info['name']}'. The setup needs Agile (or an inherited Agile process).")
    existing = next((p for p in info["all"] if p["name"] == D["processName"]), None)
    if existing:
        say("=", f"Inherited process '{D['processName']}' exists")
    elif APPLY:
        st, r = api("POST", f"{ORG}/_apis/work/processes",
                    {"name": D["processName"], "parentProcessTypeId": AGILE_TYPE_ID,
                     "description": f"Inherited Agile process of {CFG['project']['name']} (project setup)"})
        say("+" if ok(st) else "!", f"Inherited process '{D['processName']}' " + res(st, r))
    print("\n  MANUAL STEP: switch the project to the inherited process, then run this script again:\n"
          f"  Organization settings > Boards > Process > Agile > Projects > '{PROJECT}' > Change process > '{D['processName']}'\n"
          f"  ({ORG}/_settings/process)")
    return False


# ---------------------------------------------------------------- stage: extension
PERSONAS = ("agile-extensions", "personas")


def stage_extension(_info):
    print("\n=== extension (Personas) ===")
    if not D["installPersonasExtension"]:
        say("=", "disabled in Configuration.md")
        return
    org = D["organization"]
    url = f"https://extmgmt.dev.azure.com/{org}/_apis/extensionmanagement/installedextensionsbyname/{PERSONAS[0]}/{PERSONAS[1]}"
    st, r = api("GET", url, api_version="7.1-preview.1")
    if st == 200:
        say("=", "Personas extension installed")
        return
    if not APPLY:
        say("-", "Personas extension missing")
        return
    st, r = api("POST", url, api_version="7.1-preview.1")
    say("+" if ok(st) else "!", "Personas extension " + (res(st, r) if ok(st) else
        f"could not be installed ({st}); install it by hand: https://marketplace.visualstudio.com/items?itemName={PERSONAS[0]}.{PERSONAS[1]}"))


# ---------------------------------------------------------------- stage: areas / teams
def stage_areas(_info):
    print("\n=== areas ===")
    base = f"{PURL}/_apis/wit/classificationnodes/areas"
    st, root = api("GET", f"{base}?$depth=1")
    have = {c["name"] for c in (root.get("children") or [])} if st == 200 else set()
    for ws in WORKSTREAMS:
        if ws in have:
            say("=", ws)
        elif not APPLY:
            say("-", f"{ws} missing")
        else:
            st, r = api("POST", base, {"name": ws})
            say("+" if ok(st) else "!", f"{ws} " + res(st, r))


def get_teams():
    st, teams = api("GET", f"{ORG}/_apis/projects/{q(PROJECT)}/teams?$top=500")
    if st != 200:
        raise SystemExit(f"Reading teams failed ({st}): {teams}")
    return {t["name"]: t["id"] for t in teams["value"]}


def stage_teams(_info):
    print("\n=== teams ===")
    have = get_teams()
    if ROOT_TEAM not in have:
        say("!", f"Root team '{ROOT_TEAM}' not found (RootTeamName in Configuration.md); existing: {', '.join(sorted(have))}")
    for w in WS:
        ws = w["areaName"]
        if ws not in have:
            if not APPLY:
                say("-", f"team {ws} missing")
                continue
            st, r = api("POST", f"{ORG}/_apis/projects/{q(PROJECT)}/teams",
                        {"name": ws, "description": f"Workstream {w['displayName']}"})
            say("+" if ok(st) else "!", f"team {ws} " + res(st, r))
            if not ok(st):
                continue
            have[ws] = r["id"]
            time.sleep(1)
        area = f"{PROJECT}\\{ws}"
        base = f"{PURL}/{have[ws]}/_apis/work/teamsettings/teamfieldvalues"
        st, cur = api("GET", base)
        want = {"defaultValue": area, "values": [{"value": area, "includeChildren": True}]}
        if st == 200 and cur.get("defaultValue") == area and [(v["value"], v["includeChildren"]) for v in cur["values"]] == [(area, True)]:
            say("=", f"team {ws}: area ok")
        elif not APPLY:
            say("-", f"team {ws}: default area not yet '{area}'")
        else:
            st, r = api("PATCH", base, want)
            say("+" if ok(st) else "!", f"team {ws}: area {area} " + res(st, r))


# ---------------------------------------------------------------- stage: types
TYPES = [
    {"name": "Risk", "color": "cc293d", "icon": "icon_flame"},
    {"name": "Blocker", "color": "f2900d", "icon": "icon_traffic_cone"},
    {"name": "Decision", "color": "5688e0", "icon": "icon_government"},
    {"name": "Workstream Status", "color": "60af49", "icon": "icon_chart"},
]
TYPE_NAMES = [t["name"] for t in TYPES]


def existing_types(pid):
    st, wits = api("GET", f"{ORG}/_apis/work/processes/{pid}/workitemtypes")
    if st != 200:
        raise SystemExit(f"Reading work item types failed ({st}): {wits}")
    return {w["name"]: w["referenceName"] for w in wits["value"]}


def stage_types(info):
    print("\n=== types ===")
    pid = info["typeId"]
    have = existing_types(pid)
    for t in TYPES:
        if t["name"] in have:
            say("=", f"{t['name']} ({have[t['name']]})")
            continue
        if not APPLY:
            say("-", f"{t['name']} missing")
            continue
        st, r = api("POST", f"{ORG}/_apis/work/processes/{pid}/workitemtypes", dict(t, isDisabled=False))
        say("+" if ok(st) else "!", f"{t['name']} " + (r["referenceName"] if ok(st) else res(st, r)))
        time.sleep(1)


# ---------------------------------------------------------------- stage: states
_CAT_RANK = {"Proposed": 0, "InProgress": 1, "Resolved": 2, "Completed": 3, "Removed": 4}


def _states(base):
    st, s = api("GET", base)
    return s["value"] if st == 200 else []


def stage_states(info):
    # Only ONE Completed state per type is possible, therefore outcomes are InProgress states and a single
    # "Closed" is the end state. States that are not in the model are removed (with propagation waits).
    print("\n=== states ===")
    pid = info["typeId"]
    have = existing_types(pid)
    for tname in TYPE_NAMES:
        if tname not in have:
            say("!", f"{tname}: type missing (stage types)")
            continue
        targets = [(s["name"], s["category"], s["color"]) for s in CFG["stateModel"][tname]]
        base = f"{ORG}/_apis/work/processes/{pid}/workitemtypes/{have[tname]}/states"
        target_by_name = {t[0]: t for t in targets}
        cur = _states(base)
        wrong = [s for s in cur if not (s["name"] in target_by_name and s["stateCategory"] == target_by_name[s["name"]][1])]
        keep = {s["name"] for s in cur} - {w["name"] for w in wrong}
        missing = [t for t in targets if t[0] not in keep]
        if not APPLY:
            say("=" if not wrong and not missing else "-", f"{tname}: " + ", ".join(f"{s['name']}[{s['stateCategory']}]" for s in sorted(cur, key=lambda x: x.get("order", 0)))
                + (f"  -> remove {[w['name'] for w in wrong]}" if wrong else "") + (f"  -> add {[m[0] for m in missing]}" if missing else ""))
            continue
        for s in wrong:
            api("DELETE", f"{base}/{s['id']}")
            for _ in range(10):
                time.sleep(1.2)
                if s["name"] not in [x["name"] for x in _states(base)]:
                    break
            say("-", f"{tname}: {s['name']} removed")
        cur_names = {x["name"] for x in _states(base)}
        for nm, cat, color in sorted(targets, key=lambda t: _CAT_RANK[t[1]]):
            if nm in cur_names:
                continue
            st, r = api("POST", base, {"name": nm, "stateCategory": cat, "color": color})
            if ok(st):
                for _ in range(10):
                    time.sleep(1.2)
                    if nm in [x["name"] for x in _states(base)]:
                        break
            say("+" if ok(st) else "!", f"{tname}: {nm}[{cat}] " + res(st, r))
        say("=", f"{tname}: states match the model")


# ---------------------------------------------------------------- stage: fields
PICKLISTS = {
    FN["rag"]: ["Green", "Amber", "Red"],
    FN["riskProbability"]: ["Low", "Medium", "High"],
    FN["escalated"]: CFG["statusReporting"]["escalationLevels"],
}
PICK_FIELDS = {  # key -> (picklist name, [(type, required, default)])
    "rag": (FN["rag"], [("Workstream Status", True, "Green")]),
    "riskProbability": (FN["riskProbability"], [("Risk", False, None)]),
    "escalated": (FN["escalated"], [("Blocker", False, PICKLISTS[FN["escalated"]][0]), ("Decision", False, PICKLISTS[FN["escalated"]][0])]),
}


def _type_fields(pid, wref):
    st, r = api("GET", f"{ORG}/_apis/work/processes/{pid}/workItemTypes/{wref}/fields")
    return {f.get("referenceName") for f in (r["value"] if st == 200 else [])}


def _attach(pid, have, tname, ref, label, required=False, default=None):
    wref = have.get(tname)
    if not wref:
        say("!", f"{tname}: type missing")
        return
    if ref in _type_fields(pid, wref):
        say("=", f"{label} on {tname}")
        return
    if not APPLY:
        say("-", f"{label} not yet on {tname}")
        return
    body = {"referenceName": ref, "required": required}
    if default:
        body["defaultValue"] = default
    st, r = api("POST", f"{ORG}/_apis/work/processes/{pid}/workItemTypes/{wref}/fields", body)
    say("+" if ok(st) else "!", f"{label} -> {tname} " + res(st, r))
    time.sleep(1.2)


def _org_field(ref, body):
    st, _ = api("GET", f"{ORG}/_apis/wit/fields/{ref}")
    if st == 200:
        say("=", f"field {body['name']} ({ref})")
        return True
    if not APPLY:
        say("-", f"field {body['name']} ({ref}) missing")
        return False
    st, r = api("POST", f"{ORG}/_apis/wit/fields", body)
    say("+" if ok(st) else "!", f"field {body['name']} ({ref}) " + res(st, r))
    time.sleep(1.5)
    return ok(st)


def stage_fields(info):
    print("\n=== fields ===")
    pid = info["typeId"]
    st, lists = api("GET", f"{ORG}/_apis/work/processes/lists")
    have_lists = {x["name"]: x["id"] for x in lists["value"]} if st == 200 else {}
    list_id = {}
    for name, items in PICKLISTS.items():
        if name in have_lists:
            list_id[name] = have_lists[name]
            st, cur = api("GET", f"{ORG}/_apis/work/processes/lists/{have_lists[name]}")
            cur_items = cur.get("items", []) if st == 200 else items
            if cur_items != items:
                if APPLY:
                    st, r = api("PUT", f"{ORG}/_apis/work/processes/lists/{have_lists[name]}",
                                {"id": have_lists[name], "name": name, "type": "String", "items": items, "isSuggested": False})
                    say("+" if ok(st) else "!", f"picklist {name}: items {items} " + res(st, r))
                else:
                    say("-", f"picklist {name}: items {cur_items} -> {items}")
            else:
                say("=", f"picklist {name}")
        elif not APPLY:
            say("-", f"picklist {name} missing")
        else:
            st, r = api("POST", f"{ORG}/_apis/work/processes/lists", {"name": name, "type": "String", "items": items, "isSuggested": False})
            list_id[name] = r["id"] if ok(st) else None
            say("+" if ok(st) else "!", f"picklist {name} " + res(st, r))
    have = existing_types(pid)
    for key, (plname, assigns) in PICK_FIELDS.items():
        ref = F[key]
        exists = _org_field(ref, {"name": FN[key], "referenceName": ref, "type": "string", "usage": "workItem", "readOnly": False,
                                  "isPicklist": True, "isPicklistSuggested": False, "picklistId": list_id.get(plname)})
        if exists or APPLY:
            for tname, required, default in assigns:
                _attach(pid, have, tname, ref, FN[key], required, default)


def stage_decisionfields(info):
    # Optional fields to record date and person once a decision is Accepted/Declined (no rule: ADO rules cannot
    # be applied reliably on the web form's create path).
    print("\n=== decisionfields ===")
    pid = info["typeId"]
    have = existing_types(pid)
    for key, ftype in (("decidedOn", "dateTime"), ("decidedBy", "identity")):
        body = {"name": FN[key], "referenceName": F[key], "type": ftype, "usage": "workItem", "readOnly": False}
        if ftype == "identity":
            body["isIdentity"] = True
        if _org_field(F[key], body) or APPLY:
            _attach(pid, have, "Decision", F[key], FN[key])


RAG_ICON_MAP = {"Green": "🟢", "Amber": "🟡", "Red": "🔴"}


def stage_ragicon(info):
    # The "Query Results" dashboard widget shows raw field values only; a second field mirrors the RAG as emoji.
    print("\n=== ragicon ===")
    pid = info["typeId"]
    ref = F["ragIcon"]
    exists = _org_field(ref, {"name": FN["ragIcon"], "referenceName": ref, "type": "string", "usage": "workItem", "readOnly": False})
    have = existing_types(pid)
    if not (exists or APPLY) or "Workstream Status" not in have:
        return
    _attach(pid, have, "Workstream Status", ref, FN["ragIcon"], False, "🟢")
    wref = have["Workstream Status"]
    rbase = f"{ORG}/_apis/work/processes/{pid}/workItemTypes/{wref}/rules"
    st, cur = api("GET", rbase, api_version="7.1-preview.2")
    names = {r["name"] for r in cur["value"]} if st == 200 else set()
    for rag, icon in RAG_ICON_MAP.items():
        rname = f"RAG Icon: {rag}"
        if rname in names:
            say("=", f"rule {rname}")
            continue
        if not APPLY:
            say("-", f"rule {rname} missing")
            continue
        body = {"name": rname, "conditions": [{"conditionType": "when", "field": F["rag"], "value": rag}],
                "actions": [{"actionType": "copyValue", "targetField": ref, "value": icon}], "isDisabled": False}
        st, r = api("POST", rbase, body, api_version="7.1-preview.2")
        say("+" if ok(st) else "!", f"rule {rname} " + res(st, r))
        time.sleep(1)
    if not APPLY:
        return
    # Backfill existing items (rules fire on the next save only)
    st, r = api("POST", f"{PURL}/_apis/wit/wiql", {"query": "SELECT [System.Id] FROM WorkItems WHERE [System.TeamProject] = @project AND [System.WorkItemType] = 'Workstream Status'"})
    ids = [w["id"] for w in r.get("workItems", [])] if st == 200 else []
    if not ids:
        return
    st, batch = api("POST", f"{PURL}/_apis/wit/workitemsbatch", {"ids": ids, "fields": [F["rag"], ref]})
    for w in (batch["value"] if st == 200 else []):
        icon = RAG_ICON_MAP.get(w["fields"].get(F["rag"]))
        if icon and w["fields"].get(ref) != icon:
            st, r = api("PATCH", f"{PURL}/_apis/wit/workitems/{w['id']}", [{"op": "add", "path": f"/fields/{ref}", "value": icon}],
                        ctype="application/json-patch+json")
            say("+" if ok(st) else "!", f"#{w['id']} icon {icon} " + res(st, r))


BUILTIN_PLAN = {
    "Risk": ["System.Description", "Microsoft.VSTS.Common.Severity", "System.AssignedTo", "Microsoft.VSTS.Scheduling.TargetDate"],
    "Blocker": ["System.Description", "Microsoft.VSTS.Common.Severity", "System.AssignedTo", "Microsoft.VSTS.Scheduling.TargetDate"],
    "Decision": ["System.Description", "Microsoft.VSTS.Common.Priority", "System.AssignedTo", "Microsoft.VSTS.Scheduling.TargetDate"],
    "Workstream Status": ["System.Description"],
}


def stage_builtins(info):
    print("\n=== builtins ===")
    pid = info["typeId"]
    have = existing_types(pid)
    for tname, refs in BUILTIN_PLAN.items():
        for ref in refs:
            _attach(pid, have, tname, ref, ref)


# A field attached to a type is NOT shown in the form automatically; it needs a control in a layout group.
LAYOUT_PLAN = {
    "Risk": ("Impact", [(F["riskProbability"], "Probability"), ("Microsoft.VSTS.Common.Severity", "Severity"),
                        ("Microsoft.VSTS.Scheduling.TargetDate", "Target Date")]),
    "Blocker": ("Impact", [(F["escalated"], "Escalated"), ("Microsoft.VSTS.Common.Severity", "Severity"),
                           ("Microsoft.VSTS.Scheduling.TargetDate", "Target Date")]),
    "Decision": ("Impact", [(F["escalated"], "Escalated"), ("Microsoft.VSTS.Common.Priority", "Priority"),
                            ("Microsoft.VSTS.Scheduling.TargetDate", "Target Date"), (F["decidedOn"], "Decided On"),
                            (F["decidedBy"], "Decided By")]),
    "Workstream Status": ("Status", [(F["rag"], "RAG")]),
}


def _ensure_layout_group(pid, have, tname, glabel, fields):
    if tname not in have:
        say("!", f"{tname}: type missing")
        return
    lbase = f"{ORG}/_apis/work/processes/{pid}/workItemTypes/{have[tname]}/layout"
    st, layout = api("GET", lbase)
    if st != 200:
        say("!", f"{tname}: layout ERR {st}")
        return
    existing, details, group_id = set(), None, None
    for p in layout.get("pages", []):
        if p.get("label") == "Details":
            details = p
        for s in p.get("sections", []):
            for g in s.get("groups", []):
                for c in g.get("controls", []):
                    if c.get("id"):
                        existing.add(c["id"])
                if p.get("label") == "Details" and g.get("label") == glabel:
                    group_id = g.get("id")
    todo = [(r, lbl) for r, lbl in fields if r not in existing]
    if not todo:
        say("=", f"{tname}: group '{glabel}' complete")
        return
    if not APPLY:
        say("-", f"{tname}: add {[lbl for _, lbl in todo]} to group '{glabel}'")
        return
    if not group_id:
        st, g = api("POST", f"{lbase}/pages/{details['id']}/sections/{details['sections'][0]['id']}/groups", {"label": glabel, "visible": True})
        if not ok(st):
            say("!", f"{tname}: group '{glabel}' " + res(st, g))
            return
        group_id = g["id"]
        time.sleep(1.2)
    for ref, label in todo:
        st, r = api("POST", f"{lbase}/groups/{group_id}/controls", {"id": ref, "label": label, "visible": True})
        say("+" if ok(st) else "!", f"{tname}: {label} " + res(st, r))
        time.sleep(1.2)


def stage_layout(info):
    print("\n=== layout ===")
    pid = info["typeId"]
    have = existing_types(pid)
    for tname, (glabel, fields) in LAYOUT_PLAN.items():
        _ensure_layout_group(pid, have, tname, glabel, fields)


# ---------------------------------------------------------------- boards
# Azure DevOps allows at most 5 portfolio backlog levels per process: Epics + Features + these 3.
BOARD_LEVELS = {"Risk": ("Risks", "cc293d"), "Blocker": ("Blockers", "f2900d"), "Decision": ("Decisions", "5688e0")}


def stage_boards(info):
    print("\n=== boards ===")
    pid = info["typeId"]
    beh_url = f"{ORG}/_apis/work/processes/{pid}/behaviors"
    st, cur = api("GET", beh_url)
    have_beh = {b["name"]: b["referenceName"] for b in cur["value"]} if st == 200 else {}
    have = existing_types(pid)
    for tname, (bname, color) in BOARD_LEVELS.items():
        bref = have_beh.get(bname)
        if not bref:
            if not APPLY:
                say("-", f"backlog level {bname} missing")
                continue
            st, r = api("POST", beh_url, {"name": bname, "color": color, "inherits": "System.PortfolioBacklogBehavior"}, api_version="7.1-preview.2")
            if not ok(st):
                say("!", f"backlog level {bname} " + res(st, r))
                continue
            bref = r["referenceName"]
            say("+", f"backlog level {bname}")
            time.sleep(1.2)
        else:
            say("=", f"backlog level {bname}")
        if tname not in have:
            continue
        assoc = f"{ORG}/_apis/work/processes/{pid}/workItemTypesBehaviors/{have[tname]}/behaviors"
        st, c = api("GET", assoc, api_version="7.1-preview.1")
        if bref in ({x["behavior"]["id"] for x in c["value"]} if st == 200 else set()):
            say("=", f"{tname} on {bname}")
        elif not APPLY:
            say("-", f"{tname} not yet on {bname}")
        else:
            st, r = api("POST", assoc, {"behavior": {"id": bref}, "isDefault": True}, api_version="7.1-preview.1")
            say("+" if ok(st) else "!", f"{tname} -> {bname} " + res(st, r))
            time.sleep(1.2)


def _team_ids():
    have = get_teams()
    return {n: i for n, i in have.items() if n in WORKSTREAMS or n == ROOT_TEAM}


def stage_iterations(_info):
    # Without a valid backlog iteration the board API fails (TF400497).
    print("\n=== iterations ===")
    st, node = api("GET", f"{PURL}/_apis/wit/classificationnodes/iterations")
    root = node.get("identifier") if st == 200 else None
    if not root:
        say("!", f"root iteration not found ({st})")
        return
    zero = "00000000-0000-0000-0000-000000000000"
    for tname, tid in _team_ids().items():
        base = f"{PURL}/{tid}/_apis/work/teamsettings"
        st, s = api("GET", base)
        cur = (s.get("backlogIteration") or {}).get("id") if st == 200 else None
        if cur and cur != zero:
            say("=", f"{tname}: backlog iteration ok")
        elif not APPLY:
            say("-", f"{tname}: backlog iteration missing")
        else:
            st, r = api("PATCH", base, {"backlogIteration": root})
            say("+" if ok(st) else "!", f"{tname}: backlog iteration " + res(st, r))


def stage_rootscope(_info):
    print("\n=== rootscope ===")
    tid = _team_ids().get(ROOT_TEAM)
    if not tid:
        say("!", f"root team '{ROOT_TEAM}' not found")
        return
    base = f"{PURL}/{tid}/_apis/work/teamsettings/teamfieldvalues"
    st, cur = api("GET", base)
    if st != 200:
        say("!", res(st, cur))
        return
    have = {v["value"] for v in cur["values"]}
    want = {PROJECT} | {f"{PROJECT}\\{ws}" for ws in WORKSTREAMS}
    missing = want - have
    if not missing:
        say("=", "all workstream areas in the root team's scope")
    elif not APPLY:
        say("-", f"missing in root team scope: {sorted(missing)}")
    else:
        values = [{"value": v, "includeChildren": v != PROJECT} for v in sorted(want | have)]
        st, r = api("PATCH", base, {"defaultValue": cur.get("defaultValue", PROJECT), "values": values})
        say("+" if ok(st) else "!", f"root team scope +{sorted(missing)} " + res(st, r))


def _set_backlog_visibility(title, target):
    print(f"\n=== {title} ===")
    for tname, tid in _team_ids().items():
        base = f"{PURL}/{tid}/_apis/work/teamsettings"
        st, s = api("GET", base)
        if st != 200:
            say("!", f"{tname}: settings ERR {st}")
            continue
        bv = dict(s.get("backlogVisibilities", {}))
        changed = [k for k, v in target.items() if bv.get(k) is not v]
        if not changed:
            say("=", tname)
        elif not APPLY:
            say("-", f"{tname}: {changed}")
        else:
            bv.update({k: target[k] for k in changed})
            st, r = api("PATCH", base, {"backlogVisibilities": bv})
            say("+" if ok(st) else "!", f"{tname}: {changed} " + res(st, r))


def stage_govboards(info):
    st, beh = api("GET", f"{ORG}/_apis/work/processes/{info['typeId']}/behaviors")
    names = {b[0] for b in BOARD_LEVELS.values()}
    gov = {b["referenceName"] for b in beh["value"] if b["name"] in names} if st == 200 else set()
    _set_backlog_visibility("govboards (Risks/Blockers/Decisions visible)", {k: True for k in gov})


def stage_noepics(_info):
    if not D["hideEpicsAndFeatures"]:
        print("\n=== noepics ===\n  = disabled in Configuration.md")
        return
    _set_backlog_visibility("noepics (Epics/Features hidden)", {"Microsoft.EpicCategory": False, "Microsoft.FeatureCategory": False})


def stage_boardcols(info):
    # Board columns are generated once per team when the board is initialized and are not updated when states are
    # added later. This stage inserts missing columns in state order and keeps the settings of existing columns.
    print("\n=== boardcols ===")
    pid = info["typeId"]
    have = existing_types(pid)
    teams = _team_ids()
    for tname, (bname, _c) in BOARD_LEVELS.items():
        if tname not in have:
            continue
        st, sts = api("GET", f"{ORG}/_apis/work/processes/{pid}/workitemtypes/{have[tname]}/states")
        if st != 200:
            continue
        ordered = sorted(sts["value"], key=lambda x: (_CAT_RANK[x["stateCategory"]], x.get("order", 0)))
        cat = {s["name"]: s["stateCategory"] for s in ordered}
        order = [s["name"] for s in ordered]
        for team, tid in teams.items():
            base = f"{PURL}/{tid}/_apis/work/boards/{bname}/columns"
            st, cols = api("GET", base)
            if st != 200:
                say("!", f"{team}/{bname}: columns ERR {st} (run stage iterations first)")
                continue
            by_state = {c["stateMappings"][tname]: c for c in cols["value"] if tname in c.get("stateMappings", {})}
            missing = [n for n in order if n not in by_state]
            if not missing:
                say("=", f"{team}/{bname}")
                continue
            if not APPLY:
                say("-", f"{team}/{bname}: columns missing {missing}")
                continue
            new_cols = []
            for n in order:
                if n in by_state:
                    new_cols.append(by_state[n])
                    continue
                ctype = "incoming" if cat[n] == "Proposed" else ("outgoing" if cat[n] == "Completed" else "inProgress")
                col = {"name": n, "stateMappings": {tname: n}, "columnType": ctype, "itemLimit": 5 if ctype == "inProgress" else 0}
                if ctype == "inProgress":
                    col.update(isSplit=False, description="")
                new_cols.append(col)
            st, r = api("PUT", base, new_cols)
            say("+" if ok(st) else "!", f"{team}/{bname}: +{missing} " + res(st, r))


# ---------------------------------------------------------------- stage: anaqua
# Import type for the Anaqua Project Tracker (optional, CFG["anaqua"]). It sits on the regular Stories board
# (requirement backlog, uses none of the 5 portfolio slots). The default states of a custom type (New/Active/Closed)
# equal the visible User Story states, so the board columns map by name. The finer Anaqua status is kept in AQStatus.
# The AQ fields are organization-wide and independent of the project short name.
ANAQUA_TYPE = {"color": "b4009e", "icon": "icon_clipboard"}
ANAQUA_FIELDS = {"AQID": "Custom.AQID", "AQStatus": "Custom.AQStatus", "AQAssignedTo": "Custom.AQAssignedTo",
                 "AQItemType": "Custom.AQItemType", "AQModified": "Custom.AQModified"}
ANAQUA_BUILTINS = ["System.Description", "Microsoft.VSTS.Scheduling.DueDate", "Microsoft.VSTS.Common.Priority"]
ANAQUA_LAYOUT = ("Anaqua", [("Custom.AQID", "AQID"), ("Custom.AQStatus", "AQStatus"), ("Custom.AQAssignedTo", "AQ Assigned To"),
                            ("Custom.AQItemType", "AQ Item Type"), ("Microsoft.VSTS.Scheduling.DueDate", "Due Date"),
                            ("Microsoft.VSTS.Common.Priority", "Priority"), ("Custom.AQModified", "AQ Modified")])
REQUIREMENT_BEHAVIOR = "System.RequirementBacklogBehavior"
ANAQUA_COLTYPE_STATE = {"incoming": "New", "inProgress": "Active", "outgoing": "Closed"}


def stage_anaqua(info):
    print("\n=== anaqua ===")
    pid = info["typeId"]
    tname = CFG["anaqua"]["itemType"]
    have = existing_types(pid)
    if tname in have:
        say("=", f"{tname} ({have[tname]})")
    elif not APPLY:
        say("-", f"{tname} missing (fields, layout and Stories board would follow)")
        return
    else:
        st, r = api("POST", f"{ORG}/_apis/work/processes/{pid}/workitemtypes", dict(name=tname, isDisabled=False, **ANAQUA_TYPE))
        if not ok(st):
            say("!", f"{tname} " + res(st, r))
            return
        say("+", f"{tname} ({r['referenceName']})")
        time.sleep(2)
        have = existing_types(pid)
    wref = have[tname]
    st, s = api("GET", f"{ORG}/_apis/work/processes/{pid}/workitemtypes/{wref}/states")
    states = [x["name"] for x in s["value"]] if st == 200 else []
    say("=", f"states: {states}")

    for fname, ref in ANAQUA_FIELDS.items():
        exists = _org_field(ref, {"name": fname, "referenceName": ref, "type": "string", "usage": "workItem", "readOnly": False})
        if exists or APPLY:
            _attach(pid, have, tname, ref, fname)
    for ref in ANAQUA_BUILTINS:
        _attach(pid, have, tname, ref, ref)
    _ensure_layout_group(pid, have, tname, *ANAQUA_LAYOUT)

    assoc = f"{ORG}/_apis/work/processes/{pid}/workItemTypesBehaviors/{wref}/behaviors"
    st, c = api("GET", assoc, api_version="7.1-preview.1")
    if REQUIREMENT_BEHAVIOR in ({x["behavior"]["id"] for x in c["value"]} if st == 200 else set()):
        say("=", f"{tname} on the Stories board")
    elif not APPLY:
        say("-", f"{tname} not yet on the Stories board")
    else:
        st, r = api("POST", assoc, {"behavior": {"id": REQUIREMENT_BEHAVIOR}, "isDefault": False}, api_version="7.1-preview.1")
        say("+" if ok(st) else "!", f"{tname} -> Stories board " + res(st, r))
        time.sleep(2)

    # The type assignment writes placeholder mappings into every column; align them per team with the User Story
    # state of the same column (legacy columns without such a state, e.g. "Resolved", follow the column type).
    for team, tid in get_teams().items():
        base = f"{PURL}/{tid}/_apis/work/boards/Stories/columns"
        st, cols = api("GET", base)
        if st != 200:
            say("!", f"{team}: Stories columns ERR {st}: {cols}")
            continue
        new_cols, changed = [], []
        for col in cols["value"]:
            us_state = col["stateMappings"].get("User Story")
            target = us_state if us_state in states else ANAQUA_COLTYPE_STATE.get(col["columnType"])
            if col["stateMappings"].get(tname) != target:
                col = dict(col, stateMappings=dict(col["stateMappings"], **{tname: target}))
                changed.append(col["name"])
            new_cols.append(col)
        if not changed:
            say("=", f"{team}: Stories columns ok")
        elif not APPLY:
            say("-", f"{team}: Stories columns to align: {changed}")
        else:
            st, r = api("PUT", base, new_cols)
            say("+" if ok(st) else "!", f"{team}: Stories columns aligned {changed} " + res(st, r))
            time.sleep(0.5)

AGING_COLORS = {"red": ("#CC293D", "#FFFFFF"), "amber": ("#FBBC3D", "#3B3A39")}


def _aging_rule(state, days, level):
    bg, title = AGING_COLORS[level]
    value = f"@today - {days}"
    return {"name": f"{FP} Aging {level.capitalize()} ({state})", "isEnabled": "True",
            "filter": f"[Microsoft.VSTS.Common.StateChangeDate] <= {value} and [System.State] = '{state}'",
            "clauses": [{"fieldName": "Microsoft.VSTS.Common.StateChangeDate", "index": 1, "logicalOperator": "", "operator": "<=", "value": value},
                        {"fieldName": "System.State", "index": 2, "logicalOperator": "AND", "operator": "=", "value": state}],
            "settings": {"background-color": bg, "title-color": title}}


def stage_agingstyles(_info):
    # Native board style rules; "first matching rule wins", so red (subset of amber) comes first.
    print("\n=== agingstyles ===")
    sr = CFG["statusReporting"]
    for tname, (bname, _c) in BOARD_LEVELS.items():
        aging = [s["name"] for s in CFG["stateModel"][tname] if s["active"] and s["category"] == "InProgress"]
        rules = [_aging_rule(s, sr["agingRedDays"], "red") for s in aging] + [_aging_rule(s, sr["agingAmberDays"], "amber") for s in aging]
        for team, tid in _team_ids().items():
            base = f"{PURL}/{tid}/_apis/work/boards/{bname}/cardrulesettings"
            st, cur = api("GET", base)
            cur_fill = ((cur.get("rules") or {}).get("fill") or []) if st == 200 else []
            if [(r.get("name"), r.get("filter"), (r.get("settings") or {}).get("background-color")) for r in cur_fill] == \
               [(r["name"], r["filter"], r["settings"]["background-color"]) for r in rules]:
                say("=", f"{team}/{bname}: {len(rules)} rules")
                continue
            if not APPLY:
                say("-", f"{team}/{bname}: would set {len(rules)} rules ({', '.join(aging)})")
                continue
            st, r = api("PATCH", base, {"rules": {"fill": rules}})
            say("+" if ok(st) else "!", f"{team}/{bname}: {len(rules)} rules " + res(st, r))


# ---------------------------------------------------------------- work items, queries, dashboards
def ws_status_items():
    st, r = api("POST", f"{PURL}/_apis/wit/wiql", {"query": "SELECT [System.Id] FROM WorkItems WHERE [System.TeamProject] = @project "
                                                   "AND [System.WorkItemType] = 'Workstream Status' AND [System.State] <> 'Closed'"})
    ids = [w["id"] for w in r.get("workItems", [])] if st == 200 else []
    out = {}
    for i in range(0, len(ids), 200):
        st, b = api("POST", f"{PURL}/_apis/wit/workitemsbatch", {"ids": ids[i:i + 200], "fields": ["System.Id", "System.AreaPath"]})
        for w in (b["value"] if st == 200 else []):
            out.setdefault(w["fields"]["System.AreaPath"], w["id"])
    return out


def stage_wsitems(_info):
    print("\n=== wsitems ===")
    have = ws_status_items()
    for w in WS:
        area = f"{PROJECT}\\{w['areaName']}"
        if area in have:
            say("=", f"{w['areaName']}: #{have[area]}")
            continue
        if not APPLY:
            say("-", f"{w['areaName']}: status item missing")
            continue
        patch = [{"op": "add", "path": "/fields/System.Title", "value": w["displayName"]},
                 {"op": "add", "path": "/fields/System.AreaPath", "value": area},
                 {"op": "add", "path": f"/fields/{F['rag']}", "value": "Green"}]
        st, r = api("POST", f"{PURL}/_apis/wit/workitems/$Workstream%20Status", patch, ctype="application/json-patch+json")
        if not ok(st):
            say("!", f"{w['areaName']}: " + res(st, r))
            continue
        # "Active" is not a valid initial state, therefore a second update
        st2, r2 = api("PATCH", f"{PURL}/_apis/wit/workitems/{r['id']}", [{"op": "add", "path": "/fields/System.State", "value": "Active"}],
                      ctype="application/json-patch+json")
        say("+", f"{w['areaName']}: #{r['id']} ({'Active' if ok(st2) else 'New, activation failed'})")
        have[area] = r["id"]
    write_json(generated_path(CFG, "devops-ids.json"), {**(read_json(generated_path(CFG, "devops-ids.json"), {}) or {}),
                                                         "workstreamStatusItems": {a.split("\\", 1)[1]: i for a, i in have.items() if "\\" in a}})


def _active_states(tname):
    return state_names(CFG, tname, active=True)


def _norm_wiql(w):
    # The server normalizes WIQL (lower-case keywords, spacing such as "@Today - 7"); a literal project name equals @project.
    w = re.sub(r"\s+", "", (w or "").lower())
    return w.replace("[system.teamproject]='" + re.sub(r"\s+", "", PROJECT.lower()).replace("'", "''") + "'", "[system.teamproject]=@project")


def _furl(folder):
    return f"{PURL}/_apis/wit/queries/{urllib.parse.quote(folder, safe='/')}"


def _q_folder(parent, name):
    st, _ = api("GET", _furl(f"{parent}/{name}"))
    if st == 200:
        return True
    if not APPLY:
        return False
    st, r = api("POST", _furl(parent), {"name": name, "isFolder": True})
    return ok(st) or (isinstance(r, str) and ("exist" in r.lower() or "tf237018" in r.lower()))


def _q_upsert(folder, name, wiql):
    st, fq = api("GET", _furl(folder) + "?$depth=1")
    cur = next((c for c in (fq.get("children", []) if st == 200 else []) if c["name"] == name), None)
    if cur:
        st, full = api("GET", f"{PURL}/_apis/wit/queries/{cur['id']}?$expand=wiql")
        if st == 200 and _norm_wiql(full.get("wiql")) == _norm_wiql(wiql):
            return "=", "unchanged"
        if not APPLY:
            return "-", "would update"
        st, r = api("PATCH", f"{PURL}/_apis/wit/queries/{cur['id']}", {"wiql": wiql})
        return ("+" if ok(st) else "!"), ("updated" if ok(st) else res(st, r))
    if not APPLY:
        return "-", "missing"
    st, r = api("POST", _furl(folder), {"name": name, "wiql": wiql})
    return ("+" if ok(st) else "!"), ("created" if ok(st) else res(st, r))


SEL_OPEN = "SELECT [System.Id], [System.Title], [System.State], [System.AssignedTo], [System.CreatedDate] FROM WorkItems "
SEL_STATUS = f"SELECT [System.Id], [System.Title], [{F['ragIcon']}], [System.Description] FROM WorkItems "
SEL_DONE = "SELECT [System.Id], [System.Title], [Microsoft.VSTS.Common.ClosedDate] FROM WorkItems "
QUERY_TYPES = [("Risk", "Open Risks"), ("Blocker", "Open Blockers"), ("Decision", "Open Decisions")]
DONE_WS = "Completed User Stories (Last 7 Days)"
DONE_ALL = "Completed User Stories (All Workstreams, Last 7 Days)"


def _in(states):
    return ", ".join("'" + s.replace("'", "''") + "'" for s in states)


def _area(ws):
    return f"{PROJECT}\\{ws}".replace("'", "''")


def ws_query_defs(ws):
    defs = []
    for tname, qname in QUERY_TYPES:
        defs.append((qname, SEL_OPEN + f"WHERE [System.TeamProject] = @project AND [System.WorkItemType] = '{tname}' "
                     f"AND [System.AreaPath] UNDER '{_area(ws)}' AND [System.State] IN ({_in(_active_states(tname))}) ORDER BY [System.CreatedDate] DESC"))
    defs.append(("Workstream Status", SEL_STATUS + "WHERE [System.TeamProject] = @project AND [System.WorkItemType] = 'Workstream Status' "
                 f"AND [System.AreaPath] UNDER '{_area(ws)}'"))
    defs.append((DONE_WS, SEL_DONE + "WHERE [System.TeamProject] = @project AND [System.WorkItemType] = 'User Story' "
                 f"AND [System.AreaPath] UNDER '{_area(ws)}' AND [System.State] = 'Closed' AND [Microsoft.VSTS.Common.ClosedDate] >= @Today-7 "
                 "ORDER BY [Microsoft.VSTS.Common.ClosedDate] DESC"))
    return defs


def agg_query_defs():
    defs = [("Workstream Status", SEL_STATUS + "WHERE [System.TeamProject] = @project AND [System.WorkItemType] = 'Workstream Status' "
             "ORDER BY [System.Title] ASC"),
            (DONE_ALL, SEL_DONE + "WHERE [System.TeamProject] = @project AND [System.WorkItemType] = 'User Story' AND [System.State] = 'Closed' "
             "AND [Microsoft.VSTS.Common.ClosedDate] >= @Today-7 ORDER BY [Microsoft.VSTS.Common.ClosedDate] DESC")]
    for tname, qname in QUERY_TYPES:
        defs.append((f"{qname} (All Workstreams)", SEL_OPEN + f"WHERE [System.TeamProject] = @project AND [System.WorkItemType] = '{tname}' "
                     f"AND [System.State] IN ({_in(_active_states(tname))}) ORDER BY [System.CreatedDate] DESC"))
    # Input of the weekly report: every work item of the project (the report classifies them itself)
    defs.append(("Everything", "SELECT [System.Id], [System.WorkItemType], [System.Title], [System.State], [System.Tags], [System.Description], "
                 "[System.CreatedDate], [System.ChangedDate], [Microsoft.VSTS.Common.ClosedDate], [System.AreaPath], "
                 "[Microsoft.VSTS.Common.StateChangeDate] FROM WorkItems WHERE [System.TeamProject] = @project"))
    return defs


def stage_queries(_info):
    print("\n=== queries (per workstream) ===")
    parent, name = QFOLDER.rsplit("/", 1)
    if not _q_folder(parent, name):
        say("-", f"folder {QFOLDER} missing")
    for ws in WORKSTREAMS:
        if not _q_folder(QFOLDER, ws):
            say("-", f"folder {QFOLDER}/{ws} missing")
            continue
        for qname, wiql in ws_query_defs(ws):
            sym, msg = _q_upsert(f"{QFOLDER}/{ws}", qname, wiql)
            say(sym, f"{ws} / {qname}: {msg}")


def stage_aggqueries(_info):
    print("\n=== aggqueries (project-wide) ===")
    parent, name = QFOLDER.rsplit("/", 1)
    if not _q_folder(parent, name):
        say("-", f"folder {QFOLDER} missing")
        return
    for qname, wiql in agg_query_defs():
        sym, msg = _q_upsert(QFOLDER, qname, wiql)
        say(sym, f"{qname}: {msg}")
    st, r = api("GET", _furl(D["everythingQuery"]))
    if st == 200:
        ids = read_json(generated_path(CFG, "devops-ids.json"), {}) or {}
        ids["everythingQueryId"] = r["id"]
        write_json(generated_path(CFG, "devops-ids.json"), ids)


WITVIEW = "ms.vss-mywork-web.Microsoft.VisualStudioOnline.MyWork.WitViewWidget"
COLS_OPEN = [{"name": "ID", "referenceName": "System.Id"}, {"name": "Title", "referenceName": "System.Title"},
             {"name": "State", "referenceName": "System.State"}, {"name": "Assigned To", "referenceName": "System.AssignedTo"},
             {"name": "Created Date", "referenceName": "System.CreatedDate"}]
COLS_STATUS = [{"name": "Title", "referenceName": "System.Title"}, {"name": "RAG", "referenceName": F["ragIcon"]},
               {"name": "Description", "referenceName": "System.Description"}]
COLS_DONE = [{"name": "ID", "referenceName": "System.Id"}, {"name": "Title", "referenceName": "System.Title"},
             {"name": "Closed Date", "referenceName": "Microsoft.VSTS.Common.ClosedDate"}]


def _widget(name, qid, cols, size, pos):
    settings = {"query": {"queryId": qid, "queryName": name}, "selectedColumns": cols, "lastArtifactName": name}
    return {"name": name, "contributionId": WITVIEW, "settings": json.dumps(settings), "size": size, "position": pos}


def _query_ids(folder):
    st, fq = api("GET", _furl(folder) + "?$depth=1")
    return {c["name"]: c["id"] for c in fq.get("children", []) if not c.get("isFolder")} if st == 200 else {}


def _ensure_dashboard(tid, team, name):
    base = f"{PURL}/{tid}/_apis/dashboard/dashboards"
    st, dl = api("GET", base, api_version="7.1-preview.3")
    entries = (dl.get("value") or dl.get("dashboardEntries") or []) if st == 200 else []
    dash = next((d for d in entries if d["name"] == name), None)
    if dash:
        st, full = api("GET", f"{base}/{dash['id']}", api_version="7.1-preview.3")
        return full if st == 200 else dash
    if not APPLY:
        say("-", f"{team}: dashboard '{name}' missing")
        return None
    st, r = api("POST", base, {"name": name, "widgets": []}, api_version="7.1-preview.3")
    say("+" if ok(st) else "!", f"{team}: dashboard '{name}' " + res(st, r))
    return r if ok(st) else None


def _widget_key(w):
    try:
        qid = json.loads(w.get("settings") or "{}").get("query", {}).get("queryId")
    except ValueError:
        qid = None
    return (w.get("name"), qid, w["size"]["rowSpan"], w["size"]["columnSpan"], w["position"]["row"], w["position"]["column"])


def _replace_widgets(tid, team, dash, widgets):
    if sorted(map(_widget_key, dash.get("widgets") or [])) == sorted(map(_widget_key, widgets)):
        say("=", f"{team}: '{dash['name']}' {len(widgets)} widgets")
        return
    if not APPLY:
        say("-", f"{team}: would set {len(widgets)} widgets on '{dash['name']}'")
        return
    st, r = api("PUT", f"{PURL}/{tid}/_apis/dashboard/dashboards/{dash['id']}/widgets", widgets,
                api_version="7.1-preview.2", etag=dash.get("eTag"))
    say("+" if ok(st) else "!", f"{team}: '{dash['name']}' {len(widgets)} widgets " + res(st, r))


def stage_dashboards(_info):
    # Grid limit: columnSpan max. 10. On the aggregated dashboard only two widget rows render reliably, therefore
    # all lists after the status list share row 4.
    print("\n=== dashboards ===")
    teams = _team_ids()
    for ws in WORKSTREAMS:
        tid = teams.get(ws)
        if not tid:
            say("!", f"{ws}: team missing")
            continue
        dash = _ensure_dashboard(tid, ws, D["workstreamDashboard"])
        if not dash:
            continue
        qids = _query_ids(f"{QFOLDER}/{ws}")
        widgets, col = [], 1
        if qids.get("Workstream Status"):
            widgets.append(_widget("Workstream Status", qids["Workstream Status"], COLS_STATUS, {"rowSpan": 3, "columnSpan": 10}, {"row": 1, "column": 1}))
        for _t, qn in QUERY_TYPES:
            if qids.get(qn):
                widgets.append(_widget(qn, qids[qn], COLS_OPEN, {"rowSpan": 4, "columnSpan": 3}, {"row": 4, "column": col}))
            col += 3
        if qids.get(DONE_WS):
            widgets.append(_widget(DONE_WS, qids[DONE_WS], COLS_DONE, {"rowSpan": 3, "columnSpan": 10}, {"row": 8, "column": 1}))
        _replace_widgets(tid, ws, dash, widgets)
    tid = teams.get(ROOT_TEAM)
    if not tid:
        say("!", f"root team '{ROOT_TEAM}' missing")
        return
    dash = _ensure_dashboard(tid, ROOT_TEAM, D["rootDashboard"])
    if not dash:
        return
    qids = _query_ids(QFOLDER)
    widgets = []
    if qids.get("Workstream Status"):
        widgets.append(_widget("Workstream Status", qids["Workstream Status"], COLS_STATUS, {"rowSpan": 3, "columnSpan": 10}, {"row": 1, "column": 1}))
    for (_t, qn), col in zip(QUERY_TYPES, (1, 3, 5)):
        name = f"{qn} (All Workstreams)"
        if qids.get(name):
            widgets.append(_widget(name, qids[name], COLS_OPEN, {"rowSpan": 6, "columnSpan": 2}, {"row": 4, "column": col}))
    if qids.get(DONE_ALL):
        widgets.append(_widget(DONE_ALL, qids[DONE_ALL], COLS_DONE, {"rowSpan": 6, "columnSpan": 4}, {"row": 4, "column": 7}))
    _replace_widgets(tid, ROOT_TEAM, dash, widgets)


# ---------------------------------------------------------------- wiki
def _wiki_page(wiki_id, path, content):
    url = f"{PURL}/_apis/wiki/wikis/{wiki_id}/pages?path={urllib.parse.quote(path)}"
    st, _ = api("GET", url)
    if st == 200:
        say("=", f"wiki page {path}")
        return
    if not APPLY:
        say("-", f"wiki page {path} missing")
        return
    st, r = api("PUT", url, {"content": content})
    say("+" if ok(st) else "!", f"wiki page {path} " + res(st, r))


def stage_wiki(info):
    print("\n=== wiki ===")
    st, wl = api("GET", f"{PURL}/_apis/wiki/wikis")
    wikis = wl["value"] if st == 200 else []
    wiki = next((w for w in wikis if w["name"] == D["wikiName"]), None)
    if not wiki:
        project_wiki = next((w for w in wikis if w.get("type") == "projectWiki"), None)
        if project_wiki:
            say("!", f"wiki '{D['wikiName']}' not found; the project wiki is '{project_wiki['name']}'. Set WikiName in Configuration.md.")
            return
        if not APPLY:
            say("-", f"project wiki '{D['wikiName']}' missing")
            return
        st, wiki = api("POST", f"{PURL}/_apis/wiki/wikis", {"name": D["wikiName"], "projectId": info["projectId"], "type": "projectWiki"})
        say("+" if ok(st) else "!", f"project wiki {D['wikiName']} " + res(st, wiki))
        if not ok(st):
            return
    else:
        say("=", f"wiki {D['wikiName']}")
    w = CFG["weeklyReport"]
    _wiki_page(wiki["id"], w["wikiRoot"], f"Weekly status of {CFG['project']['name']}. This page is overwritten by the weekly report.")
    _wiki_page(wiki["id"], w["handbookRoot"], f"Handbook of {CFG['project']['name']}: user guide, meeting structure and links.")


# ---------------------------------------------------------------- main
def main():
    print(f"Mode: {'APPLY (writes)' if APPLY else 'DRY RUN (read only)'}\n")
    info = discover()
    chosen = [s for s in STAGES if f"--{s}" in sys.argv]
    stages = chosen or [s for s in STAGES if s != "anaqua" or CFG["anaqua"]["enabled"]]
    if "anaqua" in stages and not CFG["anaqua"]["enabled"]:
        print("Notice: stage anaqua skipped, AnaquaSyncEnabled is No in Configuration.md.")
        stages = [s for s in stages if s != "anaqua"]
        if not stages:
            print("\nDone.")
            return
    ready = process_ready(info)
    if "process" in stages:
        ready = stage_process(info)
    elif not ready:
        print("\n! The project still uses a system process. Run the stage 'process' first.")
    if not ready:
        sys.exit(2)
    if len(info["projects"]) > 1 and "--allow-shared-process" not in sys.argv and APPLY:
        raise SystemExit("Stop: the process is shared with other projects (see above).")
    funcs = {name: globals()[f"stage_{name}"] for name in STAGES}
    for s in stages:
        if s == "process":
            continue
        funcs[s](info)
    print("\nDone." + ("" if APPLY else " Dry run: nothing was changed. Run again with --apply."))


if __name__ == "__main__":
    main()
