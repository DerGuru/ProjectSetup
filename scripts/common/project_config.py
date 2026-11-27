"""
Shared helpers of the Python setup scripts: configuration, Azure CLI tokens and a small REST client.

The configuration is parsed by PowerShell (scripts/ProjectConfig.ps1, the single parser). load_config() runs
scripts/Export-Configuration.ps1 first, so generated/project.config.json always matches Configuration.md.
No secrets are stored: every token comes from `az account get-access-token` (your own login).
"""
import json
import os
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

SCRIPTS_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SETUP_ROOT = os.path.dirname(SCRIPTS_DIR)

DEVOPS_RESOURCE = "499b84ac-1321-427f-aa17-267ca6975798"  # Azure DevOps application ID
GRAPH_RESOURCE = "https://graph.microsoft.com"
FLOW_RESOURCE = "https://service.flow.microsoft.com/"
GRAPH = "https://graph.microsoft.com/v1.0"

if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")


def _pwsh():
    exe = shutil.which("pwsh")
    if not exe:
        raise SystemExit("PowerShell 7 (pwsh) not found. See prompts/01-Prerequisites.md.")
    return exe


def load_config():
    """Validates Configuration.md (via PowerShell) and returns the normalized configuration as dict."""
    script = os.path.join(SCRIPTS_DIR, "Export-Configuration.ps1")
    p = subprocess.run([_pwsh(), "-NoProfile", "-File", script, "-Quiet"], capture_output=True, text=True,
                       encoding="utf-8", errors="replace")
    if p.returncode != 0:
        sys.stderr.write(p.stdout + p.stderr)
        raise SystemExit("Configuration is invalid. Fix Configuration.md and run again.")
    cfg_path = os.environ.get("PROJECT_SETUP_CONFIG") or os.path.join(SETUP_ROOT, "Configuration.md")
    gen = os.path.join(os.path.dirname(os.path.abspath(cfg_path)), "generated")
    with open(os.path.join(gen, "project.config.json"), encoding="utf-8-sig") as f:
        cfg = json.load(f)
    os.makedirs(cfg["generatedDir"], exist_ok=True)
    return cfg


def generated_path(cfg, *parts):
    path = os.path.join(cfg["generatedDir"], *parts)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    return path


def read_json(path, default=None):
    if not os.path.exists(path):
        return default
    with open(path, encoding="utf-8-sig") as f:
        return json.load(f)


def write_json(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=2)


_TOKENS = {}


def az_token(resource, tenant=None):
    """Access token from the Azure CLI login (cached for 45 minutes)."""
    key = (resource, tenant)
    hit = _TOKENS.get(key)
    if hit and hit[1] > time.time():
        return hit[0]
    az = shutil.which("az") or shutil.which("az.cmd")
    if not az:
        raise SystemExit("Azure CLI (az) not found. See prompts/01-Prerequisites.md.")
    cmd = [az, "account", "get-access-token", "--resource", resource, "--query", "accessToken", "-o", "tsv"]
    if tenant:
        cmd += ["--tenant", tenant]
    p = subprocess.run(cmd, capture_output=True, text=True)
    tok = p.stdout.strip()
    if p.returncode != 0 or not tok:
        hint = f"az login --tenant {tenant}" if tenant else "az login"
        raise SystemExit(f"No token for {resource}. Run: {hint}\n{(p.stderr or '')[:400]}")
    _TOKENS[key] = (tok, time.time() + 45 * 60)
    return tok


class Rest:
    """Minimal JSON REST client. Returns (status, body); body is parsed JSON or the error text."""

    def __init__(self, resource, tenant=None, default_api_version=None):
        self.resource, self.tenant, self.default_api_version = resource, tenant, default_api_version

    def call(self, method, url, body=None, api_version=None, ctype="application/json", headers=None, raw=False):
        ver = api_version or self.default_api_version
        if ver and "api-version=" not in url:
            url = f"{url}{'&' if '?' in url else '?'}api-version={ver}"
        data = None
        if body is not None:
            data = body.encode("utf-8") if isinstance(body, str) else json.dumps(body, ensure_ascii=False).encode("utf-8")
        for attempt in range(4):
            req = urllib.request.Request(url, data=data, method=method)
            req.add_header("Authorization", "Bearer " + az_token(self.resource, self.tenant))
            req.add_header("Accept", "application/json")
            if data is not None:
                req.add_header("Content-Type", ctype)
            for k, v in (headers or {}).items():
                req.add_header(k, v)
            try:
                with urllib.request.urlopen(req, timeout=60) as r:
                    txt = r.read().decode("utf-8")
                    if raw:
                        return r.status, txt, dict(r.headers)
                    return r.status, (json.loads(txt) if txt.strip() else None)
            except urllib.error.HTTPError as e:
                txt = e.read().decode("utf-8", "replace")
                if (e.code == 429 or e.code >= 500) and attempt < 3:
                    time.sleep(2 * (attempt + 1))
                    continue
                if raw:
                    return e.code, txt, dict(e.headers or {})
                return e.code, txt[:1500]
            except urllib.error.URLError as e:
                if attempt < 3:
                    time.sleep(2 * (attempt + 1))
                    continue
                return -1, str(e)[:300]
        return -1, "retries exhausted"

    def list_all(self, url):
        """Follows @odata.nextLink / nextLink and returns all items of 'value'."""
        items = []
        while url:
            st, r = self.call("GET", url)
            if st != 200:
                raise SystemExit(f"GET {url} failed ({st}): {r}")
            items += r.get("value", [])
            url = r.get("@odata.nextLink") or r.get("nextLink")
        return items


def devops_client(cfg):
    return Rest(DEVOPS_RESOURCE, cfg["devops"]["tenantId"], "7.1")


def graph_client(cfg):
    return Rest(GRAPH_RESOURCE, cfg["teams"]["tenantId"])


def flow_client(cfg):
    return Rest(FLOW_RESOURCE, cfg["teams"]["tenantId"], "2016-11-01")


def q(s):
    """URL-encodes a path segment."""
    return urllib.parse.quote(s, safe="")


def ok(st):
    return st in (200, 201, 202, 204)


def states(cfg, wit):
    return cfg["stateModel"][wit]


def state_names(cfg, wit, **flags):
    """State names of a type, optionally filtered by flags (open/active/promote=True) or category=..."""
    out = []
    for s in states(cfg, wit):
        if all((s.get(k) == v) for k, v in flags.items()):
            out.append(s["name"])
    return out


def promote_state(cfg, wit):
    hit = state_names(cfg, wit, promote=True)
    return hit[0] if hit else None


def flag(argv, name):
    return f"--{name}" in argv


def arg_value(argv, name, default=None):
    if f"--{name}" in argv:
        i = argv.index(f"--{name}")
        if i + 1 < len(argv):
            return argv[i + 1]
    return default
