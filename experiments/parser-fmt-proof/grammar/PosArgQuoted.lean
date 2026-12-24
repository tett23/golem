import PosArgTrace
import ArgumentTrace
variable [PegModel.ParseEnv]
namespace PosArgTrace
open PegModel CstWrapper
variable {ind : Nat}

private theorem quoted_guards (fuel : Nat) (tail : List Char) :
    recognizeEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] (fuel+11) (.ref "Sp" []) ('"'::tail) = .ok (some ('"'::tail)) ∧
    recognizeEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] (fuel+11) noComment ('"'::tail) = .ok (some ('"'::tail)) ∧
    recognizeEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] (fuel+11) noKeyword ('"'::tail) = .ok (some ('"'::tail)) ∧
    recognizeEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] (fuel+11) noDoubleSplat ('"'::tail) = .ok (some ('"'::tail)) ∧
    recognizeEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] (fuel+11) noSplat ('"'::tail) = .ok (some ('"'::tail)) ∧
    recognizeEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] (fuel+11) (.ref "SplatArgument" []) ('"'::tail) = .ok none := by
  exact ⟨rfl,rfl,rfl,rfl,rfl,rfl⟩

theorem I1_quoted_capture [PlainQuotes] (parts : List StringRoundTrip.Part) (suffix : List Char) (extra : Nat) :
    let front := '"'::(StringRoundTrip.spell parts ++ ['"'])
    read Generated.pegGrammar ind (parts.length+13+extra) (front++suffix) =
      .ok (some (suffix,[Element.node "Argument" [Element.token "StringLit" front]])) := by
  dsimp only
  simp only [List.cons_append,List.append_assoc,List.singleton_append]
  let input := '"'::(StringRoundTrip.spell parts ++ '"'::suffix)
  let budget := parts.length+11+extra
  let reader : KeywordTrace.ReaderEnv := fun env name args source =>
    if name == "Argument" then
      ArgumentTrace.readEnv Generated.pegGrammar env budget args source
    else if name == "Sp" then
      match recognizeEnv Generated.pegGrammar env budget (.ref "Sp" args) source with
      | .error reason => .error reason
      | .ok none => .ok none
      | .ok (some rest) =>
        if rest == source then .ok (some (rest, []))
        else .error "unmodeled non-token capture"
    else KeywordTrace.leaf Generated.pegGrammar env budget name args source
  have guards := quoted_guards (ind := ind) (parts.length+extra) (StringRoundTrip.spell parts ++ '"'::suffix)
  rw [show parts.length+extra+11 = budget by dsimp [budget]; omega] at guards
  rcases guards with ⟨sp,comment,keyword,doubleSplat,splat,notSplat⟩
  change recognizeEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] budget (.ref "Sp" []) input = .ok (some input) at sp
  change recognizeEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] budget noComment input = .ok (some input) at comment
  change recognizeEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] budget noKeyword input = .ok (some input) at keyword
  change recognizeEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] budget noDoubleSplat input = .ok (some input) at doubleSplat
  change recognizeEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] budget noSplat input = .ok (some input) at splat
  dsimp only [noComment,noKeyword,noDoubleSplat,noSplat] at comment keyword doubleSplat splat
  have spHit : reader [("allowSymbol", 0), ("ind", ind)] "Sp" [] input = .ok (some (input, [])) := by
    dsimp [reader]; rw [sp]; simp; intro h; exact absurd h (by decide)
  have missing : reader [("allowSymbol", 0), ("ind", ind)] "SplatArgument" [] input = .ok none := by
    change KeywordTrace.leaf Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] budget "SplatArgument" [] input = _
    unfold KeywordTrace.leaf
    rw [notSplat]
  have argument : reader [("allowSymbol", 0), ("ind", ind)] "Argument" ["False","ind"] input =
      .ok (some (suffix,[Element.node "Argument" [Element.token "StringLit"
        ('"'::(StringRoundTrip.spell parts ++ ['"']))]])) := by
    change ArgumentTrace.readEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] budget ["False","ind"] input = _
    rw [ArgumentTrace.readEnv_values _ _ [("ind", ind)] _ _ _ (by rfl)]
    simpa only [List.cons_append,List.append_assoc,List.singleton_append] using
      ArgumentTrace.I1_quoted_capture parts suffix extra
  unfold read
  rw [if_neg (by omega),posarg_found]
  have htpl : (layout sourceRule).templateParams = [] := by rfl
  have hpar : (layout sourceRule).params = ["allowSymbol","ind"] := by rfl
  have halts : (layout sourceRule).alts.map (·.items) = branches := by rfl
  have hmap : List.mapM (integer [("ind", ind)]) ["False","ind"] = some [0, ind] := by rfl
  dsimp only
  rw [htpl, hpar, halts, hmap]
  dsimp only [List.isEmpty, ite_true, List.length, beq_self_eq_true, List.zip, List.zipWith]
  change KeywordTrace.finish Generated.pegGrammar "PosArg" input
    (choicesEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] (parts.length+13+extra-2) _ branches input) = _
  rw [show parts.length+13+extra-2 = budget by dsimp [budget]; omega]
  change KeywordTrace.finish Generated.pegGrammar "PosArg" input
    (choicesEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] budget reader branches input) = _
  have hpred : predicate [("allowSymbol", 0), ("ind", ind)] " allowSymbol " = some false := by rfl
  simp [branches,choicesEnv,sequenceEnv,expressionEnv,hpred,
    noComment,noKeyword,noDoubleSplat,noSplat,spHit,comment,keyword,doubleSplat,splat,missing,argument,
    KeywordTrace.finish,Except.map,CstWrapper.wrap,posarg_inline]

theorem I1_quoted_ast [PlainQuotes] (parts : List StringRoundTrip.Part) (suffix : List Char) (extra : Nat) :
    let front := '"'::(StringRoundTrip.spell parts ++ ['"'])
    ArgumentTrace.lower (read Generated.pegGrammar ind (parts.length+13+extra) (front++suffix)) =
      .ok (some (suffix,[.positional (.string (parts.map StringRoundTrip.partValue))])) := by
  dsimp only
  rw [I1_quoted_capture parts suffix extra]
  change (Except.ok (some (suffix,[ArgumentTrace.Argument.positional (.string (KeywordLowering.unquote
    ('"'::(StringRoundTrip.spell parts ++ ['"']))))])) :
      Except String (Option (List Char × List ArgumentTrace.Argument))) = _
  have decoded := KeywordLowering.unquote_spelling parts
  simp only [MixedKeywords.spelling] at decoded
  rw [decoded]

private theorem quoted_recognizer [PlainQuotes] (parts : List StringRoundTrip.Part) (suffix : List Char) (extra : Nat) :
    let front := '"'::(StringRoundTrip.spell parts ++ ['"'])
    recognizeEnv Generated.pegGrammar [("ind", ind)] (parts.length+13+extra) (.ref "PosArg" ["False","ind"]) (front++suffix) =
      .ok (some suffix) := by
  dsimp only
  simp only [List.cons_append,List.append_assoc,List.singleton_append]
  let input := '"'::(StringRoundTrip.spell parts ++ '"'::suffix)
  let budget := parts.length+11+extra
  have guards := quoted_guards (ind := ind) (parts.length+extra) (StringRoundTrip.spell parts ++ '"'::suffix)
  rw [show parts.length+extra+11 = budget by dsimp [budget]; omega] at guards
  rcases guards with ⟨sp,comment,keyword,doubleSplat,splat,notSplat⟩
  change recognizeEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] budget (.ref "Sp" []) input = .ok (some input) at sp
  change recognizeEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] budget noComment input = .ok (some input) at comment
  change recognizeEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] budget noKeyword input = .ok (some input) at keyword
  change recognizeEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] budget noDoubleSplat input = .ok (some input) at doubleSplat
  change recognizeEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] budget noSplat input = .ok (some input) at splat
  change recognizeEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] budget (.ref "SplatArgument" []) input = .ok none at notSplat
  dsimp only [noComment,noKeyword,noDoubleSplat,noSplat] at comment keyword doubleSplat splat
  have argument : recognizeEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] budget (.ref "Argument" ["False","ind"]) input = .ok (some suffix) := by
    have hEq : recognizeEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] budget (.ref "Argument" ["False","ind"]) input =
        recognizeEnv Generated.pegGrammar [("ind", ind)] budget (.ref "Argument" ["False","ind"]) input :=
      WordRoundTrip.scope_ref _ _ _ _ _ _ _ (by rfl)
    rw [hEq]
    have projected := ArgumentTrace.I1_quoted_erasure (ind := ind) parts suffix extra
    dsimp only at projected
    rw [ArgumentTrace.I1_quoted_capture parts suffix extra] at projected
    simpa only [KeywordTrace.erase,Except.map,Option.map,List.cons_append,List.append_assoc,List.singleton_append]
      using projected.symm
  rw [show parts.length+13+extra = budget+2 by dsimp [budget]; omega]
  conv => lhs; unfold recognizeEnv; dsimp only; rw [posarg_found]
  have htpl : (layout sourceRule).templateParams = [] := by rfl
  have hpar : (layout sourceRule).params = ["allowSymbol","ind"] := by rfl
  have halts : (layout sourceRule).alts.map (·.items) = branches := by rfl
  have hmap : List.mapM (integer [("ind", ind)]) ["False","ind"] = some [0, ind] := by rfl
  dsimp only
  rw [htpl, hpar, halts, hmap]
  dsimp only [List.isEmpty, ite_true, List.length, beq_self_eq_true, List.zip, List.zipWith]
  change runChoices (fun items => runSequence
    (fun scope item source => recognizeEnv Generated.pegGrammar scope budget item source)
    _ [("allowSymbol", 0), ("ind", ind)] items input) branches = _
  have hpred : predicate [("allowSymbol", 0), ("ind", ind)] " allowSymbol " = some false := by rfl
  have hpred_rec : recognizeEnv Generated.pegGrammar [("allowSymbol", 0), ("ind", ind)] budget (.semanticPred true " allowSymbol ") input = .ok none := by
    rw [show budget = (parts.length + extra + 10) + 1 by dsimp [budget]; omega]
    unfold recognizeEnv; dsimp only; rw [hpred]; rfl
  simp [branches,noComment,noKeyword,noDoubleSplat,noSplat,runChoices,foldChoice,runSequence,hpred_rec,
    sp,comment,keyword,doubleSplat,splat,notSplat,argument,Except.map]
  rfl

theorem I1_quoted_erasure [PlainQuotes] (parts : List StringRoundTrip.Part) (suffix : List Char) (extra : Nat) :
    let front := '"'::(StringRoundTrip.spell parts ++ ['"'])
    KeywordTrace.erase (read Generated.pegGrammar ind (parts.length+13+extra) (front++suffix)) =
      recognizeEnv Generated.pegGrammar [("ind", ind)] (parts.length+13+extra) (.ref "PosArg" ["False","ind"]) (front++suffix) := by
  dsimp only
  rw [I1_quoted_capture parts suffix extra]
  simpa only [KeywordTrace.erase,Except.map,Option.map] using (quoted_recognizer parts suffix extra).symm

#print axioms I1_quoted_capture
#print axioms I1_quoted_ast
#print axioms I1_quoted_erasure
end PosArgTrace
