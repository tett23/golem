//! 第6章：部分集合構成と遅延 DFA
//!
//! 位置オートマトンの状態の集合を、DFA の一つの状態にする。
//! 前もってすべての状態を作る `determinize` と、
//! 照合しながら必要な状態だけを作る `LazyDfa` を持つ。

use std::collections::{BTreeMap, BTreeSet};

use crate::ast::Ast;
use crate::glushkov::{
    split_anchors, Anchored, Glushkov, Positions,
};

/// 文字の全体を、どの文字クラスも区別しない区間に
/// 分けたもの。
/// 区間 i は starts[i] から starts[i + 1]
/// の手前までの文字。
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Alphabet {
    starts: Vec<u32>,
}

impl Alphabet {
    /// 範囲の端で文字の全体を切り分ける。
    pub fn new(
        ranges: impl IntoIterator<Item = (char, char)>,
    ) -> Alphabet {
        let cuts: BTreeSet<u32> = ranges
            .into_iter()
            .flat_map(|(lo, hi)| [lo as u32, hi as u32 + 1])
            .chain([0])
            .filter(|&s| s <= char::MAX as u32)
            .collect();
        Alphabet { starts: cuts.into_iter().collect() }
    }

    /// 区間の数。
    pub fn len(&self) -> usize {
        self.starts.len()
    }

    /// 文字 c の属する区間の番号。
    pub fn index(&self, c: char) -> usize {
        self.starts.partition_point(|&s| s <= c as u32) - 1
    }

    /// 区間 i の文字を一つ。サロゲートだけの区間なら None。
    pub fn representative(&self, i: usize) -> Option<char> {
        let end = self.starts.get(i + 1).copied();
        let end = end.unwrap_or(char::MAX as u32 + 1);
        (self.starts[i]..end).find_map(char::from_u32)
    }
}

/// 状態に番号を振る表。同じ鍵には同じ番号を返す。
#[derive(Clone, Debug)]
pub struct States<K: Ord + Clone> {
    pub list: Vec<K>,
    ids: BTreeMap<K, usize>,
}

impl<K: Ord + Clone> States<K> {
    pub fn new() -> States<K> {
        States { list: Vec::new(), ids: BTreeMap::new() }
    }

    /// key の番号。初めて見る鍵なら新しい番号を振る。
    pub fn id(&mut self, key: K) -> usize {
        if let Some(&id) = self.ids.get(&key) {
            return id;
        }
        self.list.push(key.clone());
        self.ids.insert(key, self.list.len() - 1);
        self.list.len() - 1
    }

    pub fn len(&self) -> usize {
        self.list.len()
    }
}

impl<K: Ord + Clone> Default for States<K> {
    fn default() -> Self {
        States::new()
    }
}

/// どの状態からも受理に届かない死んだ状態の番号。
pub const DEAD: usize = 0;

/// 完全な DFA。状態 0 はいつも死んだ状態である。
#[derive(Clone, Debug)]
pub struct Dfa {
    pub alphabet: Alphabet,
    /// next[q][a] は状態 q から区間 a の文字で移る先
    pub next: Vec<Vec<usize>>,
    pub accepting: Vec<bool>,
    pub start: usize,
}

impl Dfa {
    /// 状態の数（死んだ状態を含む）。
    pub fn len(&self) -> usize {
        self.next.len()
    }

    pub fn step(&self, q: usize, c: char) -> usize {
        self.next[q][self.alphabet.index(c)]
    }

    /// 文字列の全体を受理するか。
    pub fn accepts(&self, text: &str) -> bool {
        let step = |q, c| self.step(q, c);
        self.accepting[text.chars().fold(self.start, step)]
    }

    /// 一文字ずつ進め、受理状態に入ったところで一致とする。
    /// end が真なら、文字列の末尾でだけ一致を認める。
    pub fn search(&self, text: &str, end: bool) -> bool {
        let mut q = self.start;
        for c in text.chars() {
            if q == DEAD || (self.accepting[q] && !end) {
                return self.accepting[q];
            }
            q = self.step(q, c);
        }
        self.accepting[q]
    }
}

/// 位置オートマトンの文字クラスから区間を作る。
pub fn alphabet_of(g: &Glushkov) -> Alphabet {
    let ranges =
        g.classes.iter().flat_map(|c| c.ranges.clone());
    Alphabet::new(ranges)
}

/// 状態の集合 set から区間 a で移る先。unanchored なら、
/// 初期状態 0 を足して、どこからでも一致を始められる
/// ようにする。
fn successor(
    g: &Glushkov,
    alphabet: &Alphabet,
    set: &Positions,
    a: usize,
    unanchored: bool,
) -> Positions {
    let Some(c) = alphabet.representative(a) else {
        return Positions::new();
    };
    let mut next = g.step_set(set, c);
    if unanchored && !set.is_empty() {
        next.insert(0);
    }
    next
}

/// 部分集合構成。到達できる状態の集合を順に番号づけする。
pub fn determinize(g: &Glushkov, unanchored: bool) -> Dfa {
    let alphabet = alphabet_of(g);
    let mut sets = States::new();
    sets.id(Positions::new()); // 0 番は死んだ状態
    let start = sets.id(Positions::from([0]));
    let mut next = Vec::new();
    while next.len() < sets.len() {
        let set = sets.list[next.len()].clone();
        let row = (0..alphabet.len())
            .map(|a| {
                let u = unanchored;
                sets.id(successor(g, &alphabet, &set, a, u))
            })
            .collect();
        next.push(row);
    }
    let accepting = sets
        .list
        .iter()
        .map(|s| g.accepts_any(s))
        .collect();
    Dfa { alphabet, next, accepting, start }
}

/// 遅延 DFA。遷移を初めて使うときに作り、表に覚えておく。
/// 状態の数が capacity に達したら、表を捨てて作り直す。
pub struct LazyDfa<'g> {
    g: &'g Glushkov,
    alphabet: Alphabet,
    unanchored: bool,
    capacity: usize,
    sets: States<Positions>,
    next: Vec<Vec<Option<usize>>>,
    /// 表を捨てた回数
    pub flushes: usize,
}

impl<'g> LazyDfa<'g> {
    pub fn new(
        g: &'g Glushkov,
        unanchored: bool,
        capacity: usize,
    ) -> LazyDfa<'g> {
        // 死んだ状態、初期状態、もう一つ
        assert!(capacity >= 3);
        let mut dfa = LazyDfa {
            g,
            alphabet: alphabet_of(g),
            unanchored,
            capacity,
            sets: States::new(),
            next: Vec::new(),
            flushes: 0,
        };
        dfa.reset();
        dfa
    }

    /// 表を空にし、死んだ状態（0）と初期状態（1）だけを
    /// 置く。
    fn reset(&mut self) {
        self.sets = States::new();
        self.next = Vec::new();
        self.add(Positions::new());
        self.add(Positions::from([0]));
    }

    fn add(&mut self, set: Positions) -> usize {
        let id = self.sets.id(set);
        if id == self.next.len() {
            self.next.push(vec![None; self.alphabet.len()]);
        }
        id
    }

    pub fn start(&self) -> usize {
        1
    }

    /// 作ってある状態の数。
    pub fn len(&self) -> usize {
        self.sets.len()
    }

    pub fn is_accepting(&self, q: usize) -> bool {
        self.g.accepts_any(&self.sets.list[q])
    }

    /// 状態 q から文字 c で移る先。表になければ作る。
    pub fn step(&mut self, q: usize, c: char) -> usize {
        let a = self.alphabet.index(c);
        if let Some(to) = self.next[q][a] {
            return to;
        }
        let (set, u) =
            (&self.sets.list[q], self.unanchored);
        let to =
            successor(self.g, &self.alphabet, set, a, u);
        if self.sets.len() >= self.capacity {
            self.flushes += 1;
            self.reset();
            return self.add(to);
        }
        let id = self.add(to);
        self.next[q][a] = Some(id);
        id
    }

    /// Dfa::search と同じ手順で照合する。
    pub fn search(
        &mut self,
        text: &str,
        end: bool,
    ) -> bool {
        let mut q = self.start();
        for c in text.chars() {
            if q == DEAD || (self.is_accepting(q) && !end) {
                return self.is_accepting(q);
            }
            q = self.step(q, c);
        }
        self.is_accepting(q)
    }
}

/// 状態の上限の既定値。
pub const CACHE_CAPACITY: usize = 1000;

/// 部分集合構成で DFA を作りきってから照合する。
pub fn is_match(ast: &Ast, text: &str) -> Option<bool> {
    let Anchored { start, body, end } = split_anchors(ast);
    let g = Glushkov::new(&body)?;
    Some(determinize(&g, !start).search(text, end))
}

/// 遅延 DFA で照合する。
pub fn is_match_lazy(
    ast: &Ast,
    text: &str,
) -> Option<bool> {
    let Anchored { start, body, end } = split_anchors(ast);
    let g = Glushkov::new(&body)?;
    let mut dfa = LazyDfa::new(&g, !start, CACHE_CAPACITY);
    Some(dfa.search(text, end))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::parser::parse;

    fn glushkov(pattern: &str) -> Glushkov {
        Glushkov::new(&parse(pattern).unwrap()).unwrap()
    }

    #[test]
    fn alphabet_cuts_at_the_ends_of_ranges() {
        let alphabet =
            Alphabet::new([('a', 'a'), ('b', 'b')]);
        // [\0, a)、a、b、[c, 最大] の四つ
        assert_eq!(alphabet.len(), 4);
        assert_eq!(alphabet.index('a'), 1);
        assert_eq!(alphabet.index('b'), 2);
        assert_eq!(
            alphabet.index('z'),
            alphabet.index('c')
        );
        assert_eq!(alphabet.index('\0'), 0);
        assert_eq!(alphabet.representative(3), Some('c'));
    }

    #[test]
    fn subset_construction_of_the_running_example() {
        // ∅、{0}、{1,3}、{2}、{2,4}、{2,5} の 6 状態
        let dfa =
            determinize(&glushkov("(a|b)*abb"), false);
        assert_eq!(dfa.len(), 6);
        assert!(dfa.accepts("abb"));
        assert!(dfa.accepts("babaabb"));
        assert!(!dfa.accepts("abba"));
        assert!(!dfa.accepts("abc"));
    }

    #[test]
    fn state_explosion() {
        // (a|b)*a(a|b){n} の生きた状態は 2^(n+1) 個
        let sizes: Vec<usize> = (1..=10)
            .map(|n| format!("(a|b)*a(a|b){{{n}}}"))
            .map(|p| {
                determinize(&glushkov(&p), false).len()
            })
            .collect();
        let expected: Vec<usize> =
            (1..=10).map(|n| (1 << (n + 1)) + 2).collect();
        assert_eq!(sizes, expected);
    }

    #[test]
    fn lazy_dfa_builds_only_the_states_it_visits() {
        let g = glushkov("(a|b)*a(a|b){20}");
        let mut lazy = LazyDfa::new(&g, true, 1 << 20);
        let text = "bbbbabbbbbbbbbbbbbbbbbbbb";
        assert!(lazy.search(text, false));
        assert!(lazy.len() < 30);
    }

    #[test]
    fn lazy_dfa_flushes_its_cache() {
        let g = glushkov("(a|b)*a(a|b){8}");
        let text: String = (0..2000)
            .map(|i: u32| {
                b"abb"[i.count_ones() as usize % 3]
            })
            .map(char::from)
            .collect();
        let mut small = LazyDfa::new(&g, false, 16);
        let mut large = LazyDfa::new(&g, false, 1 << 20);
        let want = large.search(&text, true);
        assert_eq!(small.search(&text, true), want);
        assert!(small.flushes > 0);
        assert_eq!(large.flushes, 0);
        let dfa = determinize(&g, false);
        assert_eq!(dfa.search(&text, true), want);
    }

    #[test]
    fn unanchored_search() {
        let m = |p: &str, t: &str| {
            let ast = parse(p).unwrap();
            (is_match(&ast, t), is_match_lazy(&ast, t))
        };
        for (p, t, want) in [
            ("(a|b)*abb", "xxabbx", true),
            ("abb", "ababab", false),
            ("^ab", "cab", false),
            ("ab$", "abab", true),
            ("ab$", "aba", false),
            ("x*", "", true),
            ("[0-9]+-[0-9]+", "tel: 03-1234", true),
            ("é+", "caf\u{e9}", true),
        ] {
            let want = (Some(want), Some(want));
            assert_eq!(m(p, t), want, "{p} {t}");
        }
        assert_eq!(m("\\bab", "ab"), (None, None));
        assert_eq!(m("(a)\\1", "aa"), (None, None));
    }
}
