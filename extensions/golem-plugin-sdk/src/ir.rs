//! The semantic IR of modules/golem-doc/schema/golem-doc.cddl as Rust
//! types. The parts a plugin edits (inlines, paragraphs, headings, lists,
//! definition lists, tables) are typed; the rest is kept as the CBOR
//! value it came in as and written back unchanged (`BlockBody::Other`,
//! the heading attributes, deferred expressions).

use crate::cbor::{DecodeError, Value};

/// The ABI version this crate speaks (golem-plugin ADR 0001, docs/adr/0052).
pub const ABI_VERSION: u32 = 9;

/// A length in sp, the unit of lengths of Golem (golem-syntax's `Sp`):
/// the `sp` of an aki.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct Sp(pub u64);

/// `span = [file, start, end]`: byte offsets of a source file.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct Span {
    pub file: u64,
    pub start: u64,
    pub end: u64,
}

/// The kind of a segment of the origins of a text (root ADR 0609).
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum SegmentKind {
    /// 0: the characters are written verbatim; each maps to its own UTF-8
    /// bytes inside the span of the segment.
    OneToOne,
    /// 1: one character made from one token (an escape such as `\#`); it
    /// maps to the whole span.
    Token,
    /// 2: characters with no token of their own; each maps to the whole span.
    Node,
}

/// `segment = [kind, count, span]`: `count` characters of a text and the
/// source they map to (root ADR 0609).
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct Segment {
    pub kind: SegmentKind,
    pub count: u64,
    pub span: Span,
}

/// `origins = [* segment]`: the table from the characters of a text to the
/// source (root ADR 0609). The counts of the segments add up to the number
/// of characters of the text.
#[derive(Clone, Debug, PartialEq, Eq, Hash, Default)]
pub struct Origins(pub Vec<Segment>);

/// Why [`Inline::span_of`] has no span (root ADR 0609).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SpanOfError {
    /// the start is after the end
    StartAfterEnd { start: usize, end: usize },
    /// the end is past the number of characters of the text
    EndPastText { end: usize, len: usize },
}

/// What a ruby holds (root ADR 0511): its base, its reading, the reading
/// on the other side when it has one, and its overrides, kept as the host
/// wrote them.
#[derive(Clone, Debug, PartialEq)]
pub struct RubyAnnotation {
    pub base: Vec<Inline>,
    pub reading: String,
    pub other_reading: Option<String>,
    pub options: Value,
}

impl RubyAnnotation {
    /// A ruby of a base and a reading, with the overrides of the style.
    pub fn new(base: Vec<Inline>, reading: String) -> Self {
        RubyAnnotation { base, reading, other_reading: None, options: default_ruby_options() }
    }
}

/// The overrides of a ruby that keep the choices of the style: before, both
/// overhang sides, no size, no alignment, no kenten.
pub fn default_ruby_options() -> Value {
    Value::Array(vec![Value::Int(0), Value::Int(3), Value::Null, Value::Null, Value::Array(vec![]), Value::Array(vec![])])
}

/// A string paired with its UTF-8 byte span in a source file (root ADR 0701).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct LocatedText {
    pub span: Span,
    pub text: String,
}

/// The source of a figure: an image file path/URI or a TikZ fence (root ADR 0701).
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum FigureSource {
    File(String),
    Tikz {
        body: Vec<LocatedText>,
        options: Option<LocatedText>,
    },
}

/// A reduced rational with an int64 numerator and positive int64 denominator.
/// Number values use CBOR tag 30, including integral values.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Rational {
    numerator: i64,
    denominator: i64,
}

impl Rational {
    pub fn new(numerator: i64, denominator: i64) -> Option<Self> {
        if denominator == 0 { return None; }
        let mut n = numerator as i128;
        let mut d = denominator as i128;
        if d < 0 { n = -n; d = -d; }
        let (mut a, mut b) = (n.abs(), d);
        while b != 0 { (a, b) = (b, a % b); }
        n /= a;
        d /= a;
        Some(Self { numerator: i64::try_from(n).ok()?, denominator: i64::try_from(d).ok()? })
    }
    pub fn numerator(self) -> i64 { self.numerator }
    pub fn denominator(self) -> i64 { self.denominator }
}

impl From<i64> for Rational {
    fn from(numerator: i64) -> Self { Self { numerator, denominator: 1 } }
}

impl std::fmt::Display for Rational {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        if self.denominator == 1 { write!(f, "{}", self.numerator) }
        else { write!(f, "{}/{}", self.numerator, self.denominator) }
    }
}

fn rational_value(q: Rational) -> Value {
    Value::Tag(30, Box::new(Value::Array(vec![int(q.numerator), int(q.denominator)])))
}

fn rational_of(value: &Value) -> R<Rational> {
    if let Value::Tag(30, pair) = value {
        if let Value::Array(pair) = &**pair {
            if let [n, d] = pair.as_slice() {
                let (n, d) = (i64_of(n)?, i64_of(d)?);
                if d > 0 {
                    if let Some(q) = Rational::new(n, d) {
                        if (q.numerator, q.denominator) == (n, d) { return Ok(q); }
                    }
                }
            }
        }
    }
    Err(DecodeError::Shape("canonical rational"))
}

/// `number-style = 0..2`
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum NumberStyle {
    Kanji,
    KanjiDigits,
}

/// The distinct payloads of the common tate-chu-yoko inline (root ADR 0479).
#[derive(Clone, Debug, PartialEq)]
pub enum TcyContent {
    Literal(String),
    Number(Rational),
}

fn tcy_value(content: &TcyContent) -> Value {
    match content {
        TcyContent::Literal(s) => Value::Array(vec![int(0u8), text(s)]),
        TcyContent::Number(q) => Value::Array(vec![int(1u8), rational_value(*q)]),
    }
}

fn tcy_of(value: &Value) -> R<TcyContent> {
    match arr(value)? {
        [tag, s] if u64_of(tag)? == 0 => Ok(TcyContent::Literal(text_of(s)?)),
        [tag, q] if u64_of(tag)? == 1 => Ok(TcyContent::Number(rational_of(q)?)),
        _ => Err(DecodeError::Shape("tcy content")),
    }
}

/// `ref-kind = 0..4`; the last two are `[ref-number]` with `form=full` and `form=bare` (root ADR 0851)
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum RefKind {
    Number,
    Title,
    Page,
    NumberFull,
    NumberBare,
}

/// A value of a key of `StyleRef`: a word (`0`) or a string (`1`) (root ADR 0467).
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum StyleValue {
    Word(String),
    String(String),
}

/// A paragraph style reference (root ADR 0467).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct StyleRef {
    pub name: String,
    pub keys: Vec<(String, StyleValue)>,
}

impl StyleRef {
    pub fn named(name: impl Into<String>) -> Self {
        Self { name: name.into(), keys: vec![] }
    }
}

/// A structured math expression in the semantic IR (root ADR 0700).
#[derive(Clone, Debug, PartialEq)]
pub enum MathExpr {
    /// 0
    Atom(String),
    /// 1
    Seq(Vec<MathExpr>),
    /// 2
    Op { operation: String, args: Vec<MathExpr> },
    /// 3
    Script { base: Box<MathExpr>, sub: Option<Box<MathExpr>>, sup: Option<Box<MathExpr>> },
    /// 4
    Matrix { environment: String, rows: Vec<Vec<MathExpr>> },
}

/// A row of a display math block (root ADR 0700, root ADR 0702).
#[derive(Clone, Debug, PartialEq)]
pub struct MathRow {
    pub span: Span,
    pub source: String,
    pub cells: Vec<MathExpr>,
    pub numbered: bool,
    pub tag: Option<String>,
    pub label: Option<String>,
}

/// The head of a theorem paragraph (root ADR 0700).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct TheoremHead {
    pub name: String,
    pub number: Option<String>,
    pub qed: bool,
}

/// The kind of the box of a regex style (root ADR 0661).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BoxKind {
    Fit,
    Tcy,
}

/// How a unit is spaced from its neighbours (root ADR 0602).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum UnitClass {
    Ideograph,
    Western,
}

/// How a unit is set in vertical lines (root ADR 0602).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum UnitVertical {
    Sideways,
    Upright,
}

/// The size of a hidden inline (root ADR 0589).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum HideSize {
    Zw(Rational),
    Sp(Sp),
}

/// The side of a quotation mark (root ADR 0631).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum QuoteSide {
    Opening,
    Closing,
}

/// An inline of the IR, with its tag in the CDDL.
#[derive(Clone, Debug, PartialEq)]
pub enum Inline {
    /// 0: a text, with the origins of its characters when the host gave
    /// them (root ADR 0609); `None` maps every character to `span`.
    Text { span: Span, text: String, origins: Option<Origins> },
    /// 4; its base holds no ruby (root ADR 0511)
    Ruby { span: Span, ruby: RubyAnnotation },
    /// 5
    Kenten { span: Span, shape: Option<String>, body: Vec<Inline> },
    /// 6
    Color { span: Span, swatch: String, body: Vec<Inline> },
    /// 7
    CharStyle { span: Span, style: String, body: Vec<Inline> },
    /// 8
    Tcy { span: Span, content: TcyContent },
    /// 26 (root ADR 0380)
    Warichu { span: Span, text: String },
    /// 27 (root ADR 0380)
    Upright { span: Span, text: String },
    /// 9
    Number { span: Span, value: Rational, style: Option<NumberStyle> },
    /// 10
    Ref { span: Span, kind: RefKind, label: String },
    /// 11: the expression as it came in; a plugin may only pass it on
    Deferred { span: Span, expr: Value },
    /// 23 (docs/adr/0263): the body is paragraphs without a paragraph style; the label after it, if any (root ADR 0422)
    Note { span: Span, number: u64, label: Option<String>, body: Vec<Block> },
    /// 24 (docs/adr/0263): the body is one paragraph without a paragraph style; a label as a note
    Sidenote { span: Span, number: u64, label: Option<String>, body: Vec<Block> },
    /// 26 (root ADR 0412): an endnote; the body is paragraphs without a paragraph style; a label as a note
    Endnote { span: Span, number: u64, label: Option<String>, body: Vec<Block> },
    /// 14: the kind is a point, an end of a range or a reference (docs/adr/0265); a term has the inlines of the text,
    /// without a note, an index mark, a citation, a reference, a channel item or a line break (root ADR 0789)
    IndexMark { span: Span, terms: Vec<Vec<Inline>>, readings: Vec<String>, kind: IndexKind },
    /// 25 (docs/adr/0266): one item or more, their keys distinct; 15 is retired
    Cite { span: Span, items: Vec<CiteItem> },
    /// 16
    ProofComment { span: Span, text: String },
    /// 17
    LineBreak { span: Span },
    /// 18: zw as numerator and denominator, or sp; exactly one
    Aki { span: Span, zw: Option<(u64, u64)>, sp: Option<Sp> },
    /// 19 (golem-doc ADR 0007)
    ChannelItem { span: Span, channel: String, key: Option<String>, reading: Option<String>, body: Vec<Inline> },
    /// 20: a link to an external URL, as written (docs/adr ADR 0182)
    Link { span: Span, uri: String, body: Vec<Inline> },
    /// 21: a language span, the tag as written (docs/adr ADR 0187)
    Lang { span: Span, lang: String, body: Vec<Inline> },
    /// 29: a space that fills the line (root ADR 0491)
    Fill { span: Span },
    /// 30: a phrase spread over a width, zw as numerator and denominator, or sp; exactly one (root ADR 0491)
    Distribute { span: Span, zw: Option<(u64, u64)>, sp: Option<Sp>, body: Vec<Inline> },
    /// 31: a manual kern in zw (root ADR 0551)
    Kern { span: Span, amount: Rational },
    /// 32: one source scalar, its requested variation selector and the text of the Web without the glyph, if any (root ADR 0582)
    VariationGlyph { span: Span, base: char, selector: char, fallback: Option<String> },
    /// 33: the selected CID, font role and collection, with their source spans
    DirectCid { span: Span, cid: (Span, u64), role: (Span, String), collection: (Span, String), fallback: String },
    /// 34: OpenType feature overrides for a scope, and the text of the Web without them, if any
    OpenTypeFeatures { span: Span, features: Vec<(Span, String)>, body: Vec<Inline>, fallback: Option<String> },
    /// 35: a variable font instance and axis overrides for a scope
    FontAxes { span: Span, instance: Option<(Span, String)>, axes: Vec<(Span, String, Rational)>, body: Vec<Inline> },
    /// 36: the box of a regex style, its kind, its width in em and its inner tracking (root ADR 0661)
    Boxed { span: Span, kind: BoxKind, width: Rational, tracking: Option<i64>, body: Vec<Inline> },
    /// 38: the fallback fonts of a scope, each an output target and a font role with its source span (root ADR 0587)
    FontFallback { span: Span, roles: Vec<(String, (Span, String))>, body: Vec<Inline> },
    /// 39: a scope whose glyphs are outlines in the PDF (root ADR 0588)
    Outlined { span: Span, body: Vec<Inline> },
    /// 40: a string set as one unit (root ADR 0602)
    Unit { span: Span, font: Option<String>, class: UnitClass, vertical: UnitVertical, alt: Option<String>, text: String },
    /// 48: a blank of a size in the place of hidden text (root ADR 0589)
    Hide { span: Span, size: HideSize },
    /// 49: a quotation mark placed by `[q]` (root ADR 0631)
    QuoteMark { span: Span, side: QuoteSide, text: String },
    /// 50: a table cell joined to the cell on its left, the only inline of the cell (root ADR 0636)
    JoinLeft { span: Span },
    /// 51: a table cell joined to the cell above it, the only inline of the cell (root ADR 0636)
    JoinUp { span: Span },
    /// 37: an inline math expression (root ADR 0700, root ADR 0723)
    MathInline { span: Span, source: String, expr: MathExpr },
    /// 52: a displayed formula inside a paragraph, only at the top of
    /// `BlockBody::Paragraph` and `BlockBody::Theorem` (root ADR 0783)
    DisplayMath { span: Span, label: Option<String>, source: String, environment: String, rows: Vec<MathRow> },
    /// 53: a picture of TikZ in the line, with its alternative text and the
    /// same body and options as `FigureSource::Tikz` (root ADR 0786)
    TikzInline { span: Span, alt: String, body: Vec<LocatedText>, options: Option<LocatedText> },
}

/// The spans the characters of a text map to, one per character.
fn char_spans(span: Span, text: &str, origins: &Option<Origins>) -> Vec<Span> {
    match origins {
        None => text.chars().map(|_| span).collect(),
        Some(Origins(segments)) => {
            let mut chars = text.chars();
            segments
                .iter()
                .flat_map(|g| {
                    let mut at = g.span.start;
                    (0..g.count)
                        .map(|_| {
                            let n = chars.next().map_or(0, |c| c.len_utf8() as u64);
                            match g.kind {
                                SegmentKind::OneToOne => {
                                    let s = Span { start: at, end: at + n, ..g.span };
                                    at += n;
                                    s
                                }
                                SegmentKind::Token | SegmentKind::Node => g.span,
                            }
                        })
                        .collect::<Vec<_>>()
                })
                .collect()
        }
    }
}

impl Inline {
    /// The span the characters `s..e` of a text map to, as Emet's
    /// `Inline.spanOf` (root ADR 0609): from the smallest start to the
    /// largest end of the spans of those characters. When `s == e` it is a
    /// zero-length span at the start of character `s`, at the end of the
    /// last character when `s` is the length, or at the start of the span
    /// of the text when the text is empty. An inline that is not a text
    /// gives its span.
    pub fn span_of(&self, s: usize, e: usize) -> Result<Span, SpanOfError> {
        let Inline::Text { span, text, origins } = self else {
            return Ok(self.span());
        };
        let spans = char_spans(*span, text, origins);
        let n = spans.len();
        if s > e {
            return Err(SpanOfError::StartAfterEnd { start: s, end: e });
        }
        if e > n {
            return Err(SpanOfError::EndPastText { end: e, len: n });
        }
        let point = |file: u64, at: u64| Span { file, start: at, end: at };
        Ok(if s < e {
            let xs = &spans[s..e];
            Span { file: xs[0].file, start: xs.iter().map(|x| x.start).min().unwrap_or(0), end: xs.iter().map(|x| x.end).max().unwrap_or(0) }
        } else if s < n {
            point(spans[s].file, spans[s].start)
        } else if n > 0 {
            point(spans[n - 1].file, spans[n - 1].end)
        } else {
            point(span.file, span.start)
        })
    }

    pub fn span(&self) -> Span {
        match self {
            Inline::Text { span, .. }
            | Inline::Ruby { span, .. }
            | Inline::Kenten { span, .. }
            | Inline::Color { span, .. }
            | Inline::CharStyle { span, .. }
            | Inline::Tcy { span, .. }
            | Inline::Warichu { span, .. }
            | Inline::Upright { span, .. }
            | Inline::Number { span, .. }
            | Inline::Ref { span, .. }
            | Inline::Deferred { span, .. }
            | Inline::Note { span, .. }
            | Inline::Sidenote { span, .. }
            | Inline::Endnote { span, .. }
            | Inline::IndexMark { span, .. }
            | Inline::Cite { span, .. }
            | Inline::ProofComment { span, .. }
            | Inline::LineBreak { span }
            | Inline::Aki { span, .. }
            | Inline::ChannelItem { span, .. }
            | Inline::Link { span, .. }
            | Inline::Lang { span, .. }
            | Inline::VariationGlyph { span, .. }
            | Inline::DirectCid { span, .. }
            | Inline::OpenTypeFeatures { span, .. }
            | Inline::FontAxes { span, .. }
            | Inline::Fill { span }
            | Inline::Distribute { span, .. }
            | Inline::Kern { span, .. }
            | Inline::Boxed { span, .. }
            | Inline::FontFallback { span, .. }
            | Inline::Outlined { span, .. }
            | Inline::Unit { span, .. }
            | Inline::Hide { span, .. }
            | Inline::QuoteMark { span, .. }
            | Inline::JoinLeft { span }
            | Inline::JoinUp { span }
            | Inline::MathInline { span, .. }
            | Inline::DisplayMath { span, .. }
            | Inline::TikzInline { span, .. } => *span,
        }
    }
}

/// The source form of a citation (root ADR 0470), before the style is selected.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum CitationForm {
    #[default]
    Normal,
    Year,
}

/// An item of a citation: its key, locator, literal affixes and explicit form.
#[derive(Clone, Debug, PartialEq)]
pub struct CiteItem {
    pub key: String,
    pub locator: Option<Locator>,
    pub prefix: Vec<Inline>,
    pub suffix: Vec<Inline>,
    pub form: CitationForm,
}

impl CiteItem {
    /// An item of a key alone.
    pub fn key(key: impl Into<String>) -> CiteItem {
        CiteItem { key: key.into(), locator: None, prefix: vec![], suffix: vec![], form: CitationForm::Normal }
    }
}

/// Where in the cited work: a CSL locator term ("page", "chapter", ...) and its value.
#[derive(Clone, Debug, PartialEq)]
pub struct Locator {
    pub label: String,
    pub value: LocatorValue,
}

#[derive(Clone, Debug, PartialEq)]
pub enum LocatorValue {
    Number(u64),
    Range(u64, u64),
    Text(String),
}

/// The kind of an index mark (docs/adr/0265): a page, the begin or the end
/// of a range, or a reference to the terms (one level or two) of another entry.
#[derive(Clone, Debug, PartialEq)]
pub enum IndexKind {
    Point,
    RangeBegin,
    RangeEnd,
    See(SeeKind, Vec<String>),
}

/// The kind of a reference (docs/adr/0265): by the pages of the entry,
/// see alone, or see also.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SeeKind {
    Auto,
    Only,
    Also,
}

#[derive(Clone, Debug, PartialEq)]
pub struct ListItem {
    pub number: Option<u64>,
    pub blocks: Vec<Block>,
}

#[derive(Clone, Debug, PartialEq)]
pub struct DefGroup {
    pub terms: Vec<Vec<Inline>>,
    pub defs: Vec<Vec<Block>>,
}

#[derive(Clone, Debug, PartialEq)]
pub enum BlockBody {
    /// 1: level 1..6 (docs/adr/0188), the attributes as they came in
    Heading { level: u8, attrs: Value, inlines: Vec<Inline> },
    /// 2
    BulletList(Vec<ListItem>),
    /// 3
    OrderedList(Vec<ListItem>),
    /// 4
    DefList(Vec<DefGroup>),
    /// 14 (docs/adr/0262): alignments 0..3, the widths of the columns as
    /// they came in (`[]` is every column auto), the caption, whether a
    /// table with a caption goes without a number, the paragraph style of
    /// the cells (none for table), the header row and the rows of cells
    Table {
        alignments: Vec<u8>,
        widths: Vec<Value>,
        caption: Option<Vec<Inline>>,
        nonumber: bool,
        style: Option<String>,
        header: Vec<Vec<Inline>>,
        rows: Vec<Vec<Vec<Inline>>>,
    },
    /// 10: the paragraph style, none for body
    Paragraph { style: Option<String>, inlines: Vec<Inline> },
    /// 37: display math block (root ADR 0700)
    MathBlock { source: String, environment: String, rows: Vec<MathRow> },
    /// 38: theorem paragraph (root ADR 0700)
    Theorem { style: StyleRef, head: TheoremHead, inlines: Vec<Inline> },
    /// any other body (code, figure, channel output, break, page control,
    /// blank lines) as it came in: `[tag, ...]`
    Other(Value),
}

#[derive(Clone, Debug, PartialEq)]
pub struct Block {
    pub span: Span,
    pub label: Option<String>,
    /// the language of the block, as written with @lang (docs/adr ADR 0187)
    pub lang: Option<String>,
    pub body: BlockBody,
}

/// `document = [abi-version, file, blocks]`
#[derive(Clone, Debug, PartialEq)]
pub struct Document {
    pub file: u64,
    pub blocks: Vec<Block>,
}

impl Document {
    /// Rewrites every run of inlines of the typed blocks: paragraphs,
    /// headings, list items, terms and definitions, table cells. The runs
    /// inside `BlockBody::Other` (figure captions, code) and the heading
    /// attributes are not visited.
    pub fn map_inlines(&mut self, f: &mut impl FnMut(Vec<Inline>) -> Vec<Inline>) {
        for b in &mut self.blocks {
            map_block(b, f);
        }
    }
}

fn run(f: &mut impl FnMut(Vec<Inline>) -> Vec<Inline>, xs: &mut Vec<Inline>) {
    *xs = f(std::mem::take(xs));
}

fn map_block(b: &mut Block, f: &mut impl FnMut(Vec<Inline>) -> Vec<Inline>) {
    match &mut b.body {
        BlockBody::Heading { inlines, .. }
        | BlockBody::Paragraph { inlines, .. }
        | BlockBody::Theorem { inlines, .. } => run(f, inlines),
        BlockBody::BulletList(items) | BlockBody::OrderedList(items) => {
            for it in items {
                for c in &mut it.blocks {
                    map_block(c, f);
                }
            }
        }
        BlockBody::DefList(groups) => {
            for g in groups {
                for t in &mut g.terms {
                    run(f, t);
                }
                for d in &mut g.defs {
                    for c in d {
                        map_block(c, f);
                    }
                }
            }
        }
        BlockBody::Table { caption, header, rows, .. } => {
            if let Some(c) = caption {
                run(f, c);
            }
            for c in header {
                run(f, c);
            }
            for r in rows {
                for c in r {
                    run(f, c);
                }
            }
        }
        BlockBody::MathBlock { .. } | BlockBody::Other(_) => {}
    }
}

// ---- to CBOR ----

fn int<T: Into<i128>>(n: T) -> Value {
    Value::Int(n.into())
}

fn text(s: &str) -> Value {
    Value::Text(s.to_owned())
}

fn opt_text(s: &Option<String>) -> Value {
    s.as_deref().map_or(Value::Null, text)
}

pub fn span_value(s: Span) -> Value {
    Value::Array(vec![int(s.file), int(s.start), int(s.end)])
}

pub fn origins_value(o: &Origins) -> Value {
    let kind = |k: SegmentKind| match k {
        SegmentKind::OneToOne => 0u8,
        SegmentKind::Token => 1,
        SegmentKind::Node => 2,
    };
    Value::Array(o.0.iter().map(|g| Value::Array(vec![int(kind(g.kind)), int(g.count), span_value(g.span)])).collect())
}

fn located_value(span: Span, value: Value) -> Value {
    Value::Array(vec![span_value(span), value])
}

pub fn inlines_value(xs: &[Inline]) -> Value {
    Value::Array(xs.iter().map(inline_value).collect())
}

pub fn inline_value(x: &Inline) -> Value {
    let t = |tag: u8, span: &Span, rest: Vec<Value>| {
        let mut v = vec![int(tag), span_value(*span)];
        v.extend(rest);
        Value::Array(v)
    };
    match x {
        Inline::Text { span, text: s, origins } => t(0, span, std::iter::once(text(s)).chain(origins.as_ref().map(origins_value)).collect()),
        Inline::Ruby { span, ruby } => t(4, span, vec![inlines_value(&ruby.base), text(&ruby.reading), opt_text(&ruby.other_reading), ruby.options.clone()]),
        Inline::Kenten { span, shape, body } => t(5, span, vec![opt_text(shape), inlines_value(body)]),
        Inline::Color { span, swatch, body } => t(6, span, vec![text(swatch), inlines_value(body)]),
        Inline::CharStyle { span, style, body } => t(7, span, vec![text(style), inlines_value(body)]),
        Inline::Tcy { span, content } => t(8, span, vec![tcy_value(content)]),
        Inline::Warichu { span, text: s } => t(27, span, vec![text(s)]),
        Inline::Upright { span, text: s } => t(28, span, vec![text(s)]),
        Inline::Number { span, value, style } => t(
            9,
            span,
            vec![
                rational_value(*value),
                style.map_or(Value::Null, |s| int(match s {
                    NumberStyle::Kanji => 0u8,
                    NumberStyle::KanjiDigits => 1,
                })),
            ],
        ),
        Inline::Ref { span, kind, label } => t(
            10,
            span,
            vec![
                int(match kind {
                    RefKind::Number => 0u8,
                    RefKind::Title => 1,
                    RefKind::Page => 2,
                    RefKind::NumberFull => 3,
                    RefKind::NumberBare => 4,
                }),
                text(label),
            ],
        ),
        Inline::Deferred { span, expr } => t(11, span, vec![expr.clone()]),
        Inline::Note { span, number, label, body } => t(23, span, note_fields(*number, label, body)),
        Inline::Sidenote { span, number, label, body } => t(24, span, note_fields(*number, label, body)),
        Inline::Endnote { span, number, label, body } => t(26, span, note_fields(*number, label, body)),
        Inline::IndexMark { span, terms, readings, kind } => t(
            14,
            span,
            vec![
                Value::Array(terms.iter().map(|t| inlines_value(t)).collect()),
                Value::Array(readings.iter().map(|s| text(s)).collect()),
                index_kind_value(kind),
            ],
        ),
        Inline::Cite { span, items } => t(25, span, vec![Value::Array(items.iter().map(cite_item_value).collect())]),
        Inline::ProofComment { span, text: s } => t(16, span, vec![text(s)]),
        Inline::LineBreak { span } => t(17, span, vec![]),
        Inline::Aki { span, zw, sp } => t(
            18,
            span,
            vec![
                zw.map_or(Value::Null, |(n, d)| Value::Array(vec![int(n), int(d)])),
                sp.map_or(Value::Null, |Sp(s)| int(s)),
            ],
        ),
        Inline::ChannelItem { span, channel, key, reading, body } => {
            t(19, span, vec![text(channel), opt_text(key), opt_text(reading), inlines_value(body)])
        }
        Inline::Link { span, uri, body } => t(20, span, vec![text(uri), inlines_value(body)]),
        Inline::Lang { span, lang, body } => t(21, span, vec![text(lang), inlines_value(body)]),
        Inline::Fill { span } => t(29, span, vec![]),
        Inline::Distribute { span, zw, sp, body } => {
            let zw = zw.map_or(Value::Null, |(n, d)| Value::Array(vec![int(n), int(d)]));
            t(30, span, vec![zw, sp.map_or(Value::Null, |s| int(s.0)), inlines_value(body)])
        }
        Inline::Kern { span, amount } => t(31, span, vec![rational_value(*amount)]),
        Inline::VariationGlyph { span, base, selector, fallback } => t(
            32,
            span,
            [text(&base.to_string()), text(&selector.to_string())].into_iter().chain(fallback.as_deref().map(text)).collect(),
        ),
        Inline::DirectCid { span, cid, role, collection, fallback } => t(
            33,
            span,
            vec![located_value(cid.0, int(cid.1)), located_value(role.0, text(&role.1)), located_value(collection.0, text(&collection.1)), text(fallback)],
        ),
        Inline::OpenTypeFeatures { span, features, body, fallback } => t(
            34,
            span,
            [Value::Array(features.iter().map(|(at, feature)| located_value(*at, text(feature))).collect()), inlines_value(body)]
                .into_iter()
                .chain(fallback.as_deref().map(text))
                .collect(),
        ),
        Inline::FontAxes { span, instance, axes, body } => {
            let instance = instance.as_ref().map_or(Value::Null, |(at, name)| located_value(*at, text(name)));
            let axes = Value::Array(axes.iter().map(|(at, tag, value)| Value::Array(vec![span_value(*at), text(tag), rational_value(*value)])).collect());
            t(35, span, vec![instance, axes, inlines_value(body)])
        }
        Inline::Boxed { span, kind, width, tracking, body } => {
            t(36, span, vec![int(*kind as u8), rational_value(*width), tracking.map_or(Value::Null, int), inlines_value(body)])
        }
        Inline::FontFallback { span, roles, body } => t(
            38,
            span,
            vec![
                Value::Array(roles.iter().map(|(target, (at, role))| Value::Array(vec![text(target), located_value(*at, text(role))])).collect()),
                inlines_value(body),
            ],
        ),
        Inline::Outlined { span, body } => t(39, span, vec![inlines_value(body)]),
        Inline::Unit { span, font, class, vertical, alt, text: s } => {
            t(40, span, vec![opt_text(font), int(*class as u8), int(*vertical as u8), opt_text(alt), text(s)])
        }
        Inline::Hide { span, size } => t(48, span, vec![hide_size_value(size)]),
        Inline::QuoteMark { span, side, text: s } => t(49, span, vec![int(*side as u8), text(s)]),
        Inline::JoinLeft { span } => t(50, span, vec![]),
        Inline::JoinUp { span } => t(51, span, vec![]),
        Inline::MathInline { span, source, expr } => t(37, span, vec![text(source), math_expr_value(expr)]),
        Inline::DisplayMath { span, label, source, environment, rows } => t(52, span, vec![opt_text(label), math_block_value(source, environment, rows)]),
        Inline::TikzInline { span, alt, body, options } => t(53, span, vec![text(alt), tikz_source_value(body, options)]),
    }
}

/// `hide-size = [0, rational] / [1, uint64]`
fn hide_size_value(size: &HideSize) -> Value {
    Value::Array(match size {
        HideSize::Zw(q) => vec![int(0u8), rational_value(*q)],
        HideSize::Sp(sp) => vec![int(1u8), int(sp.0)],
    })
}

/// `math-block-body = [37, source, environment, [+ math-row]]`
fn math_block_value(source: &str, environment: &str, rows: &[MathRow]) -> Value {
    Value::Array(vec![int(37u8), text(source), text(environment), Value::Array(rows.iter().map(math_row_value).collect())])
}

fn style_ref_value(s: &StyleRef) -> Value {
    if s.keys.is_empty() {
        text(&s.name)
    } else {
        let keys = s
            .keys
            .iter()
            .map(|(k, v)| {
                let val = match v {
                    StyleValue::Word(w) => Value::Array(vec![int(0u8), text(w)]),
                    StyleValue::String(st) => Value::Array(vec![int(1u8), text(st)]),
                };
                Value::Array(vec![text(k), val])
            })
            .collect();
        Value::Array(vec![text(&s.name), Value::Array(keys)])
    }
}

fn math_expr_value(e: &MathExpr) -> Value {
    match e {
        MathExpr::Atom(a) => Value::Array(vec![int(0u8), text(a)]),
        MathExpr::Seq(ps) => Value::Array(vec![int(1u8), Value::Array(ps.iter().map(math_expr_value).collect())]),
        MathExpr::Op { operation, args } => Value::Array(vec![
            int(2u8),
            text(operation),
            Value::Array(args.iter().map(math_expr_value).collect()),
        ]),
        MathExpr::Script { base, sub, sup } => Value::Array(vec![
            int(3u8),
            math_expr_value(base),
            sub.as_ref().map_or(Value::Null, |x| math_expr_value(x)),
            sup.as_ref().map_or(Value::Null, |x| math_expr_value(x)),
        ]),
        MathExpr::Matrix { environment, rows } => Value::Array(vec![
            int(4u8),
            text(environment),
            Value::Array(rows.iter().map(|r| Value::Array(r.iter().map(math_expr_value).collect())).collect()),
        ]),
    }
}

fn math_row_value(r: &MathRow) -> Value {
    Value::Array(vec![
        span_value(r.span),
        text(&r.source),
        Value::Array(r.cells.iter().map(math_expr_value).collect()),
        Value::Bool(r.numbered),
        opt_text(&r.tag),
        opt_text(&r.label),
    ])
}

pub fn block_value(b: &Block) -> Value {
    let body = match &b.body {
        BlockBody::Heading { level, attrs, inlines } => Value::Array(vec![int(1u8), int(*level), attrs.clone(), inlines_value(inlines)]),
        BlockBody::BulletList(items) => Value::Array(vec![int(2u8), items_value(items)]),
        BlockBody::OrderedList(items) => Value::Array(vec![int(3u8), items_value(items)]),
        BlockBody::DefList(groups) => Value::Array(vec![
            int(4u8),
            Value::Array(
                groups
                    .iter()
                    .map(|g| {
                        Value::Array(vec![
                            Value::Array(g.terms.iter().map(|t| inlines_value(t)).collect()),
                            Value::Array(g.defs.iter().map(|d| blocks_value(d)).collect()),
                        ])
                    })
                    .collect(),
            ),
        ]),
        BlockBody::Table { alignments, widths, caption, nonumber, style, header, rows } => Value::Array(vec![
            int(14u8),
            Value::Array(vec![
                Value::Array(alignments.iter().map(|a| int(*a)).collect()),
                Value::Array(widths.clone()),
                caption.as_ref().map_or(Value::Null, |c| inlines_value(c)),
                Value::Bool(*nonumber),
                opt_text(style),
                Value::Array(header.iter().map(|c| inlines_value(c)).collect()),
                Value::Array(rows.iter().map(|r| Value::Array(r.iter().map(|c| inlines_value(c)).collect())).collect()),
            ]),
        ]),
        BlockBody::Paragraph { style, inlines } => Value::Array(vec![int(10u8), opt_text(style), inlines_value(inlines)]),
        BlockBody::MathBlock { source, environment, rows } => math_block_value(source, environment, rows),
        BlockBody::Theorem { style, head, inlines } => Value::Array(vec![
            int(38u8),
            style_ref_value(style),
            Value::Array(vec![text(&head.name), opt_text(&head.number), Value::Bool(head.qed)]),
            inlines_value(inlines),
        ]),
        BlockBody::Other(v) => v.clone(),
    };
    Value::Array(vec![span_value(b.span), opt_text(&b.label), opt_text(&b.lang), body])
}

fn items_value(items: &[ListItem]) -> Value {
    Value::Array(
        items
            .iter()
            .map(|i| Value::Array(vec![i.number.map_or(Value::Null, int), blocks_value(&i.blocks)]))
            .collect(),
    )
}

/// A figure (tag 7) of an image the response carries: its source
/// `plugin:<image>`, no web image, the alt text and the caption; not
/// wrapped, of no width, not turned (docs/adr/0123), numbered
/// (docs/adr/0200).
pub fn figure(span: Span, image: &str, alt: &str, caption: Vec<Block>) -> Block {
    let body = Value::Array(vec![
        int(7u8),
        Value::Array(vec![
            text(&format!("plugin:{image}")),
            Value::Null,
            text(alt),
            Value::Null,
            Value::Null,
            blocks_value(&caption),
            Value::Null,
            Value::Bool(false),
            Value::Bool(false),
        ]),
    ]);
    Block { span, label: None, lang: None, body: BlockBody::Other(body) }
}

pub fn figure_with_source(span: Span, src: &FigureSource, alt: &str, caption: Vec<Block>) -> Block {
    let body = Value::Array(vec![
        int(7u8),
        Value::Array(vec![
            figure_source_value(src),
            Value::Null,
            text(alt),
            Value::Null,
            Value::Null,
            blocks_value(&caption),
            Value::Null,
            Value::Bool(false),
            Value::Bool(false),
        ]),
    ]);
    Block { span, label: None, lang: None, body: BlockBody::Other(body) }
}

pub fn located_text_value(lt: &LocatedText) -> Value {
    Value::Array(vec![span_value(lt.span), text(&lt.text)])
}

pub fn located_text_of(v: &Value) -> R<LocatedText> {
    match arr(v)? {
        [sp, t] => Ok(LocatedText { span: span_of(sp)?, text: text_of(t)? }),
        _ => Err(DecodeError::Shape("located text")),
    }
}

pub fn figure_source_value(src: &FigureSource) -> Value {
    match src {
        FigureSource::File(path) => text(path),
        FigureSource::Tikz { body, options } => tikz_source_value(body, options),
    }
}

/// The lines and the options of a picture of TikZ, of a figure and of a line.
fn tikz_source_value(body: &[LocatedText], options: &Option<LocatedText>) -> Value {
    Value::Array(vec![
        int(0u8),
        Value::Array(body.iter().map(located_text_value).collect()),
        match options {
            Some(opt) => located_text_value(opt),
            None => Value::Null,
        },
    ])
}

pub fn figure_source_of(v: &Value) -> R<FigureSource> {
    match v {
        Value::Text(path) => Ok(FigureSource::File(path.clone())),
        _ => match arr(v)? {
            [tag, body, options] if u64_of(tag)? == 0 => Ok(FigureSource::Tikz {
                body: arr(body)?.iter().map(located_text_of).collect::<R<_>>()?,
                options: opt(options, located_text_of)?,
            }),
            _ => Err(DecodeError::Shape("figure source")),
        },
    }
}

/// The body of a note of one paragraph without a paragraph style (docs/adr/0263).
pub fn note_body(span: Span, inlines: Vec<Inline>) -> Vec<Block> {
    vec![Block { span, label: None, lang: None, body: BlockBody::Paragraph { style: None, inlines } }]
}

/// The runs of inlines of the paragraphs of the body of a note (docs/adr/0263).
pub fn note_paragraphs_mut(body: &mut [Block]) -> impl Iterator<Item = &mut Vec<Inline>> {
    body.iter_mut().filter_map(|b| match &mut b.body {
        BlockBody::Paragraph { inlines, .. } => Some(inlines),
        _ => None,
    })
}

fn index_kind_value(k: &IndexKind) -> Value {
    match k {
        IndexKind::Point => Value::Array(vec![int(0u8)]),
        IndexKind::RangeBegin => Value::Array(vec![int(1u8)]),
        IndexKind::RangeEnd => Value::Array(vec![int(2u8)]),
        IndexKind::See(see, target) => Value::Array(vec![
            int(3u8),
            int(match see {
                SeeKind::Auto => 0u8,
                SeeKind::Only => 1,
                SeeKind::Also => 2,
            }),
            Value::Array(target.iter().map(|s| text(s)).collect()),
        ]),
    }
}

fn cite_item_value(i: &CiteItem) -> Value {
    let locator = i.locator.as_ref().map_or(Value::Null, |l| {
        let value = match &l.value {
            LocatorValue::Number(n) => Value::Array(vec![int(0u8), int(*n)]),
            LocatorValue::Range(a, b) => Value::Array(vec![int(1u8), int(*a), int(*b)]),
            LocatorValue::Text(t) => Value::Array(vec![int(2u8), text(t)]),
        };
        Value::Array(vec![text(&l.label), value])
    });
    let mut fields = vec![text(&i.key), locator, inlines_value(&i.prefix), inlines_value(&i.suffix)];
    if i.form == CitationForm::Year {
        fields.push(text("year"));
    }
    Value::Array(fields)
}

pub fn blocks_value(bs: &[Block]) -> Value {
    Value::Array(bs.iter().map(block_value).collect())
}

/// The fields of a note after its span: the number, the body and the label, only when it has one (root ADR 0422).
fn note_fields(number: u64, label: &Option<String>, body: &[Block]) -> Vec<Value> {
    let mut fields = vec![int(number), blocks_value(body)];
    if let Some(l) = label {
        fields.push(text(l));
    }
    fields
}

pub fn document_value(d: &Document) -> Value {
    Value::Array(vec![int(ABI_VERSION), int(d.file), blocks_value(&d.blocks)])
}

// ---- from CBOR ----

type R<T> = Result<T, DecodeError>;

fn arr(v: &Value) -> R<&[Value]> {
    match v {
        Value::Array(xs) => Ok(xs),
        _ => Err(DecodeError::Shape("array")),
    }
}

pub(crate) fn u64_of(v: &Value) -> R<u64> {
    match v {
        Value::Int(i) if *i >= 0 && *i <= u64::MAX as i128 => Ok(*i as u64),
        _ => Err(DecodeError::Shape("unsigned integer")),
    }
}

fn i64_of(v: &Value) -> R<i64> {
    match v {
        Value::Int(i) if *i >= i64::MIN as i128 && *i <= i64::MAX as i128 => Ok(*i as i64),
        _ => Err(DecodeError::Shape("int64")),
    }
}

pub(crate) fn text_of(v: &Value) -> R<String> {
    match v {
        Value::Text(s) => Ok(s.clone()),
        _ => Err(DecodeError::Shape("text")),
    }
}

fn index_kind_of(v: &Value) -> R<IndexKind> {
    match arr(v)? {
        [i] if u64_of(i)? == 0 => Ok(IndexKind::Point),
        [i] if u64_of(i)? == 1 => Ok(IndexKind::RangeBegin),
        [i] if u64_of(i)? == 2 => Ok(IndexKind::RangeEnd),
        [i, see, target] if u64_of(i)? == 3 => Ok(IndexKind::See(
            match u64_of(see)? {
                0 => SeeKind::Auto,
                1 => SeeKind::Only,
                2 => SeeKind::Also,
                _ => return Err(DecodeError::Shape("see kind")),
            },
            arr(target)?.iter().map(text_of).collect::<R<_>>()?,
        )),
        _ => Err(DecodeError::Shape("index kind")),
    }
}

fn cite_item_of(v: &Value) -> R<CiteItem> {
    let (k, l, p, q, form) = match arr(v)? {
        [k, l, p, q] => (k, l, p, q, CitationForm::Normal),
        [k, l, p, q, Value::Text(form)] if form == "year" => (k, l, p, q, CitationForm::Year),
        _ => return Err(DecodeError::Shape("cite item")),
    };
    Ok(CiteItem {
        key: text_of(k)?,
        locator: opt(l, |l| match arr(l)? {
            [label, value] => Ok(Locator {
                label: text_of(label)?,
                value: match arr(value)? {
                    [i, n] if u64_of(i)? == 0 => LocatorValue::Number(u64_of(n)?),
                    [i, a, b] if u64_of(i)? == 1 => LocatorValue::Range(u64_of(a)?, u64_of(b)?),
                    [i, t] if u64_of(i)? == 2 => LocatorValue::Text(text_of(t)?),
                    _ => return Err(DecodeError::Shape("locator value")),
                },
            }),
            _ => Err(DecodeError::Shape("locator")),
        })?,
        prefix: inlines_of(p)?,
        suffix: inlines_of(q)?,
        form,
    })
}

fn opt<T>(v: &Value, f: impl Fn(&Value) -> R<T>) -> R<Option<T>> {
    match v {
        Value::Null => Ok(None),
        x => f(x).map(Some),
    }
}

pub fn span_of(v: &Value) -> R<Span> {
    match arr(v)? {
        [f, s, e] => Ok(Span { file: u64_of(f)?, start: u64_of(s)?, end: u64_of(e)? }),
        _ => Err(DecodeError::Shape("span")),
    }
}

/// The origins of `text`, checked against it (root ADR 0609).
pub fn origins_of(v: &Value, text: &str) -> R<Origins> {
    let bad = || DecodeError::Shape("origins");
    let segments = arr(v)?
        .iter()
        .map(|g| match arr(g)? {
            [k, c, sp] => {
                let kind = match u64_of(k)? {
                    0 => SegmentKind::OneToOne,
                    1 => SegmentKind::Token,
                    2 => SegmentKind::Node,
                    _ => return Err(bad()),
                };
                Ok(Segment { kind, count: u64_of(c)?, span: span_of(sp)? })
            }
            _ => Err(bad()),
        })
        .collect::<R<Vec<_>>>()?;
    let mut chars = text.chars();
    for g in &segments {
        if g.count == 0 || (g.kind == SegmentKind::Token && g.count != 1) || g.span.start > g.span.end {
            return Err(bad());
        }
        let mut bytes = 0u64;
        for _ in 0..g.count {
            bytes += chars.next().ok_or_else(bad)?.len_utf8() as u64;
        }
        if g.kind == SegmentKind::OneToOne && g.span.end - g.span.start != bytes {
            return Err(bad());
        }
    }
    match chars.next() {
        Some(_) => Err(bad()),
        None => Ok(Origins(segments)),
    }
}

pub fn inlines_of(v: &Value) -> R<Vec<Inline>> {
    arr(v)?.iter().map(inline_of).collect()
}

fn located_of<T>(value: &Value, field_of: fn(&Value) -> R<T>) -> R<(Span, T)> {
    match arr(value)? {
        [at, field] => Ok((span_of(at)?, field_of(field)?)),
        _ => Err(DecodeError::Shape("located value")),
    }
}

fn scalar_of(value: &Value) -> R<char> {
    let source = text_of(value)?;
    let mut chars = source.chars();
    match (chars.next(), chars.next()) {
        (Some(scalar), None) => Ok(scalar),
        _ => Err(DecodeError::Shape("Unicode scalar")),
    }
}

/// The numerator and the denominator of an amount in zw.
fn ratio_of(v: &Value) -> R<(u64, u64)> {
    match arr(v)? {
        [n, d] => Ok((u64_of(n)?, u64_of(d)?)),
        _ => Err(DecodeError::Shape("inline")),
    }
}

/// A text at the end of a node, written only when there is one.
fn trailing_text_of(fields: &[Value]) -> R<Option<String>> {
    match fields {
        [] => Ok(None),
        [t] => Ok(Some(text_of(t)?)),
        _ => Err(DecodeError::Shape("inline")),
    }
}

/// One of two cases, 0 or 1.
fn flag_of(v: &Value) -> R<bool> {
    match u64_of(v)? {
        0 => Ok(false),
        1 => Ok(true),
        _ => Err(DecodeError::Shape("inline")),
    }
}

pub fn inline_of(v: &Value) -> R<Inline> {
    let xs = arr(v)?;
    let (tag, span) = match xs {
        [t, s, ..] => (u64_of(t)?, span_of(s)?),
        _ => return Err(DecodeError::Shape("inline")),
    };
    let rest = &xs[2..];
    let bad = || DecodeError::Shape("inline");
    Ok(match (tag, rest) {
        (0, [s]) => Inline::Text { span, text: text_of(s)?, origins: None },
        (0, [s, o]) => {
            let text = text_of(s)?;
            let origins = origins_of(o, &text)?;
            Inline::Text { span, text, origins: Some(origins) }
        }
        (4, [b, r, o, options]) => Inline::Ruby {
            span,
            ruby: RubyAnnotation { base: inlines_of(b)?, reading: text_of(r)?, other_reading: opt(o, text_of)?, options: options.clone() },
        },
        (5, [shape, body]) => Inline::Kenten { span, shape: opt(shape, text_of)?, body: inlines_of(body)? },
        (6, [sw, body]) => Inline::Color { span, swatch: text_of(sw)?, body: inlines_of(body)? },
        (7, [st, body]) => Inline::CharStyle { span, style: text_of(st)?, body: inlines_of(body)? },
        (8, [s]) => Inline::Tcy { span, content: tcy_of(s)? },
        (27, [s]) => Inline::Warichu { span, text: text_of(s)? },
        (28, [s]) => Inline::Upright { span, text: text_of(s)? },
        (9, [n, st]) => Inline::Number {
            span,
            value: rational_of(n)?,
            style: opt(st, |s| match u64_of(s)? {
                0 => Ok(NumberStyle::Kanji),
                1 => Ok(NumberStyle::KanjiDigits),
                _ => Err(bad()),
            })?,
        },
        (10, [k, l]) => Inline::Ref {
            span,
            kind: match u64_of(k)? {
                0 => RefKind::Number,
                1 => RefKind::Title,
                2 => RefKind::Page,
                3 => RefKind::NumberFull,
                4 => RefKind::NumberBare,
                _ => return Err(bad()),
            },
            label: text_of(l)?,
        },
        (11, [e]) => Inline::Deferred { span, expr: e.clone() },
        (23, [n, body]) => Inline::Note { span, number: u64_of(n)?, label: None, body: blocks_of(body)? },
        (23, [n, body, l]) => Inline::Note { span, number: u64_of(n)?, label: Some(text_of(l)?), body: blocks_of(body)? },
        (24, [n, body]) => Inline::Sidenote { span, number: u64_of(n)?, label: None, body: blocks_of(body)? },
        (24, [n, body, l]) => Inline::Sidenote { span, number: u64_of(n)?, label: Some(text_of(l)?), body: blocks_of(body)? },
        (26, [n, body]) => Inline::Endnote { span, number: u64_of(n)?, label: None, body: blocks_of(body)? },
        (26, [n, body, l]) => Inline::Endnote { span, number: u64_of(n)?, label: Some(text_of(l)?), body: blocks_of(body)? },
        (14, [ts, rs, k]) => Inline::IndexMark {
            span,
            terms: arr(ts)?.iter().map(inlines_of).collect::<R<_>>()?,
            readings: arr(rs)?.iter().map(text_of).collect::<R<_>>()?,
            kind: index_kind_of(k)?,
        },
        (25, [items]) => Inline::Cite { span, items: arr(items)?.iter().map(cite_item_of).collect::<R<_>>()? },
        (16, [s]) => Inline::ProofComment { span, text: text_of(s)? },
        (17, []) => Inline::LineBreak { span },
        (18, [zw, sp]) => Inline::Aki { span, zw: opt(zw, ratio_of)?, sp: opt(sp, |s| u64_of(s).map(Sp))? },
        (29, []) => Inline::Fill { span },
        (30, [zw, sp, body]) => Inline::Distribute { span, zw: opt(zw, ratio_of)?, sp: opt(sp, |s| u64_of(s).map(Sp))?, body: inlines_of(body)? },
        (31, [q]) => Inline::Kern { span, amount: rational_of(q)? },
        (19, [c, k, r, body]) => Inline::ChannelItem {
            span,
            channel: text_of(c)?,
            key: opt(k, text_of)?,
            reading: opt(r, text_of)?,
            body: inlines_of(body)?,
        },
        (20, [u, body]) => Inline::Link { span, uri: text_of(u)?, body: inlines_of(body)? },
        (21, [l, body]) => Inline::Lang { span, lang: text_of(l)?, body: inlines_of(body)? },
        (32, [base, selector, fallback @ ..]) => Inline::VariationGlyph {
            span,
            base: scalar_of(base)?,
            selector: scalar_of(selector)?,
            fallback: trailing_text_of(fallback)?,
        },
        (33, [cid, role, collection, fallback]) => Inline::DirectCid {
            span,
            cid: located_of(cid, u64_of)?,
            role: located_of(role, text_of)?,
            collection: located_of(collection, text_of)?,
            fallback: text_of(fallback)?,
        },
        (34, [features, body, fallback @ ..]) => Inline::OpenTypeFeatures {
            span,
            features: arr(features)?.iter().map(|feature| located_of(feature, text_of)).collect::<R<_>>()?,
            body: inlines_of(body)?,
            fallback: trailing_text_of(fallback)?,
        },
        (35, [instance, axes, body]) => Inline::FontAxes {
            span,
            instance: opt(instance, |name| located_of(name, text_of))?,
            axes: arr(axes)?.iter().map(|axis| match arr(axis)? {
                [at, tag, value] => Ok((span_of(at)?, text_of(tag)?, rational_of(value)?)),
                _ => Err(DecodeError::Shape("font axis")),
            }).collect::<R<_>>()?,
            body: inlines_of(body)?,
        },
        (36, [kind, width, tracking, body]) => Inline::Boxed {
            span,
            kind: if flag_of(kind)? { BoxKind::Tcy } else { BoxKind::Fit },
            width: rational_of(width)?,
            tracking: opt(tracking, i64_of)?,
            body: inlines_of(body)?,
        },
        (38, [roles, body]) => Inline::FontFallback {
            span,
            roles: arr(roles)?.iter().map(|role| match arr(role)? {
                [target, role] => Ok((text_of(target)?, located_of(role, text_of)?)),
                _ => Err(DecodeError::Shape("fallback font")),
            }).collect::<R<_>>()?,
            body: inlines_of(body)?,
        },
        (39, [body]) => Inline::Outlined { span, body: inlines_of(body)? },
        (40, [font, class, vertical, alt, s]) => Inline::Unit {
            span,
            font: opt(font, text_of)?,
            class: if flag_of(class)? { UnitClass::Western } else { UnitClass::Ideograph },
            vertical: if flag_of(vertical)? { UnitVertical::Upright } else { UnitVertical::Sideways },
            alt: opt(alt, text_of)?,
            text: text_of(s)?,
        },
        (48, [size]) => Inline::Hide {
            span,
            size: match arr(size)? {
                [tag, q] if *tag == int(0u8) => HideSize::Zw(rational_of(q)?),
                [tag, s] if *tag == int(1u8) => HideSize::Sp(Sp(u64_of(s)?)),
                _ => return Err(DecodeError::Shape("hide-size")),
            },
        },
        (49, [side, s]) => Inline::QuoteMark {
            span,
            side: if flag_of(side)? { QuoteSide::Closing } else { QuoteSide::Opening },
            text: text_of(s)?,
        },
        (50, []) => Inline::JoinLeft { span },
        (51, []) => Inline::JoinUp { span },
        (37, [source, expr]) => Inline::MathInline {
            span,
            source: text_of(source)?,
            expr: math_expr_of(expr)?,
        },
        (52, [label, body]) => {
            let (source, environment, rows) = match arr(body)? {
                [tag, src, env, rows] if *tag == int(37u8) => math_block_of(src, env, rows)?,
                _ => return Err(DecodeError::Shape("math-block")),
            };
            Inline::DisplayMath { span, label: opt(label, text_of)?, source, environment, rows }
        }
        (53, [alt, source]) => match figure_source_of(source)? {
            FigureSource::Tikz { body, options } => Inline::TikzInline { span, alt: text_of(alt)?, body, options },
            FigureSource::File(_) => return Err(DecodeError::Shape("tikz-source")),
        },
        _ => return Err(bad()),
    })
}

/// The source, the environment and the rows of a `math-block-body`, a row at least.
fn math_block_of(src: &Value, env: &Value, rows: &Value) -> R<(String, String, Vec<MathRow>)> {
    let rows = arr(rows)?.iter().map(math_row_of).collect::<R<Vec<_>>>()?;
    if rows.is_empty() {
        return Err(DecodeError::Shape("math-block"));
    }
    Ok((text_of(src)?, text_of(env)?, rows))
}

fn style_ref_of(v: &Value) -> R<StyleRef> {
    match v {
        Value::Text(s) => Ok(StyleRef::named(s.clone())),
        Value::Array(xs) => match xs.as_slice() {
            [name, keys] => {
                let raw_keys = arr(keys)?;
                if raw_keys.is_empty() {
                    return Err(DecodeError::Shape("style-ref"));
                }
                let parsed = raw_keys
                    .iter()
                    .map(|pair| match arr(pair)? {
                        [k, val] => match arr(val)? {
                            [kind, s] => match u64_of(kind)? {
                                0 => Ok((text_of(k)?, StyleValue::Word(text_of(s)?))),
                                1 => Ok((text_of(k)?, StyleValue::String(text_of(s)?))),
                                _ => Err(DecodeError::Shape("style-value")),
                            },
                            _ => Err(DecodeError::Shape("style-value")),
                        },
                        _ => Err(DecodeError::Shape("style-key")),
                    })
                    .collect::<R<_>>()?;
                Ok(StyleRef { name: text_of(name)?, keys: parsed })
            }
            _ => Err(DecodeError::Shape("style-ref")),
        },
        _ => Err(DecodeError::Shape("style-ref")),
    }
}

fn math_expr_of(v: &Value) -> R<MathExpr> {
    let xs = arr(v)?;
    let tag = xs.first().map(u64_of).transpose()?.ok_or(DecodeError::Shape("math-expr"))?;
    match (tag, &xs[1..]) {
        (0, [a]) => Ok(MathExpr::Atom(text_of(a)?)),
        (1, [ps]) => Ok(MathExpr::Seq(arr(ps)?.iter().map(math_expr_of).collect::<R<_>>()?)),
        (2, [op, args]) => Ok(MathExpr::Op {
            operation: text_of(op)?,
            args: arr(args)?.iter().map(math_expr_of).collect::<R<_>>()?,
        }),
        (3, [base, sub, sup]) => Ok(MathExpr::Script {
            base: Box::new(math_expr_of(base)?),
            sub: opt(sub, |x| math_expr_of(x).map(Box::new))?,
            sup: opt(sup, |x| math_expr_of(x).map(Box::new))?,
        }),
        (4, [env, rows]) => Ok(MathExpr::Matrix {
            environment: text_of(env)?,
            rows: arr(rows)?
                .iter()
                .map(|r| arr(r)?.iter().map(math_expr_of).collect::<R<Vec<_>>>())
                .collect::<R<_>>()?,
        }),
        _ => Err(DecodeError::Shape("math-expr")),
    }
}

fn math_row_of(v: &Value) -> R<MathRow> {
    match arr(v)? {
        [sp, src, cells, num, tag, lbl] => {
            let parsed_cells = arr(cells)?.iter().map(math_expr_of).collect::<R<Vec<_>>>()?;
            if parsed_cells.is_empty() {
                return Err(DecodeError::Shape("math-row"));
            }
            let numbered = match num {
                Value::Bool(b) => *b,
                _ => return Err(DecodeError::Shape("math-row")),
            };
            Ok(MathRow {
                span: span_of(sp)?,
                source: text_of(src)?,
                cells: parsed_cells,
                numbered,
                tag: opt(tag, text_of)?,
                label: opt(lbl, text_of)?,
            })
        }
        _ => Err(DecodeError::Shape("math-row")),
    }
}

pub fn blocks_of(v: &Value) -> R<Vec<Block>> {
    arr(v)?.iter().map(block_of).collect()
}

fn items_of(v: &Value) -> R<Vec<ListItem>> {
    arr(v)?
        .iter()
        .map(|i| match arr(i)? {
            [n, bs] => Ok(ListItem { number: opt(n, u64_of)?, blocks: blocks_of(bs)? }),
            _ => Err(DecodeError::Shape("list item")),
        })
        .collect()
}

pub fn block_of(v: &Value) -> R<Block> {
    let (span, label, lang, body) = match arr(v)? {
        [s, l, g, b] => (span_of(s)?, opt(l, text_of)?, opt(g, text_of)?, b),
        _ => return Err(DecodeError::Shape("block")),
    };
    let xs = arr(body)?;
    let tag = xs.first().map(u64_of).transpose()?.ok_or(DecodeError::Shape("block body"))?;
    let body = match (tag, &xs[1..]) {
        (1, [level, attrs, inl]) => BlockBody::Heading { level: u64_of(level)? as u8, attrs: attrs.clone(), inlines: inlines_of(inl)? },
        (2, [items]) => BlockBody::BulletList(items_of(items)?),
        (3, [items]) => BlockBody::OrderedList(items_of(items)?),
        (4, [groups]) => BlockBody::DefList(
            arr(groups)?
                .iter()
                .map(|g| match arr(g)? {
                    [ts, ds] => Ok(DefGroup {
                        terms: arr(ts)?.iter().map(inlines_of).collect::<R<_>>()?,
                        defs: arr(ds)?.iter().map(blocks_of).collect::<R<_>>()?,
                    }),
                    _ => Err(DecodeError::Shape("definition group")),
                })
                .collect::<R<_>>()?,
        ),
        (14, [t]) => match arr(t)? {
            [al, ws, cap, nn, st, h, rows] => BlockBody::Table {
                alignments: arr(al)?.iter().map(|a| u64_of(a).map(|a| a as u8)).collect::<R<_>>()?,
                widths: arr(ws)?.to_vec(),
                caption: opt(cap, inlines_of)?,
                nonumber: match nn {
                    Value::Bool(b) => *b,
                    _ => return Err(DecodeError::Shape("table")),
                },
                style: opt(st, text_of)?,
                header: arr(h)?.iter().map(inlines_of).collect::<R<_>>()?,
                rows: arr(rows)?
                    .iter()
                    .map(|r| arr(r)?.iter().map(inlines_of).collect::<R<Vec<_>>>())
                    .collect::<R<_>>()?,
            },
            _ => return Err(DecodeError::Shape("table")),
        },
        (10, [st, inl]) => BlockBody::Paragraph { style: opt(st, text_of)?, inlines: inlines_of(inl)? },
        (37, [src, env, rows]) => {
            let (source, environment, rows) = math_block_of(src, env, rows)?;
            BlockBody::MathBlock { source, environment, rows }
        }
        (38, [st, hd, inl]) => {
            let head = match arr(hd)? {
                [name, num, qed] => TheoremHead {
                    name: text_of(name)?,
                    number: opt(num, text_of)?,
                    qed: match qed {
                        Value::Bool(b) => *b,
                        _ => return Err(DecodeError::Shape("theorem-head")),
                    },
                },
                _ => return Err(DecodeError::Shape("theorem-head")),
            };
            BlockBody::Theorem {
                style: style_ref_of(st)?,
                head,
                inlines: inlines_of(inl)?,
            }
        }
        (1..=4 | 10 | 14 | 37 | 38, _) => return Err(DecodeError::Shape("block body")),
        _ => BlockBody::Other(body.clone()),
    };
    Ok(Block { span, label, lang, body })
}

pub fn document_of(v: &Value) -> R<Document> {
    match arr(v)? {
        [abi, file, blocks] => {
            if u64_of(abi)? != ABI_VERSION as u64 {
                return Err(DecodeError::Shape("ABI version of the document"));
            }
            Ok(Document { file: u64_of(file)?, blocks: blocks_of(blocks)? })
        }
        _ => Err(DecodeError::Shape("document")),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::cbor::{decode, encode};

    fn sp(a: u64, b: u64) -> Span {
        Span { file: 1, start: a, end: b }
    }

    #[test]
    fn root_adr_0851_kinds_of_references_roundtrip() {
        for (n, kind) in [(0u8, RefKind::Number), (1, RefKind::Title), (2, RefKind::Page), (3, RefKind::NumberFull), (4, RefKind::NumberBare)] {
            let wire = Value::Array(vec![int(10u8), span_value(sp(0, 1)), int(n), text("a")]);
            let read = inline_of(&wire).expect("a kind of the schema");
            assert_eq!(read, Inline::Ref { span: sp(0, 1), kind, label: "a".into() });
            assert_eq!(inline_value(&read), wire);
        }
        assert!(inline_of(&Value::Array(vec![int(10u8), span_value(sp(0, 1)), int(5u8), text("a")])).is_err());
    }

    #[test]
    fn root_adr_0479_i4_common_tcy_payload_roundtrips() {
        for content in [Value::Array(vec![int(0u8), text("001")]), Value::Array(vec![int(1u8), Value::Tag(30, Box::new(Value::Array(vec![int(1i64), int(3i64)])))])] {
            let wire = Value::Array(vec![int(8u8), span_value(sp(0, 1)), content]);
            assert_eq!(inline_value(&inline_of(&wire).expect("new TCY payload")), wire);
        }
    }

    #[test]
    fn root_adr_0479_i3_i4_reject_legacy_tcy_encodings() {
        let old_literal = Value::Array(vec![int(8u8), span_value(sp(0, 1)), text("001")]);
        let old_number = Value::Array(vec![int(9u8), span_value(sp(0, 1)), rational_value(1.into()), int(2u8)]);
        assert!(inline_of(&old_literal).is_err());
        assert!(inline_of(&old_number).is_err());
    }

    /// The inlines of golem-doc.cddl that a request can hold: a filter gives
    /// back the ones it does not know as they came.
    #[test]
    fn the_inlines_of_the_schema_roundtrip() {
        let body = Value::Array(vec![Value::Array(vec![int(0u8), span_value(sp(1, 2)), text("字")])]);
        let ratio = || rational_value(Rational::new(1, 3).expect("a rational"));
        let role = || located_value(sp(0, 1), text("mincho"));
        let zw = || Value::Array(vec![int(5u8), int(2u8)]);
        for fields in [
            vec![int(29u8)],
            vec![int(30u8), zw(), Value::Null, body.clone()],
            vec![int(30u8), Value::Null, int(65536u32), body.clone()],
            vec![int(31u8), rational_value(Rational::new(-1, 10).expect("a rational"))],
            vec![int(32u8), text("葛"), text("\u{e0100}")],
            vec![int(32u8), text("葛"), text("\u{e0100}"), text("葛")],
            vec![int(34u8), Value::Array(vec![role()]), body.clone()],
            vec![int(34u8), Value::Array(vec![role()]), body.clone(), text("代わり")],
            vec![int(36u8), int(0u8), ratio(), Value::Null, body.clone()],
            vec![int(36u8), int(1u8), ratio(), int(-20i64), body.clone()],
            vec![int(38u8), Value::Array(vec![Value::Array(vec![text("pdf"), role()])]), body.clone()],
            vec![int(39u8), body.clone()],
            vec![int(40u8), Value::Null, int(0u8), int(1u8), Value::Null, text("(^_^)")],
            vec![int(40u8), text("kao"), int(1u8), int(0u8), text("笑顔"), text("(^_^)")],
            vec![int(48u8), Value::Array(vec![int(0u8), ratio()])],
            vec![int(48u8), Value::Array(vec![int(1u8), int(65536u32)])],
            vec![int(49u8), int(0u8), text("「")],
            vec![int(49u8), int(1u8), text("」")],
            vec![int(50u8)],
            vec![int(51u8)],
        ] {
            let (tag, rest) = fields.split_first().expect("a tag");
            let wire = Value::Array([tag.clone(), span_value(sp(0, 1))].into_iter().chain(rest.iter().cloned()).collect());
            let inline = inline_of(&wire).unwrap_or_else(|e| panic!("{wire:?}: {e:?}"));
            assert_eq!(inline_value(&inline), wire);
        }
    }

    #[test]
    fn root_adr_0479_i4_reject_malformed_tcy_payloads() {
        let rational = |n, d| Value::Tag(30, Box::new(Value::Array(vec![int(n), int(d)])));
        for content in [
            Value::Array(vec![int(2u8), text("001")]),
            Value::Array(vec![int(0u8), int(1u8)]),
            Value::Array(vec![int(1u8), int(1u8)]),
            Value::Array(vec![int(1u8), rational(1i64, 0i64)]),
            Value::Array(vec![int(1u8), rational(2i64, 4i64)]),
        ] {
            let wire = Value::Array(vec![int(8u8), span_value(sp(0, 1)), content]);
            assert!(inline_of(&wire).is_err());
        }
    }

    #[test]
    fn root_adr_0478_i3_rational_normalization_and_limits() {
        assert_eq!(Rational::new(2, 20), Rational::new(1, 10));
        assert_eq!(Rational::new(0, -5), Some(0.into()));
        assert_eq!(Rational::new(i64::MIN, i64::MIN), Some(1.into()));
        assert_eq!(Rational::new(i64::MIN, -1), None);
        assert_eq!(Rational::new(1, 0), None);
        for (n, d) in [(1, 0), (1, -1), (2, 4), (0, 2)] {
            let invalid = Value::Array(vec![int(9u8), span_value(sp(0, 1)), Value::Tag(30, Box::new(Value::Array(vec![int(n), int(d)]))), Value::Null]);
            assert!(inline_of(&invalid).is_err());
        }
    }

    #[test]
    fn root_adr_0478_i6_reject_integer_overflow_in_rational_payload() {
        for (n, d) in [(i64::MAX as i128 + 1, 1), (1, i64::MAX as i128 + 1)] {
            let invalid = Value::Array(vec![int(9u8), span_value(sp(0, 1)), Value::Tag(30, Box::new(Value::Array(vec![Value::Int(n), Value::Int(d)]))), Value::Null]);
            assert!(inline_of(&invalid).is_err());
        }
    }

    #[test]
    fn root_adr_0478_i6_reject_old_integer_number() {
        let old = Value::Array(vec![int(9u8), span_value(sp(0, 1)), int(1i64), Value::Null]);
        assert!(inline_of(&old).is_err(), "Number requires canonical rational tag 30");
    }

    #[test]
    fn root_adr_0478_i3_accept_fraction_number() {
        let fraction = Value::Array(vec![int(9u8), span_value(sp(0, 1)), Value::Tag(30, Box::new(Value::Array(vec![int(1i64), int(3i64)]))), Value::Null]);
        let decoded = inline_of(&fraction).expect("rational Number");
        assert_eq!(inline_value(&decoded), fraction);
    }


    #[test]
    fn inline_roundtrip() {
        let xs = vec![
            Inline::Text { span: sp(0, 3), text: "漢字".into(), origins: None },
            Inline::Warichu { span: sp(0, 3), text: "割注".into() },
            Inline::Upright { span: sp(0, 3), text: "AB".into() },
            Inline::Ruby { span: sp(0, 3), ruby: RubyAnnotation::new(vec![Inline::Text { span: sp(0, 3), text: "漢".into(), origins: None }], "かん".into()) },
            Inline::Ruby {
                span: sp(0, 3),
                ruby: RubyAnnotation {
                    base: vec![Inline::Text { span: sp(0, 3), text: "東".into(), origins: None }],
                    reading: "とう".into(),
                    other_reading: Some("Tō".into()),
                    options: Value::Array(vec![Value::Int(1), Value::Int(0), Value::Null, Value::Text("start".into()), Value::Array(vec![]), Value::Array(vec![])]),
                },
            },
            Inline::Tcy { span: sp(1, 2), content: TcyContent::Number((-5).into()) },
            Inline::Aki { span: sp(1, 2), zw: None, sp: Some(Sp(65536)) },
            Inline::Deferred { span: sp(1, 2), expr: Value::Array(vec![Value::Int(0), span_value(sp(1, 2)), Value::Int(3)]) },
            Inline::ChannelItem { span: sp(1, 2), channel: "glossary".into(), key: Some("k".into()), reading: None, body: vec![] },
            Inline::LineBreak { span: sp(4, 4) },
            Inline::Link { span: sp(1, 2), uri: "https://example.com/".into(), body: vec![Inline::Text { span: sp(1, 2), text: "例".into(), origins: None }] },
        ];
        let bytes = encode(&inlines_value(&xs));
        assert_eq!(inlines_of(&decode(&bytes).unwrap()).unwrap(), xs);
    }

    #[test]
    fn root_adr_0582_i1_i2_i3_font_controls_survive_filter_document_roundtrip() {
        let span = span_value(sp(0, 20));
        let argument = span_value(sp(3, 5));
        let feature = Value::Array(vec![argument.clone(), text("salt=2")]);
        let instance = Value::Array(vec![argument.clone(), text("Semibold")]);
        let axis = Value::Array(vec![argument.clone(), text("wght"), rational_value(Rational::new(1101, 2).unwrap())]);
        let variation = Value::Array(vec![int(32u8), span.clone(), text("葛"), text("\u{e0100}")]);
        let cid = Value::Array(vec![
            int(33u8),
            span.clone(),
            Value::Array(vec![argument.clone(), int(1234u64)]),
            Value::Array(vec![argument.clone(), text("body")]),
            Value::Array(vec![argument, text("Adobe-Japan1")]),
            text("葛"),
        ]);
        let features = Value::Array(vec![int(34u8), span.clone(), Value::Array(vec![feature]), Value::Array(vec![variation, cid])]);
        let axes = Value::Array(vec![int(35u8), span.clone(), instance, Value::Array(vec![axis]), Value::Array(vec![features])]);
        let paragraph = Value::Array(vec![int(10u8), Value::Null, Value::Array(vec![axes])]);
        let block = Value::Array(vec![span, Value::Null, Value::Null, paragraph]);
        let original = Value::Array(vec![int(ABI_VERSION), int(1u64), Value::Array(vec![block])]);
        let mut doc = document_of(&original).expect("the SDK must decode the host's font controls");
        doc.map_inlines(&mut |inlines| inlines);
        assert_eq!(encode(&document_value(&doc)), encode(&original));
    }

    /// the bytes of a language span are those of the host: [21, span, lang, inlines] (docs/adr ADR 0187)
    #[test]
    fn lang_bytes() {
        let x = Inline::Lang { span: sp(0, 1), lang: "en".into(), body: vec![] };
        let bytes = encode(&inline_value(&x));
        let expected: Vec<u8> = [&[0x84, 0x15, 0x83, 0x01, 0x00, 0x01, 0x62][..], b"en", &[0x80][..]].concat();
        assert_eq!(bytes, expected);
        assert_eq!(inline_of(&decode(&bytes).unwrap()).unwrap(), x);
    }

    /// the language of a block goes back and forth with the same bytes: [span, label, lang, body] (docs/adr ADR 0187)
    #[test]
    fn block_lang_bytes() {
        let b = Block { span: sp(0, 1), label: None, lang: Some("de-CH-1996".into()), body: BlockBody::Paragraph { style: None, inlines: vec![] } };
        let bytes = encode(&block_value(&b));
        let expected: Vec<u8> = [&[0x84, 0x83, 0x01, 0x00, 0x01, 0xf6, 0x6a][..], b"de-CH-1996", &[0x83, 0x0a, 0xf6, 0x80][..]].concat();
        assert_eq!(bytes, expected);
        assert_eq!(block_of(&decode(&bytes).unwrap()).unwrap(), b);
        let none = Block { lang: None, ..b };
        assert_eq!(block_of(&decode(&encode(&block_value(&none))).unwrap()).unwrap(), none);
    }

    /// the bytes of a table are those of the host: [14, [aligns, widths, caption, nonumber, style, header, rows]] (docs/adr/0262)
    #[test]
    fn table_bytes() {
        let b = Block {
            span: sp(0, 1),
            label: None,
            lang: None,
            body: BlockBody::Table {
                alignments: vec![1],
                widths: vec![Value::Array(vec![Value::Int(0)])],
                caption: Some(vec![]),
                nonumber: true,
                style: None,
                header: vec![vec![]],
                rows: vec![],
            },
        };
        let bytes = encode(&block_value(&b));
        let expected: Vec<u8> = vec![0x84, 0x83, 0x01, 0x00, 0x01, 0xf6, 0xf6, 0x82, 0x0e, 0x87, 0x81, 0x01, 0x81, 0x81, 0x00, 0x80, 0xf5, 0xf6, 0x81, 0x80, 0x80];
        assert_eq!(bytes, expected);
        assert_eq!(block_of(&decode(&bytes).unwrap()).unwrap(), b);
    }

    /// the bytes of a note are those of the host: [23, span, number, [+ block]] (docs/adr/0263)
    #[test]
    fn note_bytes() {
        let x = Inline::Note { span: sp(0, 1), number: 2, label: None, body: note_body(sp(0, 1), vec![]) };
        let bytes = encode(&inline_value(&x));
        let expected: Vec<u8> = vec![0x84, 0x17, 0x83, 0x01, 0x00, 0x01, 0x02, 0x81, 0x84, 0x83, 0x01, 0x00, 0x01, 0xf6, 0xf6, 0x83, 0x0a, 0xf6, 0x80];
        assert_eq!(bytes, expected);
        assert_eq!(inline_of(&decode(&bytes).unwrap()).unwrap(), x);
        let s = Inline::Sidenote { span: sp(0, 1), number: 1, label: None, body: note_body(sp(0, 1), vec![]) };
        assert_eq!(encode(&inline_value(&s))[1], 0x18);
        assert_eq!(inline_of(&decode(&encode(&inline_value(&s))).unwrap()).unwrap(), s);
    }

    /// the bytes of an endnote are those of the host: [26, span, number, [+ block]] (root ADR 0412)
    #[test]
    fn endnote_bytes() {
        let x = Inline::Endnote { span: sp(0, 1), number: 3, label: None, body: note_body(sp(0, 1), vec![]) };
        let bytes = encode(&inline_value(&x));
        let expected: Vec<u8> = vec![0x84, 0x18, 0x1a, 0x83, 0x01, 0x00, 0x01, 0x03, 0x81, 0x84, 0x83, 0x01, 0x00, 0x01, 0xf6, 0xf6, 0x83, 0x0a, 0xf6, 0x80];
        assert_eq!(bytes, expected);
        assert_eq!(inline_of(&decode(&bytes).unwrap()).unwrap(), x);
    }

    /// the label of a note is the element after its body; a note without one keeps the bytes of before (root ADR 0422)
    #[test]
    fn note_label_bytes() {
        let x = Inline::Note { span: sp(0, 1), number: 1, label: Some("x".to_string()), body: note_body(sp(0, 1), vec![]) };
        let bytes = encode(&inline_value(&x));
        let expected: Vec<u8> = vec![0x85, 0x17, 0x83, 0x01, 0x00, 0x01, 0x01, 0x81, 0x84, 0x83, 0x01, 0x00, 0x01, 0xf6, 0xf6, 0x83, 0x0a, 0xf6, 0x80, 0x61, b'x'];
        assert_eq!(bytes, expected);
        assert_eq!(inline_of(&decode(&bytes).unwrap()).unwrap(), x);
        for y in [
            Inline::Sidenote { span: sp(0, 1), number: 2, label: Some("y".to_string()), body: note_body(sp(0, 1), vec![]) },
            Inline::Endnote { span: sp(0, 1), number: 3, label: Some("z".to_string()), body: note_body(sp(0, 1), vec![]) },
            Inline::Endnote { span: sp(0, 1), number: 3, label: None, body: note_body(sp(0, 1), vec![]) },
        ] {
            assert_eq!(inline_of(&decode(&encode(&inline_value(&y))).unwrap()).unwrap(), y);
        }
        let none = Inline::Note { span: sp(0, 1), number: 1, label: None, body: note_body(sp(0, 1), vec![]) };
        assert_eq!(encode(&inline_value(&none))[0], 0x84);
    }

    /// the bytes of a citation are those of the host: [25, span, [+ item]] (docs/adr/0266)
    #[test]
    fn cite_bytes() {
        let x = Inline::Cite { span: sp(0, 1), items: vec![CiteItem::key("a")] };
        let bytes = encode(&inline_value(&x));
        let expected: Vec<u8> = vec![0x83, 0x18, 0x19, 0x83, 0x01, 0x00, 0x01, 0x81, 0x84, 0x61, b'a', 0xf6, 0x80, 0x80];
        assert_eq!(bytes, expected);
        assert_eq!(inline_of(&decode(&bytes).unwrap()).unwrap(), x);
        let p = Inline::Cite {
            span: sp(0, 1),
            items: vec![
                CiteItem { key: "a".into(), locator: Some(Locator { label: "page".into(), value: LocatorValue::Range(5, 7) }), prefix: vec![], suffix: vec![], form: CitationForm::Normal },
                CiteItem { key: "b".into(), locator: Some(Locator { label: "page".into(), value: LocatorValue::Text("xii".into()) }), prefix: vec![], suffix: vec![], form: CitationForm::Normal },
                CiteItem { key: "c".into(), locator: Some(Locator { label: "chapter".into(), value: LocatorValue::Number(2) }), prefix: vec![], suffix: vec![], form: CitationForm::Normal },
            ],
        };
        assert_eq!(inline_of(&decode(&encode(&inline_value(&p))).unwrap()).unwrap(), p);
    }

    #[test]
    fn citation_year_only_bytes() {
        let source = Value::Array(vec![text("a"), Value::Null, Value::Array(vec![]), Value::Array(vec![]), text("year")]);
        let decoded = cite_item_of(&source).expect("root ADR 0470 year form");
        assert_eq!(cite_item_value(&decoded), source);
    }

    #[test]
    fn citation_year_only_stays_with_its_locator_and_affixes() {
        let mut year = CiteItem::key("a");
        year.form = CitationForm::Year;
        year.locator = Some(Locator { label: "chapter".into(), value: LocatorValue::Number(3) });
        year.prefix = vec![Inline::Text { span: sp(0, 1), text: "<see>& ".into(), origins: None }];
        year.suffix = vec![Inline::Text { span: sp(0, 1), text: "!".into(), origins: None }];
        let input = Inline::Cite { span: sp(0, 1), items: vec![CiteItem::key("b"), year] };
        assert_eq!(inline_of(&decode(&encode(&inline_value(&input))).unwrap()).unwrap(), input);
    }

    #[test]
    fn citation_year_only_rejects_unknown_forms() {
        for form in [text("author"), text("YEAR"), text(""), int(0u8), Value::Null] {
            let source = Value::Array(vec![text("a"), Value::Null, Value::Array(vec![]), Value::Array(vec![]), form]);
            assert!(cite_item_of(&source).is_err());
        }
    }

    /// the bytes of an index mark are those of the host: [14, span, terms, readings, kind] (docs/adr/0265)
    #[test]
    fn index_mark_bytes() {
        let a = || vec![Inline::Text { span: sp(0, 1), text: "a".into(), origins: None }];
        let x = Inline::IndexMark { span: sp(0, 1), terms: vec![a()], readings: vec!["b".into()], kind: IndexKind::Point };
        let bytes = encode(&inline_value(&x));
        let term = [0x81, 0x83, 0x00, 0x83, 0x01, 0x00, 0x01, 0x61, b'a'];
        let expected: Vec<u8> =
            [&[0x85, 0x0e, 0x83, 0x01, 0x00, 0x01, 0x81][..], &term[..], &[0x81, 0x61, b'b', 0x81, 0x00][..]].concat();
        assert_eq!(bytes, expected);
        assert_eq!(inline_of(&decode(&bytes).unwrap()).unwrap(), x);
        for kind in [
            IndexKind::RangeBegin,
            IndexKind::RangeEnd,
            IndexKind::See(SeeKind::Auto, vec!["c".into()]),
            IndexKind::See(SeeKind::Only, vec!["c".into(), "d".into()]),
            IndexKind::See(SeeKind::Also, vec!["c".into()]),
        ] {
            let y = Inline::IndexMark { span: sp(0, 1), terms: vec![a()], readings: vec!["b".into()], kind };
            assert_eq!(inline_of(&decode(&encode(&inline_value(&y))).unwrap()).unwrap(), y);
        }
    }

    /// root ADR 0789 I7: round-trip marked-up terms
    #[test]
    fn index_mark_terms_with_markup() {
        let s = sp(0, 1);
        let upright = Inline::Upright { span: s, text: "SM".into() };
        let strong = Inline::CharStyle { span: s, style: "strong".into(), body: vec![upright.clone()] };
        for terms in [vec![vec![upright.clone()]], vec![vec![upright.clone(), strong.clone()], vec![strong]]] {
            let readings = terms.iter().map(|_| "え".to_string()).collect();
            let x = Inline::IndexMark { span: s, terms, readings, kind: IndexKind::Point };
            assert_eq!(inline_of(&decode(&encode(&inline_value(&x))).unwrap()).unwrap(), x);
        }
    }

    /// the bytes of a link are those of the host: [20, span, uri, inlines] (docs/adr ADR 0182)
    #[test]
    fn link_bytes() {
        let x = Inline::Link { span: sp(0, 1), uri: "https://e.jp/".into(), body: vec![] };
        let bytes = encode(&inline_value(&x));
        let expected: Vec<u8> = [&[0x84, 0x14, 0x83, 0x01, 0x00, 0x01, 0x6d][..], b"https://e.jp/", &[0x80][..]].concat();
        assert_eq!(bytes, expected);
        assert_eq!(inline_of(&decode(&bytes).unwrap()).unwrap(), x);
    }

    #[test]
    fn document_roundtrip_keeps_other_blocks() {
        let code = Value::Array(vec![Value::Int(11), Value::Int(0)]);
        let d = Document {
            file: 2,
            blocks: vec![
                Block { span: sp(0, 9), label: Some("a".into()), lang: None, body: BlockBody::Paragraph { style: None, inlines: vec![] } },
                Block { span: sp(9, 9), label: None, lang: None, body: BlockBody::Other(code) },
            ],
        };
        let bytes = encode(&document_value(&d));
        assert_eq!(document_of(&decode(&bytes).unwrap()).unwrap(), d);
    }

    // root ADR 0398 A3: SDK filters preserve an unedited separator's tag and name.
    #[test]
    fn root_adr_0398_a3_named_separator_survives_document_and_inline_filter_roundtrip() {
        let separator = Value::Array(vec![Value::Int(15), Value::Text("scene".into())]);
        let d = Document { file: 1, blocks: vec![Block { span: sp(0, 9), label: None, lang: None, body: BlockBody::Other(separator) }] };
        let bytes = encode(&document_value(&d));
        let mut restored = document_of(&decode(&bytes).unwrap()).unwrap();
        restored.map_inlines(&mut |xs| xs);
        assert_eq!(restored, d);
        assert_eq!(encode(&document_value(&restored)), bytes);
    }

    #[test]
    fn map_inlines_visits_list_items() {
        let para = |s: &str| Block { span: sp(0, 1), label: None, lang: None, body: BlockBody::Paragraph { style: None, inlines: vec![Inline::Text { span: sp(0, 1), text: s.into(), origins: None }] } };
        let mut d = Document { file: 1, blocks: vec![para("a"), Block { span: sp(0, 1), label: None, lang: None, body: BlockBody::BulletList(vec![ListItem { number: None, blocks: vec![para("b")] }]) }] };
        let mut seen = Vec::new();
        d.map_inlines(&mut |xs| {
            for x in &xs {
                if let Inline::Text { text, .. } = x {
                    seen.push(text.clone());
                }
            }
            xs
        });
        assert_eq!(seen, vec!["a", "b"]);
    }

    fn seg(kind: SegmentKind, count: u64, a: u64, b: u64) -> Segment {
        Segment { kind, count, span: sp(a, b) }
    }

    fn origin_text(text: &str, span: Span, segments: Vec<Segment>) -> Inline {
        Inline::Text { span, text: text.into(), origins: Some(Origins(segments)) }
    }

    fn wire_text(text: &str, segments: Value) -> Value {
        Value::Array(vec![int(0u8), span_value(sp(0, 9)), Value::Text(text.into()), segments])
    }

    fn wire_seg(kind: u64, count: u64, a: u64, b: u64) -> Value {
        Value::Array(vec![int(kind), int(count), span_value(sp(a, b))])
    }

    // root ADR 0609 I14: a text decoded with origins and returned unchanged re-encodes the same table.
    #[test]
    fn root_adr_0609_i14_text_with_each_segment_kind_roundtrips() {
        use SegmentKind::*;
        let x = origin_text("漢#x", sp(0, 9), vec![seg(OneToOne, 1, 0, 3), seg(Token, 1, 3, 5), seg(Node, 1, 5, 9)]);
        let wire = wire_text("漢#x", Value::Array(vec![wire_seg(0, 1, 0, 3), wire_seg(1, 1, 3, 5), wire_seg(2, 1, 5, 9)]));
        assert_eq!(inline_value(&x), wire);
        let bytes = encode(&wire);
        let back = inline_of(&decode(&bytes).unwrap()).unwrap();
        assert_eq!(back, x);
        assert_eq!(encode(&inline_value(&back)), bytes);
        for k in [OneToOne, Token, Node] {
            let (n, b) = if k == Token { (1, 2) } else { (2, 2) };
            let text = if k == Token { "#" } else { "ab" };
            let y = origin_text(text, sp(0, 2), vec![seg(k, n, 0, b)]);
            assert_eq!(inline_of(&decode(&encode(&inline_value(&y))).unwrap()).unwrap(), y);
        }
    }

    #[test]
    fn root_adr_0609_text_without_origins_keeps_the_three_element_form() {
        let x = Inline::Text { span: sp(0, 1), text: "a".into(), origins: None };
        let wire = Value::Array(vec![int(0u8), span_value(sp(0, 1)), Value::Text("a".into())]);
        assert_eq!(inline_value(&x), wire);
        assert_eq!(inline_of(&wire).unwrap(), x);
    }

    #[test]
    fn root_adr_0609_empty_origins_of_an_empty_text_decode() {
        let wire = wire_text("", Value::Array(vec![]));
        assert_eq!(inline_of(&wire).unwrap(), origin_text("", sp(0, 9), vec![]));
    }

    #[test]
    fn root_adr_0609_malformed_origins_are_rejected() {
        let cases = [
            ("bad kind", "ab", vec![wire_seg(3, 2, 0, 2)]),
            ("count 0", "ab", vec![wire_seg(0, 0, 0, 0), wire_seg(0, 2, 0, 2)]),
            ("token of two characters", "ab", vec![wire_seg(1, 2, 0, 2)]),
            ("sum short", "abc", vec![wire_seg(0, 2, 0, 2)]),
            ("sum long", "a", vec![wire_seg(0, 1, 0, 1), wire_seg(2, 1, 1, 2)]),
            ("one-to-one byte length", "漢", vec![wire_seg(0, 1, 0, 1)]),
            ("start after end", "a", vec![wire_seg(2, 1, 3, 2)]),
            ("origins of an empty text", "", vec![wire_seg(2, 1, 0, 1)]),
        ];
        for (name, text, segs) in cases {
            assert!(inline_of(&wire_text(text, Value::Array(segs))).is_err(), "{name}");
        }
        assert!(inline_of(&wire_text("a", Value::Array(vec![Value::Array(vec![int(0u8), int(1u8)])]))).is_err(), "segment of two elements");
        assert!(inline_of(&wire_text("a", Value::Null)).is_err(), "origins not an array");
    }

    // root ADR 0609 I18: span_of on the boundary inputs of 「Emet の位置の値」.
    #[test]
    fn root_adr_0609_i18_span_of_boundaries() {
        use SegmentKind::*;
        let point = |a: u64| sp(a, a);
        let empty = Inline::Text { span: sp(7, 7), text: String::new(), origins: None };
        assert_eq!(empty.span_of(0, 0), Ok(point(7)));
        assert_eq!(empty.span_of(0, 1), Err(SpanOfError::EndPastText { end: 1, len: 0 }));
        let five = origin_text("abcde", sp(10, 15), vec![seg(OneToOne, 5, 10, 15)]);
        assert_eq!(five.span_of(2, 2), Ok(point(12)));
        assert_eq!(five.span_of(5, 5), Ok(point(15)));
        assert_eq!(five.span_of(0, 1), Ok(sp(10, 11)));
        assert_eq!(five.span_of(0, 5), Ok(sp(10, 15)));
        assert_eq!(five.span_of(0, 6), Err(SpanOfError::EndPastText { end: 6, len: 5 }));
        assert_eq!(five.span_of(3, 2), Err(SpanOfError::StartAfterEnd { start: 3, end: 2 }));
        // without origins every character maps to the span of the text
        let plain = Inline::Text { span: sp(10, 15), text: "abcde".into(), origins: None };
        assert_eq!(plain.span_of(2, 2), Ok(point(10)));
        assert_eq!(plain.span_of(5, 5), Ok(point(15)));
        assert_eq!(plain.span_of(1, 2), Ok(sp(10, 15)));
        // UTF-8: each character of a one-to-one segment maps to its own bytes
        let kanji = origin_text("漢字", sp(0, 6), vec![seg(OneToOne, 2, 0, 6)]);
        assert_eq!(kanji.span_of(1, 2), Ok(sp(3, 6)));
        assert_eq!(kanji.span_of(1, 1), Ok(point(3)));
    }

    #[test]
    fn root_adr_0609_i18_span_of_escape_token_and_node_segments() {
        use SegmentKind::*;
        // `a\#b`: the `#` maps to the whole escape
        let escaped = origin_text("a#b", sp(0, 4), vec![seg(OneToOne, 1, 0, 1), seg(Token, 1, 1, 3), seg(OneToOne, 1, 3, 4)]);
        assert_eq!(escaped.span_of(1, 2), Ok(sp(1, 3)));
        assert_eq!(escaped.span_of(1, 1), Ok(sp(1, 1)));
        assert_eq!(escaped.span_of(2, 2), Ok(sp(3, 3)));
        assert_eq!(escaped.span_of(0, 3), Ok(sp(0, 4)));
        // a node segment: both characters map to the span of the node
        let node = origin_text("xyz", sp(0, 20), vec![seg(OneToOne, 1, 0, 1), seg(Node, 2, 5, 20)]);
        assert_eq!(node.span_of(1, 3), Ok(sp(5, 20)));
        assert_eq!(node.span_of(2, 3), Ok(sp(5, 20)));
        assert_eq!(node.span_of(0, 2), Ok(sp(0, 20)));
        assert_eq!(node.span_of(3, 3), Ok(sp(20, 20)));
        // an inline that is not a text gives its span
        assert_eq!(Inline::LineBreak { span: sp(4, 5) }.span_of(0, 0), Ok(sp(4, 5)));
    }

    #[test]
    fn root_adr_0701_i1_i2_figure_source_roundtrip() {
        let file_src = FigureSource::File("images/photo.jpg".into());
        let file_val = figure_source_value(&file_src);
        assert_eq!(file_val, Value::Text("images/photo.jpg".into()));
        assert_eq!(figure_source_of(&file_val).unwrap(), file_src);

        let tikz_src = FigureSource::Tikz {
            body: vec![
                LocatedText { span: sp(12, 20), text: "\\draw (0,0) -- (1,0);".into() },
            ],
            options: Some(LocatedText { span: sp(2, 9), text: "scale=1.2".into() }),
        };
        let tikz_bytes = encode(&figure_source_value(&tikz_src));
        assert_eq!(figure_source_of(&decode(&tikz_bytes).unwrap()).unwrap(), tikz_src);

        let tikz_no_opts = FigureSource::Tikz { body: vec![], options: None };
        let no_opts_bytes = encode(&figure_source_value(&tikz_no_opts));
        assert_eq!(figure_source_of(&decode(&no_opts_bytes).unwrap()).unwrap(), tikz_no_opts);

        assert!(figure_source_of(&Value::Array(vec![Value::Int(1), Value::Array(vec![]), Value::Null])).is_err());
    }

    #[test]
    fn root_adr_0700_i1_preserve_existing_document_nodes() {
        let d = Document {
            file: 1,
            blocks: vec![Block {
                span: sp(0, 12),
                label: None,
                lang: None,
                body: BlockBody::Paragraph {
                    style: None,
                    inlines: vec![
                        Inline::VariationGlyph { span: sp(0, 2), base: '葛', selector: '\u{e0100}', fallback: None },
                        Inline::FontAxes {
                            span: sp(2, 12),
                            instance: Some((sp(3, 7), "Bold".into())),
                            axes: vec![(sp(8, 12), "wght".into(), Rational::from(700))],
                            body: vec![Inline::Text { span: sp(2, 3), text: "x".into(), origins: None }],
                        },
                    ],
                },
            }],
        };
        let bytes = encode(&document_value(&d));
        let mut decoded = document_of(&decode(&bytes).unwrap()).unwrap();
        decoded.map_inlines(&mut |xs| xs);
        assert_eq!(decoded, d);
        assert_eq!(encode(&document_value(&decoded)), bytes);
    }

    #[test]
    fn root_adr_0783_i4_a_displayed_formula_in_a_paragraph_round_trips() {
        let row = |start: u64, label: Option<String>| MathRow {
            span: sp(start, start + 4),
            source: "a = b".into(),
            cells: vec![MathExpr::Atom("a = b".into())],
            numbered: label.is_some(),
            tag: None,
            label,
        };
        let written = |s: &str| Inline::Text { span: sp(0, 3), text: s.into(), origins: None };
        let formula = |label: Option<String>, rows: Vec<MathRow>| Inline::DisplayMath {
            span: sp(4, 12),
            label,
            source: "a = b".into(),
            environment: "align".into(),
            rows,
        };
        let inlines = vec![
            written("前"),
            formula(Some("eq:one".into()), vec![row(4, Some("eq:row".into())), row(8, None)]),
            formula(None, vec![row(4, None)]),
            written("後"),
        ];
        let block = |body: BlockBody| Block { span: sp(0, 20), label: None, lang: None, body };
        let doc = Document {
            file: 1,
            blocks: vec![
                block(BlockBody::Paragraph { style: None, inlines: inlines.clone() }),
                block(BlockBody::Theorem {
                    style: StyleRef::named("theorem"),
                    head: TheoremHead { name: "定理".into(), number: None, qed: false },
                    inlines,
                }),
            ],
        };
        let bytes = encode(&document_value(&doc));
        let mut decoded = document_of(&decode(&bytes).unwrap()).unwrap();
        decoded.map_inlines(&mut |xs| xs);
        assert_eq!(decoded, doc);
        assert_eq!(encode(&document_value(&decoded)), bytes);
    }

    #[test]
    fn root_adr_0786_i12_round_trip_inline_pictures() {
        let picture = |body: Vec<LocatedText>, options| Inline::TikzInline { span: sp(0, 40), alt: "図 \u{1f600}".into(), body, options };
        let lines = vec![
            LocatedText { span: sp(5, 11), text: "\\fill ".into() },
            LocatedText { span: sp(12, 30), text: "(0,0) circle (2pt);".into() },
        ];
        for one in [
            picture(lines.clone(), Some(LocatedText { span: sp(2, 4), text: "scale=2".into() })),
            picture(lines, None),
            picture(vec![], None),
        ] {
            let bytes = encode(&inline_value(&one));
            assert_eq!(inline_of(&decode(&bytes).unwrap()).unwrap(), one);
            assert_eq!(one.span(), sp(0, 40));
        }
        // the source of a picture is never the path of a file
        let file = Value::Array(vec![int(53u8), span_value(sp(0, 1)), text("a"), text("a.svg")]);
        assert!(inline_of(&file).is_err());
    }

    #[test]
    fn root_adr_0700_i2_round_trip_math_and_theorem_nodes_across_sdks() {
        let script = MathExpr::Script {
            base: Box::new(MathExpr::Atom("x".into())),
            sub: None,
            sup: Some(Box::new(MathExpr::Atom("2".into()))),
        };
        let inline_math = Inline::MathInline {
            span: sp(0, 5),
            source: "x^2".into(),
            expr: script.clone(),
        };
        let align_block = Block {
            span: sp(10, 40),
            label: Some("eq:align".into()),
            lang: None,
            body: BlockBody::MathBlock {
                source: "a &= b \\\\\n  &= c".into(),
                environment: "align".into(),
                rows: vec![
                    MathRow {
                        span: sp(10, 22),
                        source: "a &= b".into(),
                        cells: vec![MathExpr::Atom("a".into()), MathExpr::Atom("b".into())],
                        numbered: true,
                        tag: Some("(1)".into()),
                        label: Some("eq:first".into()),
                    },
                    MathRow {
                        span: sp(23, 40),
                        source: "  &= c".into(),
                        cells: vec![MathExpr::Seq(vec![]), MathExpr::Atom("c".into())],
                        numbered: false,
                        tag: None,
                        label: None,
                    },
                ],
            },
        };
        let theorem = Block {
            span: sp(41, 60),
            label: Some("thm:1".into()),
            lang: Some("ja".into()),
            body: BlockBody::Theorem {
                style: StyleRef {
                    name: "theorem".into(),
                    keys: vec![("indent".into(), StyleValue::Word("0".into()))],
                },
                head: TheoremHead {
                    name: "定理".into(),
                    number: None,
                    qed: true,
                },
                inlines: vec![inline_math.clone()],
            },
        };
        let doc = Document {
            file: 1,
            blocks: vec![
                Block {
                    span: sp(0, 6),
                    label: None,
                    lang: None,
                    body: BlockBody::Paragraph { style: None, inlines: vec![inline_math] },
                },
                align_block,
                theorem,
            ],
        };
        let bytes = encode(&document_value(&doc));
        let mut decoded = document_of(&decode(&bytes).unwrap()).unwrap();
        assert_eq!(decoded, doc);
        assert_eq!(encode(&document_value(&decoded)), bytes);
        decoded.map_inlines(&mut |xs| xs);
        assert_eq!(decoded, doc);
    }

    #[test]
    fn root_adr_0700_i3_reject_malformed_math_and_theorem_nodes() {
        // Inline tag 37 placed in block-body position must be rejected
        let inline_in_block = Value::Array(vec![
            span_value(sp(0, 1)),
            Value::Null,
            Value::Null,
            Value::Array(vec![int(37u8), span_value(sp(0, 1)), text("x"), Value::Array(vec![int(0u8), text("x")])]),
        ]);
        assert!(block_of(&inline_in_block).is_err());

        // Block tag 36 (not a valid block tag; or malformed tag 37/38) and operator with integer name
        let bad_op_expr = Value::Array(vec![
            int(37u8),
            span_value(sp(0, 1)),
            text("x"),
            Value::Array(vec![int(2u8), int(42u8), Value::Array(vec![])]),
        ]);
        assert!(inline_of(&bad_op_expr).is_err());

        // Empty rows in math-block-body must be rejected ([+ math-row])
        let empty_rows = Value::Array(vec![
            span_value(sp(0, 1)),
            Value::Null,
            Value::Null,
            Value::Array(vec![int(37u8), text("x"), text("equation"), Value::Array(vec![])]),
        ]);
        assert!(block_of(&empty_rows).is_err());

        // Empty cells in math-row must be rejected ([+ math-expr])
        let empty_cells = Value::Array(vec![
            span_value(sp(0, 1)),
            Value::Null,
            Value::Null,
            Value::Array(vec![
                int(37u8),
                text("x"),
                text("equation"),
                Value::Array(vec![Value::Array(vec![
                    span_value(sp(0, 1)),
                    text("x"),
                    Value::Array(vec![]),
                    Value::Bool(true),
                    Value::Null,
                    Value::Null,
                ])]),
            ]),
        ]);
        assert!(block_of(&empty_cells).is_err());
    }

    #[test]
    fn root_adr_0723_i2_i3_round_trip_and_reject_misplaced_math_tags() {
        // math-block-body placed in inline-no-ruby position must be rejected
        let block_in_inline = Value::Array(vec![
            int(37u8),
            text("x"),
            text("equation"),
            Value::Array(vec![]),
        ]);
        assert!(inline_of(&block_in_inline).is_err());

        // theorem-body (38) placed in inline-no-ruby position must be rejected
        let theorem_in_inline = Value::Array(vec![
            int(38u8),
            text("theorem"),
            Value::Array(vec![text("定理"), Value::Null, Value::Bool(false)]),
            Value::Array(vec![]),
        ]);
        assert!(inline_of(&theorem_in_inline).is_err());

        // theorem-body missing head fields must be rejected
        let bad_theorem = Value::Array(vec![
            span_value(sp(0, 1)),
            Value::Null,
            Value::Null,
            Value::Array(vec![int(38u8), text("theorem"), Value::Array(vec![text("定理")]), Value::Array(vec![])]),
        ]);
        assert!(block_of(&bad_theorem).is_err());
    }
}
