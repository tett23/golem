//! 正規表現の再帰下降パーサー（第4章）。
//!
//! 文法（優先順位の低い順）：
//!
//! ```text
//! alt    ::= concat ('|' concat)*
//! concat ::= repeat*
//! repeat ::= atom quant*
//! quant  ::= bounds ('?' | '+')?
//! bounds ::= '*' | '+' | '?' | '{' n (',' m?)? '}'
//! atom   ::= char | '.' | '^' | '$' | class | escape | group
//! group  ::= '(' kind? alt ')'
//! kind   ::= '?:' | '?=' | '?!' | '?<=' | '?<!' | '?>'
//! ```

use crate::ast::{Assertion, Ast, Class};

/// 構文の誤り。`pos` は誤りを見つけた位置（文字の番号）。
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ParseError {
    pub pos: usize,
    pub message: String,
}

type Parsed<T> = Result<T, ParseError>;

pub fn parse(pattern: &str) -> Result<Ast, ParseError> {
    let mut p = Parser {
        chars: pattern.chars().collect(),
        pos: 0,
        groups: 0,
    };
    let ast = p.alt()?;
    match p.peek() {
        None => Ok(ast),
        Some(_) => Err(p.error("対応する ( のない ) です")),
    }
}

/// 読んでいる途中の状態。
struct Parser {
    /// パターンを文字に分けたもの
    chars: Vec<char>,
    /// 次に読む文字の番号
    pos: usize,
    /// これまでに開いた捕獲群の数
    groups: usize,
}

impl Parser {
    fn peek(&self) -> Option<char> {
        self.peek_at(0)
    }

    fn peek_at(&self, k: usize) -> Option<char> {
        self.chars.get(self.pos + k).copied()
    }

    fn bump(&mut self) -> Option<char> {
        let c = self.peek();
        self.pos += usize::from(c.is_some());
        c
    }

    fn eat(&mut self, c: char) -> bool {
        let hit = self.peek() == Some(c);
        self.pos += usize::from(hit);
        hit
    }

    fn looking_at(&self, s: &str) -> bool {
        s.chars()
            .enumerate()
            .all(|(k, c)| self.peek_at(k) == Some(c))
    }

    fn error(&self, message: &str) -> ParseError {
        self.error_at(self.pos, message)
    }

    fn error_at(
        &self,
        pos: usize,
        message: &str,
    ) -> ParseError {
        let message = message.to_string();
        ParseError { pos, message }
    }

    fn alt(&mut self) -> Parsed<Ast> {
        let mut branches = vec![self.concat()?];
        while self.eat('|') {
            branches.push(self.concat()?);
        }
        Ok(match branches.len() {
            1 => branches.pop().unwrap(),
            _ => Ast::Alt(branches),
        })
    }

    fn concat(&mut self) -> Parsed<Ast> {
        let mut items = Vec::new();
        while self
            .peek()
            .is_some_and(|c| c != '|' && c != ')')
        {
            items.push(self.repeat()?);
        }
        Ok(match items.len() {
            0 => Ast::Empty,
            1 => items.pop().unwrap(),
            _ => Ast::Concat(items),
        })
    }

    fn repeat(&mut self) -> Parsed<Ast> {
        let start = self.pos;
        let mut ast = self.atom()?;
        while let Some((min, max)) = self.bounds()? {
            if matches!(ast, Ast::Assert(_)) {
                let m = "表明は繰り返せません";
                return Err(self.error_at(start, m));
            }
            let greedy = !self.eat('?');
            let possessive = greedy && self.eat('+');
            let sub = Box::new(ast);
            ast = Ast::Repeat { sub, min, max, greedy };
            if possessive {
                ast = Ast::Atomic(Box::new(ast));
            }
        }
        Ok(ast)
    }

    fn bounds(&mut self) -> Parsed<Option<Bounds>> {
        let bounds = match self.peek() {
            Some('*') => (0, None),
            Some('+') => (1, None),
            Some('?') => (0, Some(1)),
            Some('{')
                if self
                    .peek_at(1)
                    .is_some_and(is_digit) =>
            {
                return self.counted().map(Some);
            }
            _ => return Ok(None),
        };
        self.bump();
        Ok(Some(bounds))
    }

    /// `{n}`、`{n,}`、`{n,m}` を読む。
    fn counted(&mut self) -> Parsed<Bounds> {
        self.bump();
        let min = self.number()?;
        let max = if !self.eat(',') {
            Some(min)
        } else if self.peek() == Some('}') {
            None
        } else {
            Some(self.number()?)
        };
        if !self.eat('}') {
            return Err(self.error("} がありません"));
        }
        match max {
            Some(m) if m < min => {
                Err(self.error("上限が下限より小さいです"))
            }
            _ => Ok((min, max)),
        }
    }

    fn number(&mut self) -> Parsed<u32> {
        let start = self.pos;
        while self.peek().is_some_and(is_digit) {
            self.bump();
        }
        let digits: String =
            self.chars[start..self.pos].iter().collect();
        digits.parse().map_err(|_| {
            self.error_at(start, "数を読めません")
        })
    }

    fn atom(&mut self) -> Parsed<Ast> {
        let Some(c) = self.bump() else {
            return Err(
                self.error("式が途中で終わっています")
            );
        };
        match c {
            '.' => Ok(Ast::Class(Class::any_but_newline())),
            '^' => Ok(Ast::Assert(Assertion::Start)),
            '$' => Ok(Ast::Assert(Assertion::End)),
            '[' => self.class(),
            '\\' => self.escape(),
            '(' => self.group(),
            '*' | '+' | '?' => {
                let m = "繰り返す対象がありません";
                Err(self.error_at(self.pos - 1, m))
            }
            c => Ok(Ast::Literal(c)),
        }
    }

    fn group(&mut self) -> Parsed<Ast> {
        const KINDS: [&str; 6] =
            ["?:", "?=", "?!", "?<=", "?<!", "?>"];
        let kind =
            KINDS.into_iter().find(|k| self.looking_at(k));
        self.pos += kind.map_or(0, str::len);
        let index = kind.is_none().then(|| {
            self.groups += 1;
            self.groups
        });
        let sub = Box::new(self.alt()?);
        if !self.eat(')') {
            return Err(
                self.error(") で閉じていない群です")
            );
        }
        Ok(match kind {
            Some("?=") => look(sub, true, false),
            Some("?!") => look(sub, true, true),
            Some("?<=") => look(sub, false, false),
            Some("?<!") => look(sub, false, true),
            Some("?>") => Ast::Atomic(sub),
            _ => Ast::Group { sub, index },
        })
    }

    fn escape(&mut self) -> Parsed<Ast> {
        let Some(c) = self.bump() else {
            return Err(
                self.error("\\ で式が終わっています")
            );
        };
        Ok(match c {
            'b' => Ast::Assert(Assertion::WordBoundary),
            'B' => Ast::Assert(Assertion::NotWordBoundary),
            '1'..='9' => {
                Ast::Backref(c as usize - '0' as usize)
            }
            c => match class_escape(c) {
                Some(class) => Ast::Class(class),
                None => Ast::Literal(literal_escape(c)),
            },
        })
    }

    /// `[` の次から、対応する `]` までを読む。
    fn class(&mut self) -> Parsed<Ast> {
        let negated = self.eat('^');
        let mut ranges = Vec::new();
        loop {
            // 先頭の ] は、クラスを閉じずに文字として読む
            let first = ranges.is_empty();
            match self.peek() {
                Some(']') if !first => break,
                _ => ranges.extend(self.class_range()?),
            }
        }
        self.bump();
        Ok(Ast::Class(Class::new(ranges, negated)))
    }

    /// クラスの一項目（`a`、`a-z`、`\d` など）を
    /// 範囲の並びにする。
    fn class_range(
        &mut self,
    ) -> Result<Vec<(char, char)>, ParseError> {
        let lo = match self.class_item()? {
            Item::Set(class) => return Ok(expand(&class)),
            Item::Char(c) => c,
        };
        // a- のあとが ] なら、- はただの文字
        let range = self.peek() == Some('-')
            && !matches!(self.peek_at(1), Some(']') | None);
        if !range {
            return Ok(vec![(lo, lo)]);
        }
        self.bump();
        let hi = match self.class_item()? {
            Item::Char(c) => c,
            Item::Set(_) => {
                return Err(self
                    .error("範囲の端にクラスがあります"));
            }
        };
        if hi < lo {
            return Err(self.error("範囲の両端が逆順です"));
        }
        Ok(vec![(lo, hi)])
    }

    fn class_item(&mut self) -> Parsed<Item> {
        let unclosed = "] で閉じていない文字クラスです";
        match self.bump() {
            None => Err(self.error(unclosed)),
            Some('\\') => {
                let Some(e) = self.bump() else {
                    return Err(self.error(unclosed));
                };
                Ok(match class_escape(e) {
                    Some(class) => Item::Set(class),
                    None => Item::Char(literal_escape(e)),
                })
            }
            Some(c) => Ok(Item::Char(c)),
        }
    }
}

/// 繰り返しの回数の下限と上限。上限の `None` は無限を表す。
type Bounds = (u32, Option<u32>);

/// 文字クラスの中の一文字か、`\d` のようなクラス。
enum Item {
    Char(char),
    Set(Class),
}

fn look(sub: Box<Ast>, ahead: bool, negate: bool) -> Ast {
    Ast::Look { sub, ahead, negate }
}

fn is_digit(c: char) -> bool {
    c.is_ascii_digit()
}

/// `\d`、`\w`、`\s` とその補集合。ASCII の範囲だけを扱う。
fn class_escape(c: char) -> Option<Class> {
    let digit = vec![('0', '9')];
    let word = vec![
        ('0', '9'),
        ('A', 'Z'),
        ('_', '_'),
        ('a', 'z'),
    ];
    let space = vec![('\t', '\r'), (' ', ' ')];
    match c {
        'd' => Some(Class::new(digit, false)),
        'D' => Some(Class::new(digit, true)),
        'w' => Some(Class::new(word, false)),
        'W' => Some(Class::new(word, true)),
        's' => Some(Class::new(space, false)),
        'S' => Some(Class::new(space, true)),
        _ => None,
    }
}

fn literal_escape(c: char) -> char {
    match c {
        'n' => '\n',
        't' => '\t',
        'r' => '\r',
        other => other,
    }
}

/// 否定のクラスを、否定のない範囲の並びに直す
/// （`[\D_]` のため）。端はどれも ASCII なので、
/// サロゲートの穴を気にしなくてよい。
fn expand(class: &Class) -> Vec<(char, char)> {
    if !class.negated {
        return class.ranges.clone();
    }
    let mut sorted = class.ranges.clone();
    sorted.sort();
    let mut out = Vec::new();
    let mut next = 0u32; // まだ覆っていない最小の符号位置
    for (lo, hi) in sorted {
        if next < lo as u32 {
            out.push((
                to_char(next),
                to_char(lo as u32 - 1),
            ));
        }
        next = next.max(hi as u32 + 1);
    }
    if next <= char::MAX as u32 {
        out.push((to_char(next), char::MAX));
    }
    out
}

fn to_char(u: u32) -> char {
    char::from_u32(u).expect("ASCII の端から作った符号位置")
}

#[cfg(test)]
mod tests {
    use super::*;

    fn lit(c: char) -> Ast {
        Ast::Literal(c)
    }

    fn rep(
        c: char,
        min: u32,
        max: Option<u32>,
        greedy: bool,
    ) -> Ast {
        let sub = Box::new(lit(c));
        Ast::Repeat { sub, min, max, greedy }
    }

    #[test]
    fn precedence_of_alternation_and_concatenation() {
        let ab = Ast::Concat(vec![lit('a'), lit('b')]);
        assert_eq!(
            parse("ab|c").unwrap(),
            Ast::Alt(vec![ab, lit('c')])
        );
    }

    #[test]
    fn star_binds_tighter_than_concatenation() {
        let b_star = rep('b', 0, None, true);
        let tree = Ast::Concat(vec![lit('a'), b_star]);
        assert_eq!(parse("ab*").unwrap(), tree);
    }

    #[test]
    fn the_tree_of_a_b_or_c_star_d() {
        let alt = Ast::Alt(vec![lit('b'), lit('c')]);
        let group = Ast::Group {
            sub: Box::new(alt),
            index: Some(1),
        };
        let sub = Box::new(group);
        let star = Ast::Repeat {
            sub,
            min: 0,
            max: None,
            greedy: true,
        };
        let tree =
            Ast::Concat(vec![lit('a'), star, lit('d')]);
        assert_eq!(parse("a(b|c)*d").unwrap(), tree);
    }

    #[test]
    fn empty_branches() {
        assert_eq!(parse("").unwrap(), Ast::Empty);
        let tree = Ast::Alt(vec![lit('a'), Ast::Empty]);
        assert_eq!(parse("a|").unwrap(), tree);
    }

    #[test]
    fn counted_and_lazy_repetition() {
        assert_eq!(
            parse("a{2,3}?").unwrap(),
            rep('a', 2, Some(3), false)
        );
        assert_eq!(
            parse("a{2,}").unwrap(),
            rep('a', 2, None, true)
        );
        assert_eq!(
            parse("a{3}").unwrap(),
            rep('a', 3, Some(3), true)
        );
        assert_eq!(
            parse("a??").unwrap(),
            rep('a', 0, Some(1), false)
        );
    }

    #[test]
    fn a_brace_without_a_digit_is_a_literal() {
        let tree =
            Ast::Concat(vec![lit('a'), lit('{'), lit('x')]);
        assert_eq!(parse("a{x").unwrap(), tree);
    }

    #[test]
    fn possessive_quantifiers_become_atomic_groups() {
        assert_eq!(
            parse("a*+").unwrap(),
            parse("(?>a*)").unwrap()
        );
        assert_eq!(
            parse("a?+b").unwrap(),
            parse("(?>a?)b").unwrap()
        );
    }

    #[test]
    fn groups_are_numbered_by_their_open_parenthesis() {
        let ast = parse("((a)|(b))(?:c)").unwrap();
        assert_eq!(ast.capture_count(), 3);
        let group = |i, sub| Ast::Group {
            sub: Box::new(sub),
            index: i,
        };
        let inner = Ast::Alt(vec![
            group(Some(2), lit('a')),
            group(Some(3), lit('b')),
        ]);
        let tree = Ast::Concat(vec![
            group(Some(1), inner),
            group(None, lit('c')),
        ]);
        assert_eq!(ast, tree);
    }

    #[test]
    fn classes_with_ranges_and_negation() {
        let class = |r, n| Ast::Class(Class::new(r, n));
        let not_a_to_c = class(vec![('a', 'c')], true);
        assert_eq!(parse("[^a-c]").unwrap(), not_a_to_c);
        let bracket_a =
            class(vec![(']', ']'), ('a', 'a')], false);
        assert_eq!(parse("[]a]").unwrap(), bracket_a);
        let a_dash =
            class(vec![('a', 'a'), ('-', '-')], false);
        assert_eq!(parse("[a-]").unwrap(), a_dash);
    }

    #[test]
    fn non_regular_extensions_are_marked() {
        assert!(
            parse("(a)\\1").unwrap().capture_count() == 1
        );
        assert!(!parse("(a)\\1").unwrap().is_regular());
        assert!(!parse("a(?=b)").unwrap().is_regular());
        assert!(!parse("(?<!a)b").unwrap().is_regular());
        assert!(!parse("(?>a+)b").unwrap().is_regular());
        assert!(parse("(a|b)*abb").unwrap().is_regular());
    }

    #[test]
    fn errors_carry_a_position() {
        assert_eq!(parse("(ab").unwrap_err().pos, 3);
        assert_eq!(parse("ab)").unwrap_err().pos, 2);
        assert_eq!(parse("a|*b").unwrap_err().pos, 2);
        assert_eq!(parse("^*").unwrap_err().pos, 0);
        assert_eq!(parse("a{3,2}").unwrap_err().pos, 6);
        assert!(parse("*a").is_err());
        assert!(parse("a{2").is_err());
        assert!(parse("[b-a]").is_err());
        assert!(parse("[ab").is_err());
        assert!(parse("a\\").is_err());
    }

    #[test]
    fn error_messages_in_the_book() {
        let cases = [
            ("(ab", 3, ") で閉じていない群です"),
            ("ab)", 2, "対応する ( のない ) です"),
            ("a|*b", 2, "繰り返す対象がありません"),
            ("^*", 0, "表明は繰り返せません"),
            ("a{3,2}", 6, "上限が下限より小さいです"),
            ("[b-a]", 4, "範囲の両端が逆順です"),
            ("[ab", 3, "] で閉じていない文字クラスです"),
        ];
        for (pattern, pos, message) in cases {
            let e = parse(pattern).unwrap_err();
            assert_eq!(
                (e.pos, e.message.as_str()),
                (pos, message)
            );
        }
    }

    #[test]
    fn escaped_classes_inside_brackets() {
        let Ast::Class(digit) = parse("[\\d_]").unwrap()
        else {
            panic!()
        };
        assert!(digit.contains('7') && digit.contains('_'));
        assert!(!digit.contains('a'));
        let Ast::Class(other) = parse("[\\D]").unwrap()
        else {
            panic!()
        };
        assert!(
            !other.contains('7') && other.contains('a')
        );
        assert!(other.contains('あ'));
    }
}
