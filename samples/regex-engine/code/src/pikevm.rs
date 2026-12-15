//! Pike VM（第5章と第8章）。
//!
//! 第5章の `is_match` は、命令の番号の集合を
//! 一文字ずつ進める。
//! 第8章の `captures` は、捕獲の枠を持つスレッドを
//! 優先順位の順に並べて進め、最左優先の部分一致を返す。

use crate::ast::{Assertion, Ast};
use crate::nfa::{compile, Inst, Program};

/// 入力の文字と、各文字の始まりのバイトの番号。
struct Input {
    chars: Vec<char>,
    bytes: Vec<usize>,
}

impl Input {
    fn new(text: &str) -> Input {
        let chars = text.chars().collect();
        let mut bytes: Vec<usize> =
            text.char_indices().map(|(b, _)| b).collect();
        bytes.push(text.len());
        Input { chars, bytes }
    }

    fn char_at(&self, i: usize) -> Option<char> {
        self.chars.get(i).copied()
    }

    /// i 文字めの手前の位置。
    fn at(&self, i: usize) -> Around {
        let prev = match i {
            0 => None,
            _ => self.char_at(i - 1),
        };
        let next = self.char_at(i);
        Around { prev, next, pos: self.bytes[i] }
    }
}

/// 入力のある位置と、その前後の文字。
#[derive(Clone, Copy)]
struct Around {
    prev: Option<char>,
    next: Option<char>,
    /// バイトの番号
    pos: usize,
}

impl Around {
    fn holds(self, a: Assertion) -> bool {
        let word = |c: Option<char>| {
            c.is_some_and(|c| {
                c.is_ascii_alphanumeric() || c == '_'
            })
        };
        let boundary = word(self.prev) != word(self.next);
        match a {
            Assertion::Start => self.prev.is_none(),
            Assertion::End => self.next.is_none(),
            Assertion::WordBoundary => boundary,
            Assertion::NotWordBoundary => !boundary,
        }
    }
}

/// 命令が文字 c を読めるか。読む命令でなければ偽。
fn reads(inst: &Inst, c: Option<char>) -> bool {
    match (inst, c) {
        (Inst::Char(x), Some(c)) => *x == c,
        (Inst::Class(k), Some(c)) => k.contains(c),
        _ => false,
    }
}

/// 状態の集合。入れた順の並びと、入っているかの表を持つ。
struct States {
    order: Vec<usize>,
    seen: Vec<bool>,
}

impl States {
    fn new(len: usize) -> States {
        States { order: Vec::new(), seen: vec![false; len] }
    }

    /// pc とそこから ε 遷移でたどれる命令を足す（ε 閉包）。
    fn add(
        &mut self,
        prog: &Program,
        pc: usize,
        around: Around,
    ) {
        if self.seen[pc] {
            return;
        }
        self.seen[pc] = true;
        match &prog.insts[pc] {
            Inst::Jmp(x) => self.add(prog, *x, around),
            Inst::Split(x, y) => {
                self.add(prog, *x, around);
                self.add(prog, *y, around);
            }
            Inst::Save(_) => self.add(prog, pc + 1, around),
            Inst::Assert(a) if around.holds(*a) => {
                self.add(prog, pc + 1, around)
            }
            Inst::Assert(_) => {}
            _ => self.order.push(pc),
        }
    }
}

/// text のどこかの部分文字列が ast に一致するか。
pub fn is_match(ast: &Ast, text: &str) -> Option<bool> {
    let prog = compile(ast)?;
    let input = Input::new(text);
    let mut now = States::new(prog.insts.len());
    for i in 0..=input.chars.len() {
        // どの位置からでも一致を始められる
        now.add(&prog, 0, input.at(i));
        let mut next = States::new(prog.insts.len());
        for &pc in &now.order {
            let inst = &prog.insts[pc];
            if *inst == Inst::Match {
                return Some(true);
            }
            if reads(inst, input.char_at(i)) {
                next.add(&prog, pc + 1, input.at(i + 1));
            }
        }
        now = next;
    }
    Some(false)
}

/// 捕獲の枠。2i 番と 2i+1 番が i 番の群の始まりと終わり。
type Slots = Vec<Option<usize>>;

/// スレッド：命令の番号と、そこまでに記録した捕獲の枠。
struct Thread {
    pc: usize,
    slots: Slots,
}

/// 優先順位の高い順に並べたスレッドの列。
struct Threads {
    list: Vec<Thread>,
    seen: Vec<bool>,
}

impl Threads {
    fn new(len: usize) -> Threads {
        Threads { list: Vec::new(), seen: vec![false; len] }
    }

    /// States::add に、枠の記録と優先順位を足したもの。
    fn add(
        &mut self,
        prog: &Program,
        pc: usize,
        slots: Slots,
        around: Around,
    ) {
        if self.seen[pc] {
            return;
        }
        self.seen[pc] = true;
        match &prog.insts[pc] {
            Inst::Jmp(x) => {
                self.add(prog, *x, slots, around)
            }
            Inst::Split(x, y) => {
                self.add(prog, *x, slots.clone(), around);
                self.add(prog, *y, slots, around);
            }
            Inst::Save(n) => {
                let mut slots = slots;
                slots[*n] = Some(around.pos);
                self.add(prog, pc + 1, slots, around);
            }
            Inst::Assert(a) if around.holds(*a) => {
                self.add(prog, pc + 1, slots, around)
            }
            Inst::Assert(_) => {}
            _ => self.list.push(Thread { pc, slots }),
        }
    }
}

/// どちらの一致を選ぶか。
#[derive(Clone, Copy, PartialEq, Eq)]
enum Rule {
    /// 最左優先：優先順位のいちばん高い一致
    LeftmostFirst,
    /// 最左最長：始まりがいちばん左の一致のうち、
    /// いちばん長いもの
    LeftmostLongest,
}

/// 命令の列を text の上で走らせ、選んだ一致の枠を返す。
fn run(
    prog: &Program,
    text: &str,
    rule: Rule,
) -> Option<Slots> {
    let input = Input::new(text);
    let len = prog.insts.len();
    let mut now = Threads::new(len);
    let mut found: Option<Slots> = None;
    for i in 0..=input.chars.len() {
        if found.is_none() {
            let empty = vec![None; prog.slots];
            now.add(prog, 0, empty, input.at(i));
        }
        let mut next = Threads::new(len);
        for t in now.list {
            if starts_later(&t, &found) {
                continue;
            }
            let inst = &prog.insts[t.pc];
            if *inst == Inst::Match {
                found = Some(choose(found, t.slots, rule));
                if rule == Rule::LeftmostFirst {
                    break; // 優先順位の低いスレッドを捨てる
                }
            } else if reads(inst, input.char_at(i)) {
                next.add(
                    prog,
                    t.pc + 1,
                    t.slots,
                    input.at(i + 1),
                );
            }
        }
        if next.list.is_empty() && found.is_some() {
            break;
        }
        now = next;
    }
    found
}

/// 見つけた一致より右で始まったスレッドか。
fn starts_later(t: &Thread, found: &Option<Slots>) -> bool {
    found.as_ref().is_some_and(|f| t.slots[0] > f[0])
}

/// 二つの一致のどちらを残すか。new は old より後に
/// Match へ着いたので、最左優先なら new のほうが
/// 優先順位が高い。
fn choose(
    old: Option<Slots>,
    new: Slots,
    rule: Rule,
) -> Slots {
    match (old, rule) {
        (Some(old), Rule::LeftmostLongest)
            if old[1] >= new[1] =>
        {
            old
        }
        _ => new,
    }
}

/// 一致の範囲と、群ごとの捕獲（バイトの範囲）。
pub type Captures = Vec<Option<(usize, usize)>>;

fn pairs(slots: &[Option<usize>]) -> Captures {
    slots.chunks(2).map(|p| Some((p[0]?, p[1]?))).collect()
}

/// 最左優先の一致を探し、0 番に全体、i 番に i 番の群を
/// 入れて返す。
/// 一致しなければ `Some(None)`、扱えない構文なら `None`。
pub fn captures(
    ast: &Ast,
    text: &str,
) -> Option<Option<Captures>> {
    let prog = compile(ast)?;
    let found = run(&prog, text, Rule::LeftmostFirst);
    Some(found.map(|slots| pairs(&slots)))
}

/// 最左優先の一致の範囲。
pub fn find(
    ast: &Ast,
    text: &str,
) -> Option<Option<(usize, usize)>> {
    let caps = captures(ast, text)?;
    Some(caps.and_then(|c| c[0]))
}

/// 最左最長の一致の範囲。群の捕獲は POSIX の規則に
/// 従わないので返さない。
pub fn find_longest(
    ast: &Ast,
    text: &str,
) -> Option<Option<(usize, usize)>> {
    let prog = compile(ast)?;
    let found = run(&prog, text, Rule::LeftmostLongest);
    Some(found.and_then(|slots| pairs(&slots[..2])[0]))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::parser::parse;

    fn m(pattern: &str, text: &str) -> Option<bool> {
        is_match(&parse(pattern).unwrap(), text)
    }

    /// 捕獲を部分文字列の並びにして比べやすくする。
    fn subs<'t>(
        pattern: &str,
        text: &'t str,
    ) -> Vec<Option<&'t str>> {
        let found =
            captures(&parse(pattern).unwrap(), text)
                .unwrap();
        found
            .expect("一致するはず")
            .into_iter()
            .map(|c| c.map(|(s, e)| &text[s..e]))
            .collect()
    }

    fn span(
        pattern: &str,
        text: &str,
    ) -> Option<(usize, usize)> {
        find(&parse(pattern).unwrap(), text).unwrap()
    }

    fn longest(
        pattern: &str,
        text: &str,
    ) -> Option<(usize, usize)> {
        find_longest(&parse(pattern).unwrap(), text)
            .unwrap()
    }

    #[test]
    fn matches_anywhere_in_the_text() {
        assert_eq!(
            m("(a|b)*abb", "xxbababbyy"),
            Some(true)
        );
        assert_eq!(m("(a|b)*abb", "ababa"), Some(false));
        assert_eq!(m("", ""), Some(true));
        assert_eq!(m("a+", ""), Some(false));
    }

    #[test]
    fn classes_counts_and_laziness() {
        assert_eq!(
            m("[0-9]{3}-[0-9]{4}", "tel 012-3456"),
            Some(true)
        );
        assert_eq!(
            m("[0-9]{3}-[0-9]{4}", "tel 012-345"),
            Some(false)
        );
        assert_eq!(m("\\d+?x", "123x"), Some(true));
        assert_eq!(m("é.", "café!"), Some(true));
    }

    #[test]
    fn assertions() {
        assert_eq!(m("^abc$", "abc"), Some(true));
        assert_eq!(m("^abc$", "abcd"), Some(false));
        assert_eq!(m("^b", "ab"), Some(false));
        assert_eq!(m("\\bcat\\b", "a cat!"), Some(true));
        assert_eq!(m("\\bcat\\b", "concat"), Some(false));
        assert_eq!(m("\\Bcat", "concat"), Some(true));
        assert_eq!(m("a$|b", "ab"), Some(true));
    }

    #[test]
    fn empty_loops_terminate() {
        assert_eq!(m("(a*)*b", "aaac"), Some(false));
        assert_eq!(m("(a|)*$", "aaa"), Some(true));
    }

    #[test]
    fn pathological_pattern_is_linear() {
        // a?^n a^n を a^n に当てる（第5章の例）
        let n = 30;
        let pattern = "a?".repeat(n) + &"a".repeat(n);
        let text = "a".repeat(n);
        assert_eq!(m(&pattern, &text), Some(true));
        assert_eq!(m(&pattern, &text[1..]), Some(false));
    }

    #[test]
    fn non_regular_patterns_are_refused() {
        assert_eq!(m("(a)\\1", "aa"), None);
        assert_eq!(m("a(?=b)", "ab"), None);
        assert_eq!(m("(?>a+)b", "ab"), None);
        assert!(captures(&parse("(a)\\1").unwrap(), "aa")
            .is_none());
    }

    #[test]
    fn leftmost_first_submatches() {
        assert_eq!(
            subs("(\\d+)-(\\d+)", "tel 03-1234"),
            vec![Some("03-1234"), Some("03"), Some("1234")]
        );
        assert_eq!(
            subs("(a|ab)(c|bcd)(d*)", "abcd"),
            vec![
                Some("abcd"),
                Some("a"),
                Some("bcd"),
                Some("")
            ]
        );
        assert_eq!(
            subs("(a+)(a*)", "aaa"),
            vec![Some("aaa"), Some("aaa"), Some("")]
        );
        assert_eq!(
            subs("(a+?)(a*)", "aaa"),
            vec![Some("aaa"), Some("a"), Some("aa")]
        );
    }

    #[test]
    fn unused_and_repeated_groups() {
        assert_eq!(
            subs("(a)|(b)", "b"),
            vec![Some("b"), None, Some("b")]
        );
        assert_eq!(
            subs("(\\w)+", "abc"),
            vec![Some("abc"), Some("c")]
        );
    }

    #[test]
    fn examples_in_chapter_8() {
        let tel = subs("(\\d+)-(\\d+)", "tel 03-1234");
        assert_eq!(
            tel,
            [Some("03-1234"), Some("03"), Some("1234")]
        );
        let greedy = subs("(a+)(a*)", "aaa");
        assert_eq!(
            greedy,
            [Some("aaa"), Some("aaa"), Some("")]
        );
        let lazy = subs("(a+?)(a*)", "aaa");
        assert_eq!(
            lazy,
            [Some("aaa"), Some("a"), Some("aa")]
        );
        let unused = subs("(a)|(b)", "b");
        assert_eq!(unused, [Some("b"), None, Some("b")]);
        let last = subs("(\\w)+", "abc");
        assert_eq!(last, [Some("abc"), Some("c")]);
        assert_eq!(span("a|ab", "abc"), Some((0, 1)));
        assert_eq!(longest("a|ab", "abc"), Some((0, 2)));
    }

    #[test]
    fn exercises_in_chapter_8() {
        let mail = "mail to bob@example.org";
        let caps = subs("(\\w+)@(\\w+)", mail);
        assert_eq!(
            caps,
            [
                Some("bob@example"),
                Some("bob"),
                Some("example")
            ]
        );
        let three = subs("(a|ab)(c|bcd)(d*)", "abcd");
        assert_eq!(
            three,
            [
                Some("abcd"),
                Some("a"),
                Some("bcd"),
                Some("")
            ]
        );
        assert_eq!(span("abc|a", "aba"), Some((0, 1)));
    }

    #[test]
    fn longest_rule_does_not_give_posix_groups() {
        // POSIX なら ab、c、d になるところが、a、bcd、空になる
        let ast = parse("(a|ab)(c|bcd)(d*)").unwrap();
        let prog = compile(&ast).unwrap();
        let slots =
            run(&prog, "abcd", Rule::LeftmostLongest);
        let expected = [(0, 4), (0, 1), (1, 4), (4, 4)];
        assert_eq!(
            pairs(&slots.unwrap()),
            expected.map(Some)
        );
    }

    #[test]
    fn spans_are_byte_offsets() {
        assert_eq!(span("é+", "caféé!"), Some((3, 7)));
        assert_eq!(span("x", "abc"), None);
        assert_eq!(span("a*", "baa"), Some((0, 0)));
    }

    #[test]
    fn leftmost_first_against_leftmost_longest() {
        assert_eq!(span("a|ab", "abc"), Some((0, 1)));
        assert_eq!(longest("a|ab", "abc"), Some((0, 2)));
        assert_eq!(span("ab|abcd", "abcd"), Some((0, 2)));
        assert_eq!(
            longest("ab|abcd", "abcd"),
            Some((0, 4))
        );
        assert_eq!(longest("a*?", "aa"), Some((0, 2)));
        assert_eq!(longest("b|abc", "xabcd"), Some((1, 4)));
        assert_eq!(longest("x*", "abc"), Some((0, 0)));
    }

    #[test]
    fn closure_of_the_start_in_exercise_5_2() {
        let prog =
            compile(&parse("(a|)*b").unwrap()).unwrap();
        let input = Input::new("ab");
        let mut set = States::new(prog.insts.len());
        set.add(&prog, 0, input.at(0));
        assert_eq!(set.order, [4, 8]);
    }
}
