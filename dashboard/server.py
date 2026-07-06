#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# ============================================================================
#  server.py — tiny stdlib web dashboard for a YSF (C4FM) reflector.
#
#  Zero dependencies (Python standard library only). Runs as the unprivileged
#  reflector user, binds to 127.0.0.1 by default, and can do exactly two
#  privileged things: edit the reflector's config files (which the installer
#  makes group-writable) and restart the reflector (one narrow sudoers rule).
#
#  Reach it from your laptop with an SSH tunnel:
#     ssh -L 8073:127.0.0.1:8073 <user>@<reflector-host>   then open http://127.0.0.1:8073
#  ...or over Tailscale with `tailscale serve` (the installer sets this up).
#
#  Paths/bind are overridable via env (also handy for local testing):
#     YSF_CONF_DIR YSF_LOG_DIR YSF_SERVICE YSF_DASH_BIND YSF_DASH_PORT YSF_DASH_NOSUDO
# ============================================================================
import json, os, re, shutil, socket, subprocess, tempfile, hmac
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

CONF_DIR = os.environ.get("YSF_CONF_DIR", "/etc/ysf-reflector")
LOG_DIR  = os.environ.get("YSF_LOG_DIR",  "/var/log/YSFReflector")
SERVICE  = os.environ.get("YSF_SERVICE",  "ysf-reflector.service")
BIND     = os.environ.get("YSF_DASH_BIND", "127.0.0.1")
PORT     = int(os.environ.get("YSF_DASH_PORT", "8073"))
NOSUDO   = os.environ.get("YSF_DASH_NOSUDO") == "1"   # test mode: don't call sudo/systemctl

INI   = os.path.join(CONF_DIR, "YSFReflector.ini")
DENY  = os.path.join(CONF_DIR, "deny.db")
TOKEN_FILE = os.path.join(CONF_DIR, "dashboard.token")
HERE  = os.path.dirname(os.path.abspath(__file__))

# ---- validation ------------------------------------------------------------
RE_CALL = re.compile(r"^[A-Z0-9/\-]{3,12}$")
RE_NAME = re.compile(r"^[A-Za-z0-9 _\-]{1,16}$")
RE_ID   = re.compile(r"^[0-9]{1,5}$")
RE_DESC = re.compile(r"^[^%;\r\n]{0,40}$")

# fullmatch (not match) so a trailing "\n" can't slip a stray line into the config.
def valid_call(s): return bool(RE_CALL.fullmatch(s or ""))
def valid_name(s): return bool(RE_NAME.fullmatch(s or "")) and "%" not in s
def valid_id(s):
    s = s or ""
    return bool(RE_ID.fullmatch(s)) and int(s) != 0        # reject 0 / 00000 / ...
def valid_desc(s): return bool(RE_DESC.fullmatch(s or ""))

def base_call(s):
    """Reduce a callsign to its base form (drop -SSID and /suffix) — the form the
    reflector actually matches in whitelist mode, so AL: entries are never inert."""
    return re.split(r"[-/]", (s or "").upper(), 1)[0]
def valid_port(n):
    try: n = int(n)
    except (TypeError, ValueError): return False
    return 1 <= n <= 65535

# ---- small helpers ---------------------------------------------------------
def run(args, timeout=6):
    """Run a command as an arg list (never shell=True). Returns (rc, stdout)."""
    exe = shutil.which(args[0]) or args[0]
    try:
        p = subprocess.run([exe] + args[1:], capture_output=True, text=True, timeout=timeout)
        return p.returncode, (p.stdout or "")
    except Exception:
        return 127, ""

def read_text(path):
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as f: return f.read()
    except OSError:
        return ""

def write_atomic(path, text):
    d = os.path.dirname(path) or "."
    fd, tmp = tempfile.mkstemp(dir=d)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(text); f.flush(); os.fsync(f.fileno())
        if os.path.exists(path):
            try: shutil.copymode(path, tmp)      # keep the file's original mode (e.g. 0664)
            except OSError: pass
        os.replace(tmp, path)
    finally:
        if os.path.exists(tmp): os.remove(tmp)

def ini_get(key):
    m = re.search(r"(?m)^\s*%s\s*=\s*(.*?)\s*$" % re.escape(key), read_text(INI))
    return m.group(1) if m else ""

def ini_set(key, value):
    """Replace the first `key=...` value line, preserving comments/layout."""
    txt = read_text(INI)
    pat = re.compile(r"(?m)^(\s*%s\s*=).*$" % re.escape(key))
    if not pat.search(txt):
        raise ValueError("key %s not found in config" % key)
    write_atomic(INI, pat.sub(lambda m: m.group(1) + str(value), txt, count=1))

def allow_list():
    calls = []
    for ln in read_text(DENY).splitlines():
        s = ln.strip()
        if s.startswith("AL:") and not s.startswith("#"):
            c = s[3:].strip().upper()
            if c: calls.append(c)
    return sorted(set(calls))

def allow_add(call):
    call = base_call(call)
    if call in allow_list(): return
    txt = read_text(DENY)
    if txt and not txt.endswith("\n"): txt += "\n"
    write_atomic(DENY, txt + "AL:%s\n" % call)

def allow_remove(call):
    call = base_call(call)
    keep = [ln for ln in read_text(DENY).splitlines()
            if ln.strip().upper() != "AL:%s" % call]
    write_atomic(DENY, "\n".join(keep) + "\n")

# ---- status collectors -----------------------------------------------------
def service_active():
    if NOSUDO: return read_text(os.path.join(CONF_DIR, ".fake_active")).strip() == "1"
    rc, _ = run(["systemctl", "is-active", SERVICE])
    return rc == 0

def port_listening(port):
    rc, out = run(["ss", "-H", "-lun"])
    if rc != 0: return None            # unknown (ss missing)
    return bool(re.search(r"[:.]%d\b" % port, out))

def utc_date():
    # UTC date without importing datetime.now-style tz gymnastics
    import time
    return time.strftime("%Y-%m-%d", time.gmtime())

def log_linked_and_calls():
    """Parse today's reflector log: currently-linked stations + recent calls.
    Best-effort + defensive — never raises on an unexpected log shape."""
    path = os.path.join(LOG_DIR, "YSFReflector-%s.log" % utc_date())
    lines = read_text(path).splitlines()[-4000:]
    # currently-linked: scan the block after the LAST "Currently linked" header,
    # pulling any CALLSIGN that precedes an IP (handles single- and multi-line forms).
    idx = -1
    for i, ln in enumerate(lines):
        if "Currently linked" in ln: idx = i
    linked = []
    if idx >= 0:
        crx = re.compile(r"\b([A-Z0-9][A-Z0-9/\-]{2,11})\s*:\s*(?:\d{1,3}\.){3}\d{1,3}")
        for ln in lines[idx:idx + 40]:
            if "No repeaters/gateways" in ln and linked: break
            linked += crx.findall(ln)
    linked = list(dict.fromkeys(linked))          # dedupe, preserve order
    # recent calls: collapse each Received-data..end-of-transmission burst into one.
    calls, in_call, cur = [], False, None
    tsrx = re.compile(r"(\d\d:\d\d:\d\d)")
    for ln in lines:
        if "blocked/CS" in ln: continue
        if "Received data from" in ln and not in_call:
            in_call = True
            who = ln.split("Received data from", 1)[1].split()[0]
            t = tsrx.search(ln)
            cur = (t.group(1) if t else "", who)
        elif "Received end of transmission" in ln and in_call:
            in_call = False
            if cur: calls.append({"time": cur[0], "who": cur[1]})
            cur = None
    return linked, calls[-10:][::-1]

def firewall_hint(port):
    if shutil.which("ufw"):
        return {"tool": "ufw", "cmd": "sudo ufw allow %d/udp" % port}
    if shutil.which("firewall-cmd"):
        return {"tool": "firewalld",
                "cmd": "sudo firewall-cmd --add-port=%d/udp --permanent && sudo firewall-cmd --reload" % port}
    return {"tool": "nftables",
            "cmd": "add 'udp dport %d accept' to your nftables input chain" % port}

def tailscale_info():
    if not shutil.which("tailscale"):
        return {"installed": False, "up": False, "ip": ""}
    rc, out = run(["tailscale", "ip", "-4"])
    ip = out.strip().splitlines()[0].strip() if (rc == 0 and out.strip()) else ""
    return {"installed": True, "up": bool(ip), "ip": ip}

def lan_ip():
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("192.0.2.1", 9))          # RFC5737, no packet actually sent
        ip = s.getsockname()[0]; s.close()
        return ip
    except OSError:
        return ""

def build_status():
    name, rid = ini_get("Name"), ini_get("Id")
    desc = ini_get("Description")
    try: port = int(ini_get("Port") or 42000)
    except ValueError: port = 42000
    checkre = ini_get("CheckRE") or "1"
    linked, calls = log_linked_and_calls()
    ts = tailscale_info()
    lan = lan_ip()
    def entry(ip): return "%s;%s;%s;%s;%d;000;" % (rid or "?????", name or "MYLINK",
                                                   desc or "Private link", ip, port)
    hand_out = []
    if lan:       hand_out.append({"label": "Same LAN as reflector", "ip": lan, "entry": entry(lan)})
    if ts["ip"]:  hand_out.append({"label": "Remote via Tailscale",  "ip": ts["ip"], "entry": entry(ts["ip"])})
    if not hand_out:
        hand_out.append({"label": "Your reflector's reachable IP", "ip": "<REFLECTOR_IP>", "entry": entry("<REFLECTOR_IP>")})
    return {
        "ok": True,
        "identity": {"name": name, "id": rid, "description": desc, "port": port},
        "access": {"checkre": checkre, "allow": allow_list()},
        "service": {"active": service_active(), "listening": port_listening(port)},
        "link": {"linked": linked, "calls": calls},
        "firewall": firewall_hint(port),
        "tailscale": ts,
        "handout": hand_out,
    }

# ---- token / auth ----------------------------------------------------------
def load_token():
    t = read_text(TOKEN_FILE).strip()
    return t or None

ALLOWED_HOSTS = {"127.0.0.1", "localhost", BIND}
def host_ok(headers):
    # Anti-DNS-rebinding: require a Host we serve. (The token is the real credential;
    # this is defense-in-depth.) '.ts.net' covers access via `tailscale serve`.
    h = (headers.get("Host") or "").rsplit(":", 1)[0].strip("[]")
    return bool(h) and (h in ALLOWED_HOSTS or h.endswith(".ts.net"))

# ---- HTTP ------------------------------------------------------------------
class Handler(BaseHTTPRequestHandler):
    server_version = "ysf-dash"
    def log_message(self, *a): pass          # quiet

    def _send(self, code, body, ctype="application/json"):
        if isinstance(body, (dict, list)): body = json.dumps(body)
        data = body.encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", ctype + ("; charset=utf-8" if "text" in ctype or "json" in ctype else ""))
        self.send_header("Content-Length", str(len(data)))
        self.send_header("X-Frame-Options", "DENY")
        self.send_header("Content-Security-Policy", "default-src 'self' 'unsafe-inline'")
        self.send_header("Referrer-Policy", "no-referrer")
        self.end_headers()
        self.wfile.write(data)

    def _guard(self):
        if not host_ok(self.headers):
            self._send(403, {"ok": False, "err": "bad host header"}); return False
        return True

    def _token_ok(self):
        want = load_token()
        if not want: return True             # no token configured (test mode)
        return hmac.compare_digest(self.headers.get("X-YSF-Token", ""), want)

    def do_GET(self):
        if not self._guard(): return
        path = self.path.split("?", 1)[0]
        if path in ("/", "/index.html"):
            # App SHELL only — it carries no secret. The operator supplies the token
            # (from the install output or dashboard.token) via the URL fragment or the
            # unlock prompt; the data + actions below all require it.
            return self._send(200, read_text(os.path.join(HERE, "index.html")), "text/html")
        if path == "/api/status":
            if not self._token_ok():
                return self._send(403, {"ok": False, "err": "unauthorized"})
            try: return self._send(200, build_status())
            except Exception as e:
                return self._send(200, {"ok": False, "err": str(e)[:200]})
        if path == "/api/token":
            ok = self._token_ok()
            return self._send(200 if ok else 403, {"ok": ok})
        return self._send(404, {"ok": False, "err": "not found"})

    def _read_json(self):
        n = int(self.headers.get("Content-Length", "0") or "0")
        if n <= 0 or n > 65536: return {}
        try: return json.loads(self.rfile.read(n).decode("utf-8"))
        except Exception: return {}

    def do_POST(self):
        if not self._guard(): return
        if not self._token_ok():
            return self._send(403, {"ok": False, "err": "bad or missing token"})
        path = self.path.split("?", 1)[0]
        body = self._read_json()
        try:
            if path == "/api/access":
                mode = str(body.get("checkre", ""))
                if mode not in ("-1", "0", "1"):
                    return self._send(400, {"ok": False, "err": "checkre must be -1, 0, or 1"})
                ini_set("CheckRE", mode); return self._send(200, {"ok": True})

            if path == "/api/allow/add":
                c = str(body.get("call", "")).strip().upper()
                if not valid_call(c): return self._send(400, {"ok": False, "err": "invalid callsign"})
                allow_add(c); return self._send(200, {"ok": True, "allow": allow_list()})

            if path == "/api/allow/remove":
                c = str(body.get("call", "")).strip().upper()
                if not valid_call(c): return self._send(400, {"ok": False, "err": "invalid callsign"})
                allow_remove(c); return self._send(200, {"ok": True, "allow": allow_list()})

            if path == "/api/identity":
                name = str(body.get("name", "")).strip()
                rid  = str(body.get("id", "")).strip()
                desc = str(body.get("description", "")).strip()
                port = body.get("port", "")
                if not valid_name(name): return self._send(400, {"ok": False, "err": "name: 1-16 chars A-Z 0-9 space _ - (no %)"})
                if not valid_id(rid):    return self._send(400, {"ok": False, "err": "id: 1-5 digits, not 0"})
                if not valid_desc(desc): return self._send(400, {"ok": False, "err": "description: <=40 chars, no % or ;"})
                if not valid_port(port): return self._send(400, {"ok": False, "err": "port: 1-65535"})
                ini_set("Name", name); ini_set("Id", rid)
                ini_set("Description", desc); ini_set("Port", int(port))
                return self._send(200, {"ok": True})

            if path == "/api/restart":
                if NOSUDO: return self._send(200, {"ok": True, "note": "test mode: restart skipped"})
                sc = shutil.which("systemctl") or "/usr/bin/systemctl"
                rc, _ = run(["sudo", "-n", sc, "restart", SERVICE], timeout=20)
                return self._send(200, {"ok": rc == 0, "rc": rc})

            return self._send(404, {"ok": False, "err": "not found"})
        except Exception as e:
            return self._send(500, {"ok": False, "err": str(e)[:200]})

def main():
    httpd = ThreadingHTTPServer((BIND, PORT), Handler)
    print("ysf-reflector dashboard on http://%s:%d  (conf=%s)" % (BIND, PORT, CONF_DIR), flush=True)
    try: httpd.serve_forever()
    except KeyboardInterrupt: pass

if __name__ == "__main__":
    main()
