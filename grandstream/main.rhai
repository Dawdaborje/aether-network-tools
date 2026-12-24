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
// Its phones, one column each: 2 MAC, 3 address, 5 Wi-Fi name, 7 time connected (1/100 s), 9 name.
private fn phone(n) { `1.3.6.1.4.1.42397.1.1.3.3.1.${n}` }

fn snmp_questions(input) {
    #{ oids: [system(1), system(3), system(5), "1.3.6.1.2.1.2.1.0", model_oid(), version_oid(), own(1), own(4)],
       lists: [phone(2), phone(3), phone(5), phone(7), phone(9), clients_oid()] }
}

// The columns are read one after the other: one of another length changed in between, so it is left out.
private fn cell(column, rows, i) {
    if type_of(column) != "array" || column.len() != rows || column[i] == "" { return (); }
    column[i]
}

// The phones on the access point.
private fn phones(a) {
    let rows = [];
    let macs = a[phone(2)];
    if type_of(macs) != "array" { return rows; }
    let n = macs.len();
    for (mac, i) in macs {
        let row = #{ mac: mac };
        let address = cell(a[phone(3)], n, i);
        if address != () { row.address = address; }
        let wifi = cell(a[phone(5)], n, i);
        if wifi != () { row.port = wifi; }
        let name = cell(a[phone(9)], n, i);
        if name != () { row.name = name; }
        let time = cell(a[phone(7)], n, i);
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
