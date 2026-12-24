---
title: Grandstream access points
summary: Let NetOps watch a Grandstream GWN access point on its own network.
---

# Grandstream access points

NetOps reads the access point itself, through the site's MikroTik. Grandstream's cloud and GWN Manager are not used.

1. Open the access point's own web page, then **Service**, **SNMP**. Firmware 1.0.19.4 or newer is needed.
2. Switch on SNMPv2c. Change the community string from `public` to a word of your own.
3. In NetOps, open the router, then **Devices**, and press **Add** beside the access point. NetOps makes the word for step 2 and shows it.

It tells its model, version, time running, ports and which phones are connected: their name, address, Wi-Fi name and time connected. Grandstream marks every one of these values read-only, so the access point can only be read this way. Change its Wi-Fi name or channel on its own web page.
