//! 正規表現の構文木。
//!
//! 第4章のパーサーがこの木を作り、
//! 第5章からのエンジンがこの木を読む。
//! 正規でない拡張（後方参照、先読みと後読み、アトミックな群）
//! も同じ木に載せ、
//! それを受け付けないエンジンは `Ast::is_regular` で断る。

/// 文字の範囲の並びで表した文字クラス。
/// `negated` なら補集合を表す。
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Class {
    pub ranges: Vec<(char, char)>,
    pub negated: bool,
}

impl Class {
    pub fn new(
        ranges: Vec<(char, char)>,
        negated: bool,
    ) -> Class {
        Class { ranges, negated }
    }

    /// `.` は改行を除くすべての文字である。
    pub fn any_but_newline() -> Class {
        Class::new(vec![('\n', '\n')], true)
    }

    pub fn contains(&self, c: char) -> bool {
        self.ranges
            .iter()
            .any(|&(lo, hi)| lo <= c && c <= hi)
            != self.negated
    }
}

/// 位置についての表明。文字を消費しない。
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Assertion {
    /// `^`：入力の先頭
    Start,
    /// `$`：入力の末尾
    End,
    /// `\b`：語の境界
    WordBoundary,
    /// `\B`：語の境界でない位置
    NotWordBoundary,
}

/// 正規表現の構文木。
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Ast {
    /// 空文字列に一致する
    Empty,
    /// 一文字
    Literal(char),
    Class(Class),
    Concat(Vec<Ast>),
    Alt(Vec<Ast>),
    /// `min` 回以上 `max` 回以下の繰り返し。
    /// `max` が `None` なら上限なし。
    Repeat {
        sub: Box<Ast>,
        min: u32,
        max: Option<u32>,
        greedy: bool,
    },
    /// 群。`index` が `Some(i)` なら i 番の捕獲群。
    Group {
        sub: Box<Ast>,
        index: Option<usize>,
    },
    Assert(Assertion),
    /// 正規でない拡張：`\1` などの後方参照
    Backref(usize),
    /// 正規でない拡張：`(?=…)`、`(?!…)`、`(?<=…)`、`(?<!…)`
    Look {
        sub: Box<Ast>,
        ahead: bool,
        negate: bool,
    },
    /// 正規でない拡張：`(?>…)`
    Atomic(Box<Ast>),
}

impl Ast {
    /// 後方参照、先読みと後読み、アトミックな群を
    /// 含まなければ真。有限オートマトンで扱えるのは、
    /// この述語が真の木だけである。
    pub fn is_regular(&self) -> bool {
        match self {
            Ast::Empty
            | Ast::Literal(_)
            | Ast::Class(_)
            | Ast::Assert(_) => true,
            Ast::Concat(xs) | Ast::Alt(xs) => {
                xs.iter().all(Ast::is_regular)
            }
            Ast::Repeat { sub, .. }
            | Ast::Group { sub, .. } => sub.is_regular(),
            Ast::Backref(_)
            | Ast::Look { .. }
            | Ast::Atomic(_) => false,
        }
    }

    /// 捕獲群の数。
    pub fn capture_count(&self) -> usize {
        match self {
            Ast::Empty
            | Ast::Literal(_)
            | Ast::Class(_)
            | Ast::Assert(_)
            | Ast::Backref(_) => 0,
            Ast::Concat(xs) | Ast::Alt(xs) => {
                xs.iter().map(Ast::capture_count).sum()
            }
            Ast::Repeat { sub, .. }
            | Ast::Look { sub, .. }
            | Ast::Atomic(sub) => sub.capture_count(),
            Ast::Group { sub, index } => {
                sub.capture_count()
                    + usize::from(index.is_some())
            }
        }
    }
}
