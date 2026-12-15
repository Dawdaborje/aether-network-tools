"""Self-check for microtik/main.rhai. Run: python3 check.py (builds the small Rhai runner first)."""
import json, subprocess, sys, tempfile, os, copy
here = os.path.dirname(os.path.abspath(__file__))
script = os.path.join(here, "..", "..", "microtik", "main.rhai")
subprocess.run(["cargo", "build", "-q"], cwd=here, check=True)
exe = os.path.join(here, "target", "debug", "rhai-run")

def call(fn, data):
    with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False) as f:
        json.dump(data, f)
    p = subprocess.run([exe, script, fn, f.name], capture_output=True, text=True)
    os.unlink(f.name)
    return p.returncode, (json.loads(p.stdout) if p.returncode == 0 else p.stdout.strip())

ok = {"router_id": "router:abc123", "name": "shop-1", "tunnel_ip": "10.88.0.2",
      "server_public_key": "A" * 43 + "=", "endpoint_host": "wg.example.com", "endpoint_port": 51820,
      "radius_secret": "abcdefghijklmnop1234", "enrol_url": "https://netops.example.com/api/hooks/o/netops/enrol",
      "enrol_token": "tok_abcdefghijklmnop", "enrol_code": "CODE12345678", "portal_host": "portal.example.com",
      "walled_garden": ["*.modempay.com", "portal.example.com"]}
fails = []
def check(cond, what):
    if not cond: fails.append(what)

rc, out = call("setup_script", ok)
check(rc == 0, "valid input is accepted")
s = out["script"] if rc == 0 else ""
for needle in ['/interface wireguard add name="halcyon"', "use-radius=yes", "timeout=3s", "check-certificate=yes",
               "allowed-address=10.88.0.1/32", 'dst-host="*.modempay.com"', "login.html"]:
    check(needle in s, f"script has {needle}")
check(s.count('dst-host="portal.example.com"') == 2, "walled-garden hosts are not repeated")  # find + add
check("${" not in s and "\\$(link-login-only)" in s, "Hotspot variables are escaped for RouterOS")
check("name='username'" in s and "this.password.value=this.username.value" in s and "No code? Buy one online" in s, "the login page has a code box and a link to the portal")
check(call("setup_script", ok)[1] == out, "same input gives the same script")

def bad(key, value, what):
    d = copy.deepcopy(ok); d[key] = value
    rc, _ = call("setup_script", d)
    check(rc != 0, f"refused: {what}")
bad("name", 'x"; /system reset-configuration; "', "a quote in the name")
bad("radius_secret", 'a' * 16 + '$[/system reboot]', "script syntax in the secret")
bad("walled_garden", ['a.com" action=allow; /x'], "a quote in a walled-garden host")
bad("tunnel_ip", "10.89.0.2", "an address outside 10.88.0.0/16")
bad("tunnel_ip", "10.88.0.1", "the server's own address")
bad("tunnel_ip", "10.88.0.300", "an octet over 255")
bad("server_public_key", "short=", "a short WireGuard key")
bad("enrol_url", "http://netops.example.com/enrol", "a plain http enrol address")
bad("endpoint_port", "51820", "a port that is not a number")
bad("portal_host", "-bad..host", "a malformed host")
d = copy.deepcopy(ok); del d["enrol_code"]
check(call("setup_script", d)[0] != 0, "refused: a missing enrol code")

rc, a = call("reply_attributes", {"seconds_left": 3600, "bytes_left": 5000000000, "rate_up": 512000, "rate_down": 2000000})
check(rc == 0 and a["attributes"] == {"Session-Timeout": 3600, "Mikrotik-Total-Limit": 705032704,
      "Mikrotik-Total-Limit-Gigawords": 1, "Mikrotik-Rate-Limit": "512k/2000k", "Acct-Interim-Interval": 300},
      f"reply attributes: {a}")
check(call("reply_attributes", {"seconds_left": 0})[0] != 0, "refused: nothing left")
check(call("reply_attributes", {})[1]["attributes"] == {"Acct-Interim-Interval": 300}, "unlimited has no limits")

rc, d = call("disconnect", {"tunnel_ip": "10.88.0.2", "acct_session_id": "81c0001", "user_name": "ABCD2345"})
check(rc == 0 and d["port"] == 3799 and d["attributes"]["Acct-Session-Id"] == "81c0001", f"disconnect: {d}")
check(call("disconnect", {"tunnel_ip": "10.88.0.2"})[0] != 0, "refused: disconnect without a session id")

check(call("health", {"tunnel_online": True, "seconds_since_seen": 10})[1]["ok"] is True, "health ok")
check(call("health", {"tunnel_online": False, "seconds_since_seen": 900})[1]["ok"] is False, "health down")
check(call("describe", {})[1]["vendor"] == "MikroTik", "describe")

print("\n".join(["FAIL: " + f for f in fails]) or "all microtik checks passed")
sys.exit(1 if fails else 0)
