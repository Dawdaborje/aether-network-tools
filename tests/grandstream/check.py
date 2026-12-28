"""Self-check for grandstream/main.rhai. Run: python3 check.py (builds the small Rhai runner of tests/microtik first)."""
import json, os, subprocess, tempfile
here = os.path.dirname(os.path.abspath(__file__))
runner = os.path.join(here, "..", "microtik")
subprocess.run(["cargo", "build", "-q"], cwd=runner, check=True)

def call(fn, data):
    with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False) as f:
        json.dump(data, f)
    p = subprocess.run([os.path.join(runner, "target", "debug", "rhai-run"), os.path.join(here, "..", "..", "grandstream", "main.rhai"), fn, f.name], capture_output=True, text=True)
    os.unlink(f.name)
    assert p.returncode == 0, p.stdout + p.stderr
    return json.loads(p.stdout)

G = "1.3.6.1.4.1.42397.1.1."
col = lambda n: f"{G}3.3.1.{n}"
old = G + "1.3.1.1"
asked = call("snmp_questions", {})
assert asked["lists"] == [*map(col, range(1, 10)), old], asked["lists"]

# As a GWN7664 answered; the second phone gives no name.
a = {G + "2.1.0": "GWN7664", G + "2.4.0": "1.0.27.20\\00", old: [],
     col(2): ["02:00:00:00:00:01", "02:00:00:00:00:02"], col(3): ["10.5.50.252", "10.5.50.251"], col(5): ["Guests", "Guests"], col(7): ["15900", "odd"], col(9): ["Phone", ""]}
h = call("health", {"answers": a})
assert (h["board"], h["version"]) == ("GWN7664", "1.0.27.20"), h
assert h["wifi"] == [{"mac": "02:00:00:00:00:01", "address": "10.5.50.252", "port": "Guests", "seconds": 159, "name": "Phone"},
                     {"mac": "02:00:00:00:00:02", "address": "10.5.50.251", "port": "Guests"}], h["wifi"]
assert call("health", {"answers": {**a, G + "2.4.0": "1.0\0"}})["version"] == "1.0"
# A phone left between two columns: no name is better than another phone's name.
assert all("name" not in p for p in call("health", {"answers": {**a, col(9): ["Phone"]}})["wifi"])
# As a GWN7630LR answered: the same table, one column earlier, with the radio's address in column 3.
b = {G + "2.1.0": "GWN7630LR", G + "2.4.0": "1.0.25.42\\00", old: [], col(1): ["02:00:00:00:00:01"], col(2): ["10.10.0.119"], col(3): ["02:00:00:00:00:82"], col(4): ["Free Wi-Fi"],
     col(5): ["-71"], col(6): ["192000"], col(7): [""], col(8): ["Redmi"], col(9): ["Android"]}
assert call("health", {"answers": b})["wifi"] == [{"mac": "02:00:00:00:00:01", "address": "10.10.0.119", "port": "Free Wi-Fi", "signal": -71, "seconds": 1920, "name": "Redmi"}]
h = call("health", {"answers": {old: ["x", "y"], col(2): []}})
assert h["clients"] == 2 and "wifi" not in h, "other firmware is still counted"
assert call("health", {"answers": {**a, **{col(n): [] for n in (2, 3, 5, 7, 9)}}})["clients"] == 0
print("all grandstream checks passed")
