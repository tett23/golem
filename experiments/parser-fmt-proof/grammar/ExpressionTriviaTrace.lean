import ExpressionTriviaTraceModel
import UnboundSequenceTotal
import ExpressionTriviaEmpty
variable [PegModel.ParseEnv]
namespace ExpressionTriviaTrace
open PegModel CstWrapper KeywordTrace
set_option autoImplicit false

private theorem append_erasure (fields : List Element) (result : Result) :
    erase (appendFields fields result) = erase result := by
  cases result with
  | error reason => rfl
  | ok value => cases value <;> rfl

private theorem sequence_erasure (read : Expr → List Char → Result)
    (raw : Expr → List Char → ParseResult) (items : List Expr) (input : List Char)
    (same : ∀ item ∈ items, ∀ source, erase (read item source) = raw item source) :
    erase (sequence read items input) = UnboundSequenceTotal.follow raw items input := by
  induction items generalizing input with
  | nil => rfl
  | cons item items ih =>
    have head := same item (by simp) input
    have tail : ∀ item ∈ items, ∀ source, erase (read item source) = raw item source :=
      fun item member => same item (by simp [member])
    simp only [sequence,UnboundSequenceTotal.follow,←head]
    cases hit : read item input with
    | error reason => rfl
    | ok value => cases value with
      | none => rfl
      | some pair =>
        rcases pair with ⟨rest,fields⟩
        rw [append_erasure]
        exact ih rest tail

private theorem choices_erasure {α : Type} (read : α → Result) (raw : α → ParseResult)
    (items : List α) (same : ∀ item ∈ items, erase (read item) = raw item) :
    erase (foldChoice read items) = foldChoice raw items := by
  induction items with
  | nil => rfl
  | cons item items ih =>
    have head := same item (by simp)
    have tail : ∀ item ∈ items, erase (read item) = raw item := fun item member => same item (by simp [member])
    simp only [foldChoice,List.foldlM]
    cases hit : read item with
    | error reason =>
      have bad : raw item = .error reason := by rw [←head,hit]; rfl
      rw [bad]; rfl
    | ok value => cases value with
      | none =>
        have miss : raw item = .ok none := by rw [←head,hit]; rfl
        rw [miss]
        exact ih tail
      | some pair =>
        have yes : raw item = .ok (some pair.1) := by rw [←head,hit]; rfl
        rw [yes]
        change erase (items.foldlM _ (some pair)) = items.foldlM _ (some pair.1)
        clear ih same head tail hit yes
        induction items with
        | nil => rfl
        | cons _ _ ih => exact ih

private theorem fold_congr {α β : Type} (left right : α → Except String (Option β))
    (items : List α) (same : ∀ item ∈ items, left item = right item) :
    foldChoice left items = foldChoice right items := by
  induction items with
  | nil => rfl
  | cons item items ih =>
    have head := same item (by simp)
    have tail : ∀ item ∈ items, left item = right item := fun item member => same item (by simp [member])
    simp only [foldChoice,List.foldlM,head]
    cases right item with
    | error reason => rfl
    | ok value => cases value with
      | none => exact ih tail
      | some value =>
        change items.foldlM _ (some value) = items.foldlM _ (some value)
        clear ih same head tail
        induction items with
        | nil => rfl
        | cons _ _ ih => exact ih

private theorem unbound (item : Expr) (supported : Supported item) :
    ∀ name child, item ≠ .bind (some name) child := by
  cases supported <;> intros <;> simp

private theorem es_supported : Supported (body "ES") := by
  change Supported (.choice [[.star (.choice [[.opt (.ref "Ws" []),.ref "ExprComment" []]]),.opt (.ref "Ws" [])]])
  apply Supported.choices
  intro items member item found
  simp only [List.mem_cons,List.not_mem_nil,or_false] at member
  subst items
  simp only [List.mem_cons,List.not_mem_nil,or_false] at found
  rcases found with h | h
  · subst item
    apply Supported.repetition
    apply Supported.choices
    intro items member item found
    simp only [List.mem_cons,List.not_mem_nil,or_false] at member
    subst items
    simp only [List.mem_cons,List.not_mem_nil,or_false] at found
    rcases found with h | h
    · subst item; exact .optional _ (.token _ (by decide))
    · subst item; exact .comment
  · subst item; exact .optional _ (.token _ (by decide))

private theorem comment_supported : Supported (body "ExprComment") := by
  change Supported (.choice [[.ref "ProofComment" []],[.ref "Comment" []]])
  apply Supported.choices
  intro items member item found
  simp only [List.mem_cons,List.not_mem_nil,or_false] at member
  rcases member with h | h <;> subst items <;>
    simp only [List.mem_cons,List.not_mem_nil,or_false] at found <;>
    subst item <;> exact .token _ (by decide)

private theorem finish_erasure (name : String) (input : List Char) (result : Result) :
    erase (finish Generated.pegGrammar name input result) = erase result := by
  cases result with
  | error reason => rfl
  | ok value => cases value <;> rfl

theorem readExpr_erasure (fuel : Nat) (expr : Expr) (input : List Char)
    (supported : Supported expr) :
    erase (readExpr fuel expr input) = recognizeEnv Generated.pegGrammar [] fuel expr input := by
  induction fuel generalizing expr input with
  | zero => rfl
  | succ fuel ih =>
    cases supported with
    | token name allowed =>
      simp only [readExpr,allowed,ite_true]
      exact project_erasure _ _ _ _ _
    | es =>
      change erase (finish Generated.pegGrammar "ES" input (readExpr fuel (body "ES") input)) =
        recognizeEnv Generated.pegGrammar [] fuel (body "ES") input
      rw [finish_erasure]
      exact ih _ input es_supported
    | comment =>
      change erase (finish Generated.pegGrammar "ExprComment" input (readExpr fuel (body "ExprComment") input)) =
        recognizeEnv Generated.pegGrammar [] fuel (body "ExprComment") input
      rw [finish_erasure]
      exact ih _ input comment_supported
    | optional child supported =>
      simp only [readExpr]
      have childEq := ih child input supported
      change _ = (match recognizeEnv Generated.pegGrammar [] fuel child input with
        | .error reason => .error reason
        | .ok none => .ok (some input)
        | .ok hit => .ok hit)
      rw [←childEq]
      cases hit : readExpr fuel child input with
      | error reason => rfl
      | ok value => cases value <;> rfl
    | choices alts children =>
      simp only [readExpr]
      rw [choices_erasure (raw := fun items =>
        UnboundSequenceTotal.follow (recognizeEnv Generated.pegGrammar [] fuel) items input)
        _ alts (fun items member => sequence_erasure _ _ items input
          (fun item found source => ih item source (children items member item found)))]
      change foldChoice _ alts = foldChoice (fun items => runSequence _ _ [] items input) alts
      apply fold_congr
      intro items member
      exact (UnboundSequenceTotal.sequence (fun scope item rest => recognizeEnv Generated.pegGrammar scope fuel item rest) _ [] items input
        (fun item found => unbound item (children items member item found))).symm
    | repetition child supported =>
      simp only [readExpr]
      have childEq := ih child input supported
      change _ = (match recognizeEnv Generated.pegGrammar [] fuel child input with
        | .error reason => .error reason
        | .ok none => .ok (some input)
        | .ok (some rest) => if rest.length < input.length then
            recognizeEnv Generated.pegGrammar [] fuel (.star child) rest
          else .error "zero-width repetition")
      rw [←childEq]
      cases hit : readExpr fuel child input with
      | error reason => rfl
      | ok value => cases value with
        | none => rfl
        | some pair =>
          rcases pair with ⟨rest,fields⟩
          change erase (if rest.length < input.length then _ else _) =
            if rest.length < input.length then _ else _
          split
          · rw [append_erasure]; exact ih (.star child) rest (.repetition child supported)
          · rfl

theorem I1_erasure (fuel : Nat) (input : List Char) :
    erase (capture fuel input) = recognizeEnv Generated.pegGrammar [] fuel (.ref "ES" []) input :=
  readExpr_erasure fuel _ input .es
#print axioms I1_erasure
namespace Empty
open PegModel PegModelTest
abbrev Clean := ExpressionTriviaEmpty.Clean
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

private theorem optional_capture (input : List Char) (extra : Nat) (clean : Clean input) :
    readExpr (input.length+5+extra) (.opt (.ref "Ws" [])) input = .ok (some (input,[])) := by
  rw [show input.length+5+extra=(input.length+4+extra)+1 by omega]
  have miss := whitespace input extra clean
  have child : readExpr (input.length+4+extra) (.ref "Ws" []) input = .ok none := by
    rw [show input.length+4+extra=(input.length+3+extra)+1 by omega]
    change CstWrapper.project Generated.pegGrammar "Ws" (input.length+3+extra+1) input [] = _
    rw [show input.length+3+extra+1=input.length+4+extra by omega]
    simp [CstWrapper.project,miss]
  change ((match readExpr (input.length+4+extra) (.ref "Ws" []) input with
    | .error reason => .error reason
    | .ok none => .ok (some (input,[]))
    | .ok hit => .ok hit) : Result) = _
  rw [child]

private theorem comment_capture (input : List Char) (extra : Nat) (clean : Clean input) :
    readExpr (input.length+17+extra) (.ref "ExprComment" []) input = .ok none := by
  have erased := readExpr_erasure (input.length+17+extra) (.ref "ExprComment" []) input .comment
  rw [expression_comment input extra clean] at erased
  cases hit : readExpr (input.length+17+extra) (.ref "ExprComment" []) input with
  | error reason => rw [hit] at erased; cases erased
  | ok value => cases value with
    | none => rfl
    | some pair => rw [hit] at erased; cases erased

private def item := Expr.choice [[.opt (.ref "Ws" []),.ref "ExprComment" []]]
private theorem item_capture (input : List Char) (extra : Nat) (clean : Clean input) :
    readExpr (input.length+18+extra) item input = .ok none := by
  let fuel := input.length+17+extra
  have white := optional_capture input (12+extra) clean
  rw [show input.length+5+(12+extra)=fuel by dsimp [fuel]; omega] at white
  have comment := comment_capture input extra clean
  change readExpr fuel (.ref "ExprComment" []) input = .ok none at comment
  rw [show input.length+18+extra=fuel+1 by dsimp [fuel]; omega]
  simp only [item,readExpr]
  simp [foldChoice,List.foldlM,sequence,white,comment,appendFields,Except.map]

private theorem star_capture (input : List Char) (extra : Nat) (clean : Clean input) :
    readExpr (input.length+19+extra) (.star item) input = .ok (some (input,[])) := by
  rw [show input.length+19+extra=(input.length+18+extra)+1 by omega]
  change ((match readExpr (input.length+18+extra) item input with
    | .error reason => .error reason
    | .ok none => .ok (some (input,[]))
    | .ok (some (rest,fields)) => if rest.length < input.length then
        appendFields fields (readExpr (input.length+18+extra) (.star item) rest)
      else .error "zero-width repetition") : Result) = _
  rw [item_capture input extra clean]

theorem capture (input : List Char) (extra : Nat) (clean : Clean input) :
    ExpressionTriviaTrace.capture (input.length+21+extra) input = .ok (some (input,[])) := by
  let fuel := input.length+19+extra
  have white := optional_capture input (14+extra) clean
  rw [show input.length+5+(14+extra)=fuel by dsimp [fuel]; omega] at white
  have repeated := star_capture input extra clean
  change readExpr fuel (.star item) input = .ok (some (input,[])) at repeated
  rw [show input.length+21+extra=(fuel+1)+1 by dsimp [fuel]; omega]
  change finish Generated.pegGrammar "ES" input
    (readExpr (fuel+1) (.choice [[.star item,.opt (.ref "Ws" [])]]) input) = _
  simp only [readExpr]
  simp [foldChoice,List.foldlM,sequence,repeated,white,appendFields,Except.map,finish]
  rfl
end Empty

theorem empty_capture (input : List Char) (extra : Nat) (clean : ExpressionTriviaEmpty.Clean input) :
    capture (input.length+21+extra) input = .ok (some (input,[])) := Empty.capture input extra clean
#print axioms empty_capture
end ExpressionTriviaTrace
