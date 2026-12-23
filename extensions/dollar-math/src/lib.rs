//! A sample plugin (root ADR 0785): `$` around a formula in the text and
//! `$$` around one of its own lines, beside `[math: ...]` and `@math`.
//!
//! ```toml
//! [plugins.dollar-math]
//! path = "plugins/dollar-math.wasm"
//! ```
//!
//! The declaration is all of it: Golem reads the delimiters itself, and the
//! plugin has no command, no filter and no data. In a project with it, the
//! character `$` of the text is written `\$`.

use golem_plugin_sdk::*;

fn describe() -> Description {
    Description { math_delimiters: vec![MathDelimiter::Dollar, MathDelimiter::DoubleDollar], ..Default::default() }
}

/// Golem calls no plugin for what it does not declare.
fn invoke(_: Request) -> Response {
    panic!("dollar-math has no command and no filter")
}

export_plugin!(describe, invoke);

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn declares_the_delimiters_and_nothing_else() {
        let d = describe();
        assert_eq!(d.math_delimiters, vec![MathDelimiter::Dollar, MathDelimiter::DoubleDollar]);
        assert_eq!(Description { math_delimiters: vec![], ..d }, Description::default());
    }
}
