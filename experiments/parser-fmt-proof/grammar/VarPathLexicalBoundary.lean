import VarPathLexical
attribute [local instance] PegModel.undeclaredEnv
namespace VarPathLexicalBoundary
open VarPathLexical
set_option autoImplicit false

theorem root_adr0351_i1_nonempty (name : Name) : chars name ≠ [] := chars_nonempty name
theorem root_adr0351_i1_length (name : Name) : 0 < (chars name).length := chars_length_pos name
theorem root_adr0351_i1_initial (name : Name) : ExpressionIdentTotal.continues name.initial = true := first_continues name
theorem root_adr0351_i1_all_chars (name : Name) :
    ∀ c ∈ chars name, ExpressionIdentTotal.continues c = true := chars_continues name
theorem root_adr0351_i1_name_clean (name : Name) (suffix : List Char) :
    ExpressionTriviaEmpty.Clean (chars name ++ suffix) := name_clean name suffix
theorem root_adr0351_i1_tail_boundary (names : List Name) (suffix : List Char) :
    ∀ c rest, tailSpelling names ++ ']'::suffix = c::rest →
      ExpressionIdentTotal.continues c = false := tail_boundary names suffix
theorem root_adr0351_i1_name_token (name : Name) (names : List Name) (suffix : List Char) (extra : Nat) :
    ExprIdentTrace.capture ((chars name ++ (tailSpelling names ++ ']'::suffix)).length+4+extra)
      (chars name ++ (tailSpelling names ++ ']'::suffix)) =
      .ok (some (tailSpelling names ++ ']'::suffix,[.token "ExprIdent" (chars name)])) :=
  name_token name _ extra (tail_boundary names suffix)
theorem root_adr0351_i1_dot_token (suffix : List Char) (extra : Nat) :
    CstWrapper.project Generated.pegGrammar "Dot" (extra+3) ('.'::suffix) [] =
      .ok (some (suffix,[.token "Dot" ['.']])) := dot_token suffix extra
theorem root_adr0351_i1_empty_es (input : List Char) (extra : Nat) (clean : ExpressionTriviaEmpty.Clean input) :
    CstWrapper.project Generated.pegGrammar "ES" (input.length+21+extra) input [] =
      .ok (some (input,[])) := empty_es input extra clean
theorem root_adr0351_i1_dot_clean (suffix : List Char) : ExpressionTriviaEmpty.Clean ('.'::suffix) := dot_clean suffix
theorem root_adr0351_i1_rbr_clean (suffix : List Char) : ExpressionTriviaEmpty.Clean (']'::suffix) := rbr_clean suffix

private def tiny : Name := ⟨'_',[],by decide,by simp⟩
private def limits : Name := ⟨'A',"azAZ09_".toList,by decide,by
  intro c member
  simp only [String.toList,List.mem_cons,List.not_mem_nil,or_false] at member
  rcases member with h | h | h | h | h | h | h <;> subst c <;> decide⟩

theorem root_adr0351_i1_empty_tail : tailSpelling [] = [] := by rfl
theorem root_adr0351_i1_single_tail : tailSpelling [tiny] = ['.','_'] := by rfl
theorem root_adr0351_i1_two_names : spelling tiny [limits] ['星'] = "_.AazAZ09_]星".toList := by rfl
theorem root_adr0351_i1_short_token : ExprIdentTrace.capture 6 "_]".toList =
    .ok (some ([']'],[.token "ExprIdent" ['_']])) := by rfl
theorem root_adr0351_i1_ascii_boundaries : ExprIdentTrace.capture 13 "AazAZ09_]".toList =
    .ok (some ([']'],[.token "ExprIdent" "AazAZ09_".toList])) := by rfl
theorem root_adr0351_i1_minimal_dot : CstWrapper.project Generated.pegGrammar "Dot" 3 ['.'] [] =
    .ok (some ([],[.token "Dot" ['.']])) := by rfl
theorem root_adr0351_i1_empty_trivia : CstWrapper.project Generated.pegGrammar "ES" 21 [] [] =
    .ok (some ([],[])) := by rfl
end VarPathLexicalBoundary
