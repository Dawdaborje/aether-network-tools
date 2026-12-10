use aether_sdk::prelude::*;

handler! {
    /// Exported as `hello`; the sample only greets.
    fn hello(_: Empty) -> Value {
        let who = context::current()?;
        Ok(json!({ "message": "Hello from microtik", "actor": who.actor.id }))
    }
}
