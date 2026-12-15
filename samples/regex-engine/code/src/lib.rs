//! 『正規表現エンジンをつくる』で作る正規表現エンジン。
//!
//! 章ごとにモジュールを一つずつ足していく。
//! どのモジュールも外部のクレートに頼らない。
//!
//! 照合のモジュールは、どれも次の形の関数を持つ。
//!
//! ```text
//! pub fn is_match(ast: &Ast, text: &str) -> Option<bool>
//! ```
//!
//! `text` のどこかの部分文字列が `ast` に一致すれば `Some(true)` を返す。
//! そのエンジンが扱えない構文を含むときは `None` を返す。

pub mod ast; // 第4章
pub mod parser; // 第4章
pub mod nfa; // 第5章
pub mod pikevm; // 第5章と第8章
pub mod glushkov; // 第6章
pub mod dfa; // 第6章
pub mod minimize; // 第6章
pub mod derivative; // 第7章
pub mod backtrack; // 第9章と第10章
pub mod literal; // 第11章
