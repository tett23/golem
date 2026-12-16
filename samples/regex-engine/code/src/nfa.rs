//! Thompson の構成（第5章）。
//!
//! 構文木を、Pike VM が実行する命令の列に翻訳する。
//! 命令の列は ε-NFA の書き表しかたの一つで、
//! 命令の番号が状態にあたる。

use crate::ast::{Assertion, Ast, Class};
use std::fmt;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Inst {
    /// 文字 c を読んで次の命令へ進む
    Char(char),
    /// クラスに入る文字を読んで次の命令へ進む
    Class(Class),
    /// 表明が成り立てば、文字を読まずに次の命令へ進む
    Assert(Assertion),
    /// 文字を読まずに x へ進む
    Jmp(usize),
    /// 文字を読まずに x と y の両方へ進む。x を優先する
    Split(usize, usize),
    /// 今の位置を n 番の枠に記録して次の命令へ進む
    Save(usize),
    /// 一致した
    Match,
}

/// 命令の列と、捕獲の位置を記録する枠の数。
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Program {
    pub insts: Vec<Inst>,
    pub slots: usize,
}

/// 構文木を命令の列に翻訳する。
/// 正規でない構文を含めば `None`。
pub fn compile(ast: &Ast) -> Option<Program> {
    if !ast.is_regular() {
        return None;
    }
    let mut c = Compiler { insts: Vec::new() };
    c.emit(Inst::Save(0));
    c.node(ast);
    c.emit(Inst::Save(1));
    c.emit(Inst::Match);
    let slots = 2 * (ast.capture_count() + 1);
    Some(Program { insts: c.insts, slots })
}

struct Compiler {
    insts: Vec<Inst>,
}

impl Compiler {
    /// 次に置く命令の番号。
    fn pc(&self) -> usize {
        self.insts.len()
    }

    fn emit(&mut self, inst: Inst) {
        self.insts.push(inst);
    }

    /// 飛び先がまだ決まらない命令のために場所を空け、
    /// その番号を返す。空けた場所は patch で埋める。
    fn hole(&mut self) -> usize {
        self.emit(Inst::Jmp(usize::MAX));
        self.pc() - 1
    }

    fn patch(&mut self, at: usize, inst: Inst) {
        self.insts[at] = inst;
    }

    fn node(&mut self, ast: &Ast) {
        match ast {
            Ast::Empty => {}
            Ast::Literal(c) => self.emit(Inst::Char(*c)),
            Ast::Class(k) => {
                self.emit(Inst::Class(k.clone()))
            }
            Ast::Assert(a) => self.emit(Inst::Assert(*a)),
            Ast::Concat(xs) => {
                for x in xs {
                    self.node(x);
                }
            }
            Ast::Alt(xs) => self.alt(xs),
            Ast::Repeat { sub, min, max, greedy } => {
                self.repeat(sub, *min, *max, *greedy)
            }
            Ast::Group { sub, index: Some(i) } => {
                self.emit(Inst::Save(2 * i));
                self.node(sub);
                self.emit(Inst::Save(2 * i + 1));
            }
            Ast::Group { sub, index: None } => {
                self.node(sub)
            }
            Ast::Backref(_)
            | Ast::Look { .. }
            | Ast::Atomic(_) => {
                unreachable!("is_regular で断った")
            }
        }
    }

    /// e1|e2|…|en：split で分かれ、jmp で合流する。
    fn alt(&mut self, xs: &[Ast]) {
        let (last, init) =
            xs.split_last().expect("枝は二つ以上");
        let mut jumps = Vec::new();
        for x in init {
            let split = self.hole();
            self.node(x);
            jumps.push(self.hole());
            let next = self.pc();
            self.patch(split, Inst::Split(split + 1, next));
        }
        self.node(last);
        let end = self.pc();
        for j in jumps {
            self.patch(j, Inst::Jmp(end));
        }
    }

    /// e{min,max}：e を min 回並べ、e* か e? を続ける。
    fn repeat(
        &mut self,
        sub: &Ast,
        min: u32,
        max: Option<u32>,
        greedy: bool,
    ) {
        for _ in 0..min {
            self.node(sub);
        }
        match max {
            None => self.star(sub, greedy),
            Some(max) => {
                for _ in min..max {
                    self.quest(sub, greedy);
                }
            }
        }
    }

    /// e*：L1: split L2, L3 / L2: e / jmp L1 / L3:
    fn star(&mut self, sub: &Ast, greedy: bool) {
        let split = self.hole();
        self.node(sub);
        self.emit(Inst::Jmp(split));
        let (body, exit) = (split + 1, self.pc());
        self.patch(split, choose(body, exit, greedy));
    }

    /// e?：split L1, L2 / L1: e / L2:
    fn quest(&mut self, sub: &Ast, greedy: bool) {
        let split = self.hole();
        self.node(sub);
        let (body, exit) = (split + 1, self.pc());
        self.patch(split, choose(body, exit, greedy));
    }
}

/// 欲張りなら本体を、怠惰なら出口を優先する split。
fn choose(body: usize, exit: usize, greedy: bool) -> Inst {
    if greedy {
        Inst::Split(body, exit)
    } else {
        Inst::Split(exit, body)
    }
}

/// `0: save 0` のように、一行に一命令を書き出す。
impl fmt::Display for Program {
    fn fmt(
        &self,
        f: &mut fmt::Formatter<'_>,
    ) -> fmt::Result {
        for (pc, inst) in self.insts.iter().enumerate() {
            write!(f, "{pc}: ")?;
            match inst {
                Inst::Char(c) => writeln!(f, "char {c}"),
                Inst::Class(_) => writeln!(f, "class"),
                Inst::Assert(a) => {
                    writeln!(f, "assert {a:?}")
                }
                Inst::Jmp(x) => writeln!(f, "jmp {x}"),
                Inst::Split(x, y) => {
                    writeln!(f, "split {x}, {y}")
                }
                Inst::Save(n) => writeln!(f, "save {n}"),
                Inst::Match => writeln!(f, "match"),
            }?;
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::parser::parse;

    fn listing(pattern: &str) -> String {
        compile(&parse(pattern).unwrap())
            .unwrap()
            .to_string()
    }

    #[test]
    fn concatenation_and_alternation() {
        let expected = "\
0: save 0
1: char a
2: split 3, 5
3: char b
4: jmp 6
5: char c
6: char d
7: save 1
8: match
";
        assert_eq!(listing("a(?:b|c)d"), expected);
    }

    #[test]
    fn star_with_a_capturing_group() {
        let expected = "\
0: save 0
1: char a
2: split 3, 10
3: save 2
4: split 5, 7
5: char b
6: jmp 8
7: char c
8: save 3
9: jmp 2
10: char d
11: save 1
12: match
";
        assert_eq!(listing("a(b|c)*d"), expected);
    }

    #[test]
    fn three_branches() {
        let expected = "\
0: save 0
1: split 2, 4
2: char a
3: jmp 8
4: split 5, 7
5: char b
6: jmp 8
7: char c
8: save 1
9: match
";
        assert_eq!(listing("a|b|c"), expected);
    }

    #[test]
    fn lazy_star_prefers_the_exit() {
        assert!(listing("a*?").contains("1: split 4, 2\n"));
        assert!(listing("a*").contains("1: split 2, 4\n"));
    }

    #[test]
    fn counted_repetition_is_unrolled() {
        let expected = "\
0: save 0
1: char a
2: char a
3: split 4, 5
4: char a
5: save 1
6: match
";
        assert_eq!(listing("a{2,3}"), expected);
    }

    #[test]
    fn slots_count_the_groups() {
        let prog =
            compile(&parse("(a)(b(c))").unwrap()).unwrap();
        assert_eq!(prog.slots, 8);
    }

    #[test]
    fn non_regular_trees_are_refused() {
        assert_eq!(
            compile(&parse("(a)\\1").unwrap()),
            None
        );
        assert_eq!(
            compile(&parse("a(?=b)").unwrap()),
            None
        );
    }

    #[test]
    fn exercises_in_chapter_5() {
        let expected = "\
0: save 0
1: split 2, 5
2: char a
3: char b
4: jmp 8
5: split 6, 8
6: char c
7: jmp 5
8: save 1
9: match
";
        assert_eq!(listing("ab|c*"), expected);
        let len = |p: &str| {
            compile(&parse(p).unwrap()).unwrap().insts.len()
        };
        assert_eq!(len("a{2,5}"), 11);
        assert_eq!(len("(a{3}){3}"), 18);
    }
}
