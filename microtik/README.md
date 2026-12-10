# Microtik

An [Aether](https://github.com/Dawdaborje) plugin written in Rust.

## Build

Requires the `wasm32-unknown-unknown` target (`rustup target add wasm32-unknown-unknown`).

```sh
make        # builds out/plugin.wasm
make clean  # removes build output
```

`out/plugin.wasm` is the artifact named by `wasm_file` in `plugin.toml`.

The plugin depends on the Aether Rust SDK, fetched from <https://github.com/Dawdaborje/aether_sdk_rs> when you build. The sample export `hello` shows how to use it.

## Use

```sh
# register this package in the catalog (copies it into app_dir)
aether --app-dir <APP_DIR> --load-plugins .

# enable it for an organization
aether --install-plugin microtik --org <ORG_DB>
```
