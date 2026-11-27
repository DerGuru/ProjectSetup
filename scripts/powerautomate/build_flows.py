r"""
build_flows.py - builds the Power Automate flows of the project setup from Configuration.md.

Flows (all only Microsoft Teams, Azure DevOps, Office 365 Groups / Outlook and built-in actions; no HTTP action,
so they pass a typical DLP policy):
  WorkstreamStatus         weekly status card per workstream channel, writes RAG/narrative/states back
  SyncWSGroupsToTeam       every 10 min: members of the workstream mail groups -> team (+ tags, + access request mail)
                           (only if SyncMailGroupsToTeam = Yes)
  NotifyOnNewWorkItem      cross-workstream notification when a new item carries another workstream's Persona tag
  NotifyOnUpdatedWorkItem  same on every update
  PromoteNewItems          moves new Risks/Blockers/Decisions to their "Promote" state

Output per flow in generated/flows/<Stem>/:
  flow.json   display name, definition and required connectors (input of deploy_flows.py)
  <Stem>.zip  legacy package for "Import package (Legacy)" in Power Automate
Deploy with deploy_flows.py (management API, recommended) or import the ZIP. Flows with a native Azure DevOps
trigger (Notify*, Promote*) cannot be imported as ZIP; deploy them with deploy_flows.py or build them in the designer
(docs/Power-Automate-Flows.md).

IDs (team, channels, status items, mail groups) are read from generated/teams-ids.json and generated/devops-ids.json
(written by provision_teams.py / provision_devops.py) and looked up live if missing.

Usage:
  python "Setup Project/scripts/powerautomate/build_flows.py"                # all flows
  python "Setup Project/scripts/powerautomate/build_flows.py" --status       # only the status card flow
  python "Setup Project/scripts/powerautomate/build_flows.py" --test <slug>  # status flow for 1 workstream, own channel
  python "Setup Project/scripts/powerautomate/build_flows.py" --demo <slug>  # status flow for 1 workstream, test channel
"""
import json
import os
import shutil
import sys
import urllib.parse
import uuid
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "common"))
from project_config import (load_config, graph_client, devops_client, GRAPH, q, generated_path, read_json, write_json,  # noqa: E402
                            state_names, promote_state, arg_value)

CFG = load_config()
D = CFG["devops"]
T = CFG["teams"]
S = CFG["statusReporting"]
ORG = D["organization"]
PROJECT = D["project"]
PREFIX = S["flowNamePrefix"]
RAG = D["fields"]["rag"]["ref"]
OUT_ROOT = generated_path(CFG, "flows", "x")[:-2]
AUTH = "@parameters('$authentication')"

# ---------------------------------------------------------------- IDs
def resolve_ids():
    teams_ids = read_json(generated_path(CFG, "teams-ids.json"), {}) or {}
    devops_ids = read_json(generated_path(CFG, "devops-ids.json"), {}) or {}
    areas = [w["areaName"] for w in CFG["workstreams"]]
    need_graph = not teams_ids.get("teamGroupId") or not teams_ids.get("generalChannelId") or \
        any(a not in teams_ids.get("channels", {}) for a in areas) or (T["testChannelName"] and not teams_ids.get("testChannelId")) or \
        (T["syncMailGroupsToTeam"] and any(w["mailGroup"] and w["areaName"] not in teams_ids.get("mailGroups", {}) for w in CFG["workstreams"]))
    if need_graph:
        print("Looking up Teams IDs (Microsoft Graph) ...")
        g = graph_client(CFG)
        tid = teams_ids.get("teamGroupId") or T["teamGroupId"]
        if not tid:
            flt = urllib.parse.quote(f"displayName eq '{T['teamName'].replace(chr(39), chr(39) * 2)}'")
            hits = [h for h in g.list_all(f"{GRAPH}/groups?$filter={flt}&$select=id,resourceProvisioningOptions")
                    if "Team" in (h.get("resourceProvisioningOptions") or [])]
            if len(hits) != 1:
                raise SystemExit(f"Team '{T['teamName']}' not found uniquely. Run provision_teams.py first.")
            tid = hits[0]["id"]
        teams_ids["teamGroupId"] = tid
        st, pc = g.call("GET", f"{GRAPH}/teams/{tid}/primaryChannel")
        if st == 200:
            teams_ids["generalChannelId"] = pc["id"]
        chans = {c["displayName"].lower(): c["id"] for c in g.list_all(f"{GRAPH}/teams/{tid}/channels?$select=id,displayName")}
        teams_ids["channels"] = {w["areaName"]: chans[w["channelName"].lower()] for w in CFG["workstreams"] if w["channelName"].lower() in chans}
        if T["testChannelName"] and T["testChannelName"].lower() in chans:
            teams_ids["testChannelId"] = chans[T["testChannelName"].lower()]
        groups = teams_ids.setdefault("mailGroups", {})
        for w in CFG["workstreams"]:
            if w["mailGroup"] and w["areaName"] not in groups:
                hit = g.list_all(f"{GRAPH}/groups?$filter={urllib.parse.quote(chr(39).join(['mail eq ', w['mailGroup'], '']))}&$select=id")
                if hit:
                    groups[w["areaName"]] = hit[0]["id"]
        write_json(generated_path(CFG, "teams-ids.json"), teams_ids)
    items = devops_ids.get("workstreamStatusItems", {})
    if any(a not in items for a in areas):
        print("Looking up Workstream Status items (Azure DevOps) ...")
        dev = devops_client(CFG)
        purl = f"{D['organizationUrl']}/{urllib.parse.quote(PROJECT)}"
        st, r = dev.call("POST", f"{purl}/_apis/wit/wiql", {"query": "SELECT [System.Id] FROM WorkItems WHERE [System.TeamProject] = @project "
                                                           "AND [System.WorkItemType] = 'Workstream Status' AND [System.State] <> 'Closed'"})
        ids = [w["id"] for w in r.get("workItems", [])] if st == 200 else []
        if ids:
            st, b = dev.call("POST", f"{purl}/_apis/wit/workitemsbatch", {"ids": ids[:200], "fields": ["System.AreaPath"]})
            for w in (b["value"] if st == 200 else []):
                ap = w["fields"]["System.AreaPath"]
                if "\\" in ap:
                    items.setdefault(ap.split("\\", 1)[1], w["id"])
        devops_ids["workstreamStatusItems"] = items
        write_json(generated_path(CFG, "devops-ids.json"), devops_ids)
    missing = [a for a in areas if a not in teams_ids.get("channels", {})]
    if missing:
        raise SystemExit(f"Teams channels missing for {missing}. Run provision_teams.py --apply first.")
    missing = [a for a in areas if a not in items]
    if missing:
        raise SystemExit(f"Workstream Status items missing for {missing}. Run provision_devops.py --apply --wsitems first.")
    return teams_ids, items


TEAMS_IDS, STATUS_ITEMS = resolve_ids()
GROUP_ID = TEAMS_IDS["teamGroupId"]
GENERAL_CHANNEL_ID = TEAMS_IDS.get("generalChannelId")
TEST_CHANNEL_ID = TEAMS_IDS.get("testChannelId")
WSMAP = [{"name": w["displayName"], "areaPath": w["areaPath"], "slug": w["slug"], "channelId": TEAMS_IDS["channels"][w["areaName"]],
          "wsStatusId": STATUS_ITEMS[w["areaName"]]} for w in CFG["workstreams"]]


# ---------------------------------------------------------------- action helpers (WDL)
def teams_post_card_wait(name, run_after, card_expr, channel_expr, timeout):
    return name, {"runAfter": run_after, "type": "OpenApiConnectionWebhook", "limit": {"timeout": timeout},
                  "inputs": {"host": {"apiId": "/providers/Microsoft.PowerApps/apis/shared_teams", "connectionName": "shared_teams", "operationId": "PostCardAndWaitForResponse"},
                             "parameters": {"poster": "Flow bot", "location": "Channel", "body/body/messageBody": card_expr,
                                            "body/body/recipient/groupId": GROUP_ID, "body/body/recipient/channelId": channel_expr}}}


def teams_post_message(name, run_after, message_expr, channel_expr):
    return name, {"runAfter": run_after, "type": "OpenApiConnection",
                  "inputs": {"host": {"apiId": "/providers/Microsoft.PowerApps/apis/shared_teams", "connectionName": "shared_teams", "operationId": "PostMessageToConversation"},
                             "parameters": {"poster": "Flow bot", "location": "Channel", "body/recipient/groupId": GROUP_ID,
                                            "body/recipient/channelId": channel_expr, "body/messageBody": message_expr}}}


def ado_http(name, run_after, method, uri, body=None, ctype="application/json"):
    # "Send an HTTP request to Azure DevOps" (Azure DevOps connector, not the HTTP action).
    params = {"account": ORG, "parameters/Method": method, "parameters/Uri": uri}
    if body is not None:
        params["parameters/Headers"] = {"Content-Type": ctype}
        params["parameters/Body"] = body if isinstance(body, str) else json.dumps(body, ensure_ascii=False)
    return name, {"runAfter": run_after, "type": "OpenApiConnection",
                  "inputs": {"host": {"apiId": "/providers/Microsoft.PowerApps/apis/shared_visualstudioteamservices",
                                      "connectionName": "shared_visualstudioteamservices", "operationId": "HttpRequest"}, "parameters": params}}


def connector(name, run_after, api, operation_id, params, auth=False):
    inputs = {"host": {"apiId": f"/providers/Microsoft.PowerApps/apis/{api}", "connectionName": api, "operationId": operation_id}, "parameters": params}
    if auth:
        inputs["authentication"] = AUTH
    return name, {"runAfter": run_after, "type": "OpenApiConnection", "inputs": inputs}


def compose(name, run_after, inputs):
    return name, {"runAfter": run_after, "type": "Compose", "inputs": inputs}


def select_action(name, run_after, from_expr, select_expr):
    return name, {"runAfter": run_after, "type": "Select", "inputs": {"from": from_expr, "select": select_expr}}


def query_action(name, run_after, from_expr, where_expr):
    return name, {"runAfter": run_after, "type": "Query", "inputs": {"from": from_expr, "where": where_expr}}


def A(*pairs):
    return {n: d for n, d in pairs}


def scope(name, run_after, actions):
    return name, {"runAfter": run_after, "type": "Scope", "actions": actions}


def foreach(name, run_after, foreach_expr, actions):
    return name, {"runAfter": run_after, "type": "Foreach", "foreach": foreach_expr, "actions": actions}


def if_(name, run_after, expression, actions, else_actions=None):
    d = {"runAfter": run_after, "type": "If", "expression": expression, "actions": actions}
    if else_actions is not None:
        d["else"] = {"actions": else_actions}
    return name, d


def init_var(name, run_after, var_name, var_type, value):
    return name, {"runAfter": run_after, "type": "InitializeVariable", "inputs": {"variables": [{"name": var_name, "type": var_type, "value": value}]}}


def append_to_array(name, run_after, var_name, value_expr):
    return name, {"runAfter": run_after, "type": "AppendToArrayVariable", "inputs": {"name": var_name, "value": value_expr}}


def set_var(name, run_after, var_name, value_expr):
    return name, {"runAfter": run_after, "type": "SetVariable", "inputs": {"name": var_name, "value": value_expr}}


def concurrency(action_pair, repetitions):
    # Power Automate runs "Apply to each" sequentially unless concurrency is set (1-50).
    name, d = action_pair
    d["runtimeConfiguration"] = {"concurrency": {"repetitions": repetitions}}
    return name, d


def wdl_str(s):
    """WDL string literal: single quotes, a quote is doubled."""
    return "'" + str(s).replace("'", "''") + "'"


def json_escape_wdl(expr):
    """Makes the runtime value of a WDL string expression safe to splice into a JSON string built with concat()/replace().
    Backslash first, otherwise the later escapes get escaped twice."""
    dq, bs, cr, lf = chr(34), chr(92), chr(13), chr(10)
    qq = lambda s: "'" + s + "'"  # noqa: E731
    expr = "replace(" + expr + ", " + qq(bs) + ", " + qq(bs + bs) + ")"
    expr = "replace(" + expr + ", " + qq(dq) + ", " + qq(bs + dq) + ")"
    expr = "replace(" + expr + ", " + qq(cr) + ", " + qq(bs + "r") + ")"
    expr = "replace(" + expr + ", " + qq(lf) + ", " + qq(bs + "n") + ")"
    return expr


def replace_chain(base_expr, replacements):
    expr = base_expr
    for token, value_expr in replacements:
        expr = "replace(" + expr + ", '" + token + "', " + value_expr + ")"
    return expr


SCHEMA = "https://schema.management.azure.com/providers/Microsoft.Logic/schemas/2016-06-01/workflowdefinition.json#"


def defn(triggers, actions):
    return {"$schema": SCHEMA, "contentVersion": "1.0.0.0",
            "parameters": {"$authentication": {"defaultValue": {}, "type": "SecureObject"}, "$connections": {"defaultValue": {}, "type": "Object"}},
            "triggers": triggers, "actions": actions}


# ---------------------------------------------------------------- flow 1: Workstream Status card
def _choices(states):
    return json.dumps([{"title": s, "value": s} for s in states], ensure_ascii=False)


def build_status(ws_filter=None, channel_override=None):
    card_template = open(os.path.join(HERE, "AdaptiveCard-WorkstreamStatus.template.json"), encoding="utf-8").read()
    ws_arr = [w for w in WSMAP if w["slug"] in ws_filter] if ws_filter else WSMAP
    if not ws_arr:
        raise SystemExit(f"Unknown workstream slug(s) {ws_filter}; known: {[w['slug'] for w in WSMAP]}")
    if channel_override:
        ws_arr = [{**w, "channelId": channel_override} for w in ws_arr]
    ws_json = json.dumps(ws_arr, ensure_ascii=False)
    hh, mm = S["cardTime"].split(":")
    triggers = {"Recurrence": {"type": "Recurrence", "recurrence": {"frequency": "Week", "interval": 1,
                "schedule": {"hours": [str(int(hh))], "minutes": [int(mm)], "weekDays": [S["cardDay"]]}, "timeZone": S["flowTimeZone"]}}}
    risk, blocker, decision = (state_names(CFG, t) for t in ("Risk", "Blocker", "Decision"))
    all_choices = ("if(equals(item()?['fields']?['System.WorkItemType'],'Risk'), json('" + _choices(risk) + "'), "
                   "if(equals(item()?['fields']?['System.WorkItemType'],'Blocker'), json('" + _choices(blocker) + "'), "
                   "json('" + _choices(decision) + "')))")
    title = json_escape_wdl("item()?['fields']?['System.Title']")
    due = ("if(equals(item()?['fields']?['System.WorkItemType'], 'Decision'), "
           "concat(',{\"type\":\"TextBlock\",\"text\":\"Due: ', "
           "if(empty(item()?['fields']?['Microsoft.VSTS.Scheduling.TargetDate']), 'not set', "
           "formatDateTime(item()?['fields']?['Microsoft.VSTS.Scheduling.TargetDate'], 'yyyy-MM-dd')), "
           "'\",\"isSubtle\":true,\"spacing\":\"None\",\"wrap\":true}'), '')")
    fragment = ("concat("
                "'{\"type\":\"Container\",\"separator\":true,\"items\":[', "
                "'{\"type\":\"TextBlock\",\"text\":\"**', item()?['fields']?['System.WorkItemType'], ' #', string(item()?['id']), '** - ', " + title + ", '\",\"wrap\":true},', "
                "'{\"type\":\"TextBlock\",\"text\":\"Current status: ', item()?['fields']?['System.State'], '\",\"isSubtle\":true,\"spacing\":\"None\",\"wrap\":true}', "
                + due + ", "
                "',{\"type\":\"Input.ChoiceSet\",\"id\":\"newState_', string(item()?['id']), '\",\"label\":\"New status (optional, leave blank to keep current)\",\"style\":\"compact\",\"choices\":', string(" + all_choices + "), '}', "
                "']}'"
                ")")
    # New items are listed too (Proposed), in case the promotion flow has not run yet.
    active = []
    for t in ("Risk", "Blocker", "Decision"):
        for s in state_names(CFG, t, active=True):
            if s not in active:
                active.append(s)
    active_in = ",".join("'" + s.replace("'", "''") + "'" for s in active)
    wiql_body = ('{"query": "SELECT [System.Id] FROM WorkItems WHERE [System.AreaPath] = \'@{' +
                 json_escape_wdl("items('Foreach_Workstream')?['areaPath']") +
                 '}\' AND [System.WorkItemType] IN (\'Risk\',\'Blocker\',\'Decision\') '
                 "AND [System.State] IN (" + active_in + ") "
                 'ORDER BY [System.WorkItemType],[System.Id]"}')
    inner = A(
        ado_http("Get_WS_Status_Item", {}, "GET", PROJECT + "/_apis/wit/workitems/@{items('Foreach_Workstream')?['wsStatusId']}?api-version=7.1"),
        # The body is a pre-built STRING: a dict would be json.dumps()'d again and break the escaped area path.
        ado_http("WIQL_OpenItems", {"Get_WS_Status_Item": ["Succeeded"]}, "POST", PROJECT + "/_apis/wit/wiql?api-version=7.1", body=wiql_body),
        # No variables inside the parallel loop (variables are global); per-iteration data lives in action outputs.
        if_("If_HasOpenItems", {"WIQL_OpenItems": ["Succeeded"]}, {"greater": ["@length(body('WIQL_OpenItems')?['workItems'])", 0]},
            actions=A(
                select_action("Select_OpenItemIds", {}, "@body('WIQL_OpenItems')?['workItems']", "@item()?['id']"),
                ado_http("Batch_Get_OpenItems", {"Select_OpenItemIds": ["Succeeded"]}, "POST", PROJECT + "/_apis/wit/workitemsbatch?api-version=7.1",
                         body=("@{concat('{\"ids\":', string(body('Select_OpenItemIds')), "
                               "',\"fields\":[\"System.Id\",\"System.WorkItemType\",\"System.Title\",\"System.State\",\"Microsoft.VSTS.Scheduling.TargetDate\"]}')}")),
                select_action("Select_ItemFragments", {"Batch_Get_OpenItems": ["Succeeded"]}, "@body('Batch_Get_OpenItems')?['value']", "@{" + fragment + "}"),
                compose("Compose_ItemFragments", {"Select_ItemFragments": ["Succeeded"]}, "@{join(body('Select_ItemFragments'), ',')}"),
            ),
            else_actions=A(compose("Compose_NoItemsFragment", {}, '{"type":"TextBlock","text":"No open Risks/Blockers/Decisions \U0001F389","isSubtle":true,"wrap":true}'))),
        compose("Compose_CardJson", {"If_HasOpenItems": ["Succeeded"]},
                "@{" + replace_chain(
                    "replace(outputs('Load_Card_Template'), '@@OPEN_ITEMS@@', coalesce(outputs('Compose_ItemFragments'), outputs('Compose_NoItemsFragment')))",
                    [("${workstreamName}", "items('Foreach_Workstream')?['name']"),
                     ("${workItemId}", "string(items('Foreach_Workstream')?['wsStatusId'])"),
                     ("${areaPath}", json_escape_wdl("items('Foreach_Workstream')?['areaPath']")),
                     ("${reportingWeek}", "variables('ReportingWeek')"),
                     ("${currentRAG}", f"coalesce(body('Get_WS_Status_Item')?['fields']?['{RAG}'], 'Green')"),
                     ("${currentDescription}", json_escape_wdl("coalesce(body('Get_WS_Status_Item')?['fields']?['System.Description'], '')"))]) + "}"),
        scope("Scope_PostAndWrite", {"Compose_CardJson": ["Succeeded"]}, A(
            teams_post_card_wait("Post_Status_Card", {}, "@outputs('Compose_CardJson')", "@items('Foreach_Workstream')?['channelId']", f"P{S['cardTimeoutDays']}D"),
            ado_http("Update_WS_Status_Item", {"Post_Status_Card": ["Succeeded"]}, "PATCH",
                     PROJECT + "/_apis/wit/workitems/@{items('Foreach_Workstream')?['wsStatusId']}?api-version=7.1",
                     body=("@{concat("
                           f"'[{{\"op\":\"add\",\"path\":\"/fields/{RAG}\",\"value\":\"', body('Post_Status_Card')?['data']?['rag'], '\"}},"
                           "{\"op\":\"add\",\"path\":\"/fields/System.Description\",\"value\":\"', " +
                           json_escape_wdl("body('Post_Status_Card')?['data']?['narrative']") + ", '\"}]')}"),
                     ctype="application/json-patch+json"),
            foreach("Foreach_OpenItemRef_Update", {"Update_WS_Status_Item": ["Succeeded"]},
                    "@coalesce(body('Batch_Get_OpenItems')?['value'], json('[]'))",
                    actions=A(if_("If_ShouldUpdateState", {},
                                  {"and": [{"not": [{"equals": ["@body('Post_Status_Card')?['data']?[concat('newState_', string(item()?['id']))]", None]}]},
                                           {"not": [{"equals": ["@body('Post_Status_Card')?['data']?[concat('newState_', string(item()?['id']))]", ""]}]}]},
                                  actions=A(ado_http("Update_Item_State", {}, "PATCH", PROJECT + "/_apis/wit/workitems/@{item()?['id']}?api-version=7.1",
                                                     body=("@{concat('[{\"op\":\"add\",\"path\":\"/fields/System.State\",\"value\":\"', "
                                                           "body('Post_Status_Card')?['data']?[concat('newState_', string(item()?['id']))], '\"}]')}"),
                                                     ctype="application/json-patch+json"))))),
            teams_post_message("Post_Confirmation", {"Foreach_OpenItemRef_Update": ["Succeeded"]},
                               "@{concat('✅ Status updated – ', items('Foreach_Workstream')?['name'], ' (', string(length(coalesce(body('Batch_Get_OpenItems')?['value'], json('[]')))), ' open Risk/Blocker/Decision items checked)')}",
                               "@items('Foreach_Workstream')?['channelId']"),
        )),
        # An unanswered card ends as TimedOut -> listed in the General channel; other failures fail the run at the end.
        if_("If_CardNotAnswered", {"Scope_PostAndWrite": ["Failed", "TimedOut"]}, {"equals": ["@actions('Post_Status_Card')?['status']", "TimedOut"]},
            actions=A(append_to_array("Append_MissingWS", {}, "MissingWS", "@items('Foreach_Workstream')?['name']")),
            else_actions=A(append_to_array("Append_ErrorWS", {}, "ErrorWS", "@items('Foreach_Workstream')?['name']"))),
    )
    general = channel_override or GENERAL_CHANNEL_ID
    actions = A(
        compose("Load_Card_Template", {}, card_template),
        init_var("Init_ReportingWeek", {"Load_Card_Template": ["Succeeded"]}, "ReportingWeek", "string", "@{formatDateTime(utcNow(), 'yyyy-MM-dd')}"),
        init_var("Init_MissingWS", {"Init_ReportingWeek": ["Succeeded"]}, "MissingWS", "array", []),
        init_var("Init_ErrorWS", {"Init_MissingWS": ["Succeeded"]}, "ErrorWS", "array", []),
        concurrency(foreach("Foreach_Workstream", {"Init_ErrorWS": ["Succeeded"]}, "@json('" + ws_json.replace("'", "''") + "')", actions=inner), 50),
        if_("If_AnyMissing", {"Foreach_Workstream": ["Succeeded", "Failed"]}, {"greater": ["@length(variables('MissingWS'))", 0]},
            actions=A(teams_post_message("Post_MissingStatus_Summary", {},
                                         "@{concat('⚠️ Workstream status ', variables('ReportingWeek'), ': no response received from ', join(variables('MissingWS'), ', '), '.')}",
                                         general))),
        if_("If_AnyError", {"If_AnyMissing": ["Succeeded", "Failed"]}, {"greater": ["@length(variables('ErrorWS'))", 0]},
            actions=A(("Terminate_WithErrors", {"runAfter": {}, "type": "Terminate", "inputs": {"runStatus": "Failed", "runError": {
                "code": "WorkstreamStatusError", "message": "@{concat('Processing failed for: ', join(variables('ErrorWS'), ', '))}"}}}))),
    )
    return defn(triggers, actions), ("shared_teams", "shared_visualstudioteamservices")


# ---------------------------------------------------------------- flow 2: mail groups -> team (+ access request, + tags)
def _upn_filter(upn):
    parts = [f"not(equals({upn}, ''))"]
    for p in T["excludedUpnPatterns"]:
        fn = "endsWith" if p.startswith("@") else "contains"
        parts.append(f"not({fn}({upn}, {wdl_str(p)}))")
    return "@and(" + ", ".join(parts) + ")"


def build_groupsync():
    groups = TEAMS_IDS.get("mailGroups", {})
    ws_groups = [{"slug": w["slug"], "id": groups[w["areaName"]]} for w in CFG["workstreams"] if w["areaName"] in groups]
    if not ws_groups:
        raise SystemExit("No mail group IDs found (Workstreams 'Mail group' column). Run provision_teams.py --members first.")
    upn = "toLower(coalesce(item()?['userPrincipalName'], ''))"
    mail_on = bool(T["accessRequestRecipients"])
    triggers = {"Recurrence": {"type": "Recurrence", "recurrence": {"frequency": "Minute", "interval": 10}}}
    per_group = A(
        connector("List_Group_Members", {}, "shared_office365groups", "ListGroupMembers", {"groupId": "@items('Foreach_Group')?['id']", "$top": 999}, auth=True),
        query_action("Filter_Internal_Users", {"List_Group_Members": ["Succeeded"]}, "@body('List_Group_Members')?['value']", _upn_filter(upn)),
        select_action("Select_Group_UserIds", {"Filter_Internal_Users": ["Succeeded"]}, "@body('Filter_Internal_Users')", "@item()?['id']"),
        compose("Compose_Union", {"Select_Group_UserIds": ["Succeeded"]}, "@union(variables('AllUserIds'), body('Select_Group_UserIds'))"),
        set_var("Set_AllUserIds", {"Compose_Union": ["Succeeded"]}, "AllUserIds", "@outputs('Compose_Union')"),
        select_action("Select_Group_Users", {"Set_AllUserIds": ["Succeeded"]}, "@body('Filter_Internal_Users')",
                      {"id": "@toLower(item()?['id'])", "givenName": "@item()?['givenName']", "surname": "@item()?['surname']",
                       "mail": "@coalesce(item()?['mail'], item()?['userPrincipalName'])", "slug": "@items('Foreach_Group')?['slug']"}),
        compose("Compose_UnionUsers", {"Select_Group_Users": ["Succeeded"]}, "@union(variables('AllUsers'), body('Select_Group_Users'))"),
        set_var("Set_AllUsers", {"Compose_UnionUsers": ["Succeeded"]}, "AllUsers", "@outputs('Compose_UnionUsers')"),
    )
    add = A(
        connector("Add_Member_To_Team", {}, "shared_teams", "AddMemberToTeam", {"body/userId": "@items('Foreach_Missing')", "teamId": GROUP_ID}, auth=True),
        query_action("Filter_ThisUser", {"Add_Member_To_Team": ["Succeeded"]}, "@variables('AllUsers')", "@equals(item()?['id'], toLower(items('Foreach_Missing')))"),
        select_action("Select_Slugs", {"Filter_ThisUser": ["Succeeded"]}, "@body('Filter_ThisUser')", "@item()?['slug']"),
        append_to_array("Append_NewMember", {"Select_Slugs": ["Succeeded"]}, "NewMembers",
                        {"Name": "@{first(body('Filter_ThisUser'))?['givenName']} @{first(body('Filter_ThisUser'))?['surname']}",
                         "Email": "@{first(body('Filter_ThisUser'))?['mail']}", "Workstream(s)": "@{join(body('Select_Slugs'), ', ')}"}),
    )
    actions = A(
        init_var("Init_AllUserIds", {}, "AllUserIds", "array", []),
        init_var("Init_AllUsers", {"Init_AllUserIds": ["Succeeded"]}, "AllUsers", "array", []),
        init_var("Init_NewMembers", {"Init_AllUsers": ["Succeeded"]}, "NewMembers", "array", []),
        init_var("Init_NotifyTo", {"Init_NewMembers": ["Succeeded"]}, "NotifyTo", "string", ";".join(T["accessRequestRecipients"])),
        concurrency(foreach("Foreach_Group", {"Init_NotifyTo": ["Succeeded"]}, "@json('" + json.dumps(ws_groups, separators=(",", ":")) + "')", actions=per_group), 1),
        connector("List_Team_Members", {"Foreach_Group": ["Succeeded"]}, "shared_teams", "ListTeamMembers", {"teamId": GROUP_ID}, auth=True),
        select_action("Select_Team_UserIds", {"List_Team_Members": ["Succeeded"]}, "@body('List_Team_Members')?['value']", "@toLower(item()?['userId'])"),
        query_action("Filter_Missing", {"Select_Team_UserIds": ["Succeeded"]}, "@variables('AllUserIds')", "@not(contains(body('Select_Team_UserIds'), toLower(item())))"),
        concurrency(foreach("Foreach_Missing", {"Filter_Missing": ["Succeeded"]}, "@body('Filter_Missing')", actions=add), 1),
    )
    apis = ["shared_teams", "shared_office365groups"]
    last = "Foreach_Missing"
    if mail_on:
        name = T["accessRequestResourceName"] or "the project systems"
        link = (f"<a href=\"{T['accessRequestResourceUrl']}\">{T['accessRequestResourceUrl']}</a>" if T["accessRequestResourceUrl"] else name)
        body = (f"<p>Hello,</p><p>Please grant access for {link} to the following people:</p>@{{body('Create_HTML_Table')}}"
                f"<p>Thank you!</p><p><i>This message was sent automatically by the {PREFIX} team sync.</i></p>")
        actions.update(A(if_("Condition_Send_Access_Request", {"Foreach_Missing": ["Succeeded", "Failed"]},
                             {"and": [{"greater": ["@length(variables('NewMembers'))", 0]}, {"not": {"equals": ["@trim(variables('NotifyTo'))", ""]}}]},
                             actions=A(("Create_HTML_Table", {"runAfter": {}, "type": "Table", "inputs": {"from": "@variables('NewMembers')", "format": "HTML"}}),
                                       connector("Send_Access_Request", {"Create_HTML_Table": ["Succeeded"]}, "shared_office365", "SendEmailV2",
                                                 {"emailMessage/To": "@variables('NotifyTo')",
                                                  "emailMessage/Subject": f"{PREFIX} – access request for @{{length(variables('NewMembers'))}} new team member(s)",
                                                  "emailMessage/Body": body, "emailMessage/Importance": "Normal"}, auth=True)))))
        apis.append("shared_office365")
        last = "Condition_Send_Access_Request"
    if T["createWorkstreamTags"]:
        actions["Scope_Tag_Members"] = _tag_scope(groups, last)
    return defn(triggers, actions), tuple(apis)


def _teams_op(op, parameters, run_after):
    return {"runAfter": run_after, "type": "OpenApiConnection",
            "inputs": {"host": {"apiId": "/providers/Microsoft.PowerApps/apis/shared_teams", "connectionName": "shared_teams", "operationId": op},
                       "parameters": parameters, "authentication": AUTH}}


def _tag_scope(groups, run_after_action):
    # Every member of a workstream mail group gets the Teams tag of that workstream (tag name = area name).
    # Add only. The tags must exist; a missing tag is skipped.
    upn = "toLower(coalesce(item()?['userPrincipalName'], ''))"
    tags = json.dumps([{"id": groups[w["areaName"]], "tag": w["areaName"]} for w in CFG["workstreams"] if w["areaName"] in groups], separators=(",", ":"))
    per_group = {
        "Compose_TagId": {"runAfter": {}, "type": "Compose", "inputs": "@coalesce(first(body('Filter_Tag'))?['id'], first(body('Filter_Tag'))?['tagId'])"},
        "List_Group_Members_T": {"runAfter": {"Compose_TagId": ["Succeeded"]}, "type": "OpenApiConnection",
                                 "inputs": {"host": {"apiId": "/providers/Microsoft.PowerApps/apis/shared_office365groups", "connectionName": "shared_office365groups", "operationId": "ListGroupMembers"},
                                            "parameters": {"groupId": "@items('Foreach_Group_Tags')?['id']", "$top": 999}, "authentication": AUTH}},
        "Filter_Internal_T": {"runAfter": {"List_Group_Members_T": ["Succeeded"]}, "type": "Query",
                              "inputs": {"from": "@body('List_Group_Members_T')?['value']", "where": _upn_filter(upn)}},
        "Select_Group_Ids_T": {"runAfter": {"Filter_Internal_T": ["Succeeded"]}, "type": "Select",
                               "inputs": {"from": "@body('Filter_Internal_T')", "select": "@toLower(item()?['id'])"}},
        "List_Tag_Members": _teams_op("GetTagMembers", {"groupId": GROUP_ID, "tagId": "@outputs('Compose_TagId')"}, {"Select_Group_Ids_T": ["Succeeded"]}),
        "Select_Tag_UserIds": {"runAfter": {"List_Tag_Members": ["Succeeded"]}, "type": "Select",
                               "inputs": {"from": "@body('List_Tag_Members')?['value']", "select": "@toLower(coalesce(item()?['userId'], item()?['id'], ''))"}},
        "Filter_Not_Tagged": {"runAfter": {"Select_Tag_UserIds": ["Succeeded"]}, "type": "Query",
                              "inputs": {"from": "@body('Select_Group_Ids_T')", "where": "@not(contains(body('Select_Tag_UserIds'), item()))"}},
        "Foreach_Add_Tag": {"runAfter": {"Filter_Not_Tagged": ["Succeeded"]}, "type": "Foreach", "foreach": "@body('Filter_Not_Tagged')",
                            "runtimeConfiguration": {"concurrency": {"repetitions": 1}},
                            "actions": {"Add_Member_To_Tag": _teams_op("AddMemberToTag", {"groupId": GROUP_ID, "tagId": "@outputs('Compose_TagId')", "body/userId": "@items('Foreach_Add_Tag')"}, {})}},
    }
    return {"runAfter": {run_after_action: ["Succeeded", "Failed", "Skipped", "TimedOut"]}, "type": "Scope",
            "actions": {"List_Team_Tags": _teams_op("GetTags", {"groupId": GROUP_ID}, {}),
                        "Foreach_Group_Tags": {"runAfter": {"List_Team_Tags": ["Succeeded"]}, "type": "Foreach", "foreach": "@json('" + tags + "')",
                                               "runtimeConfiguration": {"concurrency": {"repetitions": 1}},
                                               "actions": {"Filter_Tag": {"runAfter": {}, "type": "Query", "inputs": {"from": "@body('List_Team_Tags')?['value']",
                                                           "where": "@equals(coalesce(item()?['displayName'], item()?['name']), items('Foreach_Group_Tags')?['tag'])"}},
                                                           "If_Tag_Exists": {"runAfter": {"Filter_Tag": ["Succeeded"]}, "type": "If",
                                                                             "expression": {"greater": ["@length(body('Filter_Tag'))", 0]},
                                                                             "actions": per_group, "else": {"actions": {}}}}}}}


# ---------------------------------------------------------------- flows 3/4: cross-workstream notifications
def _ado_trigger(name, operation, extra_params=None):
    params = {"account": ORG, "project": PROJECT}
    params.update(extra_params or {})
    return {name: {"recurrence": {"frequency": "Minute", "interval": 1}, "splitOn": "@triggerOutputs()?['body/value']", "type": "OpenApiConnection",
                   "inputs": {"parameters": params, "host": {"apiId": "/providers/Microsoft.PowerApps/apis/shared_visualstudioteamservices",
                                                             "connectionName": "shared_visualstudioteamservices", "operationId": operation},
                              "authentication": AUTH}}}


def build_notify(kind):
    # Posts into the channel of every workstream whose Persona tag (= area name) is on the item, unless the item already
    # belongs to that workstream. Tags come from the Personas extension (System.Tags).
    channel_map = json.dumps({w["areaName"]: TEAMS_IDS["channels"][w["areaName"]] for w in CFG["workstreams"]}, ensure_ascii=False, separators=(", ", ": "))
    areas = ",".join(wdl_str(w["areaName"]) for w in CFG["workstreams"])
    params = {"wiql__System_AreaPath": PROJECT, "areaPathComparison": "Under"}
    if kind == "new":
        trigger_name, op = "When_a_work_item_is_created", "OnWorkItemCreatedV2"
        types = S["notifyOnCreateWorkItemTypes"]
        if len(types) == 1:
            params["wiql__System_WorkItemType"] = types[0]
    else:
        trigger_name, op = "When_a_work_item_is_updated", "OnWorkItemUpdatedV2"
        types = []
    triggers = _ado_trigger(trigger_name, op, params)
    if len(types) > 1:
        triggers[trigger_name]["conditions"] = [{"expression": "@contains(createArray(" + ",".join(wdl_str(t) for t in types) +
                                                 "), triggerOutputs()?['body/fields/System_WorkItemType'])"}]
    edit_url = f"{D['organizationUrl']}/{urllib.parse.quote(PROJECT)}/_workitems/edit/"
    message = ("<p class=\"editor-paragraph\">@{concat('<b>', coalesce(triggerOutputs()?['body/fields/System_WorkItemType'], 'Item'), ' tagged for your workstream</b><br>', "
               "'<a href=\"', concat(" + wdl_str(edit_url) + ", string(triggerOutputs()?['body/id'])), '\">#', string(triggerOutputs()?['body/id']), ' – ', "
               "triggerOutputs()?['body/fields/System_Title'], '</a><br>', 'Status: ', coalesce(triggerOutputs()?['body/fields/System_State'], ''), '<br>', "
               "'From: ', last(split(triggerOutputs()?['body/fields/System_AreaPath'], '\\')), '<br>', "
               "if(equals(coalesce(triggerOutputs()?['body/fields/System_Description'], ''), ''), '', concat(coalesce(triggerOutputs()?['body/fields/System_Description'], ''), '<br>')))}</p>")
    post = {"type": "OpenApiConnection",
            "inputs": {"parameters": {"poster": "Flow bot", "location": "Channel", "body/recipient/groupId": GROUP_ID,
                                      "body/recipient/channelId": "@json(" + wdl_str(channel_map) + ")?[trim(item())]", "body/messageBody": message},
                       "host": {"apiId": "/providers/Microsoft.PowerApps/apis/shared_teams", "connectionName": "shared_teams", "operationId": "PostMessageToConversation"},
                       "authentication": AUTH}}
    condition = {"actions": {"Post_message_in_a_chat_or_channel": post}, "else": {"actions": {}},
                 "expression": {"and": [{"not": {"equals": ["@trim(item())", ""]}},
                                        {"contains": ["@createArray(" + areas + ")", "@trim(item())"]},
                                        {"not": {"equals": ["@trim(item())", "@last(split(triggerOutputs()?['body/fields/System_AreaPath'], '\\'))"]}}]},
                 "type": "If"}
    actions = {"Apply_to_each": {"foreach": "@split(coalesce(triggerOutputs()?['body/fields/System_Tags'], ''), ';')",
                                 "actions": {"Condition": condition}, "runAfter": {}, "type": "Foreach"}}
    d = defn(triggers, actions)
    d["outputs"] = {}
    return d, ("shared_visualstudioteamservices", "shared_teams")


# ---------------------------------------------------------------- flow 5: promote new items
def build_promote():
    # A process rule cannot change the state on the web form's create path, therefore this flow moves a new
    # Risk/Blocker/Decision to its first active state right after creation.
    cases = {}
    for i, t in enumerate(("Risk", "Blocker", "Decision")):
        target = promote_state(CFG, t)
        if not target:
            continue
        name = "Update_a_work_item" + ("" if i == 0 else f"_{i}")
        cases[t] = {"case": t, "actions": {name: {"type": "OpenApiConnection", "inputs": {
            "parameters": {"account": ORG, "id": "@triggerOutputs()?['body/id']", "project": PROJECT,
                           "workItem/userEnteredFields": {"System.State": target}, "type": t},
            "host": {"apiId": "/providers/Microsoft.PowerApps/apis/shared_visualstudioteamservices", "connectionName": "shared_visualstudioteamservices", "operationId": "UpdateWorkItem"},
            "authentication": AUTH}}}}
    if not cases:
        return None, None
    triggers = _ado_trigger("When_a_work_item_is_created", "OnWorkItemCreatedV2")
    actions = {"Switch": {"runAfter": {}, "cases": cases, "default": {"actions": {}},
                          "expression": "@triggerOutputs()?['body/fields/System_WorkItemType']", "type": "Switch"}}
    d = defn(triggers, actions)
    d["outputs"] = {}
    return d, ("shared_visualstudioteamservices",)


# ---------------------------------------------------------------- output
CONNECTORS = {"shared_teams": ("teams", "Microsoft Teams"), "shared_visualstudioteamservices": ("visualstudioteamservices", "Azure DevOps"),
              "shared_office365groups": ("office365groups", "Office 365 Groups"), "shared_office365": ("office365", "Office 365 Outlook")}


def write_flow(stem, display_name, description, definition, apis, zip_ok=True):
    out_dir = os.path.join(OUT_ROOT, stem)
    shutil.rmtree(out_dir, ignore_errors=True)
    os.makedirs(out_dir, exist_ok=True)
    write_json(os.path.join(out_dir, "flow.json"), {"stem": stem, "displayName": display_name, "description": description,
                                                    "apis": list(apis), "zipImport": zip_ok, "definition": definition})
    if zip_ok:
        _write_zip(out_dir, stem, display_name, description, definition, apis)
    print(f"  {display_name:48s} -> generated/flows/{stem}/" + (f" (+ {stem}.zip)" if zip_ok else " (deploy_flows.py or designer)"))


def _write_zip(out_dir, stem, display_name, description, definition, apis):
    # Legacy package format ("Import package (Legacy)"); every build gets a new flow GUID.
    flow_res = str(uuid.uuid4())
    ids = {a: (str(uuid.uuid4()), str(uuid.uuid4())) for a in apis}
    refs = {a: {"connectionName": a, "source": "Embedded", "id": f"/providers/Microsoft.PowerApps/apis/{a}", "tier": "NotSpecified",
                "apiName": CONNECTORS[a][0], "isProcessSimpleApiReferenceConversionAlreadyDone": False} for a in apis}
    flow = {"name": str(uuid.uuid4()), "id": f"/providers/Microsoft.Flow/flows/{uuid.uuid4()}", "type": "Microsoft.Flow/flows",
            "properties": {"apiId": "/providers/Microsoft.PowerApps/apis/shared_logicflows", "displayName": display_name, "definition": definition,
                           "connectionReferences": refs}}

    def api_res(logical, disp):
        return {"id": f"/providers/Microsoft.PowerApps/apis/{logical}", "name": logical, "type": "Microsoft.PowerApps/apis", "suggestedCreationType": "Existing",
                "details": {"displayName": disp}, "configurableBy": "System", "hierarchy": "Child", "dependsOn": []}

    def conn_res(disp, dep):
        return {"type": "Microsoft.PowerApps/apis/connections", "suggestedCreationType": "Existing", "creationType": "Existing",
                "details": {"displayName": disp}, "configurableBy": "User", "hierarchy": "Child", "dependsOn": [dep]}

    resources = {flow_res: {"type": "Microsoft.Flow/flows", "suggestedCreationType": "New", "creationType": "Existing, New, Update",
                            "details": {"displayName": display_name}, "configurableBy": "User", "hierarchy": "Root",
                            "dependsOn": [x for a in apis for x in ids[a]]}}
    for a in apis:
        resources[ids[a][0]] = api_res(a, CONNECTORS[a][1])
        resources[ids[a][1]] = conn_res(CONNECTORS[a][1], ids[a][0])
    manifest = {"schema": "1.0", "details": {"displayName": display_name, "description": description, "createdTime": "2026-01-01T00:00:00Z",
                                             "packageTelemetryId": str(uuid.uuid4()), "creator": "N/A", "sourceEnvironment": ""}, "resources": resources}
    rel = f"Microsoft.Flow/flows/{flow_res}"
    with zipfile.ZipFile(os.path.join(out_dir, stem + ".zip"), "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("manifest.json", json.dumps(manifest, ensure_ascii=False))
        z.writestr("Microsoft.Flow/flows/manifest.json", json.dumps({"packageSchemaVersion": "1.0", "flowAssets": {"assetPaths": [flow_res]}}))
        z.writestr(f"{rel}/definition.json", json.dumps(flow, ensure_ascii=False))
        z.writestr(f"{rel}/apisMap.json", json.dumps({a: ids[a][0] for a in apis}))
        z.writestr(f"{rel}/connectionsMap.json", json.dumps({a: ids[a][1] for a in apis}))


def main():
    argv = sys.argv
    test_slug, demo_slug = arg_value(argv, "test"), arg_value(argv, "demo")
    only = [k for k in ("status", "groupsync", "notify", "promote") if f"--{k}" in argv]
    print(f"Building flows for {CFG['project']['name']} (prefix '{PREFIX}') ...")
    if test_slug or demo_slug:
        slug = test_slug or demo_slug
        if demo_slug and not TEST_CHANNEL_ID:
            raise SystemExit("--demo needs the test channel (TestChannelName).")
        d, apis = build_status([slug], TEST_CHANNEL_ID if demo_slug else None)
        kind = "DEMO" if demo_slug else "TEST"
        write_flow(f"WorkstreamStatus-{kind}", f"{PREFIX} Workstream Status ({kind})",
                   f"{kind} build for workstream '{slug}'" + (", posts into the test channel." if demo_slug else ", posts into its own channel."), d, apis)
        return
    if not only or "status" in only:
        d, apis = build_status()
        write_flow("WorkstreamStatus", f"{PREFIX} Workstream Status",
                   f"Every {S['cardDay']} {S['cardTime']}: posts the status card into every workstream channel and writes the answer back.", d, apis)
    if (not only or "groupsync" in only):
        if T["syncMailGroupsToTeam"]:
            d, apis = build_groupsync()
            write_flow("SyncWSGroupsToTeam", f"{PREFIX} Sync WS Groups to Team",
                       "Every 10 minutes: adds members of the workstream mail groups to the team (add only)"
                       + (", tags them" if T["createWorkstreamTags"] else "") + (" and mails an access request" if T["accessRequestRecipients"] else "") + ".", d, apis)
        elif "groupsync" in only:
            print("  SyncMailGroupsToTeam is No in Configuration.md - skipped.")
    if not only or "notify" in only:
        d, apis = build_notify("new")
        write_flow("NotifyOnNewWorkItem", f"{PREFIX}-NotifyOnNewWorkItem", "Cross-workstream notification for new work items.", d, apis, zip_ok=False)
        d, apis = build_notify("updated")
        write_flow("NotifyOnUpdatedWorkItem", f"{PREFIX}-NotifyOnUpdatedWorkItem", "Cross-workstream notification for updated work items.", d, apis, zip_ok=False)
    if not only or "promote" in only:
        d, apis = build_promote()
        if d:
            write_flow("PromoteNewItems", f"{PREFIX} Promote New Risk Blocker Decision", "Moves new Risks/Blockers/Decisions to their first active state.", d, apis, zip_ok=False)
    print("Next: python \"Setup Project/scripts/powerautomate/deploy_flows.py\" (dry run) - or import the ZIP files.")


if __name__ == "__main__":
    main()
