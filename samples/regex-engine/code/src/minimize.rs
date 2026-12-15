//! 第6章：Hopcroft の最小化
//!
//! 状態を「受理か否か」で二つの群に分け、
//! 区別できる状態を含む群を割り続ける。割れなくなったとき、
//! 一つの群が最小 DFA の一つの状態になる。

use std::collections::BTreeSet;

use crate::ast::Ast;
use crate::dfa::{determinize, Dfa, DEAD};
use crate::glushkov::{split_anchors, Anchored, Glushkov};

/// 状態の群への分割。
struct Partition {
    blocks: Vec<Vec<usize>>,
    /// block_of[q] は状態 q の属する群
    block_of: Vec<usize>,
}

impl Partition {
    /// 受理状態の群と、それ以外の状態の群から始める。
    fn initial(dfa: &Dfa) -> Partition {
        let (acc, rej): (Vec<usize>, Vec<usize>) =
            (0..dfa.len()).partition(|&q| dfa.accepting[q]);
        let blocks: Vec<Vec<usize>> = [acc, rej]
            .into_iter()
            .filter(|b| !b.is_empty())
            .collect();
        let mut block_of = vec![0; dfa.len()];
        for (b, qs) in blocks.iter().enumerate() {
            for &q in qs {
                block_of[q] = b;
            }
        }
        Partition { blocks, block_of }
    }

    fn size(&self, b: usize) -> usize {
        self.blocks[b].len()
    }

    /// 群 b を、x に入る状態と入らない状態に割る。
    /// 割れたら、新しく作った群の番号を返す。
    fn split(
        &mut self,
        b: usize,
        x: &BTreeSet<usize>,
    ) -> Option<usize> {
        let (inside, outside): (Vec<usize>, Vec<usize>) =
            self.blocks[b]
                .iter()
                .partition(|q| x.contains(q));
        if inside.is_empty() || outside.is_empty() {
            return None;
        }
        let new = self.blocks.len();
        for &q in &outside {
            self.block_of[q] = new;
        }
        self.blocks[b] = inside;
        self.blocks.push(outside);
        Some(new)
    }
}

/// 逆向きの遷移。prev[a][r] は、区間 a の文字で
/// r に移る状態。
fn predecessors(dfa: &Dfa) -> Vec<Vec<Vec<usize>>> {
    let k = dfa.alphabet.len();
    let mut prev = vec![vec![Vec::new(); dfa.len()]; k];
    for (q, row) in dfa.next.iter().enumerate() {
        for (a, &r) in row.iter().enumerate() {
            prev[a][r].push(q);
        }
    }
    prev
}

/// Hopcroft のアルゴリズム。
pub fn minimize(dfa: &Dfa) -> Dfa {
    let prev = predecessors(dfa);
    let mut part = Partition::initial(dfa);
    let mut work: Vec<usize> =
        (0..part.blocks.len()).collect();
    while let Some(s) = work.pop() {
        let splitter = part.blocks[s].clone();
        for into in &prev {
            // x：ある区間の文字で splitter の中へ移る状態
            let x: BTreeSet<usize> = splitter
                .iter()
                .flat_map(|&r| into[r].clone())
                .collect();
            refine(&mut part, &x, &mut work);
        }
    }
    quotient(dfa, &part)
}

/// x で割れる群をすべて割り、割った片方を待ち行列に積む。
fn refine(
    part: &mut Partition,
    x: &BTreeSet<usize>,
    work: &mut Vec<usize>,
) {
    let touched: BTreeSet<usize> =
        x.iter().map(|&q| part.block_of[q]).collect();
    for b in touched {
        let Some(new) = part.split(b, x) else { continue };
        let small = part.size(new) <= part.size(b);
        let keep_both = work.contains(&b);
        work.push(if keep_both || small { new } else { b });
    }
}

/// 一つの群を一つの状態にした DFA を作る。
/// 死んだ状態を含む群を 0 番に、初期状態の群を 1 番に置く。
fn quotient(dfa: &Dfa, part: &Partition) -> Dfa {
    let dead = part.block_of[DEAD];
    let start = part.block_of[dfa.start];
    let rest = (0..part.blocks.len())
        .filter(|&b| b != dead && b != start);
    let mut order = vec![dead];
    if start != dead {
        order.push(start);
    }
    order.extend(rest);
    let mut id = vec![0; order.len()];
    for (i, &b) in order.iter().enumerate() {
        id[b] = i;
    }
    let of = |q: usize| id[part.block_of[q]];
    let rep = |b: usize| part.blocks[b][0];
    let row = |b: usize| -> Vec<usize> {
        dfa.next[rep(b)].iter().map(|&r| of(r)).collect()
    };
    Dfa {
        alphabet: dfa.alphabet.clone(),
        next: order.iter().map(|&b| row(b)).collect(),
        accepting: order
            .iter()
            .map(|&b| dfa.accepting[rep(b)])
            .collect(),
        start: of(dfa.start),
    }
}

/// 最小 DFA で照合する。
pub fn is_match(ast: &Ast, text: &str) -> Option<bool> {
    let Anchored { start, body, end } = split_anchors(ast);
    let g = Glushkov::new(&body)?;
    let dfa = minimize(&determinize(&g, !start));
    Some(dfa.search(text, end))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::parser::parse;

    fn dfa(pattern: &str) -> Dfa {
        let ast = parse(pattern).unwrap();
        determinize(&Glushkov::new(&ast).unwrap(), false)
    }

    /// 長さ len 以下の文字列をすべて作る。
    fn strings(alphabet: &str, len: usize) -> Vec<String> {
        let mut all = vec![String::new()];
        let mut layer = all.clone();
        for _ in 0..len {
            layer = layer
                .iter()
                .flat_map(|s| {
                    alphabet
                        .chars()
                        .map(move |c| format!("{s}{c}"))
                })
                .collect();
            all.extend(layer.clone());
        }
        all
    }

    #[test]
    fn minimal_dfa_of_the_running_example() {
        // 4 個の生きた状態と死んだ状態
        let min = minimize(&dfa("(a|b)*abb"));
        assert_eq!(min.len(), 5);
        assert_ne!(min.start, DEAD);
        assert!(!min.accepting[DEAD]);
    }

    #[test]
    fn minimization_keeps_the_language() {
        let patterns =
            ["(a|b)*abb", "a*b*", "(ab|a)*", "a{2,4}|b"];
        let words = strings("abc", 6);
        for p in patterns {
            let d = dfa(p);
            let m = minimize(&d);
            assert!(m.len() <= d.len());
            for s in &words {
                assert_eq!(
                    d.accepts(s),
                    m.accepts(s),
                    "{p}{s}"
                );
            }
        }
    }

    #[test]
    fn equivalent_patterns_have_equal_minimal_dfas() {
        let sizes = |p: &str| minimize(&dfa(p)).len();
        assert_eq!(sizes("(a|b)*"), sizes("(a*b*)*"));
        assert_eq!(sizes("a(ba)*"), sizes("(ab)*a"));
        // (a|b)*a(a|b){n} は最小化しても 2^(n+1) 個残る
        assert_eq!(sizes("(a|b)*a(a|b){3}"), (1 << 4) + 1);
    }

    #[test]
    fn is_match_with_the_minimal_dfa() {
        let m = |p: &str, t: &str| {
            is_match(&parse(p).unwrap(), t)
        };
        assert_eq!(m("(a|b)*abb", "xxabbx"), Some(true));
        assert_eq!(m("^(a|b)*abb$", "xxabbx"), Some(false));
        assert_eq!(m("a(?=b)", "ab"), None);
    }
}
