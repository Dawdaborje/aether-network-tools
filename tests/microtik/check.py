"""Self-check for microtik/main.rhai. Run: python3 check.py (builds the small Rhai runner first)."""
import json, subprocess, sys, tempfile, os, copy, re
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
      "radius_secret": "abcdefghijklmnop1234", "read_password": "readonlyreadonly1234", "enrol_url": "https://netops.example.com/api/hooks/o/netops/enrol",
      "enrol_token": "tok_abcdefghijklmnop", "enrol_code": "CODE12345678", "portal_host": "portal.example.com",
      "walled_garden": ["*.modempay.com", "portal.example.com"]}
fails = []
def check(cond, what):
    if not cond: fails.append(what)

rc, out = call("setup_script", ok)
check(rc == 0, "valid input is accepted")
s = out["script"] if rc == 0 else ""
for needle in ['/interface wireguard add name="halcyon"', "use-radius=yes", "timeout=3s", "check-certificate=yes",
               "allowed-address=10.88.0.1/32", 'dst-host="*.modempay.com"', "login.html", "alogin.html", "url=\\$(link-status)"]:
    check(needle in s, f"script has {needle}")
check(s.count("action=add-src-to-address-list") == 1 and 'ttl="equal:$n"' in s and "{63; 127}" in s, "devices behind another router are noted")
check(s.count("if(!c||!c.value)go(u)},5000)") == 4, "a page that found no portal asks again")
check(s.count('dst-host="portal.example.com"') == 4, "walled-garden hosts are not repeated")  # find + add, http and https
check('walled-garden ip add dst-host="portal.example.com" action=accept' in s and 'walled-garden ip add dst-host="*.' not in s
      and 'name="modempay.com" type=FWD match-subdomain=yes address-list="halcyon-open"' in s, "the portal and payment sites open over https before sign-in")
check(s.count("/ip dns set address-list-extra-time=1h") == 1, "a payment site stays open while a guest pays")
check("${" not in s and "\\$(link-login-only)" in s, "Hotspot variables are escaped for RouterOS")
check("name='username'" in s and "this.password.value=u.value" in s and "No code? Buy one online" in s, "the login page has a code box and a link to the portal")
# The five pages as RouterOS stores them: what stands between the quotes, with the backslashes resolved.
pages = {m[2]: re.sub(r"\\(.)", r"\1", m[1]) for m in re.finditer(r':local page "((?:[^"\\]|\\.)*)"; :if \(\[:len \[/file find name="hotspot/(\w+)\.html"', s)}
check(sorted(pages) == ["alogin", "error", "login", "logout", "status"], f"five router pages: {sorted(pages)}")
check(not re.search(r'contents="(?:[^"\\]|\\.)*(?<!\\)\$', s), "no Hotspot variable is left for RouterOS to fill in")
for name in pages:
    check(pages[name].startswith("<!-- halcyon -->") and pages[name].endswith("</html>"), f"{name} is whole")
for name in ("login", "status", "logout", "error"):
    check("className='w'" in pages.get(name, "").split("<body")[0] and "i.onerror=no" in pages.get(name, ""), f"{name} waits behind Opening, and comes up when the portal fails")
    check("stop();show()" in pages.get(name, ""), f"{name} never flashes by before a slow portal")
check("b.disabled=true" in pages.get("login", ""), "a second tap on Connect asks nothing")
check("data-s='$(radius8-14988)'" in pages.get("status", ""), "the portal is told the guest's speed")
check("dst-address=$at dst-port=443" in s and 'reject-with=tcp-reset protocol=tcp dst-port=443 in-interface=$on' in s, "https to the short address is refused, so browsers go on to http")
check("data-v='$(radius18)'" in pages.get("status", "") and "data-m='$(mac)'" in pages.get("status", ""), "the portal is told the voucher and the device's address")
check("erase-cookie=on" in pages.get("status", ""), "Log out also forgets the phone")
check("halcyon.js" not in s, "no design, no design file")
# With the owner's design: the router fetches it as a file, once, and its pages dress themselves in it.
mark = "0123456789abcdef0123456789abcdef"
rc, d = call("setup_script", dict(ok, hotspot_name="shop-wifi.example.com", guest_pages=mark, codes_key=mark, update=True, write_password="writewritewrite12345"))
check(rc == 0, "a design is accepted")
d = d["script"] if rc == 0 else ""
check(f'dst-path=$gf' in d and f'\\"mark\\":\\"{mark}\\"' in d and "output=file" in d, "the design is fetched as a file")
check(d.count(f"halcyon('/halcyon-{mark}.json'") == 4 and d.count(f"<script src='/halcyon.js?{mark}'>") == 4, "four pages use the design")
check(d.index("dst-path=$gf") < d.index("login.html") < d.index("/file remove $f }") < d.index(':error "halcyon: the guest pages did not arrive'), "fetched before the pages change, the old one removed after")
js = re.search(r'\{ :local js "((?:[^"\\]|\\.)*)"', d)
js = re.sub(r"\\(.)", lambda m: "\n" if m[1] == "n" else m[1], js[1]) if js else ""
check(subprocess.run(["node", "--check", "-"], input=js, text=True, capture_output=True).returncode == 0 and js.startswith("function halcyon"), "its script is whole")
# A router cuts a download at 64512 bytes, and then refuses all of it. With names and secrets as long as a real client's.
rc, big = call("setup_script", dict(ok, guest_pages=mark, codes_key=mark, update=True, write_password="w" * 32, read_password="r" * 32, radius_secret="s" * 32,
    router_id="mdl_" + "a" * 20 + ":" + "b" * 20, name="n" * 32, enrol_token="whsec_" + "0" * 48, enrol_url="https://a-long-client.aetherworkplace.com/api/hooks/a_long_client/netops/enrol",
    portal_host="a-long-client.aetherworkplace.com", hotspot_name="a-long-client-wifi.aetherworkplace.com", endpoint_host="cloudapi.aetherworkplace.com",
    walled_garden=["*.modempay.com", "*.wave.com"], bridge="bridge_hotspot", interfaces=[f"ether{n}" for n in range(1, 13)], guest_range="10.10.0.0/19"))
size = len(json.dumps({"script": big["script"]})) if rc == 0 else 0
check(0 < size < 60000, f"the setup stays under what a router can fetch: {size} {big if rc else ''}")
check("halcyon-codes" not in s and d.count(':local codesJob "') == 1 and f'\\\\\\"key\\\\\\":\\\\\\"{mark}' in d, "the job for offline codes, with this router's own key")
print("the longest setup, as sent:", size, "bytes")
if "--pages" in sys.argv:
    out_dir = sys.argv[sys.argv.index("--pages") + 1]
    open(os.path.join(out_dir, "halcyon.js"), "w").write(js)
    for m in re.finditer(r':local page "((?:[^"\\]|\\.)*)"; :if \(\[:len \[/file find name="hotspot/(\w+)\.html"', d): pages[m[2]] = re.sub(r"\\(.)", r"\1", m[1])
if "--pages" in sys.argv:  # write them out, to open in a browser
    for name, html in pages.items():
        with open(os.path.join(sys.argv[sys.argv.index("--pages") + 1], name + ".html"), "w") as f: f.write(html)
check(call("setup_script", ok)[1] == out, "same input gives the same script")

def bad(key, value, what):
    d = copy.deepcopy(ok); d[key] = value
    rc, _ = call("setup_script", d)
    check(rc != 0, f"refused: {what}")
bad("name", 'x"; /system reset-configuration; "', "a quote in the name")
check('policy=read,api,test' in s and 'password="readonlyreadonly1234" address=10.88.0.1/32' in s, "the read-only user is limited to the server")
# RouterOS lists each open API connection as one more, dynamic, "api" service; `get` on two items stops the script.
check(s.count('/ip service find name="api" and !dynamic]') == s.count("/ip service find") == 2, "the API service is found while the edge is connected")
check('dst-port=8728 comment="halcyon api"' in s and "policy=read,write" not in s, "the API is open to the tunnel only")
d = dict(ok); d["device_macs"] = ["AA:BB:CC:DD:EE:01"]
check("ip-binding add mac-address=AA:BB:CC:DD:EE:01 type=bypassed" in call("setup_script", d)[1]["script"], "known devices pass the sign-in wall")
check(':find "AA:BB:CC:DD:EE:01,' in call("setup_script", d)[1]["script"] and ':find "" ' in call("setup_script", dict(d, device_macs=[]))[1]["script"], "one that is no longer known does not")
bad("device_macs", ['AA:BB:CC:DD:EE:01"; /x'], "script syntax in a MAC address")
check('{"wifi.status"; "wifi.lan"}' in s and "/ip dns static add name=$n address=$at" in s and s.index("static add") > s.index(":local prof "), "guests get a short address for their status page")
check("wifi.status" not in call("setup_script", dict(ok, hotspot_name="acme-wifi.example.com"))[1]["script"].split("dns-name=")[1].split("\n")[0], "it does not replace the router's own name")
d = dict(ok); d["hotspot_name"] = "acme-wifi.example.com"
check('login-by=$lb dns-name="acme-wifi.example.com"' in call("setup_script", d)[1]["script"], "the router gets its name")
check("/ip hotspot set $srv login-timeout=2m" in call("setup_script", ok)[1]["script"], "a device that is not signed in is asked about again")
check("find default=yes] shared-users=unlimited" in s and "addresses-per-mac=10" in s, "the router leaves counting devices to NetOps")
check("dns-name" not in call("setup_script", ok)[1]["script"], "no name leaves the router's own")
bad("hotspot_name", ['a" /x', ""], "script syntax in the name")
d = dict(ok); d["write_password"] = "changechangechange12"
for fn in ("setup_script", "device_script"):
    t = call(fn, d)[1]["script"]
    check('/user add name="halcyon-change" group="halcyon-change" password="changechangechange12" address=10.88.0.1/32' in t, f"{fn}: the change account works from the server only")
    t = call(fn, ok)[1]["script"]
    check("/user add name=\"halcyon-change\"" not in t and "/user remove [/user find name=\"halcyon-change\"]" in t, f"{fn}: no change account unless allowed")
w = call("setup_script", d)[1]["script"]
job = re.search(r'/system scheduler add name="halcyon-update".*? on-event="((?:[^"\\]|\\.)*)"', w)
job = re.sub(r"\\(.)", lambda m: "\n" if m[1] == "n" else m[1], job[1]) if job else ""
check('check-certificate=yes' in job and '\\"op\\":\\"update\\"' in job and '\\"code\\":\\"$c\\"' in job and job.count("{") == job.count("}"), f"the router can update itself: {job}")
check("CODE12345678" not in job and "halcyon-update" not in s.replace("scheduler find", "").replace("scheduler remove", "").replace('name="halcyon-update"', ""), "the job holds no code, and is there only when changes are allowed")
u = call("setup_script", dict(d, update=True))[1]["script"]
check("/interface wireguard" not in u and "public_key" not in u and u.count("/system scheduler add") == 1 and "use-radius=yes" in u, "an update leaves the tunnel alone")
check("CODE12345678" not in u, "an update is the same text whatever its code")
check('src-address-list="halcyon-paying" dst-address-list="halcyon-check" action=accept' in s and 'name="connectivitycheck.gstatic.com" type=FWD address-list="halcyon-check"' in s, "a paying phone passes its internet check, and nothing else")
check("buy?login=$(link-login-only-esc)%3Fpmac%3D$(mac)&dst=" in pages["login"] and "%3Fpmac%3D$(mac)'" in pages["error"], "the portal is told which phone it is")
bad("write_password", ['short', 'x" /user add name=evil'], "a bad change password")
rc, dev = call("device_script", ok)
check(rc == 0 and "/interface wireguard add" in dev["script"] and "halcyon-read" in dev["script"] and "/radius" not in dev["script"] and "hotspot" not in dev["script"], "a device gets the tunnel and the reader only")
bad("read_password", 'a' * 16 + '"; /user add', "script syntax in the read password")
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
      "Mikrotik-Total-Limit-Gigawords": 1, "Mikrotik-Rate-Limit": "512k/2000k", "Acct-Interim-Interval": 60},
      f"reply attributes: {a}")
check(call("reply_attributes", {"seconds_left": 0})[0] != 0, "refused: nothing left")
check(call("reply_attributes", {})[1]["attributes"] == {"Acct-Interim-Interval": 60}, "unlimited has no limits")

check(call("reply_attributes", {"code": "ABCD2345"})[1]["attributes"].get("Reply-Message") == "ABCD2345", "a router let on by its MAC is told its code")
check(call("reply_attributes", {"code": "AB'+x()+"})[0] != 0, "refused: script syntax in the code")
rc, d = call("disconnect", {"tunnel_ip": "10.88.0.2", "acct_session_id": "81c0001", "user_name": "ABCD2345"})
check(rc == 0 and d["port"] == 3799 and d["attributes"]["Acct-Session-Id"] == "81c0001", f"disconnect: {d}")
rc, d = call("change_limits", {"tunnel_ip": "10.88.0.2", "acct_session_id": "81c0001", "ip": "10.5.50.10", "seconds": 600, "bytes": 6000000000, "rate_up": 3000000, "rate_down": 7000000})
check(rc == 0 and d["code"] == "CoA-Request" and d["attributes"] == {"Acct-Session-Id": "81c0001", "Framed-IP-Address": "10.5.50.10", "Session-Timeout": 600,
      "Mikrotik-Total-Limit": 1705032704, "Mikrotik-Total-Limit-Gigawords": 1, "Mikrotik-Rate-Limit": "3000k/7000k"}, f"change_limits: {d}")
rc, d = call("change_limits", {"tunnel_ip": "10.88.0.2", "acct_session_id": "81c0001"})
check(rc == 0 and [d["attributes"][k] for k in ("Session-Timeout", "Mikrotik-Total-Limit", "Mikrotik-Rate-Limit")] == [0, 0, "0k/0k"], f"no limit takes an old one away: {d}")
check(call("disconnect", {"tunnel_ip": "10.88.0.2"})[0] != 0, "refused: disconnect without a session id")
rc, d = call("disconnect", {"tunnel_ip": "10.88.0.2", "acct_session_id": "81c0001", "ip": "10.5.50.10"})
check(rc == 0 and d["attributes"]["Framed-IP-Address"] == "10.5.50.10", f"disconnect carries the guest's address: {d}")
check(call("disconnect", {"tunnel_ip": "10.88.0.2", "acct_session_id": "81c0001", "ip": "10.5.50.999"})[0] != 0, "refused: a bad guest address")

check(call("health", {"tunnel_online": True, "seconds_since_seen": 10})[1]["ok"] is True, "health ok")
check(call("health", {"tunnel_online": False, "seconds_since_seen": 900})[1]["ok"] is False, "health down")
check(call("describe", {})[1]["vendor"] == "MikroTik", "describe")

# One line to paste, and the guest network for a router that has none.
line_in = {k: ok[k] for k in ("router_id", "enrol_url", "enrol_token", "enrol_code")}
rc, out = call("setup_line", line_in)
check(rc == 0 and out["line"].index("on-error") < out["line"].index("}; $f;"), "a script that stops shows its own error, not the download's")
line = out["line"] if rc == 0 else str(out)
check(rc == 0 and "\n" not in line and "?" not in line, "the setup line is one line, without the key that opens help")
body = re.search(r'http-data="((?:[^"\\]|\\.)*)"', line)
check(body and json.loads(re.sub(r"\\(.)", r"\1", body[1])) == {"op": "script", "router": ok["router_id"], "code": ok["enrol_code"]}, "the setup line sends valid JSON")
check("check-certificate=yes" in line and line.count("{") == line.count("}"), "the setup line checks the certificate and closes its braces")
for bad in ({"enrol_url": "http://x.example/api"}, {"enrol_code": 'a"; /system reset'}, {"enrol_token": "short"}):
    check(call("setup_line", {**line_in, **bad})[0] != 0, f"setup line refuses {bad}")
check("halcyon-guests" not in s, "no guest network unless a Wi-Fi name is given")
for ports in (True, False):
    rc, out = call("setup_script", {**ok, "wifi_name": "Coast Free Wi-Fi", "guest_ports": ports})
    g = out["script"] if rc == 0 else ""
    check('configuration.ssid="Coast Free Wi-Fi"' in g and "[/ip hotspot find]] = 0) do={" in g, "the guest network carries the Wi-Fi name, only without a Hotspot")
    check(('default-name!="ether2"' in g) == ports, "cables move only when asked, never port 2")
    bare = re.sub(r'"(?:[^"\\]|\\.)*"', '""', "\n".join(l for l in g.split("\n") if not l.startswith("#")))
    check(bare.count("{") == bare.count("}") and bare.count("[") == bare.count("]"), "brackets close")
    check(g.find("connection-state=established,related in-interface") < g.find("chain=input action=drop in-interface"), "answers pass before the drop")
check(call("setup_script", {**ok, "wifi_name": 'x" /user add'})[0] != 0, "a Wi-Fi name cannot carry commands")

# A chosen existing bridge with chosen interfaces (the owner's own bridge, whatever Hotspot is already there).
cbd = {**ok, "bridge": "bridge_hostpot", "interfaces": ["wifi1-5G", "wifi2-2.4G", "ether2", "ether3", "ether4"]}
rc, out = call("setup_script", cbd)
check(rc == 0, "a chosen bridge is accepted")
cb = out["script"] if rc == 0 else ""
check("ether2 is this router's internet cable" in cb and cb.index("internet cable") < cb.index("/ip address add address=10.5.50.1"), "the internet cable is refused before anything changes")
check('address=10.5.50.1/24 interface="bridge_hostpot"' in cb and 'interface="bridge_hostpot" address-pool="halcyon-guests"' in cb, "the guest network is wired to the chosen bridge")
# The Hotspot redirects guest DNS to UDP 64872, so the UDP input rule must allow it, not only TCP — else no guest resolves and the portal never shows.
check('protocol=udp in-interface="bridge_hostpot" dst-port=53,67,64872-64875' in cb, "guest DNS over UDP (hotspot port 64872) is allowed, not just TCP")
for name in ("wifi1-5G", "wifi2-2.4G", "ether2", "ether3", "ether4"):
    check(f'/interface bridge port add bridge="bridge_hostpot" interface="{name}"' in cb, f"{name} joins the chosen bridge")
check("ether5" not in cb and "ether1" not in cb, "unchosen and WAN ports are left alone")
check('/interface bridge add name="halcyon-guests"' not in cb, "no new bridge is made when one is chosen")
check('[/ip hotspot find name="halcyon"]' in cb, "the use-radius step targets our named server, not the only-one find")
check('/interface bridge port set $p bridge="bridge_hostpot"' in cb, "an interface already on a bridge is moved, not duplicated")
check('/ip address find interface="bridge_hostpot" address=10.5.50.1/24' in cb
      and 'else={ /ip address set [/ip address find interface="bridge_hostpot" address=10.5.50.1/24] comment="halcyon" }' in cb,
      "a guest IP added by hand is adopted (found by address+interface), not re-added that aborts the import")
check(call("setup_script", cbd)[1]["script"] == cb, "same chosen-bridge input gives the same script")
check(call("setup_script", {**cbd, "interfaces": ['wifi1-5G" /user add']})[0] != 0, "an interface name cannot carry commands")
check(call("setup_script", {**cbd, "interfaces": []})[0] != 0, "at least one interface is required")

# The guest network's addresses are the owner's to choose, on their own bridge or on ours.
for shape in ({"bridge": "bridge_hostpot", "interfaces": ["ether2"]}, {"wifi_name": "Coast"}):
    rc, out = call("setup_script", {**ok, **shape, "guest_range": "10.20.4.0/22"})
    g = out["script"] if rc == 0 else str(out)
    for needle in ("address=10.20.4.1/22", "ranges=10.20.4.10-10.20.7.254", "network add address=10.20.4.0/22 gateway=10.20.4.1 dns-server=10.20.4.1",
                   "src-address=10.20.4.0/22", "hotspot-address=10.20.4.1"):
        check(needle in g, f"the chosen range is used: {needle}")
    check("10.5.50" not in g, "nothing of the usual range is left")
    check(call("setup_script", {**ok, **shape, "guest_range": ""})[1] == call("setup_script", {**ok, **shape})[1], "an empty range is the usual one")
    check("ranges=10.5.50.10-10.5.50.254" in call("setup_script", {**ok, **shape})[1]["script"], "the usual range")
for r, last in (("172.16.0.0/16", "172.16.255.254"), ("192.168.40.0/24", "192.168.40.254")):
    check(f"-{last} " in call("setup_script", {**cbd, "guest_range": r})[1]["script"], f"{r} ends at {last}")
for r in ("10.88.0.0/16", "10.88.3.0/24", "8.8.8.0/24", "172.32.0.0/16", "192.169.0.0/24", "10.0.0.0/8", "10.20.0.0/25", "10.20.1.0/22",
          "10.20.0.0", "10.20.0.0/", "10.20.0.0/24/2", '10.20.0.0/24" /user add', "300.1.1.0/24"):
    check(call("setup_script", {**cbd, "guest_range": r})[0] != 0, f"refused as a guest range: {r}")

# Guests reach no private network behind the router but what the owner allows, on a new router and on one set up earlier.
for shape, on in (({"bridge": "bridge_hostpot", "interfaces": ["ether2"]}, "bridge_hostpot"), ({"wifi_name": "Coast"}, "halcyon-guests")):
    g = call("setup_script", {**ok, **shape, "guest_allow": ["192.168.8.20", "10.30.0.0/24"]})[1]["script"]
    order = [g.find(x) for x in ("chain=input action=drop in-interface", "action=drop dst-address=10.88.0.0/16", "action=accept dst-address=192.168.8.20\n", "action=accept dst-address=10.30.0.0/24\n",
                                 '{"10.0.0.0/8"; "172.16.0.0/12"; "192.168.0.0/16"}', "/ip firewall filter remove $was")]
    check(-1 not in order and order == sorted(order), f"the tunnel is closed, then the exceptions, then the rest, on {on}: {order}")
    check(f'chain=forward in-interface="{on}" comment="halcyon guests" place-before=$wall action=drop' in g, f"on the guest network only: {on}")
    g = call("setup_script", {**ok, **shape})[1]["script"]
    check("action=accept dst-address" not in g and '"172.16.0.0/12"' in g, "nothing is allowed unless asked")
for a in ("8.8.8.8", "0.0.0.0/0", "10.0.0.0/7", "172.16.0.0/11", "192.168.0.0/15", "10.1.1.1/33", "10.1.1.1/", "10.1.1.1/8/8", '10.1.1.1" /user add', "10.1.1"):
    check(call("setup_script", {**cbd, "guest_allow": [a]})[0] != 0, f"refused as an exception: {a}")

# Admin devices log in by MAC and are redirected to Aether.
check("login-by=cookie,http-chap,http-pap,mac" in cb, "profile_allows_mac_login: the halcyon profile is created with MAC login")
check(':if ([:typeof [:find $lb "mac"]] = "nil")' in s, "an existing Hotspot profile is given MAC login too")
check(':set lb ($lb, "mac-cookie")' in s and "shared-users=unlimited mac-cookie-timeout=30d" in s, "a phone that comes back is signed in again by itself, for a month")
rc, a = call("reply_attributes", {"redirect_url": "https://app.example.com/home"})
check(rc == 0 and a["attributes"]["WISPr-Redirection-URL"] == "https://app.example.com/home", f"an admin reply carries the redirect URL: {a}")
check("WISPr-Redirection-URL" not in call("reply_attributes", {})[1]["attributes"], "no redirect unless an admin URL is given")
check(call("reply_attributes", {"redirect_url": 'https://x" /user add'})[0] != 0, "refused: script syntax in the redirect URL")

# https for the router's own page: only with a name of its own and the key the server knows this router by.
rc, out = call("setup_script", {**ok, "hotspot_name": "shop-wifi.example.com", "codes_key": "0123456789abcdef" * 2})
h = out["script"] if rc == 0 else ""
job = next((re.sub(r"\\(.)", lambda m: "\n" if m[1] == "n" else m[1], m[1]) for m in re.finditer(r':local httpsJob "((?:[^"\\]|\\.)*)"', h)), "")
check(':local wifi "shop-wifi.example.com"' in job and ok["enrol_url"] + '/" . $1' in job, "the certificate job knows its name and where to ask")
check(job.count("{") == job.count("}") and job.count("[") == job.count("]"), "the certificate job is whole")
check('"expires-after") > 2d' in job and 'check-certificate=yes' in job, "a certificate that runs out is not used")
check("halcyon-https" not in s, "no certificate job without a name")
check(h.count("L.indexOf('https:')==0") == 4, "a router page opened over http goes on to https")

print("\n".join(["FAIL: " + f for f in fails]) or "all microtik checks passed")
sys.exit(1 if fails else 0)
