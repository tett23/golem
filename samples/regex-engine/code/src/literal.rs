//! 第11章：リテラルの前置きの抽出と検索
//!
//! どの一致も決まった文字列で始まるなら、まずその文字列を
//! 速い検索で探し、見つかった位置から DFA を走らせる。

use std::collections::{BTreeMap, VecDeque};

use crate::ast::Ast;
use crate::dfa::{LazyDfa, CACHE_CAPACITY};
use crate::glushkov::{split_anchors, Anchored, Glushkov};

/// 式に一致する文字列がかならず始まる文字列と、
/// 式がその文字列だけに一致するか（complete）を返す。
pub fn literal(ast: &Ast) -> (String, bool) {
    let none = || (String::new(), false);
    match ast {
        // 幅のない表明は、一致の文字列を変えない
        Ast::Empty | Ast::Assert(_) | Ast::Look { .. } => {
            (String::new(), true)
        }
        Ast::Literal(c) => (c.to_string(), true),
        Ast::Class(class) => match class.ranges[..] {
            [(lo, hi)] if lo == hi && !class.negated => {
                (lo.to_string(), true)
            }
            _ => none(),
        },
        Ast::Group { sub, .. } => literal(sub),
        Ast::Atomic(sub) => literal(sub),
        Ast::Concat(xs) => {
            let mut out = String::new();
            for x in xs {
                let (s, complete) = literal(x);
                out.push_str(&s);
                if !complete {
                    return (out, false);
                }
            }
            (out, true)
        }
        Ast::Alt(xs) => {
            let parts: Vec<(String, bool)> =
                xs.iter().map(literal).collect();
            let common =
                common_prefix(parts.iter().map(|p| &p.0));
            let complete = parts
                .iter()
                .all(|(s, c)| *c && *s == common);
            (common, complete)
        }
        Ast::Repeat { sub, min, max, .. } => {
            let (s, complete) = literal(sub);
            match (*min, *max) {
                (0, _) => none(),
                (m, Some(n)) if complete && m == n => {
                    (s.repeat(m as usize), true)
                }
                _ => (s, false),
            }
        }
        Ast::Backref(_) => none(),
    }
}

/// 文字列の並びの最長の共通の前置き。
fn common_prefix<'a>(
    mut xs: impl Iterator<Item = &'a String>,
) -> String {
    let Some(first) = xs.next() else {
        return String::new();
    };
    xs.fold(first.clone(), |acc, x| {
        acc.chars()
            .zip(x.chars())
            .take_while(|(a, b)| a == b)
            .map(|(a, _)| a)
            .collect()
    })
}

/// どの一致もこのどれかで始まる、という文字列の集まり。
/// 空文字列を含むなら、ふるいには使えない。
pub fn prefixes(ast: &Ast) -> Vec<String> {
    match ast {
        Ast::Group { sub, .. } => prefixes(sub),
        // 前置きが空の連結は、先頭の部分式の前置きで代える
        Ast::Concat(xs) if !xs.is_empty() => {
            match literal(ast).0 {
                s if s.is_empty() => prefixes(&xs[0]),
                s => vec![s],
            }
        }
        Ast::Alt(xs) => {
            let mut all: Vec<String> =
                xs.iter().flat_map(prefixes).collect();
            all.sort();
            all.dedup();
            if all.iter().any(String::is_empty) {
                vec![String::new()]
            } else {
                all
            }
        }
        _ => vec![literal(ast).0],
    }
}

/// Boyer–Moore の簡略版の検索。needle の最初の出現の
/// バイト位置を返す。窓の末尾のバイトだけでずらす。
pub fn find(haystack: &str, needle: &str) -> Option<usize> {
    let (h, n) = (haystack.as_bytes(), needle.as_bytes());
    if n.is_empty() {
        return Some(0);
    }
    let last = n.len() - 1;
    // 窓の末尾のバイトが b のとき、窓をずらせる量
    let mut shift = [n.len(); 256];
    for (i, &b) in n[..last].iter().enumerate() {
        shift[b as usize] = last - i;
    }
    let mut i = 0;
    while i + n.len() <= h.len() {
        if h[i..i + n.len()] == *n {
            return Some(i);
        }
        i += shift[h[i + last] as usize];
    }
    None
}

/// Aho–Corasick のオートマトン（バイト単位）。
pub struct AhoCorasick {
    /// goto[s] は状態 s からバイトで進む先（トライの辺）
    goto: Vec<BTreeMap<u8, usize>>,
    /// fail[s] は、s の表す文字列の最長の真の接尾辞の状態
    fail: Vec<usize>,
    /// out[s] は、状態 s で終わる語の長さ（あれば）
    out: Vec<Option<usize>>,
    /// 語の長さの最大
    pub longest: usize,
}

impl AhoCorasick {
    pub fn new(words: &[String]) -> AhoCorasick {
        let mut ac = AhoCorasick {
            goto: vec![BTreeMap::new()],
            fail: vec![0],
            out: vec![None],
            longest: words
                .iter()
                .map(|w| w.len())
                .max()
                .unwrap(),
        };
        for w in words {
            let end =
                w.bytes().fold(0, |s, b| ac.child(s, b));
            ac.out[end] = Some(w.len());
        }
        ac.link_failures();
        ac
    }

    /// トライで s から b で進む先。なければ作る。
    fn child(&mut self, s: usize, b: u8) -> usize {
        if let Some(&t) = self.goto[s].get(&b) {
            return t;
        }
        self.goto.push(BTreeMap::new());
        self.fail.push(0);
        self.out.push(None);
        let t = self.goto.len() - 1;
        self.goto[s].insert(b, t);
        t
    }

    /// 根から幅優先で失敗の辺を張る。
    fn link_failures(&mut self) {
        let mut queue: VecDeque<usize> =
            self.goto[0].values().copied().collect();
        while let Some(s) = queue.pop_front() {
            let edges: Vec<(u8, usize)> = self.goto[s]
                .iter()
                .map(|(&b, &t)| (b, t))
                .collect();
            for (b, t) in edges {
                let f = self.next(self.fail[s], b);
                self.fail[t] = f;
                self.out[t] = self.out[t].or(self.out[f]);
                queue.push_back(t);
            }
        }
    }

    /// 状態 s からバイト b で進む先。失敗の辺をたどる。
    fn next(&self, mut s: usize, b: u8) -> usize {
        loop {
            if let Some(&t) = self.goto[s].get(&b) {
                return t;
            }
            if s == 0 {
                return 0;
            }
            s = self.fail[s];
        }
    }

    /// 最初に終わる出現の (始まり, 終わり) のバイト位置。
    pub fn find(
        &self,
        text: &str,
    ) -> Option<(usize, usize)> {
        let mut s = 0;
        for (i, b) in text.bytes().enumerate() {
            s = self.next(s, b);
            if let Some(len) = self.out[s] {
                return Some((i + 1 - len, i + 1));
            }
        }
        None
    }
}

/// 一致が始まりうる最初の位置（バイト）。なければ None。
fn candidate(
    words: &[String],
    text: &str,
) -> Option<usize> {
    if let [word] = words {
        return find(text, word);
    }
    let ac = AhoCorasick::new(words);
    let (_, end) = ac.find(text)?;
    // 最初に終わる出現より前に始まる一致も、
    // end - longest より前には始まらない
    let mut i = end.saturating_sub(ac.longest);
    while !text.is_char_boundary(i) {
        i -= 1;
    }
    Some(i)
}

/// 前置きで候補の位置まで飛んでから遅延 DFA を走らせる。
pub fn is_match(ast: &Ast, text: &str) -> Option<bool> {
    let Anchored { start, body, end } = split_anchors(ast);
    let g = Glushkov::new(&body)?;
    let words = prefixes(&body);
    let from =
        if start || words.iter().any(String::is_empty) {
            Some(0)
        } else {
            candidate(&words, text)
        };
    let Some(i) = from else {
        return Some(false);
    };
    let mut dfa = LazyDfa::new(&g, !start, CACHE_CAPACITY);
    Some(dfa.search(&text[i..], end))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::parser::parse;

    fn lit(p: &str) -> (String, bool) {
        literal(&parse(p).unwrap())
    }

    fn pre(p: &str) -> Vec<String> {
        prefixes(&parse(p).unwrap())
    }

    #[test]
    fn literal_prefixes() {
        assert_eq!(lit("abc"), ("abc".into(), true));
        assert_eq!(lit("abc(d|e)f"), ("abc".into(), false));
        assert_eq!(lit("ab*c"), ("a".into(), false));
        assert_eq!(lit("(ab){2}c"), ("ababc".into(), true));
        assert_eq!(lit("(abc|abd)x"), ("ab".into(), false));
        assert_eq!(lit("\\bfoo"), ("foo".into(), true));
        assert_eq!(lit("x*abc"), ("".into(), false));
        assert_eq!(pre("foo|bar[0-9]"), vec!["bar", "foo"]);
        assert_eq!(pre("foo|x*"), vec![""]);
        let both = vec!["bar", "foo"];
        assert_eq!(pre("(foo|bar)[0-9]"), both);
    }

    #[test]
    fn horspool_search() {
        let text = "here is a simple example";
        assert_eq!(find(text, "example"), Some(17));
        assert_eq!(find("abababc", "abc"), Some(4));
        assert_eq!(find("aaaa", "b"), None);
        assert_eq!(find("ab", "abc"), None);
        assert_eq!(find("正規表現の表", "表"), Some(6));
        // UTF-8 では、文字の途中から始まる偽の一致は
        // 起きない
        assert_eq!(find("\u{3042}", "\u{81}"), None);
    }

    fn strings(xs: &[&str]) -> Vec<String> {
        xs.iter().map(|x| x.to_string()).collect()
    }

    #[test]
    fn aho_corasick_search() {
        let words = strings(&["he", "she", "his", "hers"]);
        let ac = AhoCorasick::new(&words);
        assert_eq!(ac.find("ushers"), Some((1, 4)));
        assert_eq!(ac.find("ahis"), Some((1, 4)));
        assert_eq!(ac.find("xyz"), None);
        // 先に始まる長い語より、先に終わる短い語が見つかる
        let words = strings(&["abcd", "bc"]);
        let ac = AhoCorasick::new(&words);
        assert_eq!(ac.find("abcd"), Some((1, 3)));
        assert_eq!(candidate(&words, "xabcd"), Some(0));
    }

    #[test]
    fn prefiltered_search() {
        let m = |p: &str, t: &str| {
            is_match(&parse(p).unwrap(), t)
        };
        let p = "hello [a-z]+";
        assert_eq!(m(p, "say hello world"), Some(true));
        assert_eq!(m(p, "say hello 42"), Some(false));
        assert_eq!(m("abcd|bc", "xabcd"), Some(true));
        assert_eq!(m("abcd|bcx", "xabcd"), Some(true));
        assert_eq!(m("abcd|bcx", "xabce"), Some(false));
        assert_eq!(m("^ab", "xab"), Some(false));
        assert_eq!(m("ab$", "abxab"), Some(true));
        assert_eq!(m("表+現", "正規表現"), Some(true));
        assert_eq!(m("\\bab", "ab"), None);
    }

    /// 擬似乱数（xorshift）。テストを毎回同じにするため。
    struct Rng(u64);

    impl Rng {
        fn below(&mut self, n: u64) -> u64 {
            self.0 ^= self.0 << 13;
            self.0 ^= self.0 >> 7;
            self.0 ^= self.0 << 17;
            self.0 % n
        }
    }

    /// a と b からなる、深さ depth までの式を作る。
    fn random_regex(rng: &mut Rng, depth: u32) -> String {
        let leaf = |rng: &mut Rng| {
            ["a", "b", "ab", "[ab]", "."]
                [rng.below(5) as usize]
                .to_string()
        };
        if depth == 0 {
            return leaf(rng);
        }
        let sub =
            |rng: &mut Rng| random_regex(rng, depth - 1);
        match rng.below(6) {
            0 => leaf(rng),
            1 => format!("{}{}", sub(rng), sub(rng)),
            2 => format!("({}|{})", sub(rng), sub(rng)),
            3 => format!("({})*", sub(rng)),
            4 => format!("({})?", sub(rng)),
            _ => format!("({}){{1,2}}", sub(rng)),
        }
    }

    #[test]
    fn engines_agree_on_random_patterns() {
        use crate::{backtrack, derivative, dfa};
        use crate::{glushkov, minimize, pikevm};
        let mut rng = Rng(0x2545_f491_4f6c_dd1d);
        for _ in 0..300 {
            let body = random_regex(&mut rng, 3);
            let pattern = match rng.below(4) {
                0 => format!("^{body}"),
                1 => format!("{body}$"),
                _ => body,
            };
            let ast = parse(&pattern).unwrap();
            for _ in 0..10 {
                let len = rng.below(8);
                let text: String = (0..len)
                    .map(|_| b"abc"[rng.below(3) as usize])
                    .map(char::from)
                    .collect();
                let want =
                    derivative::is_match(&ast, &text);
                for got in [
                    glushkov::is_match(&ast, &text),
                    dfa::is_match(&ast, &text),
                    dfa::is_match_lazy(&ast, &text),
                    minimize::is_match(&ast, &text),
                    is_match(&ast, &text),
                    pikevm::is_match(&ast, &text),
                    backtrack::is_match(&ast, &text),
                ] {
                    assert_eq!(
                        got, want,
                        "{pattern} {text}"
                    );
                }
            }
        }
    }
}
