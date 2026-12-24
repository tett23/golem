import ExprIdentCapture
import ExprIdentTrace
import ExpressionTriviaEmpty
variable [PegModel.ParseEnv]
namespace VarPathLexical
open CstWrapper
set_option autoImplicit false

structure Name where
  initial : Char
  tail : List Char
  head : ExpressionIdentTotal.starts initial = true
  valid : ∀ c ∈ tail, ExpressionIdentTotal.continues c = true

def chars (name : Name) : List Char := name.initial :: name.tail

def tailSpelling : List Name → List Char
  | [] => []
  | name::names => '.' :: (chars name ++ tailSpelling names)

def spelling (first : Name) (rest : List Name) (suffix : List Char) : List Char :=
  chars first ++ tailSpelling rest ++ ']'::suffix

theorem chars_nonempty (name : Name) : chars name ≠ [] := by simp [chars]
theorem chars_length_pos (name : Name) : 0 < (chars name).length := by simp [chars]

theorem first_continues (name : Name) : ExpressionIdentTotal.continues name.initial = true := by
  have h := name.head
  change [(97,122),(65,90),(95,95)].any (fun (lo,hi) => lo ≤ name.initial.toNat && name.initial.toNat ≤ hi) = true at h
  change [(97,122),(65,90),(48,57),(95,95)].any (fun (lo,hi) => lo ≤ name.initial.toNat && name.initial.toNat ≤ hi) = true
  simp at h ⊢
  omega

theorem chars_continues (name : Name) : ∀ c ∈ chars name, ExpressionIdentTotal.continues c = true := by
  intro c member
  simp only [chars,List.mem_cons] at member
  rcases member with h | h
  · subst c; exact first_continues name
  · exact name.valid c h

private theorem start_clean (c : Char) (head : ExpressionIdentTotal.starts c = true) :
    LineBoundaryTotal.whitespace c = false ∧ c ≠ '%' := by
  change [(97,122),(65,90),(95,95)].any (fun (lo,hi) => lo ≤ c.toNat && c.toNat ≤ hi) = true at head
  have limits : c.toNat ≠ 32 ∧ c.toNat ≠ 9 ∧ c.toNat ≠ 37 := by
    simp at head
    omega
  constructor
  · change [(32,32),(9,9)].any (fun (lo,hi) => lo ≤ c.toNat && c.toNat ≤ hi) = false
    simp [Bool.or_eq_false_iff,Bool.and_eq_false_iff]
    omega
  · intro h
    subst c
    exact limits.2.2 rfl

theorem name_clean (name : Name) (suffix : List Char) :
    ExpressionTriviaEmpty.Clean (chars name ++ suffix) := by
  intro c rest h
  have first : c = name.initial := by injection h with same; exact same.symm
  subst c
  exact start_clean name.initial name.head

theorem dot_clean (suffix : List Char) : ExpressionTriviaEmpty.Clean ('.'::suffix) := by
  intro c rest h
  have first : c = '.' := by injection h with same; exact same.symm
  subst c
  decide

theorem rbr_clean (suffix : List Char) : ExpressionTriviaEmpty.Clean (']'::suffix) := by
  intro c rest h
  have first : c = ']' := by injection h with same; exact same.symm
  subst c
  decide

theorem tail_boundary (names : List Name) (suffix : List Char) :
    ∀ c rest, tailSpelling names ++ ']'::suffix = c::rest → ExpressionIdentTotal.continues c = false := by
  intro c rest h
  cases names with
  | nil =>
    have first : c = ']' := by injection h with same; exact same.symm
    subst c
    decide
  | cons name names =>
    have first : c = '.' := by injection h with same; exact same.symm
    subst c
    decide

theorem name_token (name : Name) (suffix : List Char) (extra : Nat)
    (boundary : ∀ c rest, suffix = c::rest → ExpressionIdentTotal.continues c = false) :
    ExprIdentTrace.capture ((chars name ++ suffix).length+4+extra) (chars name ++ suffix) =
      .ok (some (suffix,[.token "ExprIdent" (chars name)])) := by
  exact ExprIdentCapture.I1_generated_ident_token name.initial name.tail suffix extra name.head name.valid boundary

theorem dot_token (suffix : List Char) (extra : Nat) :
    project Generated.pegGrammar "Dot" (extra+3) ('.'::suffix) [] =
      .ok (some (suffix,[.token "Dot" ['.']])) := by
  have hit : PegModel.recognizeEnv Generated.pegGrammar [] (extra+3) (.ref "Dot" []) ('.'::suffix) = .ok (some suffix) := by
    have literal : PegModel.recognizeEnv Generated.pegGrammar [] (extra+1) (.lit "." "'.'") ('.'::suffix) = .ok (some suffix) := by
      have total := PegModelTest.literal_total Generated.pegGrammar [] extra "." "'.'" ('.'::suffix)
      simpa [List.isPrefixOf] using total
    change PegModel.runChoices (fun items => PegModel.runSequence
      (fun scope item source => PegModel.recognizeEnv Generated.pegGrammar scope (extra+1) item source)
      _ [] items ('.'::suffix)) [[.lit "." "'.'"]] = .ok (some suffix)
    simp [PegModel.runChoices,PegModel.foldChoice,PegModel.runSequence,literal,Except.map] <;> rfl
  unfold project
  rw [hit]
  simp only
  rw [wrap_token _ _ _ _ _ (by decide) (by decide)]
  exact congrArg (fun raw => (Except.ok (some (suffix,[Element.token "Dot" raw])) :
    Except String (Option (List Char × List Element)))) (consumed_append ['.'] suffix)

theorem empty_es (input : List Char) (extra : Nat) (clean : ExpressionTriviaEmpty.Clean input) :
    project Generated.pegGrammar "ES" (input.length+21+extra) input [] =
      .ok (some (input,[])) := by
  unfold project
  rw [ExpressionTriviaEmpty.I1_generated_empty_trivia input extra clean]
  simp only
  rw [wrap_inline _ _ _ _ _ (by decide)]

#print axioms name_token
#print axioms dot_token
#print axioms empty_es
end VarPathLexical
