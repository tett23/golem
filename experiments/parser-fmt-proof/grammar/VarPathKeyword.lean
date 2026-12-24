import VarPathTrace
variable [PegModel.ParseEnv]
namespace VarPathKeyword
open PegModel PegModelTest
set_option autoImplicit false

-- Lexical prefix classification only; no parser result is a premise.
def continues (c : Char) : Bool :=
  ([(97,122),(48,57),(95,95)] : List (Nat × Nat)).any
    (fun (lo,hi) => lo ≤ c.toNat && c.toNat ≤ hi)

def boundary : List Char → Bool
  | [] => true
  | c::_ => !continues c

def startsKeyword (input : List Char) : Bool :=
  match firstLiteral [("true","'true'"),("false","'false'"),("nil","'nil'")] input with
  | none => false
  | some rest => boundary rest

private theorem expected_miss (input : List Char) (safe : startsKeyword input = false) :
    keywordExpected input = none := by
  unfold startsKeyword at safe
  unfold keywordExpected
  cases found : firstLiteral [("true","'true'"),("false","'false'"),("nil","'nil'")] input with
  | none => simp [found]
  | some rest =>
    simp only [found] at safe ⊢
    cases rest with
    | nil => contradiction
    | cons c tail =>
      have hit : continues c = true := by simpa [boundary] using safe
      simp [continues] at hit
      simp [continues, hit]

theorem keyword_miss (input : List Char) (extra : Nat) (safe : startsKeyword input = false) :
    recognizeEnv Generated.pegGrammar [] (extra+5) (.ref "Keyword" []) input = .ok none := by
  rw [generated_keyword_total,expected_miss input safe]

theorem negative_capture (input : List Char) (extra : Nat) (safe : startsKeyword input = false) :
    VarPathTrace.readExpr (extra+6) (.notPred (.ref "Keyword" [])) input =
      .ok (some (input,[])) := by
  have miss := keyword_miss input extra safe
  change (match recognizeEnv Generated.pegGrammar [] (extra+5) (.ref "Keyword" []) input with
    | .error reason => if isLabelFailure reason then Except.ok (some input) else Except.error reason
    | .ok none => Except.ok (some input)
    | .ok (some _) => Except.ok none).map
      (Option.map fun rest => (rest,[])) = _
  rw [miss]
  rfl
end VarPathKeyword
