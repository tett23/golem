import Lean

namespace ManuscriptConversion

abbrev Bytes := List UInt8

inductive Dialect where
  | gfm | zenn | latex | tikz
  deriving DecidableEq, Repr

inductive Kind where
  | paragraph | heading | items | table | code | math | figure | raw | preamble
  deriving DecidableEq, Repr

structure Piece where
  kind : Kind
  source : Bytes
  deriving DecidableEq, Repr

abbrev Parser := Dialect → Bytes → Except String (List Piece)
abbrev Encoder := Dialect → Piece → Bytes

def sourceOf (ps : List Piece) : Bytes :=
  ps.bind Piece.source

-- The newlines as LF: CRLF (13 10) and a lone CR (13).
def lf : Bytes → Bytes
  | [] => []
  | b :: r =>
    if b = 13 then
      match r with
      | [] => [10]
      | c :: r' => if c = 10 then 10 :: lf r' else 10 :: lf (c :: r')
    else b :: lf r

-- The bytes a string literal writes after a backslash: \ " ] | and LF.
def special (b : UInt8) : Bool :=
  b == 92 || b == 34 || b == 93 || b == 124 || b == 10

def escape : Bytes → Bytes
  | [] => []
  | b :: r => if special b then 92 :: b :: escape r else b :: escape r

-- The bytes of a literal up to its closing quote, and what follows it; the
-- flag says whether a backslash is before the first byte.
def unescape : Bool → Bytes → Option (Bytes × Bytes)
  | _, [] => none
  | true, b :: r => (unescape false r).map fun v => (b :: v.1, v.2)
  | false, b :: r =>
    if b = 34 then some ([], r)
    else if b = 92 then unescape true r
    else (unescape false r).map fun v => (b :: v.1, v.2)

-- [unconverted "
def markOpen : Bytes := "[unconverted \"".toUTF8.data.toList

-- ]
def markClose : Bytes := [93]

-- What is not converted is a mark that has its source as a value (root ADR 0834).
def mark (source : Bytes) : Bytes :=
  markOpen ++ (escape (lf source) ++ 34 :: markClose)

-- The value of the mark at the start of the bytes, and what follows its literal.
def readMark (s : Bytes) : Option (Bytes × Bytes) :=
  unescape false (s.drop markOpen.length)

def emit (encode : Encoder) (d : Dialect) (p : Piece) : Bytes :=
  match p.kind with
  | .raw => mark p.source
  | .preamble => mark p.source
  | _ => encode d p

def output (encode : Encoder) (d : Dialect) (ps : List Piece) : Bytes :=
  ps.bind (emit encode d)

def convert (parse : Parser) (encode : Encoder) (d : Dialect) (input : Bytes) :=
  (parse d input).map (output encode d)

-- One consuming transition of the grammar, including recovery.
abbrev Step := Dialect → Bytes → Piece → Bytes → Prop

inductive Trace (step : Step) (d : Dialect) : Bytes → List Piece → Prop where
  | done : Trace step d [] []
  | more {s p rest ps} : step d s p rest → Trace step d rest ps →
      Trace step d s (p :: ps)

def Consumes (step : Step) : Prop :=
  ∀ d s p rest, step d s p rest →
    p.source ≠ [] ∧ s = p.source ++ rest ∧ (p.kind = .preamble → d = .latex)

def Refines (parse : Parser) (step : Step) : Prop :=
  ∀ d s ps, parse d s = .ok ps → Trace step d s ps

theorem progress {step : Step} (hC : Consumes step) {d s p rest}
    (hStep : step d s p rest) : rest.length < s.length := by
  rcases hC d s p rest hStep with ⟨hNe, hEq, _⟩
  rw [hEq, List.length_append]
  cases hSrc : p.source with
  | nil => exact False.elim (hNe hSrc)
  | cons _ _ =>
    simp only [List.length_cons]
    omega

theorem partition {step : Step} (hC : Consumes step) {d s ps}
    (hTr : Trace step d s ps) : sourceOf ps = s ∧ ps.length ≤ s.length := by
  induction hTr with
  | done =>
    exact ⟨rfl, Nat.le_refl 0⟩
  | @more s p rest ps hStep _ ih =>
    have _ : rest.length < s.length := progress hC hStep
    rcases hC d s p rest hStep with ⟨_, hEq, _⟩
    rcases ih with ⟨hSrc, hLen⟩
    constructor
    · simp only [sourceOf, List.bind, List.map_cons, List.join] at hSrc ⊢
      rw [hSrc, ← hEq]
    · simp only [List.length_cons]
      omega

theorem preambleOnlyInLatex {step : Step} (hC : Consumes step) {d s ps}
    (hTr : Trace step d s ps) {p} (hMem : p ∈ ps) (hPre : p.kind = .preamble) :
    d = .latex := by
  induction hTr with
  | done =>
    cases hMem
  | @more s q rest qs hStep _ ih =>
    rcases List.mem_cons.mp hMem with rfl | hIn
    · exact (hC d s p rest hStep).2.2 hPre
    · exact ih hIn

theorem escapeReadsBack (t rest : Bytes) :
    unescape false (escape t ++ 34 :: rest) = some (t, rest) := by
  induction t with
  | nil => simp [escape, unescape]
  | cons b r ih =>
    by_cases hSp : special b = true
    · simp [escape, hSp, unescape, ih]
    · have h34 : b ≠ 34 := by
        intro h; subst h; exact hSp (by decide)
      have h92 : b ≠ 92 := by
        intro h; subst h; exact hSp (by decide)
      simp [escape, hSp, unescape, h34, h92, ih]

theorem dropPrefix (pre rest : Bytes) : (pre ++ rest).drop pre.length = rest := by
  induction pre with
  | nil => rfl
  | cons _ _ ih => simpa using ih

theorem markReadsBack (source rest : Bytes) :
    readMark (mark source ++ rest) = some (lf source, markClose ++ rest) := by
  have hDrop : (mark source ++ rest).drop markOpen.length =
      escape (lf source) ++ 34 :: (markClose ++ rest) := by
    simp only [mark, List.append_assoc, List.cons_append]
    exact dropPrefix markOpen _
  rw [readMark, hDrop]
  exact escapeReadsBack (lf source) (markClose ++ rest)

theorem rawAtOffset (encode : Encoder) (d : Dialect) (pre : List Piece)
    (p : Piece) (post : List Piece) (hRaw : p.kind = .raw ∨ p.kind = .preamble) :
    output encode d (pre ++ p :: post) =
      output encode d pre ++ mark p.source ++ output encode d post := by
  induction pre with
  | nil =>
    simp only [List.nil_append, output, List.bind, List.map_cons, List.join, List.append_assoc]
    rcases hRaw with h | h <;> simp [emit, h]
  | cons q qs ih =>
    rw [List.cons_append]
    simp only [output, List.bind, List.map_cons, List.join] at ih ⊢
    rw [ih]
    simp only [List.append_assoc]

theorem conversionContract {step : Step} {parse : Parser}
    (hC : Consumes step) (hR : Refines parse step)
    (encode : Encoder) (d : Dialect) (input : Bytes) (ps : List Piece)
    (hOk : parse d input = .ok ps) :
    sourceOf ps = input ∧
    ps.length ≤ input.length ∧
    (∀ pre p post, ps = pre ++ p :: post →
      (p.kind = .raw ∨ p.kind = .preamble) →
      output encode d ps =
        output encode d pre ++ mark p.source ++ output encode d post ∧
      readMark (mark p.source ++ output encode d post) =
        some (lf p.source, markClose ++ output encode d post)) := by
  have hTr : Trace step d input ps := hR d input ps hOk
  rcases partition hC hTr with ⟨hSrc, hLen⟩
  refine ⟨hSrc, hLen, ?_⟩
  intro pre p post hSplit hRaw
  rw [hSplit]
  exact ⟨rawAtOffset encode d pre p post hRaw, markReadsBack p.source _⟩

-- The recognizer reports a kind and a byte count. The driver owns all slicing.
abbrev Recognizer := Dialect → Bytes → Option (Kind × Nat)

def next (recognize : Recognizer) (d : Dialect) (s : Bytes) : Piece × Bytes :=
  match recognize d s with
  | some (k, n) =>
    if 0 < n ∧ n ≤ s.length ∧ (k ≠ .preamble ∨ d = .latex) then
      (⟨k, s.take n⟩, s.drop n)
    else (⟨.raw, s⟩, [])
  | none => (⟨.raw, s⟩, [])

def stepOf (recognize : Recognizer) : Step :=
  fun d s p rest => s ≠ [] ∧ next recognize d s = (p, rest)

def scan (recognize : Recognizer) (d : Dialect) : Nat → Bytes → List Piece
  | 0, _ => []
  | _ + 1, [] => []
  | fuel + 1, b :: bs =>
    let (p, rest) := next recognize d (b :: bs)
    p :: scan recognize d fuel rest

def parseWith (recognize : Recognizer) : Parser :=
  fun d s => .ok (scan recognize d s.length s)

theorem nextConsumes (recognize : Recognizer) : Consumes (stepOf recognize) := by
  intro d s p rest ⟨hNe, hNext⟩
  simp only [next] at hNext
  cases hRec : recognize d s with
  | none =>
    rw [hRec] at hNext
    injection hNext with hp hrest
    subst hp; subst hrest
    refine ⟨hNe, (List.append_nil _).symm, ?_⟩
    intro hPre
    cases hPre
  | some kn =>
    rcases kn with ⟨k, n⟩
    rw [hRec] at hNext
    dsimp only at hNext
    by_cases hCond : 0 < n ∧ n ≤ s.length ∧ (k ≠ .preamble ∨ d = .latex)
    · rw [if_pos hCond] at hNext
      injection hNext with hp hrest
      subst hp; subst hrest
      rcases hCond with ⟨hPos, hLe, hPre⟩
      have hTakeNe : s.take n ≠ [] := by
        intro hEmpty
        cases n with
        | zero => exact Nat.not_lt_zero 0 hPos
        | succ m =>
          cases s with
          | nil => exact hNe rfl
          | cons _ _ => simp [List.take] at hEmpty
      refine ⟨hTakeNe, (List.take_append_drop n s).symm, ?_⟩
      intro hk
      rcases hPre with hNotPre | hLatex
      · exact False.elim (hNotPre hk)
      · exact hLatex
    · rw [if_neg hCond] at hNext
      injection hNext with hp hrest
      subst hp; subst hrest
      refine ⟨hNe, (List.append_nil _).symm, ?_⟩
      intro hPre
      cases hPre

theorem scanTrace (recognize : Recognizer) (d : Dialect) (fuel : Nat) (s : Bytes)
    (hFuel : s.length ≤ fuel) :
    Trace (stepOf recognize) d s (scan recognize d fuel s) := by
  induction fuel generalizing s with
  | zero =>
    have hNil : s = [] := List.length_eq_zero.mp (Nat.eq_zero_of_le_zero hFuel)
    subst hNil
    exact Trace.done
  | succ fuel ih =>
    cases s with
    | nil =>
      exact Trace.done
    | cons b bs =>
      simp only [scan]
      cases hNext : next recognize d (b :: bs) with
      | mk p rest =>
        have hStep : stepOf recognize d (b :: bs) p rest :=
          ⟨by simp, hNext⟩
        have hLt : rest.length < (b :: bs).length :=
          progress (nextConsumes recognize) hStep
        have hFuelRest : rest.length ≤ fuel := by
          simp only [List.length_cons] at hFuel hLt
          omega
        exact Trace.more hStep (ih rest hFuelRest)

theorem parseRefines (recognize : Recognizer) :
    Refines (parseWith recognize) (stepOf recognize) := by
  intro d s ps hOk
  simp only [parseWith, Except.ok.injEq] at hOk
  rw [← hOk]
  exact scanTrace recognize d s.length s (Nat.le_refl _)

theorem sourcePreserved (recognize : Recognizer) (d : Dialect) (s : Bytes) :
    sourceOf (scan recognize d s.length s) = s := by
  have hOk : parseWith recognize d s = .ok (scan recognize d s.length s) := rfl
  have hTr := parseRefines recognize d s (scan recognize d s.length s) hOk
  exact (partition (nextConsumes recognize) hTr).1

end ManuscriptConversion
