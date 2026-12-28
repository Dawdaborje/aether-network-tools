# MikroTik

A router driver for [NetOps](https://borjestech.com), written in Rhai (one script, nothing to build). It turns router
facts into RouterOS 7 text and RADIUS attributes. It has no database access and makes no network calls; NetOps calls it
with `plugins::call`.

| Function | In | Out |
|---|---|---|
| `describe` | none | vendor, OS, features |
| `setup_script` | router id, name, tunnel IP, server key, endpoint, RADIUS secret, enrol URL, token and code, portal host, walled-garden hosts, guest range, private addresses guests may reach, mark of the owner's guest pages, the router's key for its voucher codes | `{ script, filename, steps }` |
| `reply_attributes` | seconds left, bytes left, rates (bits/s) | RADIUS attributes for a login |
| `change_limits` | session, seconds, bytes, rates | A CoA-Request: new limits for a running session |
| `disconnect` | tunnel IP, accounting session id | the Disconnect-Request to send |
| `health` | tunnel state, seconds since seen | `{ ok, notes }` |

Every value that goes into the script is checked against a short list of allowed characters; a bad value stops the call.

## Test

```sh
python3 ../tests/microtik/check.py   # needs cargo; builds a tiny Rhai runner
```

The script text has not been run on a real router yet (see `manuals/getting_started.md`).

## Use

```sh
aether --app-dir <APP_DIR> --load-plugins .
aether --install-plugin microtik --org <ORG_DB>
```
