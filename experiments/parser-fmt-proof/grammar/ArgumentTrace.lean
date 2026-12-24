import ArgumentTraceModel
import KeywordTrace
variable [PegModel.ParseEnv]
namespace ArgumentTrace
open PegModel CstWrapper
variable {ind : Nat}

inductive Argument where
  | positional : KeywordLowering.Value → Argument
  deriving Repr

def arguments (elements : List Element) : List Argument :=
  elements.filterMap fun element => match element with
    | .node "Argument" fields => (TokenLowering.value fields).map Argument.positional
    | _ => none

def lower (result : KeywordTrace.Result) : Except String (Option (List Char × List Argument)) :=
  result.map (fun result => result.map fun (rest,children) => (rest,arguments children))

theorem I1_quoted_capture [PlainQuotes] (parts : List StringRoundTrip.Part) (suffix : List Char) (extra : Nat) :
    let front := '"'::(StringRoundTrip.spell parts ++ ['"'])
    read Generated.pegGrammar ind (parts.length+11+extra) (front++suffix) =
      .ok (some (suffix,[Element.node "Argument" [Element.token "StringLit" front]])) := by
  dsimp only
  unfold read readEnv
  rw [if_neg (by omega)]
  unfold KeywordTrace.bodyEnv
  rw [argument_found]
  have budget : parts.length+11+extra-2 = parts.length+9+extra := by omega
  have valHit : KeywordTrace.valueEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] (parts.length+9+extra) ["allowSymbol","ind"]
      ('"'::(StringRoundTrip.spell parts ++ ['"'])++suffix) =
      .ok (some (suffix,[Element.token "StringLit" ('"'::(StringRoundTrip.spell parts ++ ['"']))])) := by
    unfold KeywordTrace.valueEnv
    rw [if_neg (by omega)]
    unfold KeywordTrace.bodyEnv
    rw [QuotedArgumentRules.value_found]
    change KeywordTrace.finish Generated.pegGrammar "ArgValue" _
      (KeywordTrace.choicesEnv [("allowSymbol", 0), ("ind", ind)]
        (fun scope => KeywordTrace.leaf Generated.pegGrammar scope (parts.length+9+extra-2))
        QuotedArgumentRules.valueItems _) = _
    rw [show parts.length+9+extra-2 = parts.length+7+extra by omega]
    have predFalse : PegModel.predicate [("allowSymbol", 0), ("ind", ind)] " allowSymbol " = some false := by rfl
    simp only [QuotedArgumentRules.valueItems,KeywordTrace.choicesEnv,KeywordTrace.sequenceEnv,predFalse]
    rw [KeywordTrace.leaf_project _ _ _ _ _ CstWrapper.string_token CstWrapper.string_not_inline,
      CstWrapper.I1_generated_quoted_token parts suffix extra []]
    simp [KeywordTrace.finish,Except.map,CstWrapper.I1_generated_argvalue_inline]
  change KeywordTrace.finish Generated.pegGrammar "Argument" _
    (KeywordTrace.choicesEnv [("allowSymbol", 0), ("ind", ind)] _ [[.ref "ArgValue" ["allowSymbol","ind"]]] _) = _
  simp only [KeywordTrace.choicesEnv,KeywordTrace.sequenceEnv,List.isEmpty,budget,
    beq_self_eq_true,ite_true,valHit]
  simp [KeywordTrace.finish,Except.map,CstWrapper.wrap,argument_not_inline,argument_not_token]

theorem I1_word_capture (word : WordRoundTrip.Word) (sep : Char) (tail : List Char) (extra : Nat)
    (safe : WordRoundTrip.startsComment word.chars = false) (blocked : WordRoundTrip.allowed sep = false)
    (noCrlf : ¬(word.chars.getLast? = some '\r' ∧ sep = '\n')) :
    let input := word.chars ++ sep::tail
    read Generated.pegGrammar ind (input.length+12+extra) input =
      .ok (some (sep::tail,[Element.node "Argument" [Element.token "Word" word.chars]])) := by
  dsimp only
  let input := word.chars ++ sep::tail
  unfold read readEnv
  rw [if_neg (by omega)]
  unfold KeywordTrace.bodyEnv
  rw [argument_found]
  have budget : input.length+12+extra-2 = input.length+10+extra := by omega
  have valHit : KeywordTrace.valueEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] (input.length+10+extra) ["allowSymbol","ind"] input =
      .ok (some (sep::tail,[Element.token "Word" word.chars])) := by
    have wordHit : KeywordTrace.leaf Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] (input.length+8+extra) "Word" [] input =
        .ok (some (sep::tail,[Element.token "Word" word.chars])) := by
      rw [KeywordTrace.leaf_project _ _ _ _ _ CstWrapper.word_token CstWrapper.word_not_inline]
      exact CstWrapper.I1_generated_word_token word sep tail extra [] safe blocked noCrlf
    cases chars : word.chars with
    | nil => exact False.elim (word.nonempty chars)
    | cons c cs =>
      have allowed : WordRoundTrip.allowed c = true := word.valid c (by simp [chars])
      have inputEq : input = c::(cs++sep::tail) := by simp [input,chars]
      have misses := WordRoundTrip.ordinary_value_precedence (input.length+extra) 0 ind c (cs++sep::tail) allowed
      dsimp only at misses
      rcases misses with ⟨notString,notExpr,notReserved,notInline⟩
      rw [←inputEq] at notString notExpr notReserved notInline
      have ordered : input.length+extra+8=input.length+8+extra := by omega
      rw [ordered] at notString notExpr notReserved notInline
      have missString : KeywordTrace.leaf Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] (input.length+8+extra) "StringLit" [] input = .ok none := by
        simp [KeywordTrace.leaf,notString]
      have missExpr : KeywordTrace.leaf Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] (input.length+8+extra) "ExprCtx" [] input = .ok none := by
        simp [KeywordTrace.leaf,notExpr]
      have missReserved : KeywordTrace.leaf Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] (input.length+8+extra) "ReservedBracket" [] input = .ok none := by
        simp [KeywordTrace.leaf,notReserved]
      have missInline : KeywordTrace.leaf Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] (input.length+8+extra) "InlineCommand" ["ind"] input = .ok none := by
        simp [KeywordTrace.leaf,notInline]
      unfold KeywordTrace.valueEnv
      rw [if_neg (by omega)]
      unfold KeywordTrace.bodyEnv
      rw [QuotedArgumentRules.value_found]
      change KeywordTrace.finish Generated.pegGrammar "ArgValue" input
        (KeywordTrace.choicesEnv [("allowSymbol", 0), ("ind", ind)]
          (fun scope => KeywordTrace.leaf Generated.pegGrammar scope (input.length+10+extra-2))
          QuotedArgumentRules.valueItems input) = _
      rw [show input.length+10+extra-2=input.length+8+extra by omega]
      have predFalse : PegModel.predicate [("allowSymbol", 0), ("ind", ind)] " allowSymbol " = some false := by rfl
      simp [QuotedArgumentRules.valueItems,KeywordTrace.choicesEnv,KeywordTrace.sequenceEnv,predFalse,
        missString,missExpr,missReserved,missInline,wordHit,
        KeywordTrace.finish,Except.map,CstWrapper.I1_generated_argvalue_inline] <;> exact chars
  change KeywordTrace.finish Generated.pegGrammar "Argument" _
    (KeywordTrace.choicesEnv [("allowSymbol", 0), ("ind", ind)] _ [[.ref "ArgValue" ["allowSymbol","ind"]]] _) = _
  simp only [KeywordTrace.choicesEnv,KeywordTrace.sequenceEnv,List.isEmpty,budget,
    beq_self_eq_true,ite_true,valHit]
  simp [KeywordTrace.finish,Except.map,CstWrapper.wrap,argument_not_inline,argument_not_token]

theorem I1_quoted_ast [PlainQuotes] (parts : List StringRoundTrip.Part) (suffix : List Char) (extra : Nat) :
    let front := '"'::(StringRoundTrip.spell parts ++ ['"'])
    lower (read Generated.pegGrammar ind (parts.length+11+extra) (front++suffix)) =
      .ok (some (suffix,[.positional (.string (parts.map StringRoundTrip.partValue))])) := by
  dsimp only
  rw [I1_quoted_capture parts suffix extra]
  change (Except.ok (some (suffix,[Argument.positional (.string (KeywordLowering.unquote
    ('"'::(StringRoundTrip.spell parts ++ ['"']))))])) :
      Except String (Option (List Char × List Argument))) = _
  have decoded := KeywordLowering.unquote_spelling parts
  simp only [MixedKeywords.spelling] at decoded
  rw [decoded]

theorem I1_word_ast (word : WordRoundTrip.Word) (sep : Char) (tail : List Char) (extra : Nat)
    (safe : WordRoundTrip.startsComment word.chars = false) (blocked : WordRoundTrip.allowed sep = false)
    (noCrlf : ¬(word.chars.getLast? = some '\r' ∧ sep = '\n')) :
    let input := word.chars ++ sep::tail
    lower (read Generated.pegGrammar ind (input.length+12+extra) input) =
      .ok (some (sep::tail,[.positional (.word word.chars)])) := by
  dsimp only
  rw [I1_word_capture word sep tail extra safe blocked noCrlf]
  rfl

private theorem argument_of_value (fuel : Nat) (input rest : List Char)
    (hit : recognizeEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] fuel (.ref "ArgValue" ["allowSymbol","ind"]) input = .ok (some rest)) :
    recognizeEnv Generated.pegGrammar [("ind", ind)] (fuel+2) (.ref "Argument" ["False","ind"]) input = .ok (some rest) := by
  conv => lhs; unfold recognizeEnv; dsimp only; rw [argument_found]
  change runChoices (fun items => runSequence
    (fun scope item source => recognizeEnv Generated.pegGrammar scope fuel item source)
    _ [("allowSymbol", 0), ("ind", ind)] items input) [[.ref "ArgValue" ["allowSymbol","ind"]]] = _
  simp [runChoices,foldChoice,runSequence,hit,Except.map] <;> rfl

private theorem quoted_value_recognizer [PlainQuotes] (parts : List StringRoundTrip.Part)
    (suffix : List Char) (extra : Nat) :
    let front := '"'::(StringRoundTrip.spell parts ++ ['"'])
    recognizeEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] (parts.length+9+extra) (.ref "ArgValue" ["allowSymbol","ind"]) (front++suffix) =
      .ok (some suffix) := by
  dsimp only
  let fuel := parts.length+6+extra
  have stringHit0 := (StringRoundTrip.I1_generated_quoted_round_trip parts suffix extra).1
  have fuelString : parts.length+7+extra = fuel+1 := by dsimp [fuel]; omega
  rw [fuelString] at stringHit0
  have stringHit : recognizeEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] (fuel+1) (.ref "StringLit" [])
      ('"'::(StringRoundTrip.spell parts ++ '"'::suffix)) = .ok (some suffix) := by
    rw [WordRoundTrip.closed_ref _ _ []]
    exact stringHit0
  have fuelValue : parts.length+9+extra = fuel+3 := by dsimp [fuel]; omega
  rw [fuelValue]
  rw [QuotedArgumentRules.value_ref _ [("allowSymbol", 0), ("ind", ind)] "allowSymbol" "ind" 0 ind (by rfl) (by rfl) (fuel+2) _
    (QuotedArgumentRules.sourceRule "ArgValue") QuotedArgumentRules.value_found]
  have predFalse : recognizeEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] (fuel+1)
      (.semanticPred true " allowSymbol ") ('"'::(StringRoundTrip.spell parts ++ '"'::suffix)) = .ok none := by rfl
  simp only [List.cons_append, List.append_assoc, List.singleton_append, List.nil_append] at predFalse stringHit ⊢
  change runChoices (fun items => runSequence
    (fun scope item source => recognizeEnv Generated.pegGrammar scope (fuel+1) item source)
    _ [("allowSymbol", 0), ("ind", ind)] items _) QuotedArgumentRules.valueItems = _
  simp only [QuotedArgumentRules.valueItems,runChoices,foldChoice,runSequence,List.foldlM,
    predFalse,stringHit,Except.map] <;> rfl

theorem I1_quoted_erasure [PlainQuotes] (parts : List StringRoundTrip.Part) (suffix : List Char) (extra : Nat) :
    let front := '"'::(StringRoundTrip.spell parts ++ ['"'])
    KeywordTrace.erase (read Generated.pegGrammar ind (parts.length+11+extra) (front++suffix)) =
      recognizeEnv Generated.pegGrammar [("ind", ind)] (parts.length+11+extra) (.ref "Argument" ["False","ind"]) (front++suffix) := by
  dsimp only
  rw [I1_quoted_capture parts suffix extra]
  have recognized := argument_of_value (ind := ind) (parts.length+9+extra) _ _ (quoted_value_recognizer (ind := ind) parts suffix extra)
  have budget : parts.length+9+extra+2 = parts.length+11+extra := by omega
  rw [budget] at recognized
  simpa [KeywordTrace.erase,Except.map] using recognized.symm

theorem I1_word_erasure (word : WordRoundTrip.Word) (sep : Char) (tail : List Char) (extra : Nat)
    (safe : WordRoundTrip.startsComment word.chars = false) (blocked : WordRoundTrip.allowed sep = false)
    (noCrlf : ¬(word.chars.getLast? = some '\r' ∧ sep = '\n')) :
    let input := word.chars ++ sep::tail
    KeywordTrace.erase (read Generated.pegGrammar ind (input.length+12+extra) input) =
      recognizeEnv Generated.pegGrammar [("ind", ind)] (input.length+12+extra) (.ref "Argument" ["False","ind"]) input := by
  dsimp only
  rw [I1_word_capture word sep tail extra safe blocked noCrlf]
  have child : recognizeEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)]
      ((word.chars ++ sep :: tail).length + extra + 10)
      (.ref "ArgValue" ["allowSymbol","ind"]) (word.chars ++ sep :: tail) = .ok (some (sep :: tail)) := by
    have w0 := ArgumentsRoundTrip.canonical_word_before_separator word sep tail extra safe blocked noCrlf
    rw [show (word.chars ++ sep :: tail).length + extra + 10 =
        ((word.chars ++ sep :: tail).length + extra + 7) + 3 by omega]
    cases chars : word.chars with
    | nil => exact False.elim (word.nonempty chars)
    | cons c rest =>
      have allowed := word.valid c (by simp [chars])
      have misses := WordRoundTrip.ordinary_value_precedence
        ((word.chars ++ sep :: tail).length + extra) 0 ind c (rest ++ sep :: tail) allowed
      dsimp only at misses
      rcases misses with ⟨notString, notExpr, notReserved, notInline⟩
      have inputEq : word.chars ++ sep :: tail = c :: (rest ++ sep :: tail) := by simp [chars]
      rw [← inputEq] at notString notExpr notReserved notInline
      have fuelWord : (word.chars ++ sep :: tail).length + 8 + extra =
          ((word.chars ++ sep :: tail).length + extra + 7) + 1 := by omega
      have fuelMiss : (word.chars ++ sep :: tail).length + extra + 8 =
          ((word.chars ++ sep :: tail).length + extra + 7) + 1 := by omega
      rw [fuelWord] at w0
      rw [fuelMiss] at notString notExpr notReserved notInline
      rw [QuotedArgumentRules.value_ref _ [("allowSymbol", 0), ("ind", ind)] "allowSymbol" "ind" 0 ind (by rfl) (by rfl) _ _
        (QuotedArgumentRules.sourceRule "ArgValue") QuotedArgumentRules.value_found]
      have predFalse : recognizeEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)]
          ((c :: (rest ++ sep :: tail)).length + extra + 7 + 1)
          (.semanticPred true " allowSymbol ") (c :: (rest ++ sep :: tail)) = .ok none := by rfl
      have hW : recognizeEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)]
          ((c :: (rest ++ sep :: tail)).length + extra + 7 + 1)
          (.ref "Word" []) (c :: (rest ++ sep :: tail)) = .ok (some (sep :: tail)) := by
        rw [WordRoundTrip.closed_ref _ _ []]
        simpa [chars] using w0
      have hS : recognizeEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)]
          ((c :: (rest ++ sep :: tail)).length + extra + 7 + 1)
          (.ref "StringLit" []) (c :: (rest ++ sep :: tail)) = .ok none := by
        simpa [chars] using notString
      have hE : recognizeEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)]
          ((c :: (rest ++ sep :: tail)).length + extra + 7 + 1)
          (.ref "ExprCtx" []) (c :: (rest ++ sep :: tail)) = .ok none := by
        simpa [chars] using notExpr
      have hR : recognizeEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)]
          ((c :: (rest ++ sep :: tail)).length + extra + 7 + 1)
          (.ref "ReservedBracket" []) (c :: (rest ++ sep :: tail)) = .ok none := by
        simpa [chars] using notReserved
      have hI : recognizeEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)]
          ((c :: (rest ++ sep :: tail)).length + extra + 7 + 1)
          (.ref "InlineCommand" ["ind"]) (c :: (rest ++ sep :: tail)) = .ok none := by
        simpa [chars] using notInline
      change runChoices (fun items => runSequence
        (fun scope item source => recognizeEnv Generated.pegGrammar scope
          ((c :: (rest ++ sep :: tail)).length + extra + 7 + 1) item source)
        _ [("allowSymbol", 0), ("ind", ind)] items (c :: (rest ++ sep :: tail))) QuotedArgumentRules.valueItems = _
      simp only [QuotedArgumentRules.valueItems, runChoices, foldChoice, runSequence, List.foldlM,
        predFalse, hS, hE, hR, hI, hW, Except.map] <;> rfl
  have recognized := argument_of_value ((word.chars++sep::tail).length+extra+10) _ _ child
  have budget : (word.chars++sep::tail).length+extra+10+2 =
      (word.chars++sep::tail).length+12+extra := by omega
  rw [budget] at recognized
  simpa [KeywordTrace.erase,Except.map] using recognized.symm

#print axioms I1_quoted_capture
#print axioms I1_word_capture
#print axioms I1_quoted_ast
#print axioms I1_word_ast
#print axioms I1_quoted_erasure
#print axioms I1_word_erasure
end ArgumentTrace
