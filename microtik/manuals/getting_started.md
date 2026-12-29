---
title: What the MikroTik setup script does
summary: What the script changes on a router, and how to undo it.
---

# What the MikroTik setup script does

NetOps gives you a script for each router. It works on **RouterOS 7**. A router without a Hotspot gets one when you gave a Wi-Fi name in NetOps. Running it again
is safe: it keeps the router's WireGuard key and only changes what it made.

## What it changes

Everything it adds is commented `halcyon`.

- **WireGuard:** an interface `halcyon`, one peer (your server), the router's tunnel address and a route to the server.
- **RADIUS:** one entry for the Hotspot, and it lets the server send a disconnect (UDP 3799) through the tunnel only.
- **Firewall:** one rule that accepts that disconnect, placed first.
- **Walled garden:** the portal and the payment pages, so a guest can open them before logging in.
- **Hotspot profile in use:** RADIUS on, a 1-minute accounting update, and `http-pap` added to the login methods.
  This one is not commented `halcyon`: it is the profile your Hotspot already uses.
- **https for the Wi-Fi page:** when NetOps gives the Wi-Fi a name, the job `halcyon-https` fetches a certificate for it from your server and
  renews it. Without a good one the page works over plain http, and browsers then say "Not secure". An https of your own is left alone.
- **Two accounts for NetOps**, usable from your server only: `halcyon-read`, which reads figures, and, only after **Allow changes** in NetOps,
  `halcyon-change`, which can change settings. Without that choice the script removes the second one.
- **Guest network.** With a chosen `bridge` and `interfaces`: the guest network is wired onto that existing bridge and only the interfaces you ticked (Wi-Fi
  radios, LAN ports) join it — whatever Hotspot the router already runs; ether1 (WAN) and anything unticked are left alone. Without them, only on a router with no
  Hotspot: a `halcyon-guests` bridge (10.5.50.0/24, or the range you chose), addresses, firewall rules that keep guests off the router and every private network behind it (10., 172.16. to 172.31. and 192.168.) but the addresses you allow, and all of the router's Wi-Fi,
  open, with the name you gave. Ports 3 and up join only when you asked for it; ports 1 and 2 never do.
- **Devices you added in NetOps** may pass the sign-in page.
- **The router's pages:** `login`, `alogin`, `status`, `logout` and `error` in `hotspot/` open the guest pages of your portal. When the
  portal does not answer within 8 seconds they work by themselves: a box for the code, the time left and data used, and Log out. They have the
  design made in Halcyon, which the router keeps in `halcyon-….json` and `halcyon.js`; without those they are plain.
  Each old page is kept beside it with `.orig` at the end.

- **Voucher codes for when the server is away:** the job `halcyon-codes` keeps them as Hotspot users with a comment that begins with `halcyon,`. They are
  switched off while the server answers; do not switch them on yourself, or NetOps no longer sees those guests until they leave.

Local Hotspot users keep working.

## How to run it

Paste the **setup line** from NetOps in the router's Terminal (RouterOS 7.13 or newer). Or, by hand:

1. In WinBox or WebFig, open Files and drag in the `.rsc` file NetOps gave you.
2. Open a terminal and run `/import file-name=<the file name>`.
3. The last lines say whether the router's public key reached NetOps. If not, copy the key it prints into NetOps.

## How to undo it

Remove every item commented `halcyon` or `halcyon guests`, and the Hotspot, its profile, the address pool and DHCP server named `halcyon` or `halcyon-guests`, if the script made them (interface, peer, address, route, firewall rule, RADIUS entry, walled-garden
entries, the two users and their groups). Rename `hotspot/login.html.orig` back to `hotspot/login.html` and `hotspot/alogin.html.orig` back to `hotspot/alogin.html`, and turn `use-radius` off on the Hotspot profile.

## What was tested

The setup line ran on MikroTik's own virtual router (RouterOS 7.25.3): guest network, sign-in page, codes, internet after login, an access point let through by
its MAC address, and a second run. A virtual router has no Wi-Fi, so **the Wi-Fi name and the guest Wi-Fi are not tested yet**. Run it on a spare router first.
