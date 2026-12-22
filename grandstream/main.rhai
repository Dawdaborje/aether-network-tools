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

fn snmp_questions(input) {
    #{ oids: [system(1), system(3), system(5), "1.3.6.1.2.1.2.1.0", model_oid(), version_oid()], lists: [clients_oid()] }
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
    if type_of(a[clients_oid()]) == "array" { out.clients = a[clients_oid()].len(); }
    out
}
