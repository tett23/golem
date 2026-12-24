import CommentTotal
variable [PegModel.ParseEnv]
namespace ExpressionTriviaEmpty
open PegModel PegModelTest
set_option autoImplicit false
abbrev Clean (input : List Char) : Prop :=
  ∀ c rest, input = c::rest → LineBoundaryTotal.whitespace c = false ∧ c ≠ '%'

private theorem prefixes (input : List Char) (clean : Clean input) :
    "%%".toList.isPrefixOf input = false ∧ "%%=".toList.isPrefixOf input = false := by
  cases input with
  | nil => decide
  | cons c rest =>
    have distinct := (clean c rest rfl).2
    have unequal : ('%' == c) = false := by
      cases hit : ('%' == c)
      · rfl
      · exact False.elim (distinct (eq_of_beq hit).symm)
    simp [List.isPrefixOf, unequal]

private theorem comments (input : List Char) (extra : Nat) (clean : Clean input) :
    recognizeEnv Generated.pegGrammar [] (input.length+15+extra) (.ref "ProofComment" []) input = .ok none ∧
    recognizeEnv Generated.pegGrammar [] (input.length+15+extra) (.ref "Comment" []) input = .ok none := by
  have a := CommentTotal.generated_comment "ProofComment" "%%=" "'%%='" [] input extra (Or.inr ⟨rfl,rfl,rfl⟩)
  have b := CommentTotal.generated_comment "Comment" "%%" "'%%'" [] input extra (Or.inl ⟨rfl,rfl,rfl⟩)
  simpa [CommentTotal.result,(prefixes input clean).1,(prefixes input clean).2] using And.intro a b

private theorem whitespace (input : List Char) (extra : Nat) (clean : Clean input) :
    recognizeEnv Generated.pegGrammar [] (input.length+4+extra) (.ref "Ws" []) input = .ok none := by
  rw [LineBoundaryTotal.ws]
  cases input with
  | nil => rfl
  | cons c rest => simp [LineBoundaryTotal.wsResult,(clean c rest rfl).1]

private theorem optional_whitespace (input : List Char) (extra : Nat) (clean : Clean input) :
    recognizeEnv Generated.pegGrammar [] (input.length+5+extra) (.opt (.ref "Ws" [])) input = .ok (some input) := by
  rw [show input.length+5+extra=(input.length+4+extra)+1 by omega]
  change ((match recognizeEnv Generated.pegGrammar [] (input.length+4+extra) (.ref "Ws" []) input with
    | .error reason => .error reason
    | .ok none => .ok (some input)
    | .ok hit => .ok hit) : ParseResult) = _
  rw [whitespace input extra clean]

private theorem expression_comment (input : List Char) (extra : Nat) (clean : Clean input) :
    recognizeEnv Generated.pegGrammar [] (input.length+17+extra) (.ref "ExprComment" []) input = .ok none := by
  let fuel := input.length+15+extra
  rw [show input.length+17+extra=fuel+1+1 by dsimp [fuel]; omega]
  change runChoices (fun xs => runSequence (fun sc item rest => recognizeEnv Generated.pegGrammar sc fuel item rest)
    (fun _ _ _ => .ok none) [] xs input) [[.ref "ProofComment" []],[.ref "Comment" []]] = _
  have both := comments input extra clean
  change recognizeEnv Generated.pegGrammar [] fuel (.ref "ProofComment" []) input = .ok none ∧
    recognizeEnv Generated.pegGrammar [] fuel (.ref "Comment" []) input = .ok none at both
  simp [runChoices,foldChoice,runSequence,both.1,both.2,List.foldlM] <;> rfl
private def item := Expr.choice [[.opt (.ref "Ws" []), .ref "ExprComment" []]]

private theorem item_miss (input : List Char) (extra : Nat) (clean : Clean input) :
    recognizeEnv Generated.pegGrammar [] (input.length+18+extra) item input = .ok none := by
  let fuel := input.length+17+extra
  rw [show input.length+18+extra=fuel+1 by dsimp [fuel]; omega]
  change runChoices (fun xs => runSequence (fun sc expr rest => recognizeEnv Generated.pegGrammar sc fuel expr rest)
    (fun _ _ _ => .ok none) [] xs input) [[.opt (.ref "Ws" []),.ref "ExprComment" []]] = _
  have white := optional_whitespace input (12+extra) clean
  rw [show input.length+5+(12+extra)=fuel by dsimp [fuel]; omega] at white
  have comment := expression_comment input extra clean
  change recognizeEnv Generated.pegGrammar [] fuel (.ref "ExprComment" []) input = .ok none at comment
  simp [runChoices,foldChoice,runSequence,List.foldlM,white,comment] <;> rfl

private theorem star_empty (input : List Char) (extra : Nat) (clean : Clean input) :
    recognizeEnv Generated.pegGrammar [] (input.length+19+extra) (.star item) input = .ok (some input) := by
  let fuel := input.length+18+extra
  rw [show input.length+19+extra=fuel+1 by dsimp [fuel]; omega]
  change ((match recognizeEnv Generated.pegGrammar [] fuel item input with
    | .error reason => .error reason
    | .ok none => .ok (some input)
    | .ok (some rest) => if rest.length < input.length then
        recognizeEnv Generated.pegGrammar [] fuel (.star item) rest
      else .error "zero-width repetition") : ParseResult) = _
  rw [item_miss input extra clean]

theorem I1_generated_empty_trivia (input : List Char) (extra : Nat) (clean : Clean input) :
    recognizeEnv Generated.pegGrammar [] (input.length+21+extra) (.ref "ES" []) input = .ok (some input) := by
  let fuel := input.length+19+extra
  rw [show input.length+21+extra=fuel+1+1 by dsimp [fuel]; omega]
  change runChoices (fun xs => runSequence (fun sc expr rest => recognizeEnv Generated.pegGrammar sc fuel expr rest)
    (fun _ _ _ => .ok none) [] xs input) [[.star item,.opt (.ref "Ws" [])]] = _
  have white := optional_whitespace input (14+extra) clean
  rw [show input.length+5+(14+extra)=fuel by dsimp [fuel]; omega] at white
  have repeated := star_empty input extra clean
  change recognizeEnv Generated.pegGrammar [] fuel (.star item) input = .ok (some input) at repeated
  simp [runChoices,foldChoice,runSequence,List.foldlM,white,repeated] <;> rfl
#print axioms I1_generated_empty_trivia
end ExpressionTriviaEmpty
