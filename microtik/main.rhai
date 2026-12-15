// microtik: the MikroTik (RouterOS 7) router driver for NetOps.
// Pure functions: facts in, text or numbers out. No database, no network.
// Every value that ends up inside the generated RouterOS script is checked against a short
// list of allowed characters, so nothing a caller passes can add commands to the script.

private fn tag() { "halcyon" }
private fn server_ip() { "10.88.0.1" }

private fn lower() { "abcdefghijklmnopqrstuvwxyz" }
private fn digits() { "0123456789" }
private fn alnum() { lower() + lower().to_upper() + digits() }

// A required string made only of `allowed`, with a length in min..=max.
private fn text(v, allowed, min, max, what) {
    if type_of(v) != "string" { fail(`${what} is required`); }
    if v.len() < min || v.len() > max { fail(`${what} must be ${min} to ${max} characters`); }
    for c in v.chars() {
        if !allowed.contains(c) { fail(`${what} has a character that is not allowed`); }
    }
    v
}

private fn host(v, what, wildcard) {
    let h = v;
    if wildcard && type_of(h) == "string" && h.starts_with("*.") { h = h.sub_string(2); }
    text(h, alnum() + ".-", 1, 253, what);
    if h.contains("..") || h.starts_with(".") || h.starts_with("-") || h.ends_with(".") {
        fail(`${what} is not a host name`);
    }
    v
}

private fn ipv4(v, what) {
    text(v, digits() + ".", 7, 15, what);
    let parts = v.split(".");
    if parts.len() != 4 { fail(`${what} is not an IPv4 address`); }
    let n = [];
    for p in parts {
        if p.len() == 0 || p.len() > 3 { fail(`${what} is not an IPv4 address`); }
        let x = parse_int(p);
        if x > 255 { fail(`${what} is not an IPv4 address`); }
        n.push(x);
    }
    n
}

// The router's own address inside the tunnel: 10.88.x.y, never the server's.
private fn tunnel_address(v) {
    let n = ipv4(v, "tunnel_ip");
    if n[0] != 10 || n[1] != 88 { fail("tunnel_ip must be inside 10.88.0.0/16"); }
    if v == "10.88.0.0" || v == server_ip() || v == "10.88.255.255" {
        fail("tunnel_ip must not be the network, the server or the broadcast address");
    }
    v
}

private fn port(v, what) {
    if type_of(v) != "i64" || v < 1 || v > 65535 { fail(`${what} must be a number from 1 to 65535`); }
    v
}

private fn whole(v, what) {
    if type_of(v) == "f64" { v = v.to_int(); }
    if type_of(v) != "i64" || v < 0 { fail(`${what} must be a whole number, 0 or more`); }
    v
}

fn describe(input) {
    #{
        vendor: "MikroTik",
        os: "RouterOS 7",
        features: ["hotspot", "radius", "wireguard", "disconnect", "health"],
        disconnect_port: 3799,
        tunnel_network: "10.88.0.0/16"
    }
}

// The RouterOS script a vendor pastes into the router. Safe to run again; it keeps the existing
// WireGuard key and touches only entries commented "halcyon", plus the Hotspot profile in use
// (RADIUS on) and the Hotspot's login.html (the old one is kept as login.html.orig).
fn setup_script(input) {
    let id = text(input.router_id, alnum() + "-_:", 1, 64, "router_id");
    let name = text(input.name, lower() + digits() + "-_", 1, 32, "name");
    let tunnel_ip = tunnel_address(input.tunnel_ip);
    let server_key = text(input.server_public_key, alnum() + "+/=", 44, 44, "server_public_key");
    if !server_key.ends_with("=") { fail("server_public_key is not a WireGuard key"); }
    let endpoint = host(input.endpoint_host, "endpoint_host", false);
    let endpoint_port = port(input.endpoint_port, "endpoint_port");
    let listen = if input.listen_port == () { 13231 } else { port(input.listen_port, "listen_port") };
    let secret = text(input.radius_secret, alnum(), 16, 64, "radius_secret");
    let enrol_url = text(input.enrol_url, alnum() + "-._~:/?=&%", 9, 300, "enrol_url");
    if !enrol_url.starts_with("https://") { fail("enrol_url must start with https://"); }
    let enrol_token = text(input.enrol_token, alnum() + "-_", 16, 128, "enrol_token");
    let enrol_code = text(input.enrol_code, alnum(), 8, 64, "enrol_code");
    let portal = host(input.portal_host, "portal_host", false);
    let dir = if input.html_directory == () { "hotspot" } else { text(input.html_directory, alnum() + "-_/", 1, 64, "html_directory") };
    let hs = if input.hotspot_server == () { "" } else { text(input.hotspot_server, alnum() + "-_.", 1, 64, "hotspot_server") };

    let hosts = [portal];
    if input.walled_garden != () {
        if type_of(input.walled_garden) != "array" || input.walled_garden.len() > 50 {
            fail("walled_garden must be a list of up to 50 host names");
        }
        for h in input.walled_garden {
            host(h, "walled_garden host", true);
            if !hosts.contains(h) { hosts.push(h); }
        }
    }
    let garden = "";
    for h in hosts {
        garden += `:if ([:len [/ip hotspot walled-garden find comment="halcyon" dst-host="${h}"]] = 0) do={ /ip hotspot walled-garden add dst-host="${h}" action=allow comment="halcyon" }` + "\n";
    }

    let server_find = if hs == "" { `[/ip hotspot find]` } else { `[/ip hotspot find name="${hs}"]` };
    let portal_url = `https://${portal}/portal?r=${id}`;
    let sip = server_ip();

    let script = `# Halcyon setup for ${name}. Made by NetOps. Safe to run again.
:log info "halcyon: setup started"

# WireGuard. The router makes its own private key and keeps it.
:if ([:len [/interface wireguard find name="halcyon"]] = 0) do={ /interface wireguard add name="halcyon" listen-port=${listen} comment="halcyon" }
:if ([:len [/interface wireguard peers find interface="halcyon" comment="halcyon"]] = 0) do={ /interface wireguard peers add interface="halcyon" public-key="${server_key}" endpoint-address=${endpoint} endpoint-port=${endpoint_port} allowed-address=${sip}/32 persistent-keepalive=25s comment="halcyon" } else={ /interface wireguard peers set [/interface wireguard peers find interface="halcyon" comment="halcyon"] public-key="${server_key}" endpoint-address=${endpoint} endpoint-port=${endpoint_port} allowed-address=${sip}/32 persistent-keepalive=25s }
:if ([:len [/ip address find interface="halcyon" comment="halcyon"]] = 0) do={ /ip address add address=${tunnel_ip}/32 interface="halcyon" comment="halcyon" } else={ /ip address set [/ip address find interface="halcyon" comment="halcyon"] address=${tunnel_ip}/32 }
:if ([:len [/ip route find comment="halcyon"]] = 0) do={ /ip route add dst-address=${sip}/32 gateway="halcyon" comment="halcyon" }

# The server may send a disconnect to the router, through the tunnel only.
:if ([:len [/ip firewall filter find comment="halcyon"]] = 0) do={ :do { /ip firewall filter add chain=input action=accept protocol=udp src-address=${sip} in-interface="halcyon" dst-port=3799 comment="halcyon" place-before=0 } on-error={ /ip firewall filter add chain=input action=accept protocol=udp src-address=${sip} in-interface="halcyon" dst-port=3799 comment="halcyon" } }

# RADIUS. 3s: the 300ms default is too short for a tunnel.
:if ([:len [/radius find comment="halcyon"]] = 0) do={ /radius add service=hotspot address=${sip} secret="${secret}" timeout=3s src-address=${tunnel_ip} comment="halcyon" } else={ /radius set [/radius find comment="halcyon"] service=hotspot address=${sip} secret="${secret}" timeout=3s src-address=${tunnel_ip} }
/radius incoming set accept=yes port=3799

# Hotspot: use RADIUS and allow the code to be typed into the login page.
:local srv ${server_find}
:if ([:len $srv] != 1) do={ :error "halcyon: expected exactly one Hotspot server. Set the Hotspot up first, or name the server in NetOps." }
:local prof [/ip hotspot profile find name=[/ip hotspot get $srv profile]]
:local lb [/ip hotspot profile get $prof login-by]
:if ([:typeof [:find $lb "http-pap"]] = "nil") do={ :set lb ($lb . ",http-pap") }
/ip hotspot profile set $prof use-radius=yes radius-interim-update=5m login-by=$lb

# Walled garden: the portal and the payment pages.
${garden}
# Login page: a box for the code, and a link to the portal to buy one. The old page is kept as login.html.orig.
:local f "${dir}/login.html"
:local html "<!-- halcyon --><html><head><meta name='viewport' content='width=device-width,initial-scale=1'><title>Wi-Fi</title></head><body style='font-family:sans-serif;max-width:340px;margin:2em auto;padding:0 1em'><h2>Wi-Fi</h2>\$(if error)<p style='color:#b00'>\$(error)</p>\$(endif)<form action='\$(link-login-only)' method='post' onsubmit='this.password.value=this.username.value'><input type='hidden' name='dst' value='\$(link-orig)'><input name='username' placeholder='Your code' autocapitalize='characters' autocomplete='off' style='width:100%;padding:.6em;font-size:1.1em;box-sizing:border-box'><input type='hidden' name='password'><button style='width:100%;margin-top:.6em;padding:.6em;font-size:1.1em'>Connect</button></form><p><a href='${portal_url}&login=\$(link-login-only-esc)&dst=\$(link-orig-esc)'>No code? Buy one online</a></p></body></html>"
:if ([:len [/file find name=$f]] = 1) do={ :if ([:typeof [:find [/file get [/file find name=$f] contents] "<!-- halcyon -->"]] = "nil") do={ /file set [/file find name=$f] name=($f . ".orig") } }
:if ([:len [/file find name=$f]] = 0) do={ /file add name=$f contents=$html } else={ /file set [/file find name=$f] contents=$html }

# Tell NetOps this router's public key, so the server adds it as a peer.
:local pub [/interface wireguard get [/interface wireguard find name="halcyon"] public-key]
:put "halcyon: this router's WireGuard public key is $pub"
:do { /tool fetch url="${enrol_url}" http-method=post http-header-field="content-type: application/json,x-netops-enrol: ${enrol_token}" http-data="{\"router\":\"${id}\",\"code\":\"${enrol_code}\",\"public_key\":\"$pub\"}" check-certificate=yes output=none; :put "halcyon: public key sent to NetOps" } on-error={ :put "halcyon: could not send the key (NetOps may already have it). If not, paste it into NetOps by hand." }
:log info "halcyon: setup finished"
`;

    #{
        script: script,
        filename: `halcyon-${name}.rsc`,
        steps: [
            "Open the router in WinBox or WebFig and start a New Terminal.",
            `Upload halcyon-${name}.rsc (Files, then drag it in), then run: /import file-name=halcyon-${name}.rsc`,
            "Read the last lines. \"public key sent to NetOps\" means it worked; if it could not be sent, copy the key it prints into NetOps.",
            "Within a few seconds the router shows as online in NetOps."
        ]
    }
}

// What the router should be told when a guest logs in. Rates are in bits per second; a missing
// limit means unlimited. Returns RADIUS attribute names and values for aether-edge to send.
fn reply_attributes(input) {
    let a = #{};
    if input.seconds_left != () {
        let s = whole(input.seconds_left, "seconds_left");
        if s == 0 { fail("nothing is left to use"); }
        a["Session-Timeout"] = if s > 4294967295 { 4294967295 } else { s };
    }
    if input.bytes_left != () {
        let b = whole(input.bytes_left, "bytes_left");
        if b == 0 { fail("nothing is left to use"); }
        a["Mikrotik-Total-Limit"] = b % 4294967296;
        a["Mikrotik-Total-Limit-Gigawords"] = b / 4294967296;
    }
    if input.rate_up != () || input.rate_down != () {
        // RouterOS reads this as rx/tx from the router's side: first the guest's upload, then download.
        let up = if input.rate_up == () { 0 } else { whole(input.rate_up, "rate_up") };
        let down = if input.rate_down == () { 0 } else { whole(input.rate_down, "rate_down") };
        a["Mikrotik-Rate-Limit"] = `${up / 1000}k/${down / 1000}k`;
    }
    let interim = if input.interim_secs == () { 300 } else { whole(input.interim_secs, "interim_secs") };
    if interim > 0 { a["Acct-Interim-Interval"] = interim; }
    #{ attributes: a }
}

// The disconnect NetOps asks aether-edge to send to the router, through the tunnel.
fn disconnect(input) {
    let a = #{};
    a["Acct-Session-Id"] = text(input.acct_session_id, alnum() + "-_:.", 1, 64, "acct_session_id");
    if input.user_name != () { a["User-Name"] = text(input.user_name, alnum() + "-_", 1, 64, "user_name"); }
    #{
        code: "Disconnect-Request",
        host: tunnel_address(input.tunnel_ip),
        port: 3799,
        attributes: a
    }
}

// From what NetOps knows. It does not log in to the router.
fn health(input) {
    let notes = [];
    let online = input.tunnel_online == true;
    if !online { notes.push("The WireGuard tunnel is down."); }
    let seen = if input.seconds_since_seen == () { -1 } else { whole(input.seconds_since_seen, "seconds_since_seen") };
    if seen < 0 { notes.push("The router has not been seen yet."); }
    else if seen > 300 { notes.push("No RADIUS or accounting from this router for over 5 minutes."); }
    #{ ok: notes.len() == 0, notes: notes }
}
