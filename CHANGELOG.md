# Changelog

## 0.15.1 (workspace)

- 2026-12-29: `microtik` 0.15.1: fix: a device that was taken out of NetOps could keep its free internet for ever. The setup now removes the entries it made itself for
  devices that are no longer there. The owner's own entries stay.

## 0.15.0 (workspace)

- 2026-12-29: `microtik` 0.15.0: the router notes guest addresses whose traffic already passed another router (list `halcyon-behind`, for an hour), so that NetOps can
  show boxes in router mode and phones that share their internet. Nothing is blocked.

## 0.14.0 (workspace)

- 2026-12-29: `microtik` 0.14.0: the router's own Wi-Fi page is on https. The router fetches the certificate of its name from the server and renews it by itself;
  without a good one (missing, wrong, or less than two days left) the page is plain http, as before.
  The setup names each page once instead of twice: a router cuts a download at 64512 bytes, and a client with long names was close to that.

## 0.13.2 (workspace)

- 2026-12-28: `microtik` 0.13.2: a phone that comes back is signed in by itself for 30 days after its last visit (it was 3), so a monthly code need not be typed again.

## 0.13.1 (workspace)

- 2026-12-28: `microtik` 0.13.1: logging out no longer ends a code while the server is away; the setup takes that rule off the router.

## 0.13.0 (workspace)

- 2026-12-28: `microtik` 0.13.0: logging out ends a code for one phone while the server is away too, and NetOps is told so. Log out on the router's own page asks for a
  second tap, and an ended code gets plain words.

## 0.12.3 (workspace)

- 2026-12-28: `microtik` 0.12.2: while the server is away, a code for one phone works only on the phone it belongs to (`netops` 0.17.0 sends it), and one used
  for the first time then stays with that phone.

## 0.12.2 (workspace)

- 2026-12-28: `microtik` 0.12.1: the router's own sign-in page shows the hint in the code box ("Enter voucher code"), like the real page.

## 0.12.1 (workspace)

- 2026-12-28: `grandstream` 0.2.1: a GWN7630LR (firmware 1.0.25.42) lists its phones too, with their signal. It keeps them one column earlier than a GWN7664.

## 0.12.0 (workspace)

- 2026-12-28: `microtik` 0.12.0: **voucher codes work while the server is away.** `setup_script` takes `codes_key` and leaves a job on the router
  (`halcyon-codes`, every 30 seconds) that keeps NetOps' codes as switched-off Hotspot accounts. After two questions without an answer, or when NetOps says the
  tunnel is down, it switches them on, with each code's own time, data, speed and devices. When the server is back it switches them off and tells what was used;
  guests stay online. The router's sign-in page now takes a code in small letters or with a dash.

## 0.11.0 (workspace)

- 2026-12-28: `microtik` 0.11.0: **the router's own pages have the owner's design.** `setup_script` takes `guest_pages`; the router then fetches the design as a file
  and shows it when the portal does not answer. On the status page the time runs and the data is counted by the router itself. Without a design, or when
  its file is missing, the plain pages stay.

## 0.10.0 (workspace)

- 2026-12-28: `microtik` 0.10.0: the setup leaves a job on the router with which NetOps updates it later (`halcyon-update`, only when changes are allowed);
  `setup_script` takes `update` for the script of such an update, without the tunnel. A phone that is paying passes its internet check. The sign-in page tells the
  portal which phone it is. The setup refuses to put the router's internet cable on the guest network. Paste the setup line once more on each router.
- 2026-12-27: `microtik` 0.10.0: the setup keeps the addresses of payment sites for an hour, so a guest is not cut off while paying.
- 2026-12-27 — `microtik` 0.10.0: fix: a phone that opened the Wi-Fi page while the portal was away for a moment stayed on the router's plain page. That page now tries the portal again every 5 seconds, unless the guest is typing a code. Run the setup line again on each router.
- 2026-12-27 — the router gives the status page its speeds in Mbps, never kbps.
- 2026-12-27 — fix: a phone that slept, or left and came back, had to type its code again. The router signs it in by itself now, for 3 days and
  while the voucher lasts. After **Log out** it asks for the code.
- 2026-12-27 — new: `change_limits`, new speed, time and data for a phone that is online, without signing it out. NetOps 0.12.0 uses it when a plan changes.

## 0.9.1 (workspace)

- 2026-12-27 — `microtik` 0.9.1: when the setup stops on a router, its Terminal shows what stopped it. Every failure said "It did not work. Check that the internet cable is in port 1" before; now only a failed download has words of its own.
- Fix: the setup stopped on a router whose guest bridge already had a DHCP server. It takes that one over now, as it does with the bridge's address.
- Fix: phones showed the router's own plain page instead of the guest pages. Before signing in they could open the portal and the payment sites over http only, not https. The plain page also waits 8 seconds for the portal now, not 3: a slow internet line needs more. Run the setup line again on each router.

## 0.9.0 (workspace)

- 2026-12-27 — `microtik` 0.9.0: `setup_script` takes `guest_range`, such as `10.20.0.0/22` (/16 to /24, private, not in 10.88); without it `10.5.50.0/24` as before. Running it again with another range moves the guest network, and it stops when the router already uses that range elsewhere.
- Fix: guests could reach the owner's other networks behind the router when those used `10.` or `172.16.` to `172.31.` addresses; only `192.168.` was closed. All private networks are closed to guests now, but for the addresses in `guest_allow`. A router set up before needs its setup line once more.

## 0.8.0 (workspace)

- 2026-12-24 — `microtik` 0.8.0: the status page passes on the device's MAC address, and for a subscriber's own router its voucher code. Fix: the router allowed one sign-in for each code, so the second phone of a voucher for two devices was refused, and a subscriber's router could stay offline after a pause. The setup now lifts that limit in the default Hotspot user profile (NetOps counts the devices). A router set up before needs its setup line once more; the code also needs the `aether-edge` of the same day.

## 0.7.0 (workspace)

- 2026-12-24 — `microtik` 0.7.0: the Hotspot asks about a device that is not signed in again every two minutes (`login-timeout`). A subscriber's own router, subscribed or renewed while it is plugged in, comes online by itself. The router's own plain page no longer flashes by before a slow portal: a guest sees "Opening Wi-Fi…" for up to 20 seconds, and then one page or the other. A router set up before needs its setup line once more.

## 0.6.0 (workspace)

- 2026-12-24 — `microtik` 0.6.0: the status page passes on the guest's upload and download speed, and typing `wifi.status` without `http://` works in Chrome: the router now refuses https to that address instead of hanging up. A router set up before needs its setup line once more.

## 0.5.0 (workspace)

- 2026-12-24 — `microtik` 0.5.0: a connected guest opens `http://wifi.status` to see the time and data left. A router set up before needs its setup line once more.

## 0.4.0 (workspace)

- 2026-12-24 — `grandstream` 0.2.0: lists the connected phones (name, address, Wi-Fi name, time connected) and reads the model and version of a GWN7664, which keeps them in another place than the driver looked.
- 2026-12-24 — `microtik` 0.4.1: fix — the setup script stopped halfway with "invalid internal item number" when the edge was connected to the router's API. RouterOS lists an open API connection as a second, dynamic `api` service; the script now looks only at the real one.
- 2026-12-22 — `microtik` 0.4.1: fix — guest Wi-Fi had no DNS (so the captive portal never appeared). The Hotspot redirects guest DNS to UDP port 64872, but the firewall's UDP input rule only allowed ports 53 and 67 (the TCP rule already allowed 64872-64875). Added `64872-64875` to the UDP rule, so guest DNS resolves and the login page loads.
- 2026-12-22 — `microtik` 0.4.1: the guest-network setup no longer aborts with "already have such address" when the guest IP (10.5.50.1/24) was added to the chosen bridge by hand. The script now finds that address by address+interface (not by its `halcyon` comment) and adopts an existing one, re-tagging it `halcyon`, instead of a second `/ip address add`.

## 0.3.0 (workspace)

- 2026-12-21 — `microtik` 0.4.0: `setup_script` takes `bridge` and `interfaces` — reuse an existing bridge and put only the chosen interfaces (Wi-Fi radios, LAN ports) on the guest network, whatever Hotspot the router already runs; ether1 (WAN) and unticked interfaces are left alone. Fixes guests on 5 GHz or a LAN port getting no internet.
- 2026-12-22 — `microtik` 0.4.0: the Hotspot profile now allows MAC login (`login-by=…,mac`), so a known admin device gets online without a code; `reply_attributes` passes a `redirect_url` through as `WISPr-Redirection-URL`, so the Hotspot sends that device to Aether.

## 0.2.0 (workspace)

- 2026-12-20 — `microtik` 0.3.0: `setup_line` and the guest network ran on a RouterOS 7.25.3 virtual router, twice in a row. Wi-Fi is not tested: it has none.
- 2026-12-19 — `microtik` 0.3.0: `setup_line`, one line with which the router fetches its script. `setup_script` takes `wifi_name` and `guest_ports`, and makes a guest
  network on a router that has no Hotspot.
- 2026-12-19 — `grandstream` 0.1.0: model, version and the number of connected phones, from Grandstream's own MIB file.
- 2026-12-19 — `grandstream` 0.1.0, new: what to ask a Grandstream GWN access point by SNMP on its own network, and how to read the answer. No cloud.
- 2026-12-19 — `microtik` 0.3.0: `device_script` joins a MikroTik switch or access point without a Hotspot. `setup_script` takes `device_macs` (devices that pass
  the sign-in wall), `hotspot_name` (the router's name in the guest's browser) and `write_password` (the account `halcyon-change`; without it the script
  removes that account).
- 2026-12-18 — `microtik` 0.3.0: the router's five pages (`login`, `alogin`, `status`, `logout`, `error`) open the portal's guest pages, and work by
  themselves when the portal does not answer within 3 seconds. Until that is known they show "Opening Wi-Fi…", so the plain page does not flash by. Connect is
  blocked after one tap: a second one got "already authorizing" from the router. Log out also forgets the phone, so the router does not log it straight back in. The
  "Buy one online" link went to an address that does not exist (`/portal` in place of `/web/portal`).
- 2026-12-18 — `microtik` 0.3.0: `disconnect` takes the guest's `ip`; a real router refuses a disconnect without it. The setup script runs on a real router (RouterOS 7.25.3). It stopped at `login-by` before turning RADIUS
  on, and with a Hotspot running it put the disconnect rule last, after any "drop the rest" rule. After login a guest sees the router's status page (time left, data used), not the
  phone's blank connection-check page, also when the router logs a remembered phone in by itself (`alogin.html`). Data used is reported every minute, not every 5.

## 0.1.1 (workspace)

- 2026-12-15 — `microtik` 0.2.1: the router's login page has a box for the code and a link to buy one online (it only redirected to the
  portal, which could not send a guest back to the router).

## 0.1.0 (workspace)

- 2026-12-15 — `microtik` 0.2.0: now a Rhai driver with `describe`, `setup_script`, `reply_attributes`, `disconnect` and
  `health`; the sample Rust/WASM scaffold is removed.
