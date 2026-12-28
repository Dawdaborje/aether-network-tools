// grandstream: Grandstream GWN access points, read over SNMP on their own network. Never their cloud, never GWN Manager.
// Pure functions: NetOps has the site's MikroTik ask the questions, and gives the answers to `health`.
// GWN devices answer SNMP reads only (no Set), so this driver cannot change a setting.

private fn system(n) { `1.3.6.1.2.1.1.${n}.0` }

fn describe(input) {
    #{ vendor: "Grandstream", os: "GWN", features: ["health"], needs: "snmp" }
}

// The standard questions every SNMP device answers.
// Grandstream's own numbers are from its file GRANDSTREAM-GWN-MIB-2023-08-16. All of them are read-only there, and
// processor and memory are not among them.
private fn model_oid() { "1.3.6.1.4.1.42397.1.3.1.1.0" }
private fn version_oid() { "1.3.6.1.4.1.42397.1.3.1.4.0" }
// One row per connected phone: its MAC address.
private fn clients_oid() { "1.3.6.1.4.1.42397.1.1.1.3.1.1" }
// A GWN7664 with firmware 1.0.27.20 keeps them elsewhere (read from a real one, 2026-12-24).
private fn own(n) { `1.3.6.1.4.1.42397.1.1.2.${n}.0` }
// Its phones, one column each: MAC, address, radio, Wi-Fi name, signal, time connected (1/100 s), one more, name. A GWN7664 starts at column 2,
// a GWN7630LR with firmware 1.0.25.42 at column 1 (read from a real one, 2026-12-28).
private fn phone(n) { `1.3.6.1.4.1.42397.1.1.3.3.1.${n}` }

fn snmp_questions(input) {
    #{ oids: [system(1), system(3), system(5), "1.3.6.1.2.1.2.1.0", model_oid(), version_oid(), own(1), own(4)],
       lists: [phone(1), phone(2), phone(3), phone(4), phone(5), phone(6), phone(7), phone(8), phone(9), clients_oid()] }
}

// The columns are read one after the other: one of another length changed in between, so it is left out.
private fn cell(column, rows, i) {
    if type_of(column) != "array" || column.len() != rows || column[i] == "" { return (); }
    column[i]
}

private fn has_macs(column) { type_of(column) == "array" && column.len() > 0 && column[0].len() == 17 && column[0][2] == ':' }

// The phones on the access point.
private fn phones(a) {
    let rows = [];
    let at = if has_macs(a[phone(1)]) { 1 } else { 2 };
    let macs = a[phone(at)];
    if type_of(macs) != "array" { return rows; }
    let n = macs.len();
    for (mac, i) in macs {
        let row = #{ mac: mac };
        let address = cell(a[phone(at + 1)], n, i);
        if address != () { row.address = address; }
        let wifi = cell(a[phone(at + 3)], n, i);
        if wifi != () { row.port = wifi; }
        let name = cell(a[phone(at + 7)], n, i);
        if name != () { row.name = name; }
        let signal = cell(a[phone(at + 4)], n, i);
        if signal != () { try { row.signal = parse_int(signal); } catch { } }
        let time = cell(a[phone(at + 5)], n, i);
        if time != () { try { row.seconds = parse_int(time) / 100; } catch { } }
        rows.push(row);
    }
    rows
}

// The uptime is passed on as the router prints it.
fn health(input) {
    let a = if input.answers == () { #{} } else { input.answers };
    let out = #{};
    if a[system(1)] != () { out.about = a[system(1)]; }
    if a[system(5)] != () { out.name = a[system(5)]; }
    if a[system(3)] != () { out.uptime = a[system(3)]; }
    if a["1.3.6.1.2.1.2.1.0"] != () { out.ports = a["1.3.6.1.2.1.2.1.0"]; }
    if a[model_oid()] != () { out.board = a[model_oid()]; }
    if a[version_oid()] != () { out.version = a[version_oid()]; }
    if a[own(1)] != () { out.board = a[own(1)]; }
    // It ends in a zero byte, which the router may print as \00.
    if a[own(4)] != () { let v = a[own(4)]; v.replace("\\00", ""); v.replace("\x00", ""); out.version = v; }
    out.wifi = phones(a);
    if out.wifi.is_empty() {
        out.remove("wifi");
        if type_of(a[clients_oid()]) == "array" { out.clients = a[clients_oid()].len(); }
    }
    out
}
