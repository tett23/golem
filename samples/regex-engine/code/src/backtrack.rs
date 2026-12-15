//! 第9章と第10章：バックトラックによる照合
//!
//! 構文木を命令の列に翻訳し、命令を先頭から実行する。
//! 分かれ道では一方の枝を後回しにしてスタックに積み、
//! 進めなくなったらスタックから最後に積んだ枝を取り出す。
//! 正規でない拡張（後方参照、先読みと後読み、アトミックな群）も
//! この機械の上で実現する。後読みは長さの決まった本体だけを扱う。

use std::collections::HashSet;

use crate::ast::{Assertion, Ast, Class};

/// バックトラックの機械の命令。
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Inst {
    /// 一文字を読む
    Char(char),
    /// 文字クラスに入る一文字を読む
    Class(Class),
    /// 位置についての表明を確かめる
    Assert(Assertion),
    /// まず x へ進み、失敗したら y へ戻る
    Split(usize, usize),
    /// x へ跳ぶ
    Jmp(usize),
    /// 今の位置を枠 n に書く（捕獲群の両端）
    Save(usize),
    /// 空の繰り返しの見張り：今の位置を枠 n に書く
    Mark(usize),
    /// 枠 n の位置から進んでいなければ失敗する
    Progress(usize),
    /// 第10章：n 番の捕獲群と同じ文字列を読む
    Backref(usize),
    /// 第10章：pc+1 からの副プログラムで先読みか後読みをする
    Look {
        ahead: bool,
        negate: bool,
        len: usize,
        next: usize,
    },
    /// 第10章：pc+1 からの副プログラムを一度だけ照合する
    Atomic { next: usize },
    /// 照合に成功した
    Match,
}

/// 翻訳した命令の列。
#[derive(Clone, Debug)]
pub struct Program {
    pub insts: Vec<Inst>,
    /// 捕獲群の数（全体の 0 番を除く）
    pub groups: usize,
    /// 枠の数（捕獲群の両端と、空の繰り返しの見張り）
    pub slots: usize,
    /// 後方参照される捕獲群の番号
    pub referenced: Vec<usize>,
}

/// 構文木を命令の列に翻訳する。扱えない構文なら None。
pub fn compile(ast: &Ast) -> Option<Program> {
    let groups = ast.capture_count();
    let mut c = Compiler {
        insts: Vec::new(),
        groups,
        slots: 2 * (groups + 1),
        referenced: Vec::new(),
    };
    c.emit(Inst::Save(0));
    c.node(ast)?;
    c.emit(Inst::Save(1));
    c.emit(Inst::Match);
    Some(Program {
        insts: c.insts,
        groups,
        slots: c.slots,
        referenced: c.referenced,
    })
}

struct Compiler {
    insts: Vec<Inst>,
    groups: usize,
    slots: usize,
    referenced: Vec<usize>,
}

impl Compiler {
    fn emit(&mut self, inst: Inst) -> usize {
        self.insts.push(inst);
        self.insts.len() - 1
    }

    fn pc(&self) -> usize {
        self.insts.len()
    }

    fn node(&mut self, ast: &Ast) -> Option<()> {
        match ast {
            Ast::Empty => {}
            Ast::Literal(c) => {
                self.emit(Inst::Char(*c));
            }
            Ast::Class(k) => {
                self.emit(Inst::Class(k.clone()));
            }
            Ast::Assert(a) => {
                self.emit(Inst::Assert(*a));
            }
            Ast::Concat(xs) => {
                for x in xs {
                    self.node(x)?;
                }
            }
            Ast::Alt(xs) => self.alt(xs)?,
            Ast::Repeat {
                sub,
                min,
                max,
                greedy,
            } => self.repeat(sub, *min, *max, *greedy)?,
            Ast::Group { sub, index } => match index {
                None => self.node(sub)?,
                Some(i) => {
                    self.emit(Inst::Save(2 * i));
                    self.node(sub)?;
                    self.emit(Inst::Save(2 * i + 1));
                }
            },
            Ast::Backref(n) => self.backref(*n)?,
            Ast::Look { sub, ahead, negate } => {
                self.look(sub, *ahead, *negate)?
            }
            Ast::Atomic(sub) => self.atomic(sub)?,
        }
        Some(())
    }

    /// 欲張りなら a を先に、怠惰なら b を先に試す分かれ道。
    fn choice(a: usize, b: usize, greedy: bool) -> Inst {
        if greedy {
            Inst::Split(a, b)
        } else {
            Inst::Split(b, a)
        }
    }

    // e1|e2|e3 を次の形に翻訳する。
    //     Split(L1, L2)
    // L1: e1; Jmp(end)
    // L2: Split(L2', L3)
    // L2': e2; Jmp(end)
    // L3: e3
    // end:
    fn alt(&mut self, xs: &[Ast]) -> Option<()> {
        let (last, init) = xs.split_last()?;
        let mut jumps = Vec::new();
        for x in init {
            let split = self.emit(Inst::Split(0, 0));
            self.node(x)?;
            jumps.push(self.emit(Inst::Jmp(0)));
            let fork = Inst::Split(split + 1, self.pc());
            self.insts[split] = fork;
        }
        self.node(last)?;
        let end = self.pc();
        for j in jumps {
            self.insts[j] = Inst::Jmp(end);
        }
        Some(())
    }

    // e{min,max} は e を min 回並べ、残りを
    // 上限があれば (e(e(e)?)?)? の形に、なければ e* の形にする。
    fn repeat(
        &mut self,
        sub: &Ast,
        min: u32,
        max: Option<u32>,
        greedy: bool,
    ) -> Option<()> {
        for _ in 0..min {
            self.node(sub)?;
        }
        let Some(max) = max else {
            return self.star(sub, greedy);
        };
        let mut splits = Vec::new();
        for _ in min..max {
            splits.push(self.emit(Inst::Split(0, 0)));
            self.node(sub)?;
        }
        let end = self.pc();
        for s in splits {
            let fork = Self::choice(s + 1, end, greedy);
            self.insts[s] = fork;
        }
        Some(())
    }

    // e* を次の形に翻訳する（欲張りの場合）。
    // L: Split(L+1, end)
    //    Mark(r)        ← e が空文字列に一致しうるときだけ
    //    e
    //    Progress(r)    ← 同上
    //    Jmp(L)
    // end:
    fn star(&mut self, sub: &Ast, greedy: bool)
        -> Option<()> {
        let head = self.emit(Inst::Split(0, 0));
        let guard = nullable(sub).then(|| {
            self.slots += 1;
            self.slots - 1
        });
        if let Some(r) = guard {
            self.emit(Inst::Mark(r));
        }
        self.node(sub)?;
        if let Some(r) = guard {
            self.emit(Inst::Progress(r));
        }
        self.emit(Inst::Jmp(head));
        let end = self.pc();
        let fork = Self::choice(head + 1, end, greedy);
        self.insts[head] = fork;
        Some(())
    }

    fn backref(&mut self, n: usize) -> Option<()> {
        if n == 0 || n > self.groups {
            return None;
        }
        if !self.referenced.contains(&n) {
            self.referenced.push(n);
        }
        self.emit(Inst::Backref(n));
        Some(())
    }

    // 先読みと後読みは、本体を Match で終わる副プログラムにする。
    // 後読みは本体の長さ len だけ戻った位置から本体を照合する。
    fn look(
        &mut self,
        sub: &Ast,
        ahead: bool,
        negate: bool,
    ) -> Option<()> {
        let len = if ahead { 0 } else { fixed_len(sub)? };
        let at = self.emit(Inst::Match);
        self.node(sub)?;
        self.emit(Inst::Match);
        let next = self.pc();
        self.insts[at] = Inst::Look {
            ahead,
            negate,
            len,
            next,
        };
        Some(())
    }

    fn atomic(&mut self, sub: &Ast) -> Option<()> {
        let at = self.emit(Inst::Match);
        self.node(sub)?;
        self.emit(Inst::Match);
        self.insts[at] = Inst::Atomic { next: self.pc() };
        Some(())
    }
}

/// 空文字列に一致しうるか。後方参照は空の群を指しうるので真とする。
fn nullable(ast: &Ast) -> bool {
    match ast {
        Ast::Literal(_) | Ast::Class(_) => false,
        Ast::Empty | Ast::Assert(_) => true,
        Ast::Backref(_) | Ast::Look { .. } => true,
        Ast::Concat(xs) => xs.iter().all(nullable),
        Ast::Alt(xs) => xs.iter().any(nullable),
        Ast::Repeat { sub, min, .. } => {
            *min == 0 || nullable(sub)
        }
        Ast::Group { sub, .. } | Ast::Atomic(sub) => {
            nullable(sub)
        }
    }
}

/// 一致する文字列の長さが一つに決まるなら、その長さ。
fn fixed_len(ast: &Ast) -> Option<usize> {
    match ast {
        Ast::Empty | Ast::Assert(_) => Some(0),
        Ast::Look { .. } => Some(0),
        Ast::Literal(_) | Ast::Class(_) => Some(1),
        Ast::Backref(_) => None,
        Ast::Concat(xs) => xs.iter().map(fixed_len).sum(),
        Ast::Alt(xs) => {
            let lens: Option<Vec<usize>> =
                xs.iter().map(fixed_len).collect();
            let lens = lens?;
            let first = *lens.first()?;
            let same = lens.iter().all(|&l| l == first);
            same.then_some(first)
        }
        Ast::Repeat { sub, min, max, .. } => {
            let n = (Some(*min) == *max).then_some(*min)?;
            Some(fixed_len(sub)? * n as usize)
        }
        Ast::Group { sub, .. } | Ast::Atomic(sub) => {
            fixed_len(sub)
        }
    }
}

/// 枠の並び。捕獲群 i の両端は 2i 番と 2i+1 番。
type Slots = Vec<Option<usize>>;

/// 試している途中の一本の道。
#[derive(Clone, Debug)]
struct Thread {
    pc: usize,
    pos: usize,
    slots: Slots,
}

/// メモの鍵：命令、位置、後方参照される群の両端。
type Key = (usize, usize, Vec<Option<usize>>);

struct Machine<'a> {
    prog: &'a Program,
    text: &'a [char],
    /// 実行した命令の数
    steps: u64,
    /// 訪れた状態の表。None ならメモを使わない。
    memo: Option<HashSet<Key>>,
}

impl Machine<'_> {
    /// pc と pos から照合し、最初に Match に着いた道を返す。
    fn run(&mut self, pc: usize, pos: usize, slots: Slots)
        -> Option<Thread> {
        let mut stack = vec![Thread { pc, pos, slots }];
        while let Some(t) = stack.pop() {
            if let Some(done) = self.follow(t, &mut stack) {
                return Some(done);
            }
        }
        None
    }

    /// 一本の道を、失敗か成功まで進める。
    /// 分かれ道では、後回しにする枝を stack に積む。
    fn follow(
        &mut self,
        mut t: Thread,
        stack: &mut Vec<Thread>,
    ) -> Option<Thread> {
        let prog = self.prog;
        loop {
            if !self.first_visit(&t) {
                return None;
            }
            self.steps += 1;
            match &prog.insts[t.pc] {
                Inst::Match => return Some(t),
                Inst::Char(c) => {
                    if self.text.get(t.pos) != Some(c) {
                        return None;
                    }
                    t.pos += 1;
                    t.pc += 1;
                }
                Inst::Class(k) => {
                    let c = *self.text.get(t.pos)?;
                    if !k.contains(c) {
                        return None;
                    }
                    t.pos += 1;
                    t.pc += 1;
                }
                Inst::Assert(a) => {
                    if !holds(*a, self.text, t.pos) {
                        return None;
                    }
                    t.pc += 1;
                }
                Inst::Split(x, y) => {
                    stack.push(Thread {
                        pc: *y,
                        ..t.clone()
                    });
                    t.pc = *x;
                }
                Inst::Jmp(x) => t.pc = *x,
                Inst::Save(n) | Inst::Mark(n) => {
                    t.slots[*n] = Some(t.pos);
                    t.pc += 1;
                }
                Inst::Progress(n) => {
                    let stuck = t.slots[*n] == Some(t.pos);
                    if stuck && self.memo.is_none() {
                        return None;
                    }
                    t.pc += 1;
                }
                Inst::Backref(n) => {
                    t.pos = self.backref(*n, &t)?;
                    t.pc += 1;
                }
                Inst::Look {
                    ahead,
                    negate,
                    len,
                    next,
                } => {
                    let from = if *ahead {
                        Some(t.pos)
                    } else {
                        t.pos.checked_sub(*len)
                    };
                    let body = t.pc + 1;
                    let slots = t.slots.clone();
                    let found = from.and_then(|from| {
                        self.sub(body, from, slots)
                    });
                    match (found, *negate) {
                        (Some(inner), false) => {
                            t.slots = inner.slots
                        }
                        (None, true) => {}
                        _ => return None,
                    }
                    t.pc = *next;
                }
                Inst::Atomic { next } => {
                    let body = t.pc + 1;
                    let inner =
                        self.sub(body, t.pos, t.slots)?;
                    t = Thread { pc: *next, ..inner };
                }
            }
        }
    }

    /// 先読み、後読み、アトミックな群の本体を、
    /// 別のスタックで照合する。本体の中に残った分かれ道は、
    /// ここを出るときに捨てられる。
    fn sub(&mut self, pc: usize, pos: usize, slots: Slots)
        -> Option<Thread> {
        let outer = self.memo.as_mut().map(std::mem::take);
        let found = self.run(pc, pos, slots);
        if outer.is_some() {
            self.memo = outer;
        }
        found
    }

    /// n 番の群が読んだ文字列が pos から続けば、その後ろの位置。
    fn backref(&self, n: usize, t: &Thread)
        -> Option<usize> {
        let start = t.slots[2 * n]?;
        let end = t.slots[2 * n + 1]?;
        let len = end.checked_sub(start)?;
        let want = &self.text[start..end];
        let have = self.text.get(t.pos..t.pos + len)?;
        (want == have).then_some(t.pos + len)
    }

    /// メモを使うとき、この状態に初めて来たなら真。
    fn first_visit(&mut self, t: &Thread) -> bool {
        let Some(seen) = self.memo.as_mut() else {
            return true;
        };
        let ends = |&g: &usize| {
            [t.slots[2 * g], t.slots[2 * g + 1]]
        };
        let groups = self.prog.referenced.iter();
        let inside = groups.flat_map(ends);
        seen.insert((t.pc, t.pos, inside.collect()))
    }
}

/// 位置 pos で表明 a が成り立つか。
fn holds(a: Assertion, text: &[char], pos: usize) -> bool {
    let word = |i: Option<usize>| {
        let c = i.and_then(|i| text.get(i)).copied();
        c.is_some_and(|c| {
            c == '_' || c.is_ascii_alphanumeric()
        })
    };
    let before = word(pos.checked_sub(1));
    let boundary = before != word(Some(pos));
    match a {
        Assertion::Start => pos == 0,
        Assertion::End => pos == text.len(),
        Assertion::WordBoundary => boundary,
        Assertion::NotWordBoundary => !boundary,
    }
}

/// 捕獲群ごとの一致の範囲（文字の番号）。0 番は一致の全体。
pub type Captures = Vec<Option<(usize, usize)>>;

/// 照合の結果と、実行した命令の数。
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Outcome {
    pub captures: Option<Captures>,
    pub steps: u64,
}

/// 開始位置を左から一つずつずらして照合する。
/// memo が真なら、訪れた状態を覚えて二度目は試さない。
pub fn search(prog: &Program, text: &str, memo: bool)
    -> Outcome {
    let chars: Vec<char> = text.chars().collect();
    let mut m = Machine {
        prog,
        text: &chars,
        steps: 0,
        memo: memo.then(HashSet::new),
    };
    let found = (0..=chars.len()).find_map(|start| {
        m.run(0, start, vec![None; prog.slots])
    });
    let captures = found.map(|t| {
        let ends = |g: usize| {
            Some((t.slots[2 * g]?, t.slots[2 * g + 1]?))
        };
        (0..=prog.groups).map(ends).collect()
    });
    Outcome {
        captures,
        steps: m.steps,
    }
}

/// どこかの部分文字列が一致すれば Some(true)。
pub fn is_match(ast: &Ast, text: &str) -> Option<bool> {
    let prog = compile(ast)?;
    Some(search(&prog, text, false).captures.is_some())
}

/// 最左優先で選んだ一致の、捕獲群ごとの範囲。
pub fn captures(ast: &Ast, text: &str)
    -> Option<Option<Captures>> {
    let prog = compile(ast)?;
    Some(search(&prog, text, false).captures)
}

/// 照合が終わるまでに実行した命令の数。
pub fn steps(ast: &Ast, text: &str, memo: bool)
    -> Option<u64> {
    let prog = compile(ast)?;
    Some(search(&prog, text, memo).steps)
}

/// 再帰で書いた照合。正規な構文だけを扱う。
pub fn is_match_recursive(ast: &Ast, text: &str)
    -> Option<bool> {
    if !ast.is_regular() {
        return None;
    }
    let prog = compile(ast)?;
    let chars: Vec<char> = text.chars().collect();
    let found = (0..=chars.len()).any(|start| {
        let mut slots = vec![None; prog.slots];
        rec(&prog.insts, &chars, 0, start, &mut slots)
    });
    Some(found)
}

fn rec(
    prog: &[Inst],
    text: &[char],
    pc: usize,
    pos: usize,
    slots: &mut Slots,
) -> bool {
    let go = |pc, pos, slots: &mut Slots| {
        rec(prog, text, pc, pos, slots)
    };
    match &prog[pc] {
        Inst::Match => true,
        Inst::Char(c) => {
            let ok = text.get(pos) == Some(c);
            ok && go(pc + 1, pos + 1, slots)
        }
        Inst::Class(k) => {
            let ok = text.get(pos).is_some_and(|&c| {
                k.contains(c)
            });
            ok && go(pc + 1, pos + 1, slots)
        }
        Inst::Assert(a) => {
            holds(*a, text, pos) && go(pc + 1, pos, slots)
        }
        Inst::Split(x, y) => {
            go(*x, pos, slots) || go(*y, pos, slots)
        }
        Inst::Jmp(x) => go(*x, pos, slots),
        Inst::Save(n) | Inst::Mark(n) => {
            let old = slots[*n].replace(pos);
            let ok = go(pc + 1, pos, slots);
            slots[*n] = old;
            ok
        }
        Inst::Progress(n) => {
            slots[*n] != Some(pos) && go(pc + 1, pos, slots)
        }
        _ => false,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::parser::parse;

    fn m(pattern: &str, text: &str) -> bool {
        let ast = parse(pattern).unwrap();
        let plain = is_match(&ast, text).unwrap();
        let prog = compile(&ast).unwrap();
        let memo = search(&prog, text, true).captures.is_some();
        assert_eq!(plain, memo, "memo differs: {pattern} {text}");
        if let Some(r) = is_match_recursive(&ast, text) {
            assert_eq!(plain, r, "recursion differs: {pattern}");
        }
        plain
    }

    fn caps(pattern: &str, text: &str) -> Vec<Option<String>> {
        let ast = parse(pattern).unwrap();
        let chars: Vec<char> = text.chars().collect();
        let found = captures(&ast, text).unwrap().unwrap();
        found
            .iter()
            .map(|c| c.map(|(s, e)| chars[s..e].iter().collect()))
            .collect()
    }

    fn group(pattern: &str, text: &str, g: usize) -> String {
        caps(pattern, text)[g].clone().unwrap()
    }

    fn count(pattern: &str, text: &str, memo: bool) -> u64 {
        steps(&parse(pattern).unwrap(), text, memo).unwrap()
    }

    #[test]
    fn regular_patterns() {
        assert!(m("(a|b)*abb", "xxbabb"));
        assert!(!m("(a|b)*abb", "abab"));
        assert!(m("a{2,3}", "xaay"));
        assert!(!m("a{2,3}", "xay"));
        assert!(m("[0-9]+-[0-9]+", "tel 03-1234"));
        assert!(m("", ""));
    }

    #[test]
    fn greedy_and_lazy() {
        assert_eq!(group("<(.+)>", "<a><b>", 1), "a><b");
        assert_eq!(group("<(.+?)>", "<a><b>", 1), "a");
        assert_eq!(group("a{2,3}", "aaaa", 0), "aaa");
        assert_eq!(group("a{2,3}?", "aaaa", 0), "aa");
    }

    #[test]
    fn alternatives_are_tried_in_order() {
        let c = caps("(a|ab)(c|bcd)", "abcd");
        assert_eq!(c[1].as_deref(), Some("a"));
        assert_eq!(c[2].as_deref(), Some("bcd"));
        let c = caps("(a|ab)(c|bcd)(d*)", "abcd");
        assert_eq!(c[1].as_deref(), Some("a"));
        assert_eq!(c[2].as_deref(), Some("bcd"));
        assert_eq!(c[3].as_deref(), Some(""));
        assert!(m("^(.)\\1*$", "aaaa"));
        assert!(!m("^(.)\\1*$", "aaba"));
    }

    #[test]
    fn anchors_and_word_boundaries() {
        let ast = parse("\\bcat\\b").unwrap();
        let found = captures(&ast, "concat cat").unwrap().unwrap();
        assert_eq!(found[0], Some((7, 10)));
        assert!(!m("^a", "ba"));
        assert!(m("a$", "ba"));
        assert!(m("\\Bat", "cat"));
        assert!(!m("\\Bcat", "cat"));
    }

    #[test]
    fn empty_loops_terminate() {
        assert!(m("(a*)*b", "aaab"));
        assert!(!m("(a*)*b", "aaa"));
        assert!(m("(a|)*b", "b"));
        assert!(!m("(|a)+c", "aa"));
    }

    #[test]
    fn nested_plus_is_exponential() {
        let s: Vec<u64> = [5, 10, 15]
            .iter()
            .map(|&n| count("(a+)+b", &"a".repeat(n), false))
            .collect();
        assert_eq!(s, vec![485, 17279, 556832]);
        assert!(!m("(a+)+b", &"a".repeat(12)));
    }

    #[test]
    fn memoization_makes_it_linear() {
        let s: Vec<u64> = [10, 20, 40]
            .iter()
            .map(|&n| count("(a+)+b", &"a".repeat(n), true))
            .collect();
        assert_eq!(s, vec![156, 316, 636]);
    }

    #[test]
    fn tables_in_the_book() {
        let a = |n: usize| "a".repeat(n);
        let row = |n: usize| {
            [
                count("(a+)+b", &a(n), false),
                count("(a+)+b", &a(n), true),
                count("((?>a+))+b", &a(n), false),
                count("(a|a)*b", &a(n), false),
                count("(a|a)*b", &a(n), true),
            ]
        };
        assert_eq!(row(5), [485, 76, 99, 1011, 57]);
        assert_eq!(row(10), [17279, 156, 269, 34689, 107]);
        assert_eq!(row(15), [556832, 236, 514, 1113935, 157]);
        assert_eq!(count("(a+)+b", &a(20), false), 17825448);
        assert_eq!(count("((?>a+))+b", &a(20), false), 834);
        assert_eq!(count("a*a*b", &a(200), false), 5535406);
        let ws = format!("{}x", " ".repeat(400));
        assert_eq!(count("\\s+$", &ws, true), 2403);
        assert_eq!(count("a*a*b", &a(100), false), 717706);
        assert_eq!(count("a*a*b", &a(100), true), 806);
        let br = "^(a+)+\\1b";
        assert_eq!(count(br, &a(4), false), 140);
        assert_eq!(count(br, &a(4), true), 92);
        assert_eq!(count(br, &a(8), false), 2264);
        assert_eq!(count(br, &a(8), true), 316);
        assert_eq!(count(br, &a(12), false), 36188);
        assert_eq!(count(br, &a(12), true), 676);
        let look = "(?=a*b)a";
        assert_eq!(count(look, &a(100), false), 20705);
        assert_eq!(count(look, &a(100), true), 20705);
        assert_eq!(count(look, &a(200), true), 81405);
    }

    #[test]
    fn trailing_spaces_are_quadratic() {
        let text = |n: usize| format!("{}x", " ".repeat(n));
        let s: Vec<u64> = [100, 200, 400]
            .iter()
            .map(|&n| count("\\s+$", &text(n), false))
            .collect();
        assert_eq!(s, vec![20304, 80604, 321204]);
    }

    #[test]
    fn backreferences() {
        assert!(m("(a|b)\\1", "xbb"));
        assert!(!m("(a|b)\\1", "ab"));
        assert!(m("^(.+)\\1$", "abcabc"));
        assert!(!m("^(.+)\\1$", "abcab"));
        assert!(m("^(a*)b\\1$", "aabaa"));
        assert!(!m("^(a*)b\\1$", "aaba"));
        assert!(!m("(a)|\\1b", "b"));
        assert_eq!(group("(\\w+) \\1", "it is is ok", 1), "is");
        assert!(compile(&parse("(a)\\2").unwrap()).is_none());
        let composite = "^(aa+)\\1+$";
        assert!(m(composite, &"a".repeat(9)));
        assert!(!m(composite, &"a".repeat(7)));
        assert!(!m("(a)*\\1", "a"));
    }

    #[test]
    fn lookahead_and_lookbehind() {
        assert!(m("a(?=b)", "ab"));
        assert!(!m("a(?=b)", "ac"));
        assert_eq!(group("a(?=b)", "ab", 0), "a");
        assert!(m("a(?!b)", "ab ac"));
        assert!(!m("a(?!b)", "ab"));
        assert!(m("(?<=a)b", "ab"));
        assert!(!m("(?<=a)b", "cb"));
        assert!(m("(?<!a)b", "ab cb"));
        assert_eq!(group("(?<=\\$)[0-9]+", "x $42", 0), "42");
        let pw = "^(?=.*[0-9])(?=.*[a-z]).{6,}$";
        assert!(m(pw, "abc123"));
        assert!(!m(pw, "abcdef"));
    }

    #[test]
    fn variable_length_lookbehind_is_unsupported() {
        let p = |s: &str| parse(s).unwrap();
        assert_eq!(is_match(&p("(?<=a+)b"), "ab"), None);
        assert_eq!(is_match(&p("(?<=ab|cd)e"), "cde"), Some(true));
        assert_eq!(is_match(&p("(?<=ab|c)e"), "ce"), None);
    }

    #[test]
    fn atomic_groups() {
        assert!(m("a+ab", "aaab"));
        assert!(!m("(?>a+)ab", "aaab"));
        assert!(!m("(?>a|ab)c", "abc"));
        assert!(m("(?>ab|a)c", "abc"));
        assert!(m("(?>a|ab)c", "ac"));
        assert!(m("(?>ab|a)c", "ac"));
        let prog = compile(&parse("ab|c").unwrap()).unwrap();
        let want = [
            Inst::Save(0),
            Inst::Split(2, 5),
            Inst::Char('a'),
            Inst::Char('b'),
            Inst::Jmp(6),
            Inst::Char('c'),
            Inst::Save(1),
            Inst::Match,
        ];
        assert_eq!(prog.insts, want);
        let s = count("((?>a+))+b", &"a".repeat(20), false);
        assert_eq!(s, 834);
    }

    #[test]
    fn possessive_quantifiers_are_atomic_groups() {
        assert_eq!(parse("a++").unwrap(), parse("(?>a+)").unwrap());
        assert!(!m("a++a", "aaa"));
        assert!(m("a+a", "aaa"));
        assert!(m("\\d++foo", "123foo"));
        assert!(!m("\\d++foo", "123456bar"));
    }

    #[test]
    fn every_parsed_pattern_is_supported() {
        let patterns = [
            "a|b*",
            "(a)(?:b)\\1",
            "(?=a)(?!b)(?<=c)(?<!d)",
            "(?>x+)y",
            "^\\bq\\B$",
            "[^a-z]{2,}?",
        ];
        for p in patterns {
            assert!(is_match(&parse(p).unwrap(), "xyz").is_some());
        }
    }
}
