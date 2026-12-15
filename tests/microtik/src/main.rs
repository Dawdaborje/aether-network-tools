// Runs a plugin's Rhai function: rt <script> <fn> <json-input-file>; prints JSON. `fail` stops with a message.
use rhai::{Engine, Scope, Dynamic, EvalAltResult};
fn main() {
    let a: Vec<String> = std::env::args().collect();
    let mut e = Engine::new();
    e.set_max_operations(2_000_000);
    e.set_max_string_size(1_000_000);
    e.register_fn("fail", |m: &str| -> Result<(), Box<EvalAltResult>> { Err(format!("FAIL: {m}").into()) });
    let ast = e.compile_file(a[1].clone().into()).unwrap_or_else(|x| { eprintln!("compile: {x}"); std::process::exit(2) });
    let input: serde_json::Value = serde_json::from_str(&std::fs::read_to_string(&a[3]).unwrap()).unwrap();
    let d: Dynamic = rhai::serde::to_dynamic(input).unwrap();
    match e.call_fn::<Dynamic>(&mut Scope::new(), &ast, &a[2], (d,)) {
        Ok(v) => println!("{}", serde_json::to_string_pretty(&rhai::serde::from_dynamic::<serde_json::Value>(&v).unwrap()).unwrap()),
        Err(x) => { println!("{x}"); std::process::exit(1) }
    }
}
