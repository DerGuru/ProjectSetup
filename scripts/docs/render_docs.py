r"""
render_docs.py - renders the project documents from Configuration.md into generated/docs/ and optionally
publishes them to the project wiki below HandbookRoot.

Documents:
  User-Guide.md                        templates/User-Guide.template.md
  Meeting-Structure-and-Escalation.md  templates/Meeting-Structure.template.md (variant 1 or 2)
  Deep-Links.md                        per workstream: boards, dashboard, status item, "new item" forms
  Personas-and-Tags.md                 the Personas and Teams tags to create by hand
  Order-Custom-Process.md              mail to order the custom process (templates/Order-Custom-Process.template.md; not published)

Usage:
  python "Setup Project/scripts/docs/render_docs.py"            # render only
  python "Setup Project/scripts/docs/render_docs.py" --publish  # render and publish to the wiki
"""
import os
import re
import sys
import urllib.parse

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "common"))
from project_config import (SETUP_ROOT, load_config, devops_client, generated_path, read_json, state_names, ok, q)  # noqa: E402

CFG = load_config()
D, T, S, M, W = CFG["devops"], CFG["teams"], CFG["statusReporting"], CFG["meetings"], CFG["weeklyReport"]
PAGES = [("User-Guide.md", "User Guide"), ("Meeting-Structure-and-Escalation.md", "Meeting Structure and Escalation"),
         ("Deep-Links.md", "Deep Links"), ("Personas-and-Tags.md", "Personas and Tags")]


def md_cell(s):
    return (s or "").replace("|", "\\|")


def workstream_table():
    domain = M["variant"] == 2
    head = "| Workstream | Area / team | Lead | Teams channel |" + (" Domain |" if domain else "")
    sep = "|---|---|---|---|" + ("---|" if domain else "")
    rows = [f"| {md_cell(w['displayName'])} | {md_cell(w['areaName'])} | {md_cell(w['lead']) or '-'} | {md_cell(w['channelName'])} |"
            + (f" {md_cell(w['domain']) or '-'} |" if domain else "") for w in CFG["workstreams"]]
    return "\n".join([head, sep] + rows)


def domain_table():
    names = {w["areaName"]: w["displayName"] for w in CFG["workstreams"]}
    rows = [f"| {md_cell(d['name'])} | {md_cell(d['lead']) or '-'} | {md_cell(', '.join(names.get(x, x) for x in d['workstreams']))} |" for d in M["domains"]]
    return "\n".join(["| Domain | Domain lead | Workstreams |", "|---|---|---|"] + rows)


def card_states():
    parts = []
    for t in ("Risk", "Blocker", "Decision"):
        parts.append(f"{t}: {', '.join(state_names(CFG, t, active=True))}")
    return "; ".join(parts)


def tokens():
    contacts = ", ".join(x for x in (f"{M['projectManager']} (PM)" if M["projectManager"] else "",
                                       f"{M['projectLead']} (PL)" if M["projectLead"] else "") if x) or "PM/PL"
    exe = M["executiveBoardName"]
    return {
        "ProjectName": CFG["project"]["name"], "TeamName": T["teamName"],
        "StatusCardDay": S["cardDay"], "StatusCardTime": S["cardTime"], "StatusDeadlineDay": S["deadlineDay"], "StatusDeadlineTime": S["deadlineTime"],
        "TimeZoneLabel": S["timeZoneLabel"], "StatusCardTimeoutDays": str(S["cardTimeoutDays"]),
        "AgingAmberDays": str(S["agingAmberDays"]), "AgingRedDays": str(S["agingRedDays"]),
        "EscalationLevelsText": ", ".join(S["escalationLevels"]),
        "GovernanceMeetingName": M["governanceMeetingName"], "GovernanceMeetingDay": M["governanceMeetingDay"],
        "GovernanceMeetingTime": M["governanceMeetingTime"], "GovernanceMeetingMinutes": str(M["governanceMeetingMinutes"]),
        "SteeringCommitteeName": M["steeringCommitteeName"], "SteeringCommitteeShortName": M["steeringCommitteeShortName"],
        "SteeringCommitteeCadence": M["steeringCommitteeCadence"], "ExecutiveBoardName": exe,
        "ExecutiveEscalation": f"; connection to the line organization → consult/escalate to the {exe}" if exe else "",
        "ExecutiveArrow": f", possibly {exe}" if exe else "",
        "ProjectSponsor": M["projectSponsor"] or "-", "ProjectLead": M["projectLead"] or "-", "ProjectManager": M["projectManager"] or "-",
        "EscalationBusinessDays": str(M["escalationBusinessDays"]),
        "WorkstreamCount": str(len(CFG["workstreams"])), "DomainCount": str(len(M["domains"])),
        "WorkstreamTable": workstream_table(), "DomainTable": domain_table() if M["domains"] else "",
        "RagFieldName": D["fields"]["rag"]["name"], "WikiRoot": W["wikiRoot"], "CardStatesText": card_states(),
        "CoreTeamContacts": contacts,
        "Project": D["project"], "ProjectUrl": D["url"], "ProcessName": D["processName"], "ProjectShortName": CFG["project"]["shortName"],
    }


def render(text, tok, flags):
    def block(m):
        return m.group(2) if flags.get(m.group(1)) else ""
    text = re.sub(r"<!-- IF (\w+) -->\r?\n?(.*?)<!-- END \1 -->\r?\n?", block, text, flags=re.S)
    for k, v in tok.items():
        text = text.replace("{{" + k + "}}", v)
    left = sorted(set(re.findall(r"\{\{(\w+)\}\}", text)))
    if left:
        raise SystemExit(f"Unknown placeholders in template: {left}")
    return re.sub(r"\n{3,}", "\n\n", text)


def deep_links():
    org, proj = D["organizationUrl"], D["project"]
    purl = f"{org}/{urllib.parse.quote(proj)}"
    items = (read_json(generated_path(CFG, "devops-ids.json"), {}) or {}).get("workstreamStatusItems", {})
    out = [f"# {CFG['project']['name']} – Deep Links", "",
           "Links per workstream. The \"New ...\" links open the Azure DevOps form with the workstream's area already filled in;",
           "add them to the channel as bookmarks or website tabs if needed. Pattern:",
           f"`{purl}/_workitems/create/<Type>?[System.AreaPath]=<Project>\\<Workstream>`", "",
           f"Project dashboard: [{D['rootDashboard']}]({purl}/_dashboards) (team \"{D['rootTeamName']}\")", ""]
    for w in CFG["workstreams"]:
        area = urllib.parse.quote(f"{proj}\\{w['areaName']}", safe="")
        team = urllib.parse.quote(w["areaName"])
        out += [f"## {w['displayName']}", "",
                f"- Boards: [Workpackages]({purl}/_boards/board/t/{team}/Stories) · [Risks]({purl}/_boards/board/t/{team}/Risks) · "
                f"[Blockers]({purl}/_boards/board/t/{team}/Blockers) · [Decisions]({purl}/_boards/board/t/{team}/Decisions)",
                f"- Dashboard: [{D['workstreamDashboard']}]({purl}/_dashboards) (team \"{w['areaName']}\")"]
        if items.get(w["areaName"]):
            out.append(f"- Status item: [#{items[w['areaName']]}]({purl}/_workitems/edit/{items[w['areaName']]})")
        out.append("- New: " + " · ".join(f"[{t}]({purl}/_workitems/create/{urllib.parse.quote(t)}?%5BSystem.AreaPath%5D={area})"
                                           for t in ("Risk", "Blocker", "Decision", "User Story")))
        out.append("")
    return "\n".join(out)


def personas_and_tags():
    org = D["organizationUrl"]
    out = [f"# {CFG['project']['name']} – Personas and Teams Tags", "",
           "## Personas (cross-workstream tagging in Azure DevOps)", "",
           f"Extension: [Personas](https://marketplace.visualstudio.com/items?itemName=agile-extensions.personas) "
           f"(installed by `provision_devops.py --extension` or by an organization administrator in {org}/_settings/extensions).",
           "Create one Persona per workstream under Boards > Personas: **Tag = exact area name** (the notification flows match on it), "
           "Category `Workstream`, visible for \"All teams in this project\". The Persona picker appears in every work item form automatically.", "",
           "| Persona name | Tag (exact) | Category |", "|---|---|---|"]
    out += [f"| {md_cell(w['displayName'])} | `{w['areaName']}` | Workstream |" for w in CFG["workstreams"]]
    out += ["", "## Teams tags", ""]
    if not T["createWorkstreamTags"]:
        out.append("Disabled in Configuration.md (CreateWorkstreamTags = No).")
    else:
        out += [f"Create these tags once in the team \"{T['teamName']}\" (team > ... > Manage team > Tags). One member per tag is enough; "
                "the group sync flow adds the members of the mail group every 10 minutes (if SyncMailGroupsToTeam = Yes).", "",
                "| Tag name (exact) | Members from |", "|---|---|"]
        out += [f"| `{w['areaName']}` | {w['mailGroup'] or 'maintain by hand'} |" for w in CFG["workstreams"]]
    return "\n".join(out) + "\n"


def publish(docs):
    dev = devops_client(CFG)
    purl = f"{D['organizationUrl']}/{urllib.parse.quote(D['project'])}"
    base = f"{purl}/_apis/wiki/wikis/{q(D['wikiName'])}/pages"
    root = W["handbookRoot"]
    pages = [(root, f"# {CFG['project']['name']} – Handbook\n\n" + "\n".join(f"- [{title}]({root}/{urllib.parse.quote(title)})" for _f, title in PAGES) + "\n")]
    pages += [(f"{root}/{title}", docs[f]) for f, title in PAGES]
    for path, content in pages:
        url = f"{base}?path={urllib.parse.quote(path)}"
        st, txt, hdr = dev.call("GET", url, raw=True)
        etag = (hdr.get("ETag") or hdr.get("etag")) if st == 200 else None
        # Relative links of the generated files point to sibling pages in the wiki
        content = re.sub(r"\]\(\./([\w-]+)\.md\)", lambda m: f"]({root}/{urllib.parse.quote(dict(PAGES)[m.group(1) + '.md'])})"
                         if m.group(1) + ".md" in dict(PAGES) else m.group(0), content)
        st, r = dev.call("PUT", url, {"content": content}, headers={"If-Match": etag} if etag else None)
        print(f"  {'+' if ok(st) else '!'} {path} " + (("updated" if etag else "created") if ok(st) else f"ERR {st}: {r}"))


def main():
    tok = tokens()
    flags = {"VARIANT1": M["variant"] == 1, "VARIANT2": M["variant"] == 2, "EXECUTIVE": bool(M["executiveBoardName"])}
    docs = {}
    for name, tpl in (("User-Guide.md", "User-Guide.template.md"), ("Meeting-Structure-and-Escalation.md", "Meeting-Structure.template.md")):
        with open(os.path.join(SETUP_ROOT, "templates", tpl), encoding="utf-8") as f:
            docs[name] = render(f.read(), tok, flags)
    docs["Deep-Links.md"] = deep_links()
    docs["Personas-and-Tags.md"] = personas_and_tags()
    # Order mail for the custom process: only the mail part (after the first "---"), not published to the wiki
    with open(os.path.join(SETUP_ROOT, "templates", "Order-Custom-Process.template.md"), encoding="utf-8") as f:
        docs["Order-Custom-Process.md"] = render(f.read().split("\n---\n", 1)[1].lstrip(), tok, flags)
    for name, text in docs.items():
        path = generated_path(CFG, "docs", name)
        with open(path, "w", encoding="utf-8") as f:
            f.write(text)
        print(f"  written: {path}")
    if "--publish" in sys.argv:
        print(f"Publishing to wiki {D['wikiName']} below {W['handbookRoot']} ...")
        publish(docs)


if __name__ == "__main__":
    main()
