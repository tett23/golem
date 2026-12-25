import ArgumentLoweringShape
import KwArgTraceModel
variable [PegModel.ParseEnv]
namespace KeywordLoweringShape
open PegModel CstWrapper KeywordTrace ArgumentLoweringShape
set_option autoImplicit false

def Fields (fields : List Element) : Prop :=
  ∃ name middle children,
    fields = [.node "KeywordArgument" (.token "Word" name :: .token "Eq" middle :: children)] ∧
      KeywordValueFields children

private theorem leaf_fields (env : Params) (name : String) (fuel : Nat) (input rest : List Char)
    (fields : List Element) (tokenFlag : Generated.pegGrammar.tokens.contains name = true)
    (inlineFlag : Generated.pegGrammar.inline.contains name = false)
    (hit : leaf Generated.pegGrammar env fuel name [] input = .ok (some (rest,fields))) :
    fields = [.token name (consumed input rest)] := by
  unfold leaf at hit
  cases raw : recognizeEnv Generated.pegGrammar env fuel (.ref name []) input with
  | error reason => simp [raw] at hit
  | ok answer => cases answer with
    | none => simp [raw] at hit
    | some after =>
      simp [raw,tokenFlag,inlineFlag,wrap] at hit
      obtain ⟨rfl,eq⟩ := hit
      exact eq.symm

theorem keyword_shape (ind fuel : Nat) (input : List Char) :
    Valid Fields (keyword Generated.pegGrammar ind fuel input) := by
  unfold keyword
  split
  · trivial
  · unfold bodyEnv
    rw [QuotedArgumentRules.keyword_found]
    have htpl : (QuotedArgumentRules.keywordLayout (QuotedArgumentRules.sourceRule "KeywordArgument")).templateParams = [] := by rfl
    have hpar : (QuotedArgumentRules.keywordLayout (QuotedArgumentRules.sourceRule "KeywordArgument")).params = ["ind"] := by rfl
    have hmap : List.mapM (integer [("ind", ind)]) ["ind"] = some [ind] := by rfl
    have halts : (QuotedArgumentRules.keywordLayout (QuotedArgumentRules.sourceRule "KeywordArgument")).alts.map (·.items) =
        [QuotedArgumentRules.keywordItems] := by rfl
    dsimp only
    rw [htpl, hpar, halts, hmap]
    dsimp only [List.isEmpty, List.length, beq_self_eq_true, ite_true, List.zip, List.zipWith]
    change Valid Fields (finish Generated.pegGrammar "KeywordArgument" input
      (choicesEnv [("ind", ind)] _ [QuotedArgumentRules.keywordItems] input))
    simp only [QuotedArgumentRules.keywordItems,choicesEnv,KeywordTrace.sequenceEnv]
    simp only [show ("Word" == "ArgValue") = false by decide,
      show ("Eq" == "ArgValue") = false by decide,show ("ArgValue" == "ArgValue") = true by decide,
      if_false,if_true]
    cases wordHit : leaf Generated.pegGrammar [("ind", ind)] (fuel-2) "Word" [] input with
    | error e => trivial
    | ok wordAnswer => cases wordAnswer with
      | none => trivial
      | some wordPair =>
        rcases wordPair with ⟨afterName,nameFields⟩
        have wordFields := leaf_fields _ "Word" (fuel-2) input afterName nameFields
          CstWrapper.word_token CstWrapper.word_not_inline wordHit
        simp only
        cases eqHit : leaf Generated.pegGrammar [("ind", ind)] (fuel-2) "Eq" [] afterName with
        | error e => trivial
        | ok eqAnswer => cases eqAnswer with
          | none => trivial
          | some eqPair =>
            rcases eqPair with ⟨afterEq,eqFields⟩
            have equalFields := leaf_fields _ "Eq" (fuel-2) afterName afterEq eqFields
              CstWrapper.eq_token CstWrapper.eq_not_inline eqHit
            have child := ArgumentLoweringShape.valueEnv_shape [("ind", ind)] (fuel-2) ["True","ind"] afterEq
            simp only
            cases valHit : valueEnv Generated.pegGrammar [("ind", ind)] (fuel-2) ["True","ind"] afterEq with
            | error e => trivial
            | ok valAnswer => cases valAnswer with
              | none => trivial
              | some valPair =>
                rcases valPair with ⟨rest,valueFields⟩
                rw [valHit] at child
                simp only [finish,Except.map,Option.map]
                rw [CstWrapper.I1_generated_keyword_node]
                change Fields [.node "KeywordArgument" (nameFields ++ (eqFields ++ (valueFields ++ [])))]
                refine ⟨consumed input afterName,consumed afterName afterEq,valueFields,?_,child⟩
                simp [wordFields,equalFields]

theorem kwarg_shape (ind fuel : Nat) (input : List Char) :
    Valid Fields (KwArgTrace.read Generated.pegGrammar ind fuel input) := by
  unfold KwArgTrace.read
  split
  · trivial
  · unfold bodyEnv
    have metadata := KwArgTrace.kwarg_found
    cases found : Generated.pegGrammar.rules.find? (fun rule => rule.name == "KwArg") with
    | none => simp [found] at metadata
    | some rule =>
      rw [found] at metadata
      have metadata := Option.some.inj metadata
      have params : rule.params = ["ind"] := congrArg Prod.fst metadata
      have templates : rule.templateParams = [] := congrArg (Prod.fst ∘ Prod.snd) metadata
      have items : rule.alts.map (·.items) = [.ref "KeywordArgument" ["ind"]]::KwArgTrace.fallback := congrArg (Prod.snd ∘ Prod.snd) metadata
      have fallback : KwArgTrace.fallback = [[.andPred (.lit "**[" "'**['"),.ref "SplatArgument" []]] := by rfl
      have hmap : List.mapM (integer [("ind", ind)]) ["ind"] = some [ind] := by rfl
      rw [fallback] at items
      simp only [params,templates,items,hmap]
      change Valid Fields (finish Generated.pegGrammar "KwArg" input
        (choicesEnv [("ind", ind)] _ [[.ref "KeywordArgument" ["ind"]],
          [.andPred (.lit "**[" "'**['"),.ref "SplatArgument" []]] input))
      simp only [choicesEnv,KeywordTrace.sequenceEnv]
      simp only [show ("KeywordArgument" == "KeywordArgument") = true by decide,hmap,if_true]
      have child := keyword_shape ind (fuel-2) input
      cases hit : keyword Generated.pegGrammar ind (fuel-2) input with
      | error reason => trivial
      | ok answer => cases answer with
        | none => trivial
        | some pair =>
          rcases pair with ⟨rest,fields⟩
          rw [hit] at child
          simpa [finish,Except.map,wrap,KwArgTrace.kwarg_inline,Valid] using child

def Corresponds (fields : List Element) (rest : List Char)
    (result : Except String (Option (List Char × List (List Char × KeywordLowering.Value)))) : Prop :=
  (∃ name middle chars,
    fields = [.node "KeywordArgument" [.token "Word" name,.token "Eq" middle,.token "Word" chars]] ∧
      result = .ok (some (rest,[(name,.word chars)]))) ∨
  (∃ name middle chars,
    fields = [.node "KeywordArgument" [.token "Word" name,.token "Eq" middle,.token "StringLit" chars]] ∧
      result = .ok (some (rest,[(name,.string (KeywordLowering.unquote chars))]))) ∨
  (∃ name middle chars,
    fields = [.node "KeywordArgument" [.token "Word" name,.token "Eq" middle,.token "SymbolLit" chars]] ∧
      result = .ok (some (rest,[])))

private theorem lower_corresponds (result : Result) (rest : List Char) (fields : List Element)
    (hit : result = .ok (some (rest,fields))) (shape : Fields fields) :
    Corresponds fields rest (KeywordTrace.lower result) := by
  obtain ⟨name,middle,children,eq,shape⟩ := shape
  rcases shape with (⟨chars,childEq⟩ | ⟨chars,childEq⟩) | ⟨chars,childEq⟩
  · apply Or.inl
    refine ⟨name,middle,chars,?_,?_⟩
    · rw [eq,childEq]
    · rw [hit,eq,childEq]; rfl
  · apply Or.inr; apply Or.inl
    refine ⟨name,middle,chars,?_,?_⟩
    · rw [eq,childEq]
    · rw [hit,eq,childEq]; rfl
  · apply Or.inr; apply Or.inr
    refine ⟨name,middle,chars,?_,?_⟩
    · rw [eq,childEq]
    · rw [hit,eq,childEq]; rfl

theorem I1_keyword (ind fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : keyword Generated.pegGrammar ind fuel input = .ok (some (rest,fields))) :
    Corresponds fields rest (KeywordTrace.lower (keyword Generated.pegGrammar ind fuel input)) := by
  have shape := keyword_shape ind fuel input
  rw [hit] at shape
  exact lower_corresponds _ rest fields hit shape

theorem I1_kwarg (ind fuel : Nat) (input rest : List Char) (fields : List Element)
    (hit : KwArgTrace.read Generated.pegGrammar ind fuel input = .ok (some (rest,fields))) :
    Corresponds fields rest (KeywordTrace.lower (KwArgTrace.read Generated.pegGrammar ind fuel input)) := by
  have shape := kwarg_shape ind fuel input
  rw [hit] at shape
  exact lower_corresponds _ rest fields hit shape
#print axioms I1_keyword
#print axioms I1_kwarg
end KeywordLoweringShape
