//! 第7章：Brzozowski の微分
//!
//! 式を文字で微分して、照合と DFA の構成を行う。
//! 似た式を同じ形に直す賢いコンストラクタ（cat、or、and、
//! star、not）が、微分の種類を有限に保つ。

use std::collections::BTreeSet;

use crate::ast::{Ast, Class};
use crate::dfa::{Alphabet, Dfa, States};
use crate::glushkov::{desugar, split_anchors, Anchored};

/// 文字の集合。範囲は昇順で、重ならず、隣り合わない。
#[derive(
    Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash,
)]
pub struct CharSet(Vec<(char, char)>);

impl CharSet {
    /// すべての文字。
    pub fn any() -> CharSet {
        CharSet(vec![('\0', char::MAX)])
    }

    /// 文字クラスを、否定のない範囲の並びに直す。
    pub fn from_class(class: &Class) -> CharSet {
        let mut ranges = class.ranges.clone();
        ranges.sort();
        let mut merged: Vec<(char, char)> = Vec::new();
        for (lo, hi) in ranges {
            match merged.last_mut() {
                // 重なるか隣り合う範囲はつなぐ
                Some((_, end))
                    if next(*end)
                        .is_none_or(|n| n >= lo) =>
                {
                    *end = (*end).max(hi)
                }
                _ => merged.push((lo, hi)),
            }
        }
        let set = CharSet(merged);
        if class.negated {
            set.complement()
        } else {
            set
        }
    }

    fn complement(&self) -> CharSet {
        let mut out = Vec::new();
        let mut from = Some('\0');
        for &(lo, hi) in &self.0 {
            if let Some(f) = from.filter(|&f| f < lo) {
                out.push((f, prev(lo)));
            }
            from = next(hi);
        }
        out.extend(from.map(|f| (f, char::MAX)));
        CharSet(out)
    }

    pub fn contains(&self, c: char) -> bool {
        self.0.iter().any(|&(lo, hi)| lo <= c && c <= hi)
    }

    pub fn ranges(&self) -> &[(char, char)] {
        &self.0
    }
}

/// c の次の文字（サロゲートは飛ばす）。
fn next(c: char) -> Option<char> {
    match c {
        '\u{d7ff}' => Some('\u{e000}'),
        _ => char::from_u32(c as u32 + 1),
    }
}

/// c の前の文字（lo > '\0' のときだけ呼ぶ）。
fn prev(c: char) -> char {
    match c {
        '\u{e000}' => '\u{d7ff}',
        _ => char::from_u32(c as u32 - 1).unwrap(),
    }
}

/// 微分で扱う正規表現。
#[derive(
    Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash,
)]
pub enum Re {
    /// ∅：どの文字列にも一致しない
    Null,
    /// ε：空文字列だけに一致する
    Eps,
    Chars(CharSet),
    /// 連結。左の項は Cat でない（右に寄せてある）
    Cat(Box<Re>, Box<Re>),
    /// 和。項は昇順に並び、重複せず、Or を含まない
    Or(Vec<Re>),
    /// 積。項の並びは Or と同じ
    And(Vec<Re>),
    Star(Box<Re>),
    /// 補集合
    Not(Box<Re>),
}

use Re::*;

/// 連結 rs。∅s = ∅、εs = s、(rs)t = r(st) など。
pub fn cat(r: Re, s: Re) -> Re {
    match (r, s) {
        (Null, _) | (_, Null) => Null,
        (Eps, s) => s,
        (r, Eps) => r,
        (Cat(r1, r2), s) => cat(*r1, cat(*r2, s)),
        (r, s) => Cat(Box::new(r), Box::new(s)),
    }
}

/// 和や積の項を、平らにして整列し、重複を除く。
fn terms(r: Re, s: Re, flat: fn(Re) -> Vec<Re>) -> Vec<Re> {
    let mut xs: Vec<Re> =
        flat(r).into_iter().chain(flat(s)).collect();
    xs.sort();
    xs.dedup();
    xs
}

/// 和 r|s。∅|r = r、r|r = r、¬∅|r = ¬∅、可換、結合的。
pub fn or(r: Re, s: Re) -> Re {
    let flat = |r| match r {
        Or(xs) => xs,
        Null => vec![],
        r => vec![r],
    };
    let xs = terms(r, s, flat);
    if xs.contains(&not(Null)) {
        return not(Null);
    }
    match xs.len() {
        0 => Null,
        1 => xs.into_iter().next().unwrap(),
        _ => Or(xs),
    }
}

/// 積 r&s。∅&r = ∅、r&r = r、¬∅&r = r、可換、結合的。
pub fn and(r: Re, s: Re) -> Re {
    let flat = |r| match r {
        And(xs) => xs,
        Not(r) if *r == Null => vec![],
        r => vec![r],
    };
    let xs = terms(r, s, flat);
    if xs.contains(&Null) {
        return Null;
    }
    match xs.len() {
        0 => not(Null),
        1 => xs.into_iter().next().unwrap(),
        _ => And(xs),
    }
}

/// r*。(r*)* = r*、ε* = ∅* = ε。
pub fn star(r: Re) -> Re {
    match r {
        Star(_) => r,
        Null | Eps => Eps,
        r => Star(Box::new(r)),
    }
}

/// ¬r。¬¬r = r。
pub fn not(r: Re) -> Re {
    match r {
        Not(r) => *r,
        r => Not(Box::new(r)),
    }
}

/// ν(r)：r が空文字列に一致するか。
pub fn nullable(r: &Re) -> bool {
    match r {
        Null | Chars(_) => false,
        Eps | Star(_) => true,
        Cat(r, s) => nullable(r) && nullable(s),
        Or(xs) => xs.iter().any(nullable),
        And(xs) => xs.iter().all(nullable),
        Not(r) => !nullable(r),
    }
}

/// ∂c(r)：r に一致する文字列のうち、c で始まるものから
/// 先頭の c を取り去った文字列の集合を表す式。
pub fn derive(r: &Re, c: char) -> Re {
    match r {
        Null | Eps => Null,
        Chars(set) => {
            if set.contains(c) {
                Eps
            } else {
                Null
            }
        }
        Cat(r1, r2) => {
            let left = cat(derive(r1, c), (**r2).clone());
            if nullable(r1) {
                or(left, derive(r2, c))
            } else {
                left
            }
        }
        Or(xs) => {
            xs.iter().map(|x| derive(x, c)).fold(Null, or)
        }
        And(xs) => xs
            .iter()
            .map(|x| derive(x, c))
            .fold(not(Null), and),
        Star(r1) => cat(derive(r1, c), r.clone()),
        Not(r1) => not(derive(r1, c)),
    }
}

/// 文字列の全体が r に一致するか。
pub fn matches(r: &Re, text: &str) -> bool {
    let step = |r: Re, c| derive(&r, c);
    nullable(&text.chars().fold(r.clone(), step))
}

/// 構文木を Re に直す。表明と正規でない拡張は None。
pub fn from_ast(ast: &Ast) -> Option<Re> {
    fn convert(ast: &Ast) -> Re {
        match ast {
            Ast::Empty => Eps,
            Ast::Class(c) => Chars(CharSet::from_class(c)),
            Ast::Concat(xs) => xs
                .iter()
                .rev()
                .fold(Eps, |s, x| cat(convert(x), s)),
            Ast::Alt(xs) => xs
                .iter()
                .fold(Null, |r, x| or(r, convert(x))),
            Ast::Repeat { sub, .. } => star(convert(sub)),
            _ => unreachable!("desugar で消えている"),
        }
    }
    desugar(ast).map(|core| convert(&core))
}

/// 前後に .* を補って、部分文字列の一致を調べる。
pub fn is_match(ast: &Ast, text: &str) -> Option<bool> {
    let Anchored { start, body, end } = split_anchors(ast);
    let anything = star(Chars(CharSet::any()));
    let mut r = from_ast(&body)?;
    if !start {
        r = cat(anything.clone(), r);
    }
    if !end {
        r = cat(r, anything);
    }
    for c in text.chars() {
        if r == Null || (nullable(&r) && !end) {
            return Some(nullable(&r));
        }
        r = derive(&r, c);
    }
    Some(nullable(&r))
}

/// r に現れる文字の集合の範囲をすべて集める。
fn ranges(r: &Re, out: &mut Vec<(char, char)>) {
    match r {
        Null | Eps => {}
        Chars(set) => out.extend(set.ranges()),
        Cat(r, s) => {
            ranges(r, out);
            ranges(s, out);
        }
        Or(xs) | And(xs) => {
            xs.iter().for_each(|x| ranges(x, out))
        }
        Star(r) | Not(r) => ranges(r, out),
    }
}

/// 微分を状態とする DFA を作る。状態 0 は ∅ である。
pub fn to_dfa(r: &Re) -> Dfa {
    let mut cuts = Vec::new();
    ranges(r, &mut cuts);
    let alphabet = Alphabet::new(cuts);
    let mut states = States::new();
    states.id(Null);
    let start = states.id(r.clone());
    let mut next = Vec::new();
    while next.len() < states.len() {
        let q = states.list[next.len()].clone();
        let row = (0..alphabet.len())
            .map(|a| match alphabet.representative(a) {
                Some(c) => states.id(derive(&q, c)),
                None => 0,
            })
            .collect();
        next.push(row);
    }
    let accepting =
        states.list.iter().map(nullable).collect();
    Dfa { alphabet, next, accepting, start }
}

/// Antimirov の部分微分。積と補集合を含む式には None。
pub fn partial(r: &Re, c: char) -> Option<BTreeSet<Re>> {
    Some(match r {
        Null | Eps => BTreeSet::new(),
        Chars(set) if set.contains(c) => {
            BTreeSet::from([Eps])
        }
        Chars(_) => BTreeSet::new(),
        Cat(r1, r2) => {
            let left = partial(r1, c)?
                .into_iter()
                .map(|p| cat(p, (**r2).clone()));
            if nullable(r1) {
                left.chain(partial(r2, c)?).collect()
            } else {
                left.collect()
            }
        }
        Or(xs) => {
            let parts: Option<Vec<_>> =
                xs.iter().map(|x| partial(x, c)).collect();
            parts?.into_iter().flatten().collect()
        }
        Star(r1) => partial(r1, c)?
            .into_iter()
            .map(|p| cat(p, r.clone()))
            .collect(),
        And(_) | Not(_) => return None,
    })
}

/// 部分微分の集合を進めて照合する（文字列の全体）。
pub fn partial_matches(r: &Re, text: &str) -> Option<bool> {
    let mut set = BTreeSet::from([r.clone()]);
    for c in text.chars() {
        let parts: Option<Vec<_>> =
            set.iter().map(|x| partial(x, c)).collect();
        set = parts?.into_iter().flatten().collect();
    }
    Some(set.iter().any(nullable))
}

/// r から部分微分を繰り返して届く式をすべて集める。
/// これが Antimirov の NFA の状態である。
pub fn partial_states(r: &Re) -> Option<BTreeSet<Re>> {
    let mut cuts = Vec::new();
    ranges(r, &mut cuts);
    let alphabet = Alphabet::new(cuts);
    let reps: Vec<char> = (0..alphabet.len())
        .filter_map(|a| alphabet.representative(a))
        .collect();
    let mut seen = BTreeSet::from([r.clone()]);
    let mut todo = vec![r.clone()];
    while let Some(x) = todo.pop() {
        for &c in &reps {
            for p in partial(&x, c)? {
                if seen.insert(p.clone()) {
                    todo.push(p);
                }
            }
        }
    }
    Some(seen)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::minimize::minimize;
    use crate::parser::parse;

    fn re(pattern: &str) -> Re {
        from_ast(&parse(pattern).unwrap()).unwrap()
    }

    fn ch(c: char) -> Re {
        Chars(CharSet(vec![(c, c)]))
    }

    #[test]
    fn smart_constructors_normalise_similar_expressions() {
        let (a, b) = (ch('a'), ch('b'));
        let ab = or(a.clone(), b.clone());
        assert_eq!(ab, or(b.clone(), a.clone()));
        assert_eq!(or(a.clone(), a.clone()), a);
        assert_eq!(or(Null, a.clone()), a);
        assert_eq!(cat(Eps, a.clone()), a);
        assert_eq!(cat(Null, a.clone()), Null);
        assert_eq!(star(star(a.clone())), star(a.clone()));
        assert_eq!(not(not(a.clone())), a);
        assert_eq!(and(not(Null), a.clone()), a);
        assert_eq!(or(ab.clone(), a.clone()), ab);
    }

    #[test]
    fn derivatives_of_the_running_example() {
        // ∂a((a|b)*abb) = (a|b)*abb | bb
        let r = re("(a|b)*abb");
        let bb = cat(ch('b'), ch('b'));
        assert_eq!(derive(&r, 'a'), or(r.clone(), bb));
        assert_eq!(derive(&r, 'b'), r);
        assert_eq!(derive(&r, 'c'), Null);
    }

    #[test]
    fn matching_by_derivatives() {
        let r = re("(a|b)*abb");
        assert!(matches(&r, "abb"));
        assert!(matches(&r, "aababb"));
        assert!(!matches(&r, "abba"));
        assert!(matches(&re("a{2,3}"), "aaa"));
        assert!(!matches(&re("a{2,3}"), "aaaa"));
        assert!(matches(&re("[^a]x"), "bx"));
        assert!(!matches(&re("[^a]x"), "ax"));
    }

    #[test]
    fn derivatives_along_aabb() {
        let r = re("(a|b)*abb");
        let b = ch('b');
        let bb = cat(ch('b'), ch('b'));
        let trace: Vec<Re> = "aabb"
            .chars()
            .scan(r.clone(), |x, c| {
                *x = derive(x, c);
                Some(x.clone())
            })
            .collect();
        let want = [bb.clone(), bb, b, Eps]
            .map(|s| or(r.clone(), s))
            .to_vec();
        assert_eq!(trace, want);
        assert!(nullable(&trace[3]));
    }

    #[test]
    fn the_derivative_dfa_is_small_and_correct() {
        let dfa = to_dfa(&re("(a|b)*abb"));
        // ∅、r、r|bb、r|b、r|ε の 5 状態
        assert_eq!(dfa.len(), 5);
        assert!(dfa.accepts("babb") && !dfa.accepts("bab"));
        assert_eq!(minimize(&dfa).len(), 5);
    }

    #[test]
    fn similarity_is_weaker_than_equivalence() {
        // (微分の DFA, 最小 DFA) の状態の数
        let sizes = |p: &str| {
            let dfa = to_dfa(&re(p));
            (dfa.len(), minimize(&dfa).len())
        };
        assert_eq!(sizes("a*b*a*"), (5, 4));
        assert_eq!(sizes("(aa|a)*"), (4, 2));
        assert_eq!(sizes("(a|b)*a(a|b){3}"), (17, 17));
    }

    #[test]
    fn derivative_dfa_and_subset_construction_agree() {
        use crate::dfa::determinize;
        use crate::glushkov::Glushkov;
        let patterns =
            ["(a|b)*a(a|b){3}", "(ab|a)*", "a*b*a*", "a*b"];
        for p in patterns {
            let ast = parse(p).unwrap();
            let g = Glushkov::new(&ast).unwrap();
            let by_subsets =
                minimize(&determinize(&g, false));
            let by_derivatives = minimize(&to_dfa(&re(p)));
            let x = by_subsets.len();
            let y = by_derivatives.len();
            assert_eq!(x, y, "{p}");
        }
    }

    #[test]
    fn complement_and_intersection() {
        let any = star(Chars(CharSet::any()));
        // p をどこかに含む文字列
        let has = |p: &str| {
            cat(any.clone(), cat(re(p), any.clone()))
        };
        // 数字と英字をともに含む文字列
        let both = and(has("[0-9]"), has("[a-z]"));
        assert!(matches(&both, "abc1"));
        assert!(!matches(&both, "abc"));
        assert!(!matches(&both, "123"));
        // ab を含まない文字列
        let no_ab = not(has("ab"));
        assert!(matches(&no_ab, "bbaa"));
        assert!(!matches(&no_ab, "aab"));
        // 状態は「どちらもまだ」「数字だけ」「英字だけ」
        // 「両方」と ∅ の 5 個
        assert_eq!(to_dfa(&both).len(), 5);
    }

    #[test]
    fn unanchored_search() {
        let m = |p: &str, t: &str| {
            is_match(&parse(p).unwrap(), t)
        };
        assert_eq!(m("(a|b)*abb", "xxabbx"), Some(true));
        assert_eq!(m("^abb", "xabb"), Some(false));
        assert_eq!(m("abb$", "abbabb"), Some(true));
        assert_eq!(m("abb$", "abba"), Some(false));
        assert_eq!(m("", ""), Some(true));
        assert_eq!(m("a\\bb", "ab"), None);
    }

    #[test]
    fn antimirov_partial_derivatives() {
        // ∂a((a|b)*abb) = {(a|b)*abb, bb}
        let r = re("(a|b)*abb");
        let bb = cat(ch('b'), ch('b'));
        let want = BTreeSet::from([r.clone(), bb]);
        assert_eq!(partial(&r, 'a'), Some(want));
        assert_eq!(partial_matches(&r, "aabb"), Some(true));
        assert_eq!(
            partial_matches(&r, "aabba"),
            Some(false)
        );
        assert_eq!(partial(&not(r), 'a'), None);
    }

    #[test]
    fn antimirov_states_stay_linear() {
        // 文字の出現が 2n+3 個なら、状態は高々 2n+4 個
        for n in 1..=8 {
            let r = re(&format!("(a|b)*a(a|b){{{n}}}"));
            let states = partial_states(&r).unwrap().len();
            assert!(states <= 2 * n + 4, "{n}: {states}");
            assert_eq!(states, n + 2);
        }
    }
}
