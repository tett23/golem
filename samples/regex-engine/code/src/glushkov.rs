//! 第6章：位置オートマトン（Glushkov の構成）
//!
//! 構文木の文字の出現（位置）をそのまま状態にした、
//! ε 遷移のない NFA を作る。状態 0 が初期状態で、
//! 状態 p（1 ≤ p ≤ n）が p 番目の位置である。

use std::collections::BTreeSet;

use crate::ast::{Assertion, Ast, Class};

/// 位置の集合。
pub type Positions = BTreeSet<usize>;

/// 位置オートマトン。
#[derive(Clone, Debug)]
pub struct Glushkov {
    /// classes[p] は位置 p の文字クラス（[0] は使わない）
    pub classes: Vec<Class>,
    /// 一致の最初の文字になりうる位置
    pub first: Positions,
    /// 一致の最後の文字になりうる位置
    pub last: Positions,
    /// follow[p] は位置 p の直後に来うる位置
    pub follow: Vec<Positions>,
    /// 式が空文字列に一致するか
    pub nullable: bool,
}

/// 部分式について求める三つの量。
struct Info {
    nullable: bool,
    first: Positions,
    last: Positions,
}

impl Info {
    /// 空文字列だけに一致する式の量
    fn empty() -> Info {
        let none = Positions::new();
        Info {
            nullable: true,
            first: none.clone(),
            last: none,
        }
    }

    /// 位置 p の一文字だけに一致する式の量
    fn single(p: usize) -> Info {
        let p = Positions::from([p]);
        Info { nullable: false, first: p.clone(), last: p }
    }
}

impl Glushkov {
    /// 扱えない構文（表明と正規でない拡張）を含めば None。
    pub fn new(ast: &Ast) -> Option<Glushkov> {
        let core = desugar(ast)?;
        let mut g = Glushkov {
            classes: vec![Class::new(vec![], false)],
            first: Positions::new(),
            last: Positions::new(),
            follow: vec![Positions::new()],
            nullable: false,
        };
        let info = g.walk(&core);
        g.first = info.first;
        g.last = info.last;
        g.nullable = info.nullable;
        Some(g)
    }

    /// 位置に番号を振りながら、三つの量と follow を求める。
    fn walk(&mut self, ast: &Ast) -> Info {
        match ast {
            Ast::Empty => Info::empty(),
            Ast::Class(class) => {
                self.classes.push(class.clone());
                self.follow.push(Positions::new());
                Info::single(self.classes.len() - 1)
            }
            Ast::Concat(xs) => {
                xs.iter().fold(Info::empty(), |a, x| {
                    let b = self.walk(x);
                    self.link(&a.last, &b.first);
                    concat(a, b)
                })
            }
            Ast::Alt(xs) => {
                let first = self.walk(&xs[0]);
                xs[1..].iter().fold(first, |a, x| {
                    let b = self.walk(x);
                    Info {
                        nullable: a.nullable || b.nullable,
                        first: &a.first | &b.first,
                        last: &a.last | &b.last,
                    }
                })
            }
            Ast::Repeat { sub, .. } => {
                // desugar の後に残る繰り返しは r* だけ
                let s = self.walk(sub);
                self.link(&s.last, &s.first);
                Info { nullable: true, ..s }
            }
            _ => unreachable!("desugar で消えている"),
        }
    }

    /// from のどの位置の後にも、to のどの位置も来うる。
    fn link(&mut self, from: &Positions, to: &Positions) {
        for &p in from {
            self.follow[p].extend(to);
        }
    }

    /// 状態の数（初期状態を含む）。
    pub fn len(&self) -> usize {
        self.classes.len()
    }

    /// 状態 q から文字 c で移る先。
    pub fn step(
        &self,
        q: usize,
        c: char,
    ) -> impl Iterator<Item = usize> + '_ {
        let next = if q == 0 {
            &self.first
        } else {
            &self.follow[q]
        };
        next.iter()
            .copied()
            .filter(move |&p| self.classes[p].contains(c))
    }

    /// 状態の集合 set から文字 c で移る先の集合。
    pub fn step_set(
        &self,
        set: &Positions,
        c: char,
    ) -> Positions {
        set.iter().flat_map(|&q| self.step(q, c)).collect()
    }

    pub fn is_accepting(&self, q: usize) -> bool {
        if q == 0 {
            self.nullable
        } else {
            self.last.contains(&q)
        }
    }

    pub fn accepts_any(&self, set: &Positions) -> bool {
        set.iter().any(|&q| self.is_accepting(q))
    }
}

/// 連結 ab の三つの量。
fn concat(a: Info, b: Info) -> Info {
    Info {
        nullable: a.nullable && b.nullable,
        first: if a.nullable {
            &a.first | &b.first
        } else {
            a.first
        },
        last: if b.nullable {
            &a.last | &b.last
        } else {
            b.last
        },
    }
}

/// 位置オートマトンが扱う形に構文木を直す。
/// 残るのは Empty、Class、Concat、Alt、r* の五つ。
pub fn desugar(ast: &Ast) -> Option<Ast> {
    let all = |xs: &[Ast]| -> Option<Vec<Ast>> {
        xs.iter().map(desugar).collect()
    };
    Some(match ast {
        Ast::Empty => Ast::Empty,
        Ast::Literal(c) => {
            Ast::Class(Class::new(vec![(*c, *c)], false))
        }
        Ast::Class(_) => ast.clone(),
        Ast::Group { sub, .. } => desugar(sub)?,
        Ast::Concat(xs) => Ast::Concat(all(xs)?),
        Ast::Alt(xs) => Ast::Alt(all(xs)?),
        Ast::Repeat { sub, min, max, .. } => {
            repeat(desugar(sub)?, *min, *max)
        }
        _ => return None,
    })
}

fn star(r: Ast) -> Ast {
    let sub = Box::new(r);
    Ast::Repeat { sub, min: 0, max: None, greedy: true }
}

/// r{min,max} を、r の写しの連結に開く。
fn repeat(r: Ast, min: u32, max: Option<u32>) -> Ast {
    let optional =
        |r: &Ast| Ast::Alt(vec![Ast::Empty, r.clone()]);
    let rest: Vec<Ast> = match max {
        None => vec![star(r.clone())],
        Some(max) => {
            (min..max).map(|_| optional(&r)).collect()
        }
    };
    let required = (0..min).map(|_| r.clone());
    Ast::Concat(required.chain(rest).collect())
}

/// 式の先頭の `^` と末尾の `$` を外したもの。
pub struct Anchored {
    pub start: bool,
    pub body: Ast,
    pub end: bool,
}

/// 先頭の `^` と末尾の `$` だけを外す。それ以外の
/// 位置の表明は body に残り、desugar が断る。
pub fn split_anchors(ast: &Ast) -> Anchored {
    let items = match ast {
        Ast::Concat(xs) => xs.clone(),
        other => vec![other.clone()],
    };
    let is =
        |a: Option<&Ast>, k| a == Some(&Ast::Assert(k));
    let start = is(items.first(), Assertion::Start);
    let rest = &items[usize::from(start)..];
    let end = is(rest.last(), Assertion::End);
    let body =
        rest[..rest.len() - usize::from(end)].to_vec();
    Anchored { start, body: Ast::Concat(body), end }
}

/// 状態の集合を一文字ずつ進める。先頭に `^` がなければ
/// 毎回初期状態を足し、どの位置からでも一致を始める。
pub fn is_match(ast: &Ast, text: &str) -> Option<bool> {
    let Anchored { start, body, end } = split_anchors(ast);
    let g = Glushkov::new(&body)?;
    let mut set = Positions::from([0]);
    for c in text.chars() {
        if g.accepts_any(&set) && !end {
            return Some(true);
        }
        set = g.step_set(&set, c);
        if !start {
            set.insert(0);
        }
    }
    Some(g.accepts_any(&set))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::parser::parse;

    fn build(pattern: &str) -> Glushkov {
        Glushkov::new(&parse(pattern).unwrap()).unwrap()
    }

    fn set(xs: &[usize]) -> Positions {
        xs.iter().copied().collect()
    }

    #[test]
    fn first_last_follow_of_the_running_example() {
        // (a|b)*abb の位置は a₁ b₂ a₃ b₄ b₅
        let g = build("(a|b)*abb");
        assert_eq!(g.len(), 6);
        assert_eq!(g.first, set(&[1, 2, 3]));
        assert_eq!(g.last, set(&[5]));
        assert_eq!(g.follow[1], set(&[1, 2, 3]));
        assert_eq!(g.follow[2], set(&[1, 2, 3]));
        assert_eq!(g.follow[3], set(&[4]));
        assert_eq!(g.follow[4], set(&[5]));
        assert_eq!(g.follow[5], set(&[]));
        assert!(!g.nullable);
    }

    #[test]
    fn counted_repetition_is_expanded_into_copies() {
        // a{2,3} は a a (ε|a)
        let g = build("a{2,3}");
        assert_eq!(g.len(), 4);
        assert_eq!(g.last, set(&[2, 3]));
    }

    #[test]
    fn nullable_patterns_accept_in_the_initial_state() {
        assert!(build("a*").is_accepting(0));
        assert!(build("").is_accepting(0));
        assert!(!build("a+").is_accepting(0));
    }

    #[test]
    fn unanchored_search() {
        let m = |p: &str, t: &str| {
            is_match(&parse(p).unwrap(), t)
        };
        assert_eq!(m("(a|b)*abb", "xxabbx"), Some(true));
        assert_eq!(m("(a|b)*abb", "abab"), Some(false));
        assert_eq!(m("^abb", "xabb"), Some(false));
        assert_eq!(m("^abb", "abbx"), Some(true));
        assert_eq!(m("abb$", "abbx"), Some(false));
        assert_eq!(m("abb$", "xabb"), Some(true));
        assert_eq!(m("^$", ""), Some(true));
        assert_eq!(m("^$", "a"), Some(false));
        assert_eq!(m("", "xyz"), Some(true));
    }

    #[test]
    fn assertions_and_non_regular_syntax_are_refused() {
        let m =
            |p: &str| is_match(&parse(p).unwrap(), "ab");
        assert_eq!(m("a\\b"), None);
        assert_eq!(m("a^b"), None);
        assert_eq!(m("(a)\\1"), None);
        assert_eq!(m("a(?=b)"), None);
    }
}
