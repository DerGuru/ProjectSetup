r"""
deploy_flows.py - creates or updates the flows built by build_flows.py directly in Power Automate.

Uses the Power Automate management API with your own login (az account get-access-token), the same way the
designer saves a flow. This also works for flows with a native Azure DevOps trigger, which cannot be imported as
legacy ZIP package. Connections: your existing, connected connections of each connector in the environment are used
(create them once in Power Automate > Connections if one is missing).

Without --apply: dry run. Shows per flow whether it would be created or updated and how many differences the new
definition has compared to the live one.
With --apply: updates existing flows (same display name; a backup of the live definition is written to
generated/flows/backup/) and creates missing ones (switched off unless --enable).

Usage:
  python "Setup Project/scripts/powerautomate/deploy_flows.py"                          # dry run, all built flows
  python "Setup Project/scripts/powerautomate/deploy_flows.py" --apply                  # create/update
  python "Setup Project/scripts/powerautomate/deploy_flows.py" --apply --enable         # ... and switch them on
  python "Setup Project/scripts/powerautomate/deploy_flows.py" --only WorkstreamStatus  # one flow (stem); DEMO/TEST builds only this way
  python "Setup Project/scripts/powerautomate/deploy_flows.py" --connection shared_teams=<connection name>
"""
import glob
import json
import os
import sys
import time
import urllib.parse

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "common"))
from project_config import load_config, Rest, flow_client, generated_path, write_json, ok, arg_value  # noqa: E402

CFG = load_config()
ENV = CFG["statusReporting"]["powerPlatformEnvironment"]
APPLY = "--apply" in sys.argv
ENABLE = "--enable" in sys.argv
FLOWS = f"https://api.flow.microsoft.com/providers/Microsoft.ProcessSimple/environments/{ENV}/flows"
FLOW = flow_client(CFG)
PAPPS = Rest("https://service.powerapps.com/", CFG["teams"]["tenantId"], "2016-11-01")
IGNORE = {"evaluatedRecurrence", "metadata", "authentication"}


def clean(x):
    if isinstance(x, dict):
        return {k: clean(v) for k, v in x.items() if k not in IGNORE}
    if isinstance(x, list):
        return [clean(v) for v in x]
    return x


def count_diff(a, b):
    if type(a) != type(b):
        return 1
    if isinstance(a, dict):
        return sum(1 if (k not in a or k not in b) else count_diff(a[k], b[k]) for k in set(a) | set(b))
    if isinstance(a, list):
        return abs(len(a) - len(b)) + sum(count_diff(x, y) for x, y in zip(a, b))
    return 0 if a == b else 1


def connections(apis):
    forced = {}
    i = 0
    while i < len(sys.argv):
        if sys.argv[i] == "--connection" and i + 1 < len(sys.argv) and "=" in sys.argv[i + 1]:
            k, v = sys.argv[i + 1].split("=", 1)
            forced[k] = v
        i += 1
    out = {}
    for api in sorted(apis):
        if api in forced:
            out[api] = forced[api]
            continue
        flt = urllib.parse.quote(f"environment eq '{ENV}'")
        st, r = PAPPS.call("GET", f"https://api.powerapps.com/providers/Microsoft.PowerApps/apis/{api}/connections?$filter={flt}")
        conns = [c for c in (r.get("value", []) if st == 200 else [])
                 if any(s.get("status") == "Connected" for s in c["properties"].get("statuses", []))]
        if not conns:
            out[api] = None
            continue
        out[api] = conns[0]["name"]
        if len(conns) > 1:
            print(f"  note: {len(conns)} connections for {api}, using '{conns[0]['name']}' ({conns[0]['properties'].get('displayName')}); "
                  f"choose another one with --connection {api}=<name>")
    return out


def conn_refs(apis, conns):
    return {a: {"connectionName": conns[a], "source": "Embedded", "id": f"/providers/Microsoft.PowerApps/apis/{a}"} for a in apis}


def main():
    only = arg_value(sys.argv, "only")
    files = sorted(glob.glob(os.path.join(CFG["generatedDir"], "flows", "*", "flow.json")))
    built = [json.load(open(f, encoding="utf-8")) for f in files]
    built = [b for b in built if ((b["stem"] == only) if only else not b["stem"].endswith(("-DEMO", "-TEST")))]
    if not built:
        raise SystemExit("No built flows found. Run build_flows.py first.")
    print(f"Mode: {'APPLY (writes)' if APPLY else 'DRY RUN (read only)'}  |  environment {ENV}")
    existing = {}
    for f in FLOW.list_all(FLOWS):
        existing.setdefault(f["properties"]["displayName"], []).append(f)
    apis = {a for b in built for a in b["apis"]}
    conns = connections(apis)
    missing = [a for a, c in conns.items() if not c]
    for a in missing:
        print(f"  ! no connected connection for {a} in this environment: create it in Power Automate > Connections")
    for b in built:
        name = b["displayName"]
        hits = existing.get(name, [])
        if len(hits) > 1:
            print(f"\n! {name}: {len(hits)} flows with this name - delete the duplicates first. Skipped.")
            continue
        if hits:
            fid = hits[0]["name"]
            st, live = FLOW.call("GET", f"{FLOWS}/{fid}?$expand=properties.definition")
            n = count_diff(clean(b["definition"]), clean(live["properties"]["definition"])) if st == 200 else -1
            state = hits[0]["properties"].get("state")
            print(f"\n= {name}: exists ({fid}, {state}), {n} difference(s) to the new definition")
            if not APPLY:
                continue
            updated = n == 0
            if n != 0:
                backup = generated_path(CFG, "flows", "backup", f"{b['stem']}-{time.strftime('%Y%m%d-%H%M%S')}.json")
                write_json(backup, live)
                refs = dict(live["properties"].get("connectionReferences") or {})
                missing_conn = [a for a in b["apis"] if a not in refs and not conns.get(a)]
                if missing_conn:
                    print(f"  ! connection missing for {missing_conn} - skipped")
                    continue
                for a in b["apis"]:
                    refs.setdefault(a, conn_refs([a], conns)[a])
                st, res = FLOW.call("PATCH", f"{FLOWS}/{fid}", {"properties": {"definition": b["definition"], "connectionReferences": refs}})
                updated = ok(st)
                print(f"  {'+' if ok(st) else '!'} updated (backup: {backup}) " + ("" if ok(st) else f"ERR {st}: {res}"))
            if updated and ENABLE and state != "Started":
                st, res = FLOW.call("POST", f"{FLOWS}/{fid}/start")
                print(f"  {'+' if ok(st) else '!'} switched on " + ("" if ok(st) else f"ERR {st}: {res}"))
        else:
            print(f"\n- {name}: does not exist yet")
            if not APPLY:
                continue
            if any(not conns.get(a) for a in b["apis"]):
                print("  ! connection missing - skipped")
                continue
            body = {"properties": {"displayName": name, "definition": b["definition"], "connectionReferences": conn_refs(b["apis"], conns),
                                   "state": "Started" if ENABLE else "Stopped"}}
            st, res = FLOW.call("POST", FLOWS, body)
            if ok(st):
                print(f"  + created ({res['name']}, {'on' if ENABLE else 'off'}): https://make.powerautomate.com/environments/{ENV}/flows/{res['name']}/details")
            else:
                print(f"  ! create failed ({st}): {res}\n    Fallback: import generated/flows/{b['stem']}/{b['stem']}.zip (if present) or build it in the designer "
                      "(docs/Power-Automate-Flows.md).")
    print("\nDone." + ("" if APPLY else " Dry run: nothing was changed. Run again with --apply."))


if __name__ == "__main__":
    main()
