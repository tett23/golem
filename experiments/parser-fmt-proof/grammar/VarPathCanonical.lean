import VarPathLexical
import VarPathKeyword
variable [PegModel.ParseEnv]
namespace VarPathCanonical
open PegModel CstWrapper VarPathLexical VarPathTrace
set_option autoImplicit false

def fields : List Name → List Element
  | [] => []
  | name::names => .token "Dot" ['.'] :: .token "ExprIdent" (chars name) :: fields names

def segment : Expr := .choice [[.ref "ES" [], .ref "Dot" [], .ref "ES" [], .ref "ExprIdent" []]]

private theorem es_at (fuel : Nat) (input : List Char) (clean : ExpressionTriviaEmpty.Clean input)
    (enough : input.length+21 ≤ fuel) :
    readExpr fuel (.ref "ES" []) input = .ok (some (input,[])) := by
  cases fuel with
  | zero => simp at enough <;> omega
  | succ fuel =>
    change ExpressionTriviaTrace.capture (fuel+1) input = _
    rw [show fuel+1=input.length+21+(fuel+1-(input.length+21)) by omega]
    exact ExpressionTriviaTrace.empty_capture _ _ clean

private theorem name_at (fuel : Nat) (name : Name) (suffix : List Char)
    (boundary : ∀ c rest, suffix = c::rest → ExpressionIdentTotal.continues c = false)
    (enough : (chars name ++ suffix).length+4 ≤ fuel) :
    readExpr fuel (.ref "ExprIdent" []) (chars name ++ suffix) =
      .ok (some (suffix,[.token "ExprIdent" (chars name)])) := by
  cases fuel with
  | zero => simp at enough <;> omega
  | succ fuel =>
    change ExprIdentTrace.capture (fuel+1) (chars name ++ suffix) = _
    rw [show fuel+1=(chars name ++ suffix).length+4+(fuel+1-((chars name++suffix).length+4)) by omega]
    exact name_token _ _ _ boundary

private theorem dot_at (fuel : Nat) (suffix : List Char) (enough : 3 ≤ fuel) :
    readExpr fuel (.ref "Dot" []) ('.'::suffix) = .ok (some (suffix,[.token "Dot" ['.']])) := by
  cases fuel with
  | zero => simp at enough <;> omega
  | succ fuel =>
    change project Generated.pegGrammar "Dot" (fuel+1) ('.'::suffix) [] = _
    rw [show fuel+1=(fuel+1-3)+3 by omega]
    exact dot_token _ _

private theorem dot_miss (fuel : Nat) (suffix : List Char) (enough : 3 ≤ fuel) :
    readExpr fuel (.ref "Dot" []) (']'::suffix) = .ok none := by
  cases fuel with
  | zero => simp at enough <;> omega
  | succ fuel =>
    change project Generated.pegGrammar "Dot" (fuel+1) (']'::suffix) [] = _
    obtain ⟨extra,eq⟩ : ∃ extra, fuel+1=extra+3 := ⟨fuel+1-3,by omega⟩
    rw [eq]
    have hit : recognizeEnv Generated.pegGrammar [] (extra+3) (.ref "Dot" []) (']'::suffix) = .ok none := by
      have literal : recognizeEnv Generated.pegGrammar [] (extra+1) (.lit "." "'.'") (']'::suffix) = .ok none := by
        have total := PegModelTest.literal_total Generated.pegGrammar [] extra "." "'.'" (']'::suffix)
        simpa [List.isPrefixOf] using total
      change runChoices (fun items => runSequence
        (fun scope item source => recognizeEnv Generated.pegGrammar scope (extra+1) item source)
        (fun _ _ _ => .ok none) [] items (']'::suffix)) [[.lit "." "'.'"]] = .ok none
      simp [runChoices,foldChoice,runSequence,literal,Except.map] <;> rfl
    simp [project,hit]

private theorem segment_hit (fuel : Nat) (name : Name) (names : List Name) (suffix : List Char)
    (enough : ('.'::(chars name ++ (tailSpelling names ++ ']'::suffix))).length+21 ≤ fuel) :
    readExpr (fuel+1) segment ('.'::(chars name ++ (tailSpelling names ++ ']'::suffix))) =
      .ok (some (tailSpelling names ++ ']'::suffix,
        [.token "Dot" ['.'], .token "ExprIdent" (chars name)])) := by
  let after := tailSpelling names ++ ']'::suffix
  let input := '.'::(chars name ++ after)
  have initial := es_at fuel input (dot_clean _) enough
  have dot := dot_at fuel (chars name ++ after) (by omega)
  have trivia := es_at fuel (chars name ++ after) (name_clean _ _) (by
    change (chars name ++ after).length+21 ≤ fuel
    change (chars name ++ after).length+1+21 ≤ fuel at enough
    omega)
  have nameHit := name_at fuel name after (tail_boundary names suffix) (by
    change (chars name ++ after).length+4 ≤ fuel
    change (chars name ++ after).length+1+21 ≤ fuel at enough
    omega)
  change readExpr (fuel+1) segment input = _
  simp only [segment,readExpr,foldChoice,List.foldlM]
  simp [sequence,initial,dot,trivia,nameHit,appendFields,Except.map]

private theorem segment_miss (fuel : Nat) (suffix : List Char)
    (enough : (']'::suffix).length+21 ≤ fuel) :
    readExpr (fuel+1) segment (']'::suffix) = .ok none := by
  have trivia := es_at fuel (']'::suffix) (rbr_clean _) enough
  have dot := dot_miss fuel suffix (by omega)
  simp only [segment,readExpr,foldChoice,List.foldlM]
  simp [sequence,trivia,dot,appendFields,Except.map]

theorem tail_capture (names : List Name) (suffix : List Char) (fuel : Nat)
    (enough : (tailSpelling names ++ ']'::suffix).length+23 ≤ fuel) :
    readExpr fuel (.star segment) (tailSpelling names ++ ']'::suffix) =
      .ok (some (']'::suffix, fields names)) := by
  induction names generalizing fuel with
  | nil =>
    cases fuel with
    | zero => simp at enough <;> omega
    | succ fuel => cases fuel with
      | zero => simp at enough <;> omega
      | succ fuel =>
        have miss := segment_miss fuel suffix (by
          simp only [tailSpelling,List.nil_append,List.length_cons,Nat.succ_eq_add_one] at enough ⊢
          omega)
        change (match readExpr (fuel+1) segment (']'::suffix) with
          | .error reason => Except.error reason
          | .ok none => .ok (some (']'::suffix,[]))
          | .ok (some (rest,first)) => if rest.length < (']'::suffix).length then
              appendFields first (readExpr (fuel+1) (.star segment) rest)
            else .error "zero-width repetition") = _
        rw [miss]
        rfl
  | cons name names ih =>
    cases fuel with
    | zero => simp at enough <;> omega
    | succ fuel => cases fuel with
      | zero => simp at enough <;> omega
      | succ fuel =>
        let after := tailSpelling names ++ ']'::suffix
        let input := '.'::(chars name ++ after)
        have positive := chars_length_pos name
        have len : input.length = 1+(chars name).length+after.length := by simp [input]; omega
        have same : tailSpelling (name::names) ++ ']'::suffix = input := by
          simp [tailSpelling,input,after,List.append_assoc]
        rw [same] at enough ⊢
        have hit := segment_hit fuel name names suffix (by
          change input.length+21 ≤ fuel
          simp only [Nat.succ_eq_add_one] at enough
          omega)
        change readExpr (fuel+1) segment input = .ok (some (after,[.token "Dot" ['.'],.token "ExprIdent" (chars name)])) at hit
        have recursive := ih (fuel+1) (by change after.length+23 ≤ fuel+1; omega)
        change readExpr (fuel+1) (.star segment) after = .ok (some (']'::suffix,fields names)) at recursive
        change (match readExpr (fuel+1) segment input with
          | .error reason => Except.error reason
          | .ok none => .ok (some (input,[]))
          | .ok (some (rest,first)) => if rest.length < input.length then
              appendFields first (readExpr (fuel+1) (.star segment) rest)
            else .error "zero-width repetition") = _
        rw [hit]
        change (if after.length < input.length then _ else _) = _
        rw [if_pos (by omega),recursive]
        rfl

theorem I1_capture (first : Name) (rest : List Name) (suffix : List Char) (extra : Nat)
    (safe : VarPathKeyword.startsKeyword (spelling first rest suffix) = false) :
    capture ((spelling first rest suffix).length+25+extra) (spelling first rest suffix) =
      .ok (some (']'::suffix,[.node "VarExpr" (.token "ExprIdent" (chars first) :: fields rest)])) := by
  let after := tailSpelling rest ++ ']'::suffix
  let input := spelling first rest suffix
  let fuel := input.length+23+extra
  have inputEq : input = chars first ++ after := by simp [input,spelling,after,List.append_assoc]
  have negative := VarPathKeyword.negative_capture input (input.length+17+extra) safe
  have nbudget : input.length+17+extra+6=fuel := by dsimp [fuel]; omega
  rw [nbudget] at negative
  have nameHit := name_at fuel first after (tail_boundary rest suffix) (by
    rw [←inputEq]
    dsimp [fuel]
    omega)
  rw [←inputEq] at nameHit
  have repeated := tail_capture rest suffix fuel (by
    change after.length+23 ≤ fuel
    have lengthEq : input.length=(chars first).length+after.length := by rw [inputEq,List.length_append]
    dsimp [fuel]
    omega)
  change readExpr fuel (.star segment) after = .ok (some (']'::suffix,fields rest)) at repeated
  have budget : input.length+25+extra=(fuel+1)+1 := by dsimp [fuel]; omega
  change capture (input.length+25+extra) input = _
  rw [budget]
  change KeywordTrace.finish Generated.pegGrammar "VarExpr" input
    (readExpr (fuel+1) (.choice [[.notPred (.ref "Keyword" []),.ref "ExprIdent" [],.star segment]]) input) = _
  simp only [readExpr,foldChoice,List.foldlM]
  simp [sequence,negative,nameHit,repeated,appendFields,Except.map,KeywordTrace.finish]
  rfl

private theorem lower_fields (rest : List Name) :
    ExprIdentTrace.lower (fields rest) = rest.map chars := by
  induction rest with
  | nil => rfl
  | cons name rest ih =>
    change chars name :: ExprIdentTrace.lower (fields rest) = chars name :: rest.map chars
    rw [ih]

theorem I1_names (first : Name) (rest : List Name) (suffix : List Char) (extra : Nat)
    (safe : VarPathKeyword.startsKeyword (spelling first rest suffix) = false) :
    VarPathTrace.read ((spelling first rest suffix).length+25+extra) (spelling first rest suffix) =
      .ok (some (']'::suffix,chars first :: rest.map chars)) := by
  unfold VarPathTrace.read
  rw [I1_capture first rest suffix extra safe]
  simp [Except.map,names,ExprIdentTrace.lower,List.filterMap,←lower_fields rest]

#print axioms I1_capture
#print axioms I1_names
end VarPathCanonical
