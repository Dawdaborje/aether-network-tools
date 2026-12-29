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

// The guest network's addresses from a range such as "10.20.4.0/22": the router has the first, phones get the tenth and up.
private fn guest_addresses(v) {
    let range = if v == () || v == "" { "10.5.50.0/24" } else { text(v, digits() + "./", 9, 18, "guest_range") };
    let parts = range.split("/");
    if parts.len() != 2 || parts[1].len() != 2 { fail("guest_range must look like 10.20.0.0/22"); }
    let n = ipv4(parts[0], "guest_range");
    let bits = parse_int(parts[1]);
    if bits < 16 || bits > 24 { fail("guest_range must be from /16 to /24"); }
    if !(n[0] == 10 || (n[0] == 172 && n[1] >= 16 && n[1] <= 31) || (n[0] == 192 && n[1] == 168)) { fail("guest_range must be a private range"); }
    if n[0] == 10 && n[1] == 88 { fail("guest_range must not be inside 10.88.0.0/16, the tunnel's own"); }
    let thirds = 1 << (24 - bits);
    if n[3] != 0 || n[2] % thirds != 0 { fail("guest_range must start at the range's first address"); }
    let net = `${n[0]}.${n[1]}`;
    #{ range: range, bits: bits, first: parts[0], router: `${net}.${n[2]}.1`, pool: `${net}.${n[2]}.10-${net}.${n[2] + thirds - 1}.254` }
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

// RouterOS commands that write one Hotspot page. In a RouterOS string `\`, `"` and `$` need a backslash.
fn page_file(dir, name, title, body, code) {
    // A page that may hand over to the portal stays behind "Opening" until that is decided, or the guest sees it flash by.
    let hide = if code == "" { "" } else { `<style>#w,.w #b{display:none}.w #w{display:block}#e{color:#b00}@media(prefers-color-scheme:dark){#e{color:#f99}}</style><script>document.documentElement.className='w';var L='$(link-login-only)';if(location.protocol=='http:'&&L.indexOf('https:')==0)location.replace(L.replace(/login$/,location.pathname.slice(1)||'login')+location.search)</script>` };
    let inner = if code == "" { body } else { `<p id='w' style='text-align:center;margin-top:40vh'>Opening Wi-Fi&hellip;</p><div id='b'>${body}</div>` };
    let html = `<!-- halcyon --><html><head><meta charset='utf-8'><meta name='viewport' content='width=device-width,initial-scale=1'><meta name='color-scheme' content='light dark'><title>${title}</title>${hide}</head><body style='font-family:sans-serif;max-width:340px;margin:2em auto;padding:0 1em'>${inner}${code}</body></html>`;
    html.replace("\\", "\\\\");
    html.replace("\"", "\\\"");
    html.replace("$", "\\$");
    let file = `"${dir}/${name}.html"`;
    `:if ([:len [/file find name=${file}]] = 1) do={ :if ([:typeof [:find [/file get [/file find name=${file}] contents] "<!-- halcyon -->"]] = "nil") do={ /file set [/file find name=${file}] name="${dir}/${name}.html.orig" } }
{ :local page "${html}"; :if ([:len [/file find name=${file}]] = 0) do={ /file add name=${file} contents=$page } else={ /file set [/file find name=${file}] contents=$page } }
`
}

// The pages the router serves itself. `$(…)` are its own values. A picture of the portal that loads within 8 seconds (a slow line needs four or five round trips) shows
// that the portal is up, and only then the guest is sent there. What the portal is told about a session stands after the `#`,
// so it never leaves the phone.
// `mark`: the owner's design is on the router too (`guest_file`). Its script then dresses each page in it, and what a page has of
// its own is what is left when that file cannot be read.
fn hotspot_pages(dir, portal, mark) {
    let dress = |page| if mark == () { "" } else { `if(window.halcyon)halcyon('/halcyon-${mark}.json','${page}')` };
    let load = if mark == () { "" } else { `<script src='/halcyon.js?${mark}'></script>` };
    let base = `https://${portal}/web/portal`;
    // The login address carries the phone's own (`pmac`), so that NetOps can let it pay, and sign it in once it has paid.
    // `show` brings the router's own page up: no answer, a failed picture, or a portal that stops answering on the way there.
    // It asks again every 5 seconds, until a guest starts to type a code there: a short outage must not leave phones on this page.
    // `stop` ends the trip first: else a slow portal still arrives, and the guest sees the router's page flash by.
    let visit = `function g(i){return document.getElementById(i)}function show(){document.documentElement.className=''}function go(u){var i=new Image(),t=setTimeout(no,8000);function no(){i.onload=i.onerror=null;clearTimeout(t);show();setTimeout(function(){var c=g('c');if(!c||!c.value)go(u)},5000)}i.onerror=no;i.onload=function(){clearTimeout(t);setTimeout(function(){stop();show()},20000);location.replace(u)};i.src='https://${portal}/web/favicon.svg?'+Date.now()}`;
    let error = `(g('e')?'&error='+encodeURIComponent(g('e').textContent):'')`;
    // The router's figures stand in the page, where the page itself can read newer ones from a fresh copy.
    let state = `<i id='v' hidden data-l='$(session-time-left-secs)' data-i='$(bytes-in)' data-o='$(bytes-out)' data-r='$(remain-bytes-total)' data-u='$(uptime-secs)' data-v='$(radius18)' data-m='$(mac)' data-s='$(radius8-14988)'></i>`;
    let session = `function figs(d){var l=Number(d.l)||0,b=(Number(d.i)||0)+(Number(d.o)||0),r=Number(d.r)||0,q=[['voucher',(/^[A-Z0-9]{8}$/.exec(d.v)||[g('n').textContent])[0]],['mac',d.m],['data',b]];if(l)q.push(['time',l],['time_of',l+(Number(d.u)||0)],['ends',new Date(Date.now()+l*1000).toLocaleString([],l>86400?{weekday:'short',hour:'2-digit',minute:'2-digit'}:{hour:'2-digit',minute:'2-digit'})]);if(r)q.push(['data_of',b+r]);(d.s||'').split('/').forEach(function(x,i){var k=parseInt(x);if(k)q.push([i?'down':'up','Up to '+(+(k/1000).toFixed(2))+' Mbps'])});return q}var q=figs(g('v').dataset);if(g('o'))q.push(['out',g('o').href]);q=q.map(function(x){return x[0]+'='+encodeURIComponent(x[1])}).join('&');`;
    let used = state + `<p>$(if session-time-left)Time left: $(session-time-left)<br>$(endif)Data used: $(bytes-in-nice) sent, $(bytes-out-nice) received</p>`;

    page_file(dir, "login", "Wi-Fi",
        `<h2>Wi-Fi</h2>$(if error)<p id='e'>$(error)</p>$(endif)<form action='$(link-login-only)' method='post' onsubmit='var u=this.username,n=u.value.replace(/[\s-]/g,"").toUpperCase();if(/^[A-Z2-9]{8}$/.test(n))u.value=n;this.password.value=u.value;var b=this.querySelector("button"),t=b.textContent;b.disabled=true;b.textContent="Loading&hellip;";setTimeout(function(){b.disabled=false;b.textContent=t},15000)'><input type='hidden' name='dst' value='$(link-status)'><input id='c' name='username' placeholder='Your code' aria-label='Your code' autocapitalize='characters' autocomplete='off' style='width:100%;padding:.6em;font-size:1.1em;box-sizing:border-box'><input type='hidden' name='password'><button style='width:100%;margin-top:.6em;padding:.6em;font-size:1.1em'>Connect</button></form><p><a id='h' href="${base}/buy?login=$(link-login-only-esc)%3Fpmac%3D$(mac)&dst=$(link-orig-esc)">No code? Buy one online</a></p>`,
        `${load}<script>${visit}go(g('h').href.replace('/portal/buy?','/portal?')+${error});${dress.call("login")}</script>`)
    // The page after every login, a remembered phone's automatic one too. The stock page sends guests to the address their
    // phone first asked for, which is usually its own connection check; this one opens the status page.
    + page_file(dir, "alogin", "Wi-Fi",
        `<meta http-equiv='refresh' content='0; url=$(link-status)'><p style='text-align:center;margin-top:40vh'><a href='$(link-status)' style='color:inherit;text-decoration:none'>Opening Wi-Fi&hellip;</a></p>`, "")
    // erase-cookie: without it the router would log the phone straight back in.
    + page_file(dir, "status", "Wi-Fi",
        `<h2>Hi, <span id='n'>$(username)</span></h2>${used}<p><a id='o' href='$(link-logout)?erase-cookie=on'>Log out</a></p>`,
        `${load}<script>${visit}${session}go('${base}/connected#'+q);${dress.call("connected")}</script>`)
    + page_file(dir, "logout", "Wi-Fi",
        `<h2>You are logged out</h2><p>Voucher: <span id='n'>$(username)</span></p>${used}<p><a id='in' href='$(link-login)'>Log in again</a></p>`,
        `${load}<script>${visit}${session}go('${base}/logged-out#'+q);${dress.call("logged_out")}</script>`)
    + page_file(dir, "error", "Wi-Fi",
        `<h2>Wi-Fi</h2><p id='e'>$(error)</p><p><a id='in' href='$(link-login)'>Try again</a></p>`,
        `${load}<script>${visit}go('${base}/error?login=$(link-login-only-esc)%3Fpmac%3D$(mac)'+${error});${dress.call("error")}</script>`)
}

// Puts the owner's design around a page: it takes the design from the file and moves the page's own form, message and links to where
// the design has them. On the status page the time runs by itself, and every 10 seconds the figures come fresh from the router.
private fn dressing() {
    `function halcyon(file,page){
var b=g('b'),v=g('v'),map={},at=0,on=page=='connected';
function size(n){return n>=1e9?+(n/1e9).toFixed(1)+' GB':n>=1e6?+(n/1e6).toFixed(1)+' MB':Math.round(n/1e3)+' KB'}
function time(n){var u=[[Math.floor(n/86400),'d'],[Math.floor(n/3600)%24,'h'],[Math.floor(n/60)%60,'min'],[Math.floor(n)%60,'s']],i=0;while(i<3&&!u[i][0])i++;return u.slice(i,i+2).filter(function(x,k){return !k||x[0]&&(on||x[1]!='s')}).map(function(x){return x.join(' ')}).join(' ')}
function read(){map={};figs(v.dataset).forEach(function(x){map[x[0]]=x[1]});at=Date.now();
if(/:/.test(map.voucher))map.voucher='';else if(/^[A-Z0-9]{8}$/.test(map.voucher))map.voucher=map.voucher.replace(/(.{4})/,'$1-');
if(on&&!map.time)map.time_free='Unlimited';if(on&&!map.data_of)map.data_free='Unlimited'}
function each(what,f){Array.prototype.forEach.call(b.querySelectorAll(what),f)}
function draw(){each('[data-f]',function(e){var d=e.dataset,n=map[d.f],of=map[d.of],bar=e.querySelector('.bar'),t=n;
if(d.as=='duration'&&n){n=Math.max(0,n-(on?(Date.now()-at)/1000:0));t=time(n)}
if(d.as=='bytes'&&n!=null)t=size(n)+(of?' of '+size(of):'');
e.hidden=t==null||t==='';e.querySelector('strong').textContent=t==null?'':t;
if(bar){bar.hidden=!of;if(of)bar.firstChild.style.width=Math.min(100,n/of*100)+'%'}})}
function fresh(){fetch(location.href,{cache:'no-store'}).then(function(r){return r.text()}).then(function(t){var n=new DOMParser().parseFromString(t,'text/html').getElementById('v');if(!n)return location.reload();v=n;read();draw()}).catch(function(){})}
fetch(file).then(function(r){if(!r.ok)throw r;return r.json()}).then(function(d){
if(!d.pages[page])return;
var own=document.createElement('div'),css=document.createElement('style'),f=g('c')&&g('c').form;
own.hidden=true;while(b.firstChild)own.appendChild(b.firstChild);
css.textContent=d.css;document.head.appendChild(css);document.body.removeAttribute('style');
b.innerHTML=d.pages[page];b.appendChild(own);
each('[data-p]',function(e){var p=d.pictures[e.dataset.p];if(p){e.src=p;e.hidden=false}});
each('[data-r]',function(e){var r=e.dataset.r,m=own.querySelector(r=='error'?'#e':r=='out'?'#o':'#in');
if(r=='code'){if(!f)return;var l=document.createElement('label'),c=g('c'),k=f.querySelector('button');
l.htmlFor='c';l.textContent=e.dataset.label;c.removeAttribute('style');if(e.dataset.hint)c.placeholder=e.dataset.hint;else c.removeAttribute('placeholder');c.removeAttribute('aria-label');k.removeAttribute('style');k.textContent=e.dataset.button;
f.insertBefore(l,c);e.parentNode.replaceChild(f,e)}
else if(!m)e.parentNode.removeChild(e);
else if(r=='error'){e.textContent=/MAC address/.test(m.textContent)?'This code is already used by another phone.':/uptime limit/.test(m.textContent)?'This code has ended. You need a new one.':/radius/i.test(m.textContent)?'This code is not known here, or cannot be checked right now. Look at it once more, or try again in a few minutes.':m.textContent;e.hidden=false}
else e.href=m.href});
if(v){read();draw();if(on){setInterval(draw,1000);setInterval(fresh,10000)}}
}).catch(function(){})}`
}

// The owner's design on the router: fetched as a file, for it can hold pictures, and a setup script cannot be that long. It is
// fetched before the pages change, and the one before it goes after that.
private fn guest_file(dir, mark, enrol_url, enrol_token, id) {
    let js = `"${dir}/halcyon.js"`;
    let body = `{\"op\":\"guest\",\"router\":\"${id}\",\"mark\":\"${mark}\"}`;
    `# The owner's own guest pages.
:local gf "${dir}/halcyon-${mark}.json"
:local gn 0
:while (([:len [/file find name=$gf]] = 0) and ($gn < 3)) do={ :set gn ($gn + 1); :do { /tool fetch url="${enrol_url}" http-method=post http-header-field="content-type: application/json,x-netops-enrol: ${enrol_token}" http-data="${body}" check-certificate=yes output=file dst-path=$gf; :delay 1s } on-error={ :do { /file remove [/file find name=$gf] } on-error={}; :delay 2s } }
{ :local js "${quoted(dressing())}"; :if ([:len [/file find name=${js}]] = 0) do={ /file add name=${js} contents=$js } else={ /file set [/file find name=${js}] contents=$js } }
`
}

// The parts every MikroTik gets, a router with a Hotspot or a switch or access point without one.
private fn wireguard_part(listen, server_key, endpoint, endpoint_port, tunnel_ip) {
    let sip = server_ip();
    `# WireGuard. The router makes its own private key and keeps it.
:if ([:len [/interface wireguard find name="halcyon"]] = 0) do={ /interface wireguard add name="halcyon" listen-port=${listen} comment="halcyon" }
:if ([:len [/interface wireguard peers find interface="halcyon" comment="halcyon"]] = 0) do={ /interface wireguard peers add interface="halcyon" public-key="${server_key}" endpoint-address=${endpoint} endpoint-port=${endpoint_port} allowed-address=${sip}/32 persistent-keepalive=25s comment="halcyon" } else={ /interface wireguard peers set [/interface wireguard peers find interface="halcyon" comment="halcyon"] public-key="${server_key}" endpoint-address=${endpoint} endpoint-port=${endpoint_port} allowed-address=${sip}/32 persistent-keepalive=25s }
:if ([:len [/ip address find interface="halcyon" comment="halcyon"]] = 0) do={ /ip address add address=${tunnel_ip}/32 interface="halcyon" comment="halcyon" } else={ /ip address set [/ip address find interface="halcyon" comment="halcyon"] address=${tunnel_ip}/32 }
:if ([:len [/ip route find comment="halcyon"]] = 0) do={ /ip route add dst-address=${sip}/32 gateway="halcyon" comment="halcyon" }
`
}
private fn reader_part(read_password, write_password) {
    let sip = server_ip();
    `# NetOps reads figures (processor, memory, traffic) through the tunnel, as a user that may only read.
# The test right lets it ask the router to ping or query the switches and access points behind it.
:if ([:len [/user group find name="halcyon-read"]] = 0) do={ /user group add name="halcyon-read" policy=read,api,test comment="halcyon" } else={ /user group set [/user group find name="halcyon-read"] policy=read,api,test }
:if ([:len [/user find name="halcyon-read"]] = 0) do={ /user add name="halcyon-read" group="halcyon-read" password="${read_password}" address=${sip}/32 comment="halcyon" } else={ /user set [/user find name="halcyon-read"] group="halcyon-read" password="${read_password}" address=${sip}/32 disabled=no }
:if ([/ip service get [/ip service find name="api" and !dynamic] disabled]) do={ /ip service set [/ip service find name="api" and !dynamic] disabled=no address=${sip}/32 }
:if ([:len [/ip firewall filter find comment="halcyon api"]] = 0) do={ :do { /ip firewall filter add chain=input action=accept protocol=tcp src-address=${sip} in-interface="halcyon" dst-port=8728 comment="halcyon api" place-before=[:pick [/ip firewall filter find where !dynamic] 0] } on-error={ /ip firewall filter add chain=input action=accept protocol=tcp src-address=${sip} in-interface="halcyon" dst-port=8728 comment="halcyon api" } }
${change_part(write_password)}`
}
// The account that may change settings: only when the owner allowed it in NetOps, and removed when no longer allowed.
private fn change_part(password) {
    if password == () { return ":if ([:len [/user find name=\"halcyon-change\"]] > 0) do={ /user remove [/user find name=\"halcyon-change\"] }\n"; }
    let sip = server_ip();
    text(password, alnum(), 16, 64, "write_password");
    let group = "policy=read,write,reboot,api";
    let user = `group="halcyon-change" password="${password}" address=${sip}/32`;
    `:if ([:len [/user group find name="halcyon-change"]] = 0) do={ /user group add name="halcyon-change" ${group} comment="halcyon" } else={ /user group set [/user group find name="halcyon-change"] ${group} }
:if ([:len [/user find name="halcyon-change"]] = 0) do={ /user add name="halcyon-change" ${user} comment="halcyon" } else={ /user set [/user find name="halcyon-change"] ${user} disabled=no }
`
}
private fn enrol_part(enrol_url, enrol_token, id, enrol_code) {
    `# Tell NetOps this router's public key, so the server adds it as a peer.
:local pub [/interface wireguard get [/interface wireguard find name="halcyon"] public-key]
:put "halcyon: this router's WireGuard public key is $pub"
:do { /tool fetch url="${enrol_url}" http-method=post http-header-field="content-type: application/json,x-netops-enrol: ${enrol_token}" http-data="{\"router\":\"${id}\",\"code\":\"${enrol_code}\",\"public_key\":\"$pub\"}" check-certificate=yes output=none; :put "halcyon: public key sent to NetOps" } on-error={ :put "halcyon: could not send the key (NetOps may already have it). If not, paste it into NetOps by hand." }
:log info "halcyon: setup finished"
`
}

// The script for a MikroTik switch or access point behind a router: its own tunnel and the read-only user. No Hotspot, no RADIUS.
fn device_script(input) {
    let id = text(input.router_id, alnum() + "-_:", 1, 64, "router_id");
    let tunnel_ip = tunnel_address(input.tunnel_ip);
    let server_key = text(input.server_public_key, alnum() + "+/=", 44, 44, "server_public_key");
    if !server_key.ends_with("=") { fail("server_public_key is not a WireGuard key"); }
    let endpoint = host(input.endpoint_host, "endpoint_host", false);
    let endpoint_port = port(input.endpoint_port, "endpoint_port");
    let read_password = text(input.read_password, alnum(), 16, 64, "read_password");
    let enrol_url = text(input.enrol_url, alnum() + "-._~:/?=&%", 9, 300, "enrol_url");
    if !enrol_url.starts_with("https://") { fail("enrol_url must start with https://"); }
    let enrol_token = text(input.enrol_token, alnum() + "-_", 16, 128, "enrol_token");
    let enrol_code = text(input.enrol_code, alnum(), 8, 64, "enrol_code");
    let script = `# Halcyon setup for a switch or access point. Made by NetOps. Safe to run again.
${wireguard_part(13231, server_key, endpoint, endpoint_port, tunnel_ip)}
${reader_part(read_password, input.write_password)}
${enrol_part(enrol_url, enrol_token, id, enrol_code)}`;
    #{ script: script, filename: "halcyon-device.rsc" }
}

// One line to paste into the Terminal. The router fetches its script over https with a one-time code and runs it.
// `:deserialize` needs RouterOS 7.13.
fn setup_line(input) {
    let id = text(input.router_id, alnum() + "-_:", 1, 64, "router_id");
    let url = text(input.enrol_url, alnum() + "-._~:/?=&%", 9, 300, "enrol_url");
    if !url.starts_with("https://") { fail("enrol_url must start with https://"); }
    let token = text(input.enrol_token, alnum() + "-_", 16, 128, "enrol_token");
    let code = text(input.enrol_code, alnum(), 8, 64, "enrol_code");
    let body = `{\"op\":\"script\",\"router\":\"${id}\",\"code\":\"${code}\"}`;
    let get = `/tool fetch url="${url}" http-method=post http-header-field="content-type: application/json,x-netops-enrol: ${token}" http-data="${body}" check-certificate=yes output=user as-value`;
    // Only the download has words of its own for a failure. The script runs outside them, so the router prints what stopped it.
    let load = `:local r [${get}]; :local d [:deserialize from=json value=($r->"data")]; :set f [:parse ($d->"script")]`;
    #{ line: `{ :local f; :do { ${load} } on-error={ :error "The router could not get its setup. Check its internet cable, then copy a new line in NetOps and try again." }; $f; :put "Done. Look at the NetOps page." }` }
}

// Text as it stands between quotes in a RouterOS script.
private fn quoted(t) {
    t.replace("\\", "\\\\"); t.replace("\"", "\\\""); t.replace("$", "\\$"); t.replace("\n", "\\n");
    t
}

// The job with which NetOps updates this router later. Every 10 seconds it looks for a one-time code, which the change account
// leaves in the comment of an address-list entry. With it the job fetches the newest setup from the address below, over https with a
// checked certificate, runs it, and writes in that comment how it ended. That account cannot change the job. The router starts it
// itself: to a script that is started through the API, `/tool fetch` gives no answer.
private fn update_job(input, enrol_url, enrol_token, id) {
    let have = `[/system scheduler find name="halcyon-update"]`;
    if input.write_password == () { return `:if ([:len ${have}] > 0) do={ /system scheduler remove ${have} }` + "\n"; }
    let body = `{\"op\":\"update\",\"router\":\"${id}\",\"code\":\"$c\"}`;
    let job = `:local i [/ip firewall address-list find list="halcyon-update"]
:local c "running"
:if ([:len $i] > 0) do={ :set i [:pick $i 0]; :set c [/ip firewall address-list get $i comment] }
:if ($c ~ "^[A-Za-z0-9]{16}\$") do={ /ip firewall address-list set $i comment="running"; :onerror e in={ :local r [/tool fetch url="${enrol_url}" http-method=post http-header-field="content-type: application/json,x-netops-enrol: ${enrol_token}" http-data="${body}" check-certificate=yes output=user as-value]; :local d [:deserialize from=json value=($r->"data")]; :local f [:parse ($d->"script")]; $f; /ip firewall address-list set $i comment="done" } do={ /ip firewall address-list set $i comment="failed: $e" } }`;
    let set = `interval=10s disabled=no policy=ftp,reboot,read,write,policy,test,password,sensitive on-event="${quoted(job)}"`;
    `# NetOps sends later changes itself, through the tunnel.
:if ([:len ${have}] = 0) do={ /system scheduler add name="halcyon-update" comment="halcyon" ${set} } else={ /system scheduler set ${have} ${set} }
`
}

// Voucher codes while the server is away. The router keeps the codes that work here as its own Hotspot accounts, switched off: as
// long as they are off it asks the server about every code. This job asks NetOps every 30 seconds. When nobody answers twice in a
// row, or NetOps says the tunnel is down, it switches them on. Afterwards they go off again, which leaves the guests on them
// online, and it tells NetOps what each has used until the guest is gone, 60 guests at a time. An account's comment is
// `halcyon,<first use>,<expires>,<duration>,<the code's limits as they were sent>`, in seconds since 1970.
private fn codes_job(enrol_url, enrol_token, id, key) {
    let fetch = `/tool fetch url="${enrol_url}" http-method=post http-header-field="content-type: application/json,x-netops-enrol: ${enrol_token}" check-certificate=yes output=user as-value duration=20s`;
    let who = `{\"op\":\"codes\",\"router\":\"${id}\",\"key\":\"${key}\"`;
    let job = `:global halcyonC
:global halcyonM
:if ([:typeof $halcyonC] != "array") do={ :set halcyonC {"fails"=0;"run"=0;"busy"=0;"mark"="";"skip"=0} }
:if ([:typeof $halcyonM] != "array") do={ :set halcyonM [:toarray ""] }
:local now [:tonum [:timestamp]]
:local since ($now - ($halcyonC->"busy"))
:if (($since < 0) or ($since > 180)) do={
:set ($halcyonC->"busy") $now
:onerror oops in={
:local away ([:len [/ip hotspot user find where comment~"^halcyon," and !disabled]] > 0)
:local here [:toarray ""]
:foreach a in=[/ip hotspot active find where !radius] do={ :onerror e in={
:local s [/ip hotspot active get $a]
:local u ($s->"user")
:local n {[:tonum ($s->"uptime")];($s->"bytes-in");($s->"bytes-out")}
:if ([:typeof ($here->$u)] = "array") do={ :local o ($here->$u); :set n {(($o->0)+($n->0));(($o->1)+($n->1));(($o->2)+($n->2))} }
:set ($here->$u) $n
:set ($halcyonM->$u) (($s->"mac-address") . "\",\"ip\":\"" . ($s->"address"))
} do={} }
:local used ""
:local told [:toarray ""]
:local seen 0
:foreach u in=[/ip hotspot user find where comment~"^halcyon,"] do={
:local s [/ip hotspot user get $u]
:local code ($s->"name")
:local live ($here->$code)
:local inUse ([:typeof $live] = "array")
:local up [:tonum ($s->"uptime")]
:if ($inUse or ($up > 0)) do={
:local c [:toarray ($s->"comment")]
:local first [:tonum ($c->1)]
:local ends [:tonum ($c->2)]
:local secs $up
:local got ($s->"bytes-in")
:local sent ($s->"bytes-out")
:if ($inUse) do={ :set secs ($secs + ($live->0)); :set got ($got + ($live->1)); :set sent ($sent + ($live->2)) }
:if ($first = 0) do={
:set first ($now - $secs)
:if (($ends = 0) and ([:tonum ($c->3)] > 0)) do={ :set ends ($first + [:tonum ($c->3)]) }
/ip hotspot user set $u comment=("halcyon," . $first . "," . $ends . [:pick ($s->"comment") [:find ($s->"comment") "," [:find ($s->"comment") "," 8]] 200])
:if (([:tonum ($c->6)] = 1) and ([:typeof ($halcyonM->$code)] = "str")) do={ /ip hotspot user set $u mac-address=[:pick ($halcyonM->$code) 0 17] }
}
:if (($ends > 0) and ($now >= $ends)) do={ /ip hotspot user set $u disabled=yes; /ip hotspot active remove [/ip hotspot active find where user=$code and !radius] }
:set seen ($seen + 1)
:if (($seen > ($halcyonC->"skip")) and ([:len $told] < 60)) do={
:if ([:len $used] > 0) do={ :set used ($used . ",") }
:set used ($used . "{\"code\":\"c" . $code . "\",\"since\":" . $first . ",\"secs\":" . $secs . ",\"in\":" . $got . ",\"out\":" . $sent . ",\"on\":" . [:tostr $inUse] . ",\"mac\":\"" . ($halcyonM->$code) . "\"}")
:set ($told->$code) $up
}
}
}
:local list ((($halcyonC->"run") % 10) = 0)
:local d
:local ok false
:onerror e in={
:local r [${fetch} http-data=("${who},\"used\":[" . $used . "],\"list\":" . [:tostr $list] . ",\"mark\":\"" . ($halcyonC->"mark") . "\"}")]
:set d [:deserialize from=json value=($r->"data")]
:set ok true
:set ($halcyonC->"fails") 0
} do={ :if ([:typeof [:find $e "Status 4"]] = "nil") do={ :set ($halcyonC->"fails") (($halcyonC->"fails") + 1) } else={ :log warning "halcyon: NetOps does not give this router its codes: $e" } }
:local want (($halcyonC->"fails") >= 2)
:if ($ok) do={ :set want ($d->"away") } else={ :if ($away) do={ :set want true } }
:if ($want and !$away) do={ :log warning "halcyon: the server is away, voucher codes are checked here"; :foreach u in=[/ip hotspot user find where comment~"^halcyon,"] do={ :local ends [:tonum ([:toarray [/ip hotspot user get $u comment]]->2)]; :if (($ends = 0) or ($now < $ends)) do={ :if ($ends > 0) do={ /ip hotspot user set $u disabled=no limit-uptime=[:totime ($ends - $now + [:tonum [/ip hotspot user get $u uptime]])] } else={ /ip hotspot user set $u disabled=no } } } }
:if (!$want and $away) do={ :log warning "halcyon: the server is back"; /ip hotspot user set [/ip hotspot user find where comment~"^halcyon,"] disabled=yes }
:if ($ok) do={
:foreach c in=($d->"drop") do={ :local n [:pick $c 1 20]; /ip hotspot user set [/ip hotspot user find where name=$n and comment~"^halcyon,"] disabled=yes; /ip hotspot active remove [/ip hotspot active find where user=$n and !radius] }
:foreach c in=($d->"settled") do={
:local n [:pick $c 1 20]
:local u [/ip hotspot user find where name=$n and comment~"^halcyon,"]
:if (!$want and ([:len $u] = 1) and ([:typeof ($here->$n)] != "array") and ([:tonum [/ip hotspot user get $u uptime]] = ($told->$n))) do={ /ip hotspot user remove $u; :set ($halcyonM->$n); :set ($halcyonC->"mark") ""; :set ($halcyonC->"run") 9 }
}
:if ($list and ([:typeof ($d->"rows")] = "array")) do={
:local have [:toarray ""]
:local mark ($d->"mark")
:local whole true
:local more true
:while ($more) do={
:foreach w in=($d->"rows") do={
:local c [:toarray $w]
:local n [:pick ($c->0) 1 20]
:set ($have->$n) 1
:local note ("halcyon,0," . [:pick $w ([:find $w ","] + 1) 200])
:local p ("halcyon-" . ($c->5) . "-" . ($c->6) . "-" . ($c->7))
:if ([:len [/ip hotspot user profile find name=$p]] = 0) do={ /ip hotspot user profile add name=$p shared-users=[:tonum ($c->5)] rate-limit=(($c->6) . "k/" . ($c->7) . "k") mac-cookie-timeout=30d }
:local left [:totime ($c->3)]
:if ([:tonum ($c->1)] > $now) do={ :set left [:totime ([:tonum ($c->1)] - $now)] }
:local phone "00:00:00:00:00:00"
:if ([:len [:tostr ($c->8)]] = 17) do={ :set phone [:tostr ($c->8)] }
:local u [/ip hotspot user find where name=$n]
:if ([:len $u] = 0) do={ /ip hotspot user add name=$n password=$n mac-address=$phone profile=$p limit-uptime=$left limit-bytes-total=[:tonum ($c->4)] disabled=(!$want) comment=$note } else={
:local s [/ip hotspot user get $u]
:if ((($s->"comment") ~ "^halcyon,0,") and (($s->"comment") != $note) and ([:tonum ($s->"uptime")] = 0) and ([:typeof ($here->$n)] != "array")) do={ /ip hotspot user set $u mac-address=$phone profile=$p limit-uptime=$left limit-bytes-total=[:tonum ($c->4)] comment=$note }
}
}
:if ([:tonum ($d->"next")] > 0) do={
:onerror e in={ :local r [${fetch} http-data=("${who},\"list\":true,\"from\":" . [:tonum ($d->"next")] . "}")]; :set d [:deserialize from=json value=($r->"data")]; :if (($d->"mark") != $mark) do={ :set whole false; :set more false } } do={ :set whole false; :set more false }
} else={ :set more false }
}
:if ($whole) do={
:foreach u in=[/ip hotspot user find where comment~"^halcyon,0,"] do={ :local s [/ip hotspot user get $u]; :local n ($s->"name"); :if (([:typeof ($have->$n)] = "nothing") and ([:tonum ($s->"uptime")] = 0) and ([:typeof ($here->$n)] != "array")) do={ /ip hotspot user remove $u } }
:set ($halcyonC->"mark") $mark
} else={ :set ($halcyonC->"run") 9 }
}
}
:if ($ok) do={ :set ($halcyonC->"run") (($halcyonC->"run") + 1); :if ($seen > (($halcyonC->"skip") + 60)) do={ :set ($halcyonC->"skip") (($halcyonC->"skip") + 60) } else={ :set ($halcyonC->"skip") 0 } }
} do={ :log warning "halcyon: the job for voucher codes stopped: $oops" }
:set ($halcyonC->"busy") 0
}`;
    let policy = "policy=ftp,read,write,policy,test,password,sensitive";
    let script = `[/system script find name="halcyon-codes"]`;
    let timer = `[/system scheduler find name="halcyon-codes"]`;
    `# Voucher codes that work while the server is away. 0.13.0 let a log out end a code: that rule goes.
/ip hotspot user profile set [/ip hotspot user profile find where name~"^halcyon-" and on-logout~"user request"] on-logout=""
/ip hotspot user profile set [/ip hotspot user profile find where name~"^halcyon-"] mac-cookie-timeout=30d
:local codesJob "${quoted(job)}"
:if ([:len ${script}] = 0) do={ /system script add name="halcyon-codes" comment="halcyon" ${policy} source=$codesJob } else={ /system script set ${script} ${policy} source=$codesJob }
:if ([:len ${timer}] = 0) do={ /system scheduler add name="halcyon-codes" comment="halcyon" interval=30s ${policy} on-event="/system script run halcyon-codes" } else={ /system scheduler set ${timer} interval=30s disabled=no ${policy} on-event="/system script run halcyon-codes" }
`
}

// https for the router's own page. Every 10 minutes this job looks whether its certificate is good; once an hour it asks the server for
// the newest, which the web server there gets and renews. Only a certificate with its key, its issuer and more than two days left is
// used. Without one the page goes back to plain http: a browser lets nobody past a bad certificate. An owner's own https is left alone.
// The certificate's name holds the beginning of the certificate itself (its serial number), so a new one is seen as new.
private fn https_job(wifi, enrol_url, enrol_token, id, key) {
    let who = `{\"op\":\"codes\",\"router\":\"${id}\",\"key\":\"${key}\"}`;
    let job = `:global halcyonH
:local wifi "${wifi}"
:local ask do={ :return ([/tool fetch url=("${enrol_url}/" . $1) http-method=post http-header-field="content-type: application/json,x-netops-enrol: ${enrol_token}" http-data="${who}" check-certificate=yes output=user as-value duration=20s]->"data") }
:local fit do={ :local ok false
:foreach c in=[/certificate find where name=$1 and private-key=yes and common-name=$2] do={
:local v [/certificate get $c]
:if (([:typeof ($v->"expires-after")] = "time") and (($v->"expires-after") > 2d) and ([:len [/certificate find where skid=($v->"akid")]] > 0)) do={ :set ok true } }
:return $ok }
:local prof [/ip hotspot profile find where dns-name=$wifi]
:if ([:len $prof] > 0) do={
:set prof [:pick $prof 0]
:local lb [/ip hotspot profile get $prof login-by]
:local on ([:typeof [:find $lb "https"]] != "nil")
:local use [:tostr [/ip hotspot profile get $prof ssl-certificate]]
:if ((!$on) or ($use ~ "^halcyon-wifi ")) do={
:local now [:tonum [:timestamp]]
:if (([:typeof $halcyonH] != "num") or (($now - $halcyonH) > 3500) or ($now < $halcyonH)) do={ :set halcyonH $now; :onerror e in={
:local got [$ask "crt"]
:local new ("halcyon-wifi " . [:pick $got 28 76])
:if (([:pick $got 0 27] = "-----BEGIN CERTIFICATE-----") and ($new != $use)) do={
:if ([:len [/certificate find where name=$new and private-key=yes]] = 0) do={
:local k [$ask "key"]
:foreach f in={"crt";"key"} do={ :do { /file remove [/file find where name=("halcyon-wifi." . $f)] } on-error={} }
/file add name="halcyon-wifi.crt" contents=$got
/file add name="halcyon-wifi.key" contents=$k
:delay 1s
:onerror bad in={ /certificate import file-name="halcyon-wifi.crt" name=$new passphrase="" trusted=no; /certificate import file-name="halcyon-wifi.key" name=$new passphrase="" trusted=no } do={ :log info "halcyon: $bad" }
:foreach f in={"crt";"key"} do={ :do { /file remove [/file find where name=("halcyon-wifi." . $f)] } on-error={} } }
:if ([$fit $new $wifi]) do={
/ip hotspot profile set $prof ssl-certificate=[:pick [/certificate find where name=$new and private-key=yes] 0]
:set use $new
:foreach c in=[/certificate find where name~"^halcyon-wifi " and private-key=yes and name!=$new] do={ /certificate remove $c } } } } do={ :log info "halcyon: no newer certificate for the Wi-Fi page: $e" } }
:local good [$fit $use $wifi]
:if ($good and !$on) do={ /ip hotspot profile set $prof login-by=($lb, "https"); :log info "halcyon: the Wi-Fi page is on https" }
:if (!$good and $on) do={ :local less [:toarray ""]; :foreach m in=$lb do={ :if ($m != "https") do={ :set less ($less, $m) } }; /ip hotspot profile set $prof login-by=$less; :log warning "halcyon: no good certificate for the Wi-Fi page, it is plain http for now" }
:if ($good != $on) do={ :foreach r in=[/ip firewall nat find comment="halcyon status"] do={ /ip firewall nat set $r disabled=$good }; :foreach r in=[/ip firewall filter find comment="halcyon status"] do={ /ip firewall filter set $r disabled=$good } }
} }`;
    let have = `[/system scheduler find name="halcyon-https"]`;
    let set = `interval=10m disabled=no policy=ftp,read,write,policy,test,password,sensitive on-event="/system script run halcyon-https"`;
    let own = `policy=ftp,read,write,policy,test,password,sensitive source=$httpsJob`;
    `# The router's own page on https.
:local httpsJob "${quoted(job)}"
:if ([:len [/system script find name="halcyon-https"]] = 0) do={ /system script add name="halcyon-https" comment="halcyon" ${own} } else={ /system script set [/system script find name="halcyon-https"] ${own} }
:if ([:len ${have}] = 0) do={ /system scheduler add name="halcyon-https" comment="halcyon" ${set} } else={ /system scheduler set ${have} ${set} }
`
}

// The sites phones ask to see whether a Wi-Fi has internet.
private fn check_hosts() {
    ["connectivitycheck.gstatic.com", "connectivitycheck.android.com", "clients3.google.com", "play.googleapis.com", "www.google.com", "captive.apple.com"]
}

// Android keeps apps such as Wave off a Wi-Fi whose check fails. For a phone in "halcyon-paying" (NetOps puts it there for five
// minutes) the check passes, and nothing else opens.
private fn paying_part() {
    let out = "";
    for h in check_hosts() {
        out += `:if ([:len [/ip dns static find comment="halcyon" name="${h}" type=FWD]] = 0) do={ /ip dns static add name="${h}" type=FWD address-list="halcyon-check" comment="halcyon" }` + "\n";
    }
    out + `:if ([:len [/ip hotspot walled-garden ip find comment="halcyon" src-address-list="halcyon-paying"]] = 0) do={ /ip hotspot walled-garden ip add src-address-list="halcyon-paying" dst-address-list="halcyon-check" action=accept comment="halcyon" }` + "\n"
}

// Before the guest addresses are made: stop when another network of this router has them, and move a guest network that
// an earlier script made with another range. A network that has its range already is left as it is.
private fn guest_move(bridge, g) {
    `:if ([:len [/ip address find interface="${bridge}" address=${g.router}/${g.bits}]] = 0) do={ :foreach a in=[/ip address find where interface!="${bridge}" !disabled] do={ :if (([/ip address get $a network] in ${g.range}) or (${g.first} in [/ip address get $a address])) do={ :put "The guest range ${g.range} is already used on this router. Choose another one in NetOps and run this again."; :error "halcyon: the guest range ${g.range} is already used on this router" } } }
:local old [/ip address find where interface="${bridge}" comment="halcyon" address!="${g.router}/${g.bits}"]
:if ([:len $old] > 0) do={
:if ([:len [/ip address find interface="${bridge}" address=${g.router}/${g.bits}]] = 0) do={ /ip address set $old address=${g.router}/${g.bits} network=${g.first} } else={ /ip address remove $old }
/ip pool set [/ip pool find name="halcyon-guests"] ranges=${g.pool}
/ip dhcp-server network set [/ip dhcp-server network find comment="halcyon"] address=${g.range} gateway=${g.router} dns-server=${g.router}
/ip firewall nat set [/ip firewall nat find comment="halcyon guests"] src-address=${g.range}
/ip hotspot profile set [/ip hotspot profile find name="halcyon"] hotspot-address=${g.router}
/ip dhcp-server lease remove [/ip dhcp-server lease find server="halcyon-guests" dynamic]
}
`
}

// The guest network's addresses, DHCP, NAT, firewall and Hotspot, all on `bridge`. Idempotent and safe beside an
// existing Hotspot: each entry is found by its halcyon comment or the "halcyon" name before it is added. The guest
// address is found by its address+interface, not its comment, so a guest IP the owner added by hand is adopted
// (re-tagged "halcyon"), never a second /ip address add that aborts the import with "already have such address".
private fn guest_wiring(bridge, g) {
    guest_move(bridge, g) + `:if ([:len [/ip address find interface="${bridge}" address=${g.router}/${g.bits}]] = 0) do={ /ip address add address=${g.router}/${g.bits} interface="${bridge}" comment="halcyon" } else={ /ip address set [/ip address find interface="${bridge}" address=${g.router}/${g.bits}] comment="halcyon" }
:if ([:len [/ip pool find name="halcyon-guests"]] = 0) do={ /ip pool add name="halcyon-guests" ranges=${g.pool} }
:if ([:len [/ip dhcp-server network find address=${g.range}]] = 0) do={ /ip dhcp-server network add address=${g.range} gateway=${g.router} dns-server=${g.router} comment="halcyon" }
# An interface has room for one DHCP server: the one the owner already made on this bridge is taken over.
:if ([:len [/ip dhcp-server find name="halcyon-guests"]] = 0) do={ :local own [/ip dhcp-server find interface="${bridge}"]; :if ([:len $own] > 0) do={ /ip dhcp-server set $own name="halcyon-guests" address-pool="halcyon-guests" lease-time=1h } }
:if ([:len [/ip dhcp-server find name="halcyon-guests"]] = 0) do={ /ip dhcp-server add name="halcyon-guests" interface="${bridge}" address-pool="halcyon-guests" lease-time=1h disabled=no } else={ /ip dhcp-server set [/ip dhcp-server find name="halcyon-guests"] interface="${bridge}" disabled=no }
/ip dns set allow-remote-requests=yes
:if ([:len [/ip firewall nat find comment="halcyon guests"]] = 0) do={ /ip firewall nat add chain=srcnat action=masquerade src-address=${g.range} comment="halcyon guests" }
:if ([:len [/ip firewall filter find comment="halcyon guests"]] = 0) do={
/ip firewall filter add chain=input action=accept connection-state=established,related in-interface="${bridge}" comment="halcyon guests"
/ip firewall filter add chain=forward action=accept connection-state=established,related in-interface="${bridge}" comment="halcyon guests"
/ip firewall filter add chain=input action=accept protocol=udp in-interface="${bridge}" dst-port=53,67,64872-64875 comment="halcyon guests"
/ip firewall filter add chain=input action=accept protocol=tcp in-interface="${bridge}" dst-port=53,64872-64875 comment="halcyon guests"
/ip firewall filter add chain=input action=drop in-interface="${bridge}" comment="halcyon guests"
:foreach r in=[/ip firewall filter find comment="halcyon guests"] do={ :do { /ip firewall filter move $r destination=[:pick [/ip firewall filter find where !dynamic and comment!="halcyon guests"] 0] } on-error={} }
}
:if ([:len [/ip hotspot profile find name="halcyon"]] = 0) do={ /ip hotspot profile add name="halcyon" hotspot-address=${g.router} html-directory=hotspot login-by=cookie,http-chap,http-pap,mac }
:if ([:len [/ip hotspot find name="halcyon"]] = 0) do={ /ip hotspot add name="halcyon" interface="${bridge}" address-pool="halcyon-guests" profile="halcyon" disabled=no } else={ /ip hotspot set [/ip hotspot find name="halcyon"] interface="${bridge}" disabled=no }
`
}

// Guests reach the internet, and of the private networks behind the router only what the owner allowed; the tunnel never.
// Made anew each time, new rules before the old ones go, so that a router set up earlier gets them and a changed list works.
// They stand after the rule that lets answers pass: the owner may still open an access point's page.
private fn guest_walls(bridge, allowed) {
    let rule = `/ip firewall filter add chain=forward in-interface="${bridge}" comment="halcyon guests" place-before=$wall`;
    let rules = `${rule} action=drop dst-address=10.88.0.0/16` + "\n";
    for a in allowed { rules += `${rule} action=accept dst-address=${a}` + "\n"; }
    rules += `:foreach n in={"10.0.0.0/8"; "172.16.0.0/12"; "192.168.0.0/16"} do={ ${rule} action=drop dst-address=$n }`;
    `/ip firewall filter set [/ip firewall filter find where comment="halcyon guests"] in-interface="${bridge}"
:if ([:len [/ip firewall filter find where comment="halcyon guests" chain="input" action="drop"]] = 0) do={ /ip firewall filter add chain=input action=drop in-interface="${bridge}" comment="halcyon guests" }
:local wall [:pick [/ip firewall filter find where comment="halcyon guests" chain="input" action="drop"] 0]
:local was [/ip firewall filter find where comment="halcyon guests" chain="forward" !connection-state]
${rules}
:if ([:len $was] > 0) do={ /ip firewall filter remove $was }
`
}

// Private addresses guests may reach: "192.168.8.20" or "10.30.0.0/24".
private fn guest_allowed(list) {
    if list == () { return []; }
    if type_of(list) != "array" || list.len() > 20 { fail("guest_allow must be a list of up to 20 addresses"); }
    for v in list {
        text(v, digits() + "./", 7, 18, "guest_allow");
        let parts = v.split("/");
        let n = ipv4(parts[0], "guest_allow");
        let bits = 32;
        if parts.len() > 1 {
            text(parts[1], digits(), 1, 2, "guest_allow");
            bits = parse_int(parts[1]);
        }
        // The largest range that is private from end to end.
        let least = 33;
        if n[0] == 10 { least = 8; }
        if n[0] == 172 && n[1] / 16 == 1 { least = 12; }
        if n[0] == 192 && n[1] == 168 { least = 16; }
        if parts.len() > 2 || bits > 32 || bits < least {
            fail("guest_allow must hold private addresses such as 192.168.8.20 or 10.30.0.0/24");
        }
    }
    list
}

// A guest network. Two shapes. With `bridge` + `interfaces`: reuse the bridge the owner already made, whatever Hotspot
// exists, and move only the interfaces they ticked onto it. Without: our own `halcyon-guests` bridge and an open Wi-Fi,
// only for a router that has no Hotspot yet. Either way ether1 (WAN) and anything not chosen are left alone.
private fn hotspot_part(input) {
    let g = guest_addresses(input.guest_range);
    let allowed = guest_allowed(input.guest_allow);
    let bridge = input.bridge;
    if type_of(bridge) == "string" && bridge != "" {
        let b = text(bridge, alnum() + "-_.", 1, 32, "bridge");
        let ifs = input.interfaces;
        if type_of(ifs) != "array" || ifs.len() == 0 || ifs.len() > 32 {
            fail("interfaces must be a list of 1 to 32 interface names");
        }
        let moves = "";
        let safe = "";
        for i in ifs {
            let name = text(i, alnum() + "-_.", 1, 32, "an interface name");
            // On the guest bridge the internet cable would take the internet away, and with it NetOps' own way to this router.
            safe += `:foreach r in=[/ip route find where dst-address=0.0.0.0/0 active] do={ :local w [:tostr [/ip route get $r immediate-gw]]; :if (([:pick $w ([:len $w] - ${name.len()}) [:len $w]] = "${name}") and ([:pick $w ([:len $w] - ${name.len() + 1})] = "%")) do={ :error "halcyon: ${name} is this router's internet cable, so it cannot be on the guest network" } }` + "\n";
            moves += `:if ([:len [/interface find name="${name}"]] = 0) do={ :error "halcyon: interface ${name} is not on this router" }
:local p [/interface bridge port find interface="${name}"]
:if ([:len $p] > 0) do={ /interface bridge port set $p bridge="${b}" } else={ /interface bridge port add bridge="${b}" interface="${name}" comment="halcyon" }
`;
        }
        return `# A guest network on the bridge the owner chose. Safe to run again.
${safe}${guest_wiring(b, g)}${guest_walls(b, allowed)}${moves}`;
    }
    let wifi_name = input.wifi_name;
    let guest_ports = input.guest_ports;
    if wifi_name == () || wifi_name == "" { return ""; }
    let ssid = text(wifi_name, alnum() + " -_.", 1, 32, "wifi_name");
    let move = "{ :local p [/interface bridge port find interface=[/interface get $i name]]; :if ([:len $p] > 0) do={ /interface bridge port set $p bridge=\"halcyon-guests\" } else={ /interface bridge port add bridge=\"halcyon-guests\" interface=[/interface get $i name] comment=\"halcyon\" } }";
    let cables = "";
    if guest_ports == true { cables = `:foreach i in=[/interface find where type="ether" default-name!="ether1" default-name!="ether2"] do=${move}` + "\n"; }
    // Only on a router whose guest network is ours, or that gets it now: any other Hotspot is left alone.
    `:if (([:len [/ip hotspot find]] = 0) or ([:len [/interface bridge find name="halcyon-guests"]] > 0)) do={
${guest_move("halcyon-guests", g)}}
# A guest network, only when the router has no Hotspot yet.
:if ([:len [/ip hotspot find]] = 0) do={
:if ([:len [/interface bridge find name="halcyon-guests"]] = 0) do={ /interface bridge add name="halcyon-guests" comment="halcyon" }
:if ([:len [/ip address find interface="halcyon-guests"]] = 0) do={ /ip address add address=${g.router}/${g.bits} interface="halcyon-guests" comment="halcyon" }
:if ([:len [/ip pool find name="halcyon-guests"]] = 0) do={ /ip pool add name="halcyon-guests" ranges=${g.pool} }
:if ([:len [/ip dhcp-server network find address=${g.range}]] = 0) do={ /ip dhcp-server network add address=${g.range} gateway=${g.router} dns-server=${g.router} comment="halcyon" }
:if ([:len [/ip dhcp-server find name="halcyon-guests"]] = 0) do={ /ip dhcp-server add name="halcyon-guests" interface="halcyon-guests" address-pool="halcyon-guests" lease-time=1h disabled=no }
/ip dns set allow-remote-requests=yes
:if ([:len [/ip firewall nat find comment="halcyon guests"]] = 0) do={ /ip firewall nat add chain=srcnat action=masquerade src-address=${g.range} comment="halcyon guests" }
# Guests may ask the router for names, and may not reach the router itself or the owner's own network. Answers may pass:
# the router asks the access points for their figures, and the owner opens their pages.
:if ([:len [/ip firewall filter find comment="halcyon guests"]] = 0) do={
/ip firewall filter add chain=input action=accept connection-state=established,related in-interface="halcyon-guests" comment="halcyon guests"
/ip firewall filter add chain=forward action=accept connection-state=established,related in-interface="halcyon-guests" comment="halcyon guests"
/ip firewall filter add chain=input action=accept protocol=udp in-interface="halcyon-guests" dst-port=53,67,64872-64875 comment="halcyon guests"
/ip firewall filter add chain=input action=accept protocol=tcp in-interface="halcyon-guests" dst-port=53,64872-64875 comment="halcyon guests"
/ip firewall filter add chain=input action=drop in-interface="halcyon-guests" comment="halcyon guests"
:foreach r in=[/ip firewall filter find comment="halcyon guests"] do={ :do { /ip firewall filter move $r destination=[:pick [/ip firewall filter find where !dynamic and comment!="halcyon guests"] 0] } on-error={} }
}
/ip hotspot profile add name="halcyon" hotspot-address=${g.router} html-directory=hotspot login-by=cookie,http-chap,http-pap,mac
/ip hotspot add name="halcyon" interface="halcyon-guests" address-pool="halcyon-guests" profile="halcyon" disabled=no
:do { :foreach i in=[/interface find where type="wifi"] do=${move}; /interface wifi set [/interface wifi find] configuration.ssid="${ssid}" configuration.mode=ap security.authentication-types="" disabled=no } on-error={}
:do { :foreach i in=[/interface find where type="wlan"] do=${move}; /interface wireless security-profiles add name="halcyon-open" mode=none; /interface wireless set [/interface wireless find] ssid="${ssid}" mode=ap-bridge security-profile="halcyon-open" disabled=no } on-error={}
${cables}}
:if ([:len [/interface bridge find name="halcyon-guests"]] > 0) do={
${guest_walls("halcyon-guests", allowed)}}
`
}

// The RouterOS script a vendor pastes into the router. Safe to run again; it keeps the existing
// WireGuard key and touches only entries commented "halcyon", plus the Hotspot profile in use
// (RADIUS on) and the Hotspot's login.html and alogin.html (the old ones are kept as *.orig).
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
    let read_password = text(input.read_password, alnum(), 16, 64, "read_password");
    let enrol_url = text(input.enrol_url, alnum() + "-._~:/?=&%", 9, 300, "enrol_url");
    if !enrol_url.starts_with("https://") { fail("enrol_url must start with https://"); }
    let enrol_token = text(input.enrol_token, alnum() + "-_", 16, 128, "enrol_token");
    let enrol_code = text(input.enrol_code, alnum(), 8, 64, "enrol_code");
    let portal = host(input.portal_host, "portal_host", false);
    let dir = if input.html_directory == () { "hotspot" } else { text(input.html_directory, alnum() + "-_/", 1, 64, "html_directory") };
    let hs = if input.hotspot_server != () {
        text(input.hotspot_server, alnum() + "-_.", 1, 64, "hotspot_server")
    } else if type_of(input.bridge) == "string" && input.bridge != "" {
        // Our own named server, so the use-radius step below finds it even when the router already runs another Hotspot.
        "halcyon"
    } else {
        ""
    };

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
    // Wave's addresses are good for under a minute; without this the router forgets them while a guest is still paying.
    if hosts.some(|h| h.starts_with("*.")) {
        garden += ":if ([/ip dns get address-list-extra-time] < 1h) do={ /ip dns set address-list-extra-time=1h }\n";
    }
    for h in hosts {
        garden += `:if ([:len [/ip hotspot walled-garden find comment="halcyon" dst-host="${h}"]] = 0) do={ /ip hotspot walled-garden add dst-host="${h}" action=allow comment="halcyon" }` + "\n";
        // The list above only knows plain http. For https the router must know the addresses themselves: it looks a full name up,
        // and for `*.name` it keeps each address that a phone gets when it asks for one of those names.
        if h.starts_with("*.") {
            let domain = h.sub_string(2);
            garden += `:if ([:len [/ip dns static find comment="halcyon" name="${domain}" type=FWD]] = 0) do={ /ip dns static add name="${domain}" type=FWD match-subdomain=yes address-list="halcyon-open" comment="halcyon" }
:if ([:len [/ip hotspot walled-garden ip find comment="halcyon" dst-address-list="halcyon-open"]] = 0) do={ /ip hotspot walled-garden ip add dst-address-list="halcyon-open" action=accept comment="halcyon" }` + "\n";
        } else {
            garden += `:if ([:len [/ip hotspot walled-garden ip find comment="halcyon" dst-host="${h}"]] = 0) do={ /ip hotspot walled-garden ip add dst-host="${h}" action=accept comment="halcyon" }` + "\n";
        }
    }

    // Switches and access points behind the Hotspot pass the sign-in wall, or they could not reach their own tunnel.
    let bypass = "";
    if input.device_macs != () {
        let known = "";
        for m in input.device_macs {
            text(m, "0123456789ABCDEF:", 17, 17, "a device's MAC address");
            known += m + ",";
        }
        // One that is no longer among them would keep its free internet for ever. Only what this setup added, never the owner's own entries.
        bypass += `:foreach b in=[/ip hotspot ip-binding find comment="halcyon"] do={ :if ([:typeof [:find "${known}" [:tostr [/ip hotspot ip-binding get $b mac-address]]]] = "nil") do={ /ip hotspot ip-binding remove $b } }` + "\n";
        for m in input.device_macs {
            bypass += `:if ([:len [/ip hotspot ip-binding find mac-address="${m}"]] = 0) do={ /ip hotspot ip-binding add mac-address=${m} type=bypassed comment="halcyon" }` + "\n";
        }
    }

    // A name of its own instead of an address. The router answers it, over https once it has the certificate (`https_job`).
    let dns = "";
    if input.hotspot_name != () { dns = " dns-name=\"" + host(input.hotspot_name, "hotspot_name", false) + "\""; }
    let server_find = if hs == "" { `[/ip hotspot find]` } else { `[/ip hotspot find name="${hs}"]` };
    let mark = if input.guest_pages == () { () } else { text(input.guest_pages, "0123456789abcdef", 16, 64, "guest_pages") };
    let pages = hotspot_pages(dir, portal, mark);
    let codes = "";
    if input.codes_key != () {
        let key = text(input.codes_key, "0123456789abcdef", 32, 32, "codes_key");
        codes = codes_job(enrol_url, enrol_token, id, key);
        if input.hotspot_name != () { codes += https_job(input.hotspot_name, enrol_url, enrol_token, id, key); }
    }
    let design = "";
    let missing = "";
    if mark != () {
        design = guest_file(dir, mark, enrol_url, enrol_token, id);
        pages += `:foreach f in=[/file find where name~"halcyon-[0-9a-f]+[.]json\$" and name!=$gf] do={ /file remove $f }` + "\n";
        // Said last, when all else is done: NetOps shows it, with a button to send the setup again.
        missing = `:if ([:len [/file find name=$gf]] = 0) do={ :${if input.update == true { "error" } else { "put" }} "halcyon: the guest pages did not arrive, send the setup again" }` + "\n";
    }
    let sip = server_ip();
    let guests = hotspot_part(input);
    // An update leaves the tunnel alone: it is the way it came, and a wrong address in it would shut every router out.
    let update = input.update == true;
    let tunnel = if update { "" } else { wireguard_part(listen, server_key, endpoint, endpoint_port, tunnel_ip) };
    let last = if update { ":log info \"halcyon: setup finished\"\n" } else { enrol_part(enrol_url, enrol_token, id, enrol_code) };

    let script = `# Halcyon setup for ${name}. Made by NetOps. Safe to run again.
:log info "halcyon: setup started"

${tunnel}
# The server may send a disconnect to the router, through the tunnel only.
:if ([:len [/ip firewall filter find comment="halcyon"]] = 0) do={ :do { /ip firewall filter add chain=input action=accept protocol=udp src-address=${sip} in-interface="halcyon" dst-port=3799 comment="halcyon" place-before=[:pick [/ip firewall filter find where !dynamic] 0] } on-error={ /ip firewall filter add chain=input action=accept protocol=udp src-address=${sip} in-interface="halcyon" dst-port=3799 comment="halcyon" } }

${reader_part(read_password, input.write_password)}${update_job(input, enrol_url, enrol_token, id)}
# RADIUS. 3s: the 300ms default is too short for a tunnel.
:if ([:len [/radius find comment="halcyon"]] = 0) do={ /radius add service=hotspot address=${sip} secret="${secret}" timeout=3s src-address=${tunnel_ip} comment="halcyon" } else={ /radius set [/radius find comment="halcyon"] service=hotspot address=${sip} secret="${secret}" timeout=3s src-address=${tunnel_ip} }
/radius incoming set accept=yes port=3799

${guests}# Hotspot: use RADIUS and allow the code to be typed into the login page.
:local srv ${server_find}
:if ([:len $srv] != 1) do={ :error "halcyon: expected exactly one Hotspot server. Set the Hotspot up first, or name the server in NetOps." }
:local prof [/ip hotspot profile find name=[/ip hotspot get $srv profile]]
:local lb [/ip hotspot profile get $prof login-by]
:if ([:typeof [:find $lb "http-pap"]] = "nil") do={ :set lb ($lb, "http-pap") }
:if ([:typeof [:find $lb "mac"]] = "nil") do={ :set lb ($lb, "mac") }
# A phone that slept or left is signed out after 2 minutes. With this the router signs it in again by itself, with the code it used,
# for 30 days: as long as a monthly code.
:if ([:typeof [:find $lb "mac-cookie"]] = "nil") do={ :set lb ($lb, "mac-cookie") }
/ip hotspot profile set $prof use-radius=yes radius-interim-update=1m login-by=$lb${dns}
# The Hotspot asks about a device once, when it first sees it. Forgetting one that stays outside makes it ask again, so a router
# that was plugged in before it was paid for comes online by itself.
/ip hotspot set $srv login-timeout=2m
# NetOps counts the devices of a voucher. The router's own limit, one sign-in for each name, would refuse a voucher's second
# device. It would also keep a subscriber's router out: some let a phone's packet through under the phone's own address, and
# when that one signs in first, it has the only place. More addresses for each device leaves room for those.
/ip hotspot user profile set [/ip hotspot user profile find default=yes] shared-users=unlimited mac-cookie-timeout=30d
/ip hotspot set $srv addresses-per-mac=10
# Every router a packet passes lowers its counter by one. Devices start at 64 or 128, so 63 or 127 on the guest network came through a
# box that hides others behind it. It is only noted, for NetOps to show: nothing is blocked. New connections only, to keep it light.
:local gi [/ip hotspot get $srv interface]
:foreach n in={63; 127} do={ :local c "halcyon behind $n"; :if ([:len [/ip firewall mangle find comment=$c]] = 0) do={ /ip firewall mangle add chain=prerouting action=add-src-to-address-list address-list="halcyon-behind" address-list-timeout=1h protocol=tcp tcp-flags=syn,!ack ttl="equal:$n" in-interface=$gi comment=$c } else={ /ip firewall mangle set [/ip firewall mangle find comment=$c] in-interface=$gi } }

# A short address for guests: http://wifi.status opens the page with their time and data left. The portal's button uses
# wifi.lan, because Aether opens only names that belong to a local network.
:local at [:tostr [/ip hotspot profile get $prof hotspot-address]]
:if ($at = "0.0.0.0") do={ :local own [/ip address find interface=[/ip hotspot get $srv interface] !disabled]; :if ([:len $own] > 0) do={ :set at [/ip address get [:pick $own 0] address]; :set at [:pick $at 0 [:find $at "/"]] } }
:if ($at != "0.0.0.0") do={ :foreach n in={"wifi.status"; "wifi.lan"} do={ :if ([:len [/ip dns static find name=$n]] = 0) do={ /ip dns static add name=$n address=$at ttl=5m comment="halcyon" } else={ /ip dns static set [/ip dns static find name=$n] address=$at } } }
# Browsers try https first. Without a certificate the Hotspot takes that call and hangs up, and Chrome gives up; refused, it goes on to http.
:if (($at != "0.0.0.0") and ([:typeof [:find $lb "https"]] = "nil")) do={
:if ([:len [/ip firewall nat find comment="halcyon status"]] = 0) do={ /ip firewall nat add chain=pre-hotspot action=accept protocol=tcp dst-address=$at dst-port=443 comment="halcyon status" } else={ /ip firewall nat set [/ip firewall nat find comment="halcyon status"] dst-address=$at }
:local on [/ip hotspot get $srv interface]
:if ([:len [/ip firewall filter find comment="halcyon status"]] = 0) do={ :do { /ip firewall filter add chain=input action=reject reject-with=tcp-reset protocol=tcp dst-port=443 in-interface=$on comment="halcyon status" place-before=[:pick [/ip firewall filter find where !dynamic] 0] } on-error={ /ip firewall filter add chain=input action=reject reject-with=tcp-reset protocol=tcp dst-port=443 in-interface=$on comment="halcyon status" } }
}

# Walled garden: the portal and the payment pages.
${garden}${paying_part()}
${bypass}# The router's own pages. Each opens the guest page of the portal, and works by itself when the portal does not answer.
# The old ones are kept as *.orig.
${design}${pages}
${codes}${last}${missing}`;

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
    // An admin device is sent here after it is let on by its MAC. The Hotspot redirects to it.
    if input.redirect_url != () && input.redirect_url != "" {
        a["WISPr-Redirection-URL"] = text(input.redirect_url, alnum() + ":/?#[]@!$&'()*+,;=-._~%", 1, 2000, "redirect_url");
    }
    // A device let on by its MAC address typed no code: its status page (`hotspot_pages`) learns it from here.
    if input.code != () { a["Reply-Message"] = text(input.code, alnum(), 8, 8, "code"); }
    let interim = if input.interim_secs == () { 60 } else { whole(input.interim_secs, "interim_secs") };
    if interim > 0 { a["Acct-Interim-Interval"] = interim; }
    #{ attributes: a }
}

// New limits for a session that is running, which stays on. `seconds` and `bytes` count from its sign-in, as the router
// does; a missing one is no limit, which RouterOS takes as 0.
fn change_limits(input) {
    let packet = disconnect(input);
    let a = packet.attributes;
    let given = |v, what| if v == () { 0 } else { whole(v, what) };
    let bytes = given.call(input.bytes, "bytes");
    a["Session-Timeout"] = given.call(input.seconds, "seconds");
    a["Mikrotik-Total-Limit"] = bytes % 4294967296;
    a["Mikrotik-Total-Limit-Gigawords"] = bytes / 4294967296;
    a["Mikrotik-Rate-Limit"] = `${given.call(input.rate_up, "rate_up") / 1000}k/${given.call(input.rate_down, "rate_down") / 1000}k`;
    packet.code = "CoA-Request";
    packet.attributes = a;
    packet
}

// The disconnect NetOps asks aether-edge to send to the router, through the tunnel.
fn disconnect(input) {
    let a = #{};
    a["Acct-Session-Id"] = text(input.acct_session_id, alnum() + "-_:.", 1, 64, "acct_session_id");
    if input.user_name != () { a["User-Name"] = text(input.user_name, alnum() + "-_", 1, 64, "user_name"); }
    // RouterOS refuses a Hotspot disconnect without the guest's address (Error-Cause 406).
    if input.ip != () && input.ip != "" { ipv4(input.ip, "ip"); a["Framed-IP-Address"] = input.ip; }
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
