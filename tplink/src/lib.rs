use aether_sdk::prelude::*;

handler! {
    /// Exported as `hello`; the sample only greets.
    fn hello(_: Empty) -> Value {
        let who = context::current()?;
        Ok(json!({ "message": "Hello from tplink", "actor": who.actor.id }))
    }
}
