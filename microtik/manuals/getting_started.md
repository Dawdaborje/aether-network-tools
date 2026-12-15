---
title: What the MikroTik setup script does
summary: What the script changes on a router, and how to undo it.
---

# What the MikroTik setup script does

NetOps gives you a script for each router. It works on **RouterOS 7** with a Hotspot already running. Running it again
is safe: it keeps the router's WireGuard key and only changes what it made.

## What it changes

Everything it adds is commented `halcyon`.

- **WireGuard:** an interface `halcyon`, one peer (your server), the router's tunnel address and a route to the server.
- **RADIUS:** one entry for the Hotspot, and it lets the server send a disconnect (UDP 3799) through the tunnel only.
- **Firewall:** one rule that accepts that disconnect, placed first.
- **Walled garden:** the portal and the payment pages, so a guest can open them before logging in.
- **Hotspot profile in use:** RADIUS on, a 5-minute accounting update, and `http-pap` added to the login methods.
  This one is not commented `halcyon`: it is the profile your Hotspot already uses.
- **Login page:** `hotspot/login.html` sends the guest to the portal. The old page is kept as `hotspot/login.html.orig`.

Local Hotspot users keep working.

## How to run it

1. In WinBox or WebFig, open Files and drag in the `.rsc` file NetOps gave you.
2. Open a terminal and run `/import file-name=<the file name>`.
3. The last lines say whether the router's public key reached NetOps. If not, copy the key it prints into NetOps.

## How to undo it

Remove every item commented `halcyon` (interface, peer, address, route, firewall rule, RADIUS entry, walled-garden
entries). Rename `hotspot/login.html.orig` back to `hotspot/login.html`, and turn `use-radius` off on the Hotspot profile.

## Not tested on hardware

The script is checked by a test for what it contains, not yet by a real router. Run it on a spare router first.
