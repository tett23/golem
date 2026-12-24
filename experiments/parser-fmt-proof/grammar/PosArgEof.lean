import ArgumentEof
import PosArgTrace
variable [PegModel.ParseEnv]
namespace PosArgEof
open PegModel CstWrapper PosArgTrace
set_option autoImplicit false
private theorem bracket_miss (word : WordRoundTrip.Word) (c : Char)
    (member : c ∈ word.chars) : ('[' == c) = false := by
  have valid := word.valid c member
  cases equal : ('[' == c) with
  | false => rfl
  | true =>
    have same : '[' = c := eq_of_beq equal
    subst c
    contradiction

private theorem splat_prefixes_at_eof (word : WordRoundTrip.Word) :
    "*[".toList.isPrefixOf word.chars = false ∧
    "**[".toList.isPrefixOf word.chars = false := by
  cases chars : word.chars with
  | nil => exact False.elim (word.nonempty chars)
  | cons first rest =>
    cases rest with
    | nil => simp [List.isPrefixOf]
    | cons second rest =>
      have secondMiss := bracket_miss word second (by simp [chars])
      cases rest with
      | nil => simp [List.isPrefixOf,secondMiss]
      | cons third rest =>
        have thirdMiss := bracket_miss word third (by simp [chars])
        simp [List.isPrefixOf,secondMiss,thirdMiss]

private theorem keyword_misses_at_eof (word : WordRoundTrip.Word) (extra : Nat)
    (safe : WordRoundTrip.startsComment word.chars = false) :
    recognizeEnv Generated.pegGrammar [] (word.chars.length+11+extra)
      (.choice [[.ref "Word" [],.ref "Eq" []]]) word.chars = .ok none := by
  let input := word.chars
  let n := input.length+extra
  have eqMiss : recognizeEnv Generated.pegGrammar [] (n+10)
      (.ref "Eq" []) [] = .ok none := by rfl
  have wordHit := WordEof.I1_word_at_eof word (extra+2) safe
  rw [show word.chars.length+8+(extra+2)=n+10 by dsimp [n,input]; omega] at wordHit
  have actual : recognizeEnv Generated.pegGrammar [] (n+11)
      (.choice [[.ref "Word" [],.ref "Eq" []]]) input = .ok none := by
    change runChoices (fun items => runSequence
      (fun scope item source => recognizeEnv Generated.pegGrammar scope (n+10) item source)
      _ [] items input) [[.ref "Word" [],.ref "Eq" []]] = _
    simp [runChoices,foldChoice,runSequence,wordHit,eqMiss,Except.map] <;> rfl
  rw [show word.chars.length+11+extra=n+11 by dsimp [n,input]; omega]
  exact actual

private theorem literal_miss (fuel : Nat) (value written : String) (input : List Char)
    (miss : value.toList.isPrefixOf input = false) :
    recognizeEnv Generated.pegGrammar [] (fuel + 1) (.lit value written) input = .ok none := by
  simp [recognizeEnv, miss]; rfl

private theorem negative_miss (fuel : Nat) (child : Expr) (input : List Char)
    (miss : recognizeEnv Generated.pegGrammar [] fuel child input = .ok none) :
    recognizeEnv Generated.pegGrammar [] (fuel + 1) (.notPred child) input = .ok (some input) := by
  change (match recognizeEnv Generated.pegGrammar [] fuel child input with
    | .error reason => if isLabelFailure reason then Except.ok (some input) else Except.error reason
    | .ok none => Except.ok (some input)
    | .ok (some _) => Except.ok none) = Except.ok (some input)
  rw [miss]

private theorem splat_miss (word : WordRoundTrip.Word) (fuel : Nat)
 :
    recognizeEnv Generated.pegGrammar [] (fuel + 3) (.ref "Splat" [])
      (word.chars) = .ok none := by
  have prefixes := splat_prefixes_at_eof word
  have first := literal_miss fuel "**[" "'**['" _ prefixes.2
  have second := literal_miss fuel "*[" "'*['" _ prefixes.1
  change runChoices (fun items => runSequence
    (fun scope item source => recognizeEnv Generated.pegGrammar scope (fuel+1) item source)
    _ [] items (word.chars)) [[.lit "**[" "'**['"], [.lit "*[" "'*['"]] = _
  simp [runChoices,foldChoice,runSequence,first,second,Except.map] <;> rfl

private theorem sp_on_word (word : WordRoundTrip.Word) (fuel : Nat) (env : Params) :
    recognizeEnv Generated.pegGrammar env (fuel + 7) (.ref "Sp" []) word.chars = .ok (some word.chars) := by
  cases hchars : word.chars with
  | nil => exact False.elim (word.nonempty hchars)
  | cons c rest =>
    have hvalid := word.valid c (by simp [hchars])
    have hord : WordRoundTrip.ordinaryWordRanges.any
        (fun (lo, hi) => lo ≤ c.toNat && c.toNat ≤ hi) = false := by
      rw [WordRoundTrip.ordinary_ranges_allowed, hvalid]; rfl
    have hany : [(32, 32), (9, 9)].any (fun (lo, hi) => lo ≤ c.toNat && c.toNat ≤ hi) = false := by
      rw [show WordRoundTrip.ordinaryWordRanges =
          [(32, 32), (9, 9), (10, 10), (93, 93), (58, 58),
           (124, 124), (61, 61), (91, 91), (34, 34), (92, 92)] from rfl] at hord
      simp only [List.any_cons, Bool.or_eq_false_iff] at hord
      simp [hord.1, hord.2.1]
    have hclass : recognizeEnv Generated.pegGrammar [] (fuel + 1)
        (.charClass [(32, 32), (9, 9)] "[ \\t]") (c :: rest) = .ok none := by
      conv => lhs; unfold recognizeEnv; dsimp only
      simp [hany]; rfl
    have hws_found : Generated.pegGrammar.rules.find? (fun rule => rule.name == "Ws") =
        some { name := "Ws", line := 275, params := [], templateParams := [], resultType := "()",
               alts := [{ line := 275, items := [.plus (.charClass [(32, 32), (9, 9)] "[ \\t]")],
                          action := some " () ", constructor := none }] } := by rfl
    have hws_step : recognizeEnv Generated.pegGrammar [] (fuel + 4) (.ref "Ws" []) (c :: rest) =
        recognizeEnv Generated.pegGrammar [] (fuel + 3)
          (.choice [[.plus (.charClass [(32, 32), (9, 9)] "[ \\t]")]]) (c :: rest) := by
      conv => lhs; unfold recognizeEnv; dsimp only; rw [hws_found]
    have hplus : recognizeEnv Generated.pegGrammar [] (fuel + 2)
        (.plus (.charClass [(32, 32), (9, 9)] "[ \\t]")) (c :: rest) = .ok none := by
      unfold recognizeEnv; dsimp only; rw [hclass]; rfl
    have hws : recognizeEnv Generated.pegGrammar [] (fuel + 4) (.ref "Ws" []) (c :: rest) = .ok none := by
      rw [hws_step]
      conv => lhs; unfold recognizeEnv
      simp only [runChoices, foldChoice, List.foldlM, runSequence, Except.map, Except.bind, bind, pure, Except.pure, hplus]
      rfl
    have hsp_found : Generated.pegGrammar.rules.find? (fun rule => rule.name == "Sp") =
        some { name := "Sp", line := 278, params := [], templateParams := [], resultType := "()",
               alts := [{ line := 278, items := [.opt (.ref "Ws" [])],
                          action := some " () ", constructor := none }] } := by rfl
    have hsp_step : recognizeEnv Generated.pegGrammar env (fuel + 7) (.ref "Sp" []) (c :: rest) =
        recognizeEnv Generated.pegGrammar [] (fuel + 6)
          (.choice [[.opt (.ref "Ws" [])]]) (c :: rest) := by
      conv => lhs; unfold recognizeEnv; dsimp only; rw [hsp_found]
    have hopt : recognizeEnv Generated.pegGrammar [] (fuel + 5) (.opt (.ref "Ws" [])) (c :: rest) =
        .ok (some (c :: rest)) := by
      unfold recognizeEnv; dsimp only; rw [hws]; rfl
    rw [hsp_step]
    conv => lhs; unfold recognizeEnv
    simp only [runChoices, foldChoice, List.foldlM, runSequence, Except.map, Except.bind, bind, pure, Except.pure, hopt]
    rfl

private theorem word_guards (word : WordRoundTrip.Word) (extra : Nat)
    (safe : WordRoundTrip.startsComment word.chars = false)
 :
    let input := word.chars
    let budget := input.length+12+extra
    recognizeEnv Generated.pegGrammar [] budget noComment input = .ok (some input) ∧
    recognizeEnv Generated.pegGrammar [] budget noKeyword input = .ok (some input) ∧
    recognizeEnv Generated.pegGrammar [] budget noDoubleSplat input = .ok (some input) ∧
    recognizeEnv Generated.pegGrammar [] budget noSplat input = .ok (some input) ∧
    recognizeEnv Generated.pegGrammar [] budget (.ref "SplatArgument" []) input = .ok none := by
  dsimp only
  let input := word.chars
  let n := input.length+extra
  have commentPrefix := WordRoundTrip.safe_comment_prefixes input (safe)
  have splatPrefix := splat_prefixes_at_eof word
  have comment := literal_miss (n+10) "%%" "'%%'" input commentPrefix.1
  have double := literal_miss (n+10) "**[" "'**['" input splatPrefix.2
  have splat := splat_miss word (n+8)
  have keywordMiss := keyword_misses_at_eof word extra safe
  rw [show (word.chars).length+11+extra = n+11 by dsimp [n,input]; omega] at keywordMiss
  have argumentMiss : recognizeEnv Generated.pegGrammar [] (n+12) (.ref "SplatArgument" []) input = .ok none := by
    change runChoices (fun items => runSequence
      (fun scope item source => recognizeEnv Generated.pegGrammar scope (n+10) item source)
      _ [] items input) [[.ref "Splat" [], .ref "ExprBody" [], .label (.choice [[.ref "RBr" []]]) "close"]] = _
    simp only [runChoices,foldChoice,List.foldlM]
    rw [PegModelTest.sequence_head_miss _ _ [] (.ref "Splat" []) _ input
      (splat_miss word (n+7))]
    rfl
  have budget : (word.chars).length+12+extra = n+12 := by dsimp [n,input]; omega
  rw [budget]
  exact ⟨negative_miss (n+11) _ _ comment,negative_miss (n+11) _ _ keywordMiss,
    negative_miss (n+11) _ _ double,negative_miss (n+11) _ _ splat,argumentMiss⟩

theorem I1_capture (word : WordRoundTrip.Word) (extra : Nat)
    (safe : WordRoundTrip.startsComment word.chars = false)
 :
    let input := word.chars
    read Generated.pegGrammar (input.length+14+extra) input =
      .ok (some ([],[Element.node "Argument" [Element.token "Word" word.chars]])) := by
  dsimp only
  let input := word.chars
  let budget := input.length+12+extra
  let reader : KeywordTrace.ReaderEnv := fun env name args source =>
    if name == "Argument" then
      match args.mapM (integer env) with
      | none => .error "opaque guarded trace argument"
      | some childVals =>
        ArgumentTrace.read Generated.pegGrammar budget source
          (childVals.map (fun v => if v == 0 then "False" else "True"))
    else if name == "Sp" then
      match recognizeEnv Generated.pegGrammar env budget (.ref "Sp" args) source with
      | .error reason => .error reason
      | .ok none => .ok none
      | .ok (some rest) =>
        if rest == source then .ok (some (rest, []))
        else .error "unmodeled non-token capture"
    else KeywordTrace.leaf Generated.pegGrammar budget name args source
  have guards := word_guards word extra safe
  rcases guards with ⟨comment,keyword,doubleSplat,splat,notSplat⟩
  change recognizeEnv Generated.pegGrammar [] budget noComment input = .ok (some input) at comment
  change recognizeEnv Generated.pegGrammar [] budget noKeyword input = .ok (some input) at keyword
  change recognizeEnv Generated.pegGrammar [] budget noDoubleSplat input = .ok (some input) at doubleSplat
  change recognizeEnv Generated.pegGrammar [] budget noSplat input = .ok (some input) at splat
  dsimp only [noComment,noKeyword,noDoubleSplat,noSplat] at comment keyword doubleSplat splat
  have missing : reader [("allowSymbol", 0)] "SplatArgument" [] input = .ok none := by
    change KeywordTrace.leaf Generated.pegGrammar budget "SplatArgument" [] input = _
    change recognizeEnv Generated.pegGrammar [] budget (.ref "SplatArgument" []) input = .ok none at notSplat
    unfold KeywordTrace.leaf
    rw [notSplat]
  have argument : reader [("allowSymbol", 0)] "Argument" ["False"] input =
      .ok (some ([],[Element.node "Argument" [Element.token "Word" word.chars]])) := by
    change ArgumentTrace.read Generated.pegGrammar budget input ["False"] = _
    exact ArgumentEof.I1_capture word extra safe
  have spHit : reader [("allowSymbol", 0)] "Sp" [] input = .ok (some (input, [])) := by
    have hsp := sp_on_word word (word.chars.length + 5 + extra) [("allowSymbol", 0)]
    rw [show word.chars.length + 5 + extra + 7 = budget by dsimp [budget, input]; omega] at hsp
    dsimp [reader]
    rw [hsp]
    simp; intro h; exact absurd h (by decide)
  have notSplatLeaf : reader [("allowSymbol", 0)] "SplatArgument" [] input = .ok none := missing
  unfold PosArgTrace.read
  rw [if_neg (by omega),posarg_found]
  have htpl : (layout sourceRule).templateParams = [] := by rfl
  have hpar : (layout sourceRule).params = ["allowSymbol"] := by rfl
  have halts : (layout sourceRule).alts.map (·.items) = branches := by rfl
  have hmap : List.mapM (integer []) ["False"] = some [0] := by rfl
  dsimp only
  rw [htpl, hpar, halts, hmap]
  dsimp only [List.isEmpty, ite_true, List.length, beq_self_eq_true, List.zip, List.zipWith]
  change KeywordTrace.finish Generated.pegGrammar "PosArg" input
    (choicesEnv Generated.pegGrammar [("allowSymbol", 0)] (input.length+14+extra-2) _ branches input) = _
  rw [show input.length+14+extra-2 = budget by dsimp [budget]; omega]
  change KeywordTrace.finish Generated.pegGrammar "PosArg" input
    (choicesEnv Generated.pegGrammar [("allowSymbol", 0)] budget reader branches input) = _
  have hcomment : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] budget noComment input = .ok (some input) := by
    rw [show budget = (word.chars.length + 10 + extra) + 2 by dsimp [budget, input]; omega] at comment ⊢
    unfold noComment recognizeEnv; dsimp only
    simpa [noComment, recognizeEnv] using comment
  have hkeyword : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] budget noKeyword input = .ok (some input) := by
    rw [show budget = (word.chars.length + 10 + extra) + 2 by dsimp [budget, input]; omega]
    have hword : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (word.chars.length + 10 + extra) (.ref "Word" []) input = .ok (some []) := by
      rw [show word.chars.length + 10 + extra = (word.chars.length + 9 + extra) + 1 by omega]
      have h1 : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (word.chars.length + 9 + extra + 1) (.ref "Word" []) input =
          recognizeEnv Generated.pegGrammar [] (word.chars.length + 9 + extra + 1) (.ref "Word" []) input := by
        unfold recognizeEnv; dsimp only
        cases Generated.pegGrammar.rules.find? (fun rule => rule.name == "Word") <;> rfl
      rw [h1]
      have hw := WordEof.I1_word_at_eof word (extra + 2) safe
      rw [show word.chars.length + 8 + (extra + 2) = word.chars.length + 9 + extra + 1 by omega] at hw
      exact hw
    have heq : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (word.chars.length + 10 + extra) (.ref "Eq" []) [] = .ok none := by
      rw [show word.chars.length + 10 + extra = (word.chars.length + 5 + extra) + 5 by omega]
      rfl
    have hchoice : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (word.chars.length + 10 + extra + 1)
        (.choice [[.ref "Word" [], .ref "Eq" []]]) input = .ok none := by
      change runChoices (fun items => runSequence
        (fun scope item source => recognizeEnv Generated.pegGrammar scope (word.chars.length + 10 + extra) item source)
        _ [("allowSymbol", 0)] items input) [[.ref "Word" [], .ref "Eq" []]] = _
      simp [runChoices, foldChoice, runSequence, hword, heq, Except.map] <;> rfl
    unfold noKeyword recognizeEnv; dsimp only; rw [hchoice]; rfl
  have hdouble : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] budget noDoubleSplat input = .ok (some input) := by
    rw [show budget = (word.chars.length + 10 + extra) + 2 by dsimp [budget, input]; omega] at doubleSplat ⊢
    unfold noDoubleSplat recognizeEnv; dsimp only
    simpa [noDoubleSplat, recognizeEnv] using doubleSplat
  have hsplat : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] budget noSplat input = .ok (some input) := by
    rw [show budget = (word.chars.length + 10 + extra) + 2 by dsimp [budget, input]; omega] at splat ⊢
    have hEq : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (word.chars.length + 10 + extra + 1) (.ref "Splat" []) input =
        recognizeEnv Generated.pegGrammar [] (word.chars.length + 10 + extra + 1) (.ref "Splat" []) input := by
      unfold recognizeEnv; dsimp only
      cases Generated.pegGrammar.rules.find? (fun rule => rule.name == "Splat") <;> rfl
    simpa [noSplat, recognizeEnv, hEq] using splat
  have hpred : predicate [("allowSymbol", 0)] " allowSymbol " = some false := by rfl
  dsimp only [noComment] at hcomment
  dsimp only [noKeyword] at hkeyword
  dsimp only [noDoubleSplat] at hdouble
  dsimp only [noSplat] at hsplat
  simp [branches,choicesEnv,sequenceEnv,expressionEnv,hpred,
    noComment,noKeyword,noDoubleSplat,noSplat,hcomment,hkeyword,hdouble,hsplat,
    spHit,notSplatLeaf,argument,KeywordTrace.finish,Except.map,CstWrapper.wrap,posarg_inline]

theorem I1_ast (word : WordRoundTrip.Word) (extra : Nat)
    (safe : WordRoundTrip.startsComment word.chars = false)
 :
    let input := word.chars
    ArgumentTrace.lower (read Generated.pegGrammar (input.length+14+extra) input) =
      .ok (some ([],[.positional (.word word.chars)])) := by
  dsimp only
  rw [I1_capture word extra safe]
  rfl

private theorem word_recognizer (word : WordRoundTrip.Word) (extra : Nat)
    (safe : WordRoundTrip.startsComment word.chars = false)
 :
    let input := word.chars
    recognizeEnv Generated.pegGrammar [] (input.length+14+extra) (.ref "PosArg" ["False"]) input =
      .ok (some ([])) := by
  dsimp only
  let input := word.chars
  let budget := input.length+12+extra
  have guards := word_guards word extra safe
  rcases guards with ⟨comment,keyword,doubleSplat,splat,notSplat⟩
  change recognizeEnv Generated.pegGrammar [] budget noComment input = .ok (some input) at comment
  change recognizeEnv Generated.pegGrammar [] budget noKeyword input = .ok (some input) at keyword
  change recognizeEnv Generated.pegGrammar [] budget noDoubleSplat input = .ok (some input) at doubleSplat
  change recognizeEnv Generated.pegGrammar [] budget noSplat input = .ok (some input) at splat
  change recognizeEnv Generated.pegGrammar [] budget (.ref "SplatArgument" []) input = .ok none at notSplat
  dsimp only [noComment,noKeyword,noDoubleSplat,noSplat] at comment keyword doubleSplat splat
  have argument : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] budget (.ref "Argument" ["False"]) input = .ok (some ([])) := by
    have hEq : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] budget (.ref "Argument" ["False"]) input =
        recognizeEnv Generated.pegGrammar [] budget (.ref "Argument" ["False"]) input := by
      rw [show budget = (word.chars.length + 11 + extra) + 1 by dsimp [budget, input]; omega]
      conv => lhs; unfold recognizeEnv; dsimp only; rw [ArgumentTrace.argument_found]
    rw [hEq]
    have projected := ArgumentEof.I1_erasure word extra safe
    rw [ArgumentEof.I1_capture word extra safe] at projected
    simpa only [KeywordTrace.erase,Except.map,Option.map] using projected.symm
  have spHit : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] budget (.ref "Sp" []) input = .ok (some input) := by
    have hsp := sp_on_word word (word.chars.length + 5 + extra) [("allowSymbol", 0)]
    rw [show word.chars.length + 5 + extra + 7 = budget by dsimp [budget, input]; omega] at hsp
    exact hsp
  have hcomment : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] budget noComment input = .ok (some input) := by
    rw [show budget = (word.chars.length + 10 + extra) + 2 by dsimp [budget, input]; omega] at comment ⊢
    unfold noComment recognizeEnv; dsimp only
    simpa [noComment, recognizeEnv] using comment
  have hkeyword : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] budget noKeyword input = .ok (some input) := by
    rw [show budget = (word.chars.length + 10 + extra) + 2 by dsimp [budget, input]; omega]
    have hword : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (word.chars.length + 10 + extra) (.ref "Word" []) input = .ok (some []) := by
      rw [show word.chars.length + 10 + extra = (word.chars.length + 9 + extra) + 1 by omega]
      have h1 : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (word.chars.length + 9 + extra + 1) (.ref "Word" []) input =
          recognizeEnv Generated.pegGrammar [] (word.chars.length + 9 + extra + 1) (.ref "Word" []) input := by
        unfold recognizeEnv; dsimp only
        cases Generated.pegGrammar.rules.find? (fun rule => rule.name == "Word") <;> rfl
      rw [h1]
      have hw := WordEof.I1_word_at_eof word (extra + 2) safe
      rw [show word.chars.length + 8 + (extra + 2) = word.chars.length + 9 + extra + 1 by omega] at hw
      exact hw
    have heq : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (word.chars.length + 10 + extra) (.ref "Eq" []) [] = .ok none := by
      rw [show word.chars.length + 10 + extra = (word.chars.length + 5 + extra) + 5 by omega]
      rfl
    have hchoice : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (word.chars.length + 10 + extra + 1)
        (.choice [[.ref "Word" [], .ref "Eq" []]]) input = .ok none := by
      change runChoices (fun items => runSequence
        (fun scope item source => recognizeEnv Generated.pegGrammar scope (word.chars.length + 10 + extra) item source)
        _ [("allowSymbol", 0)] items input) [[.ref "Word" [], .ref "Eq" []]] = _
      simp [runChoices, foldChoice, runSequence, hword, heq, Except.map] <;> rfl
    unfold noKeyword recognizeEnv; dsimp only; rw [hchoice]; rfl
  have hdouble : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] budget noDoubleSplat input = .ok (some input) := by
    rw [show budget = (word.chars.length + 10 + extra) + 2 by dsimp [budget, input]; omega] at doubleSplat ⊢
    unfold noDoubleSplat recognizeEnv; dsimp only
    simpa [noDoubleSplat, recognizeEnv] using doubleSplat
  have hsplat : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] budget noSplat input = .ok (some input) := by
    rw [show budget = (word.chars.length + 10 + extra) + 2 by dsimp [budget, input]; omega] at splat ⊢
    have hEq : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (word.chars.length + 10 + extra + 1) (.ref "Splat" []) input =
        recognizeEnv Generated.pegGrammar [] (word.chars.length + 10 + extra + 1) (.ref "Splat" []) input := by
      unfold recognizeEnv; dsimp only
      cases Generated.pegGrammar.rules.find? (fun rule => rule.name == "Splat") <;> rfl
    simpa [noSplat, recognizeEnv, hEq] using splat
  have hnotSplat : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] budget (.ref "SplatArgument" []) input = .ok none := by
    rw [show budget = (word.chars.length + 11 + extra) + 1 by dsimp [budget, input]; omega] at notSplat ⊢
    have hEq : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (word.chars.length + 11 + extra + 1) (.ref "SplatArgument" []) input =
        recognizeEnv Generated.pegGrammar [] (word.chars.length + 11 + extra + 1) (.ref "SplatArgument" []) input := by
      unfold recognizeEnv; dsimp only
      cases Generated.pegGrammar.rules.find? (fun rule => rule.name == "SplatArgument") <;> rfl
    rw [hEq]; exact notSplat
  rw [show input.length+14+extra = budget+2 by dsimp [budget]; omega]
  conv => lhs; unfold recognizeEnv; dsimp only; rw [posarg_found]
  have htpl : (layout sourceRule).templateParams = [] := by rfl
  have hpar : (layout sourceRule).params = ["allowSymbol"] := by rfl
  have halts : (layout sourceRule).alts.map (·.items) = branches := by rfl
  have hmap : List.mapM (integer []) ["False"] = some [0] := by rfl
  dsimp only
  rw [htpl, hpar, halts, hmap]
  dsimp only [List.isEmpty, ite_true, List.length, beq_self_eq_true, List.zip, List.zipWith]
  change runChoices (fun items => runSequence
    (fun scope item source => recognizeEnv Generated.pegGrammar scope budget item source)
    _ [("allowSymbol", 0)] items input) branches = _
  have hpred : predicate [("allowSymbol", 0)] " allowSymbol " = some false := by rfl
  have hpred_rec : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] budget (.semanticPred true " allowSymbol ") input = .ok none := by
    rw [show budget = (word.chars.length + 11 + extra) + 1 by dsimp [budget, input]; omega]
    unfold recognizeEnv; dsimp only; rw [hpred]; rfl
  dsimp only [noComment] at hcomment
  dsimp only [noKeyword] at hkeyword
  dsimp only [noDoubleSplat] at hdouble
  dsimp only [noSplat] at hsplat
  simp [branches,runChoices,foldChoice,runSequence,hpred_rec,
    noComment,noKeyword,noDoubleSplat,noSplat,
    spHit,hcomment,hkeyword,hdouble,hsplat,hnotSplat,argument,Except.map]
  rfl

theorem I1_erasure (word : WordRoundTrip.Word) (extra : Nat)
    (safe : WordRoundTrip.startsComment word.chars = false)
 :
    let input := word.chars
    KeywordTrace.erase (read Generated.pegGrammar (input.length+14+extra) input) =
      recognizeEnv Generated.pegGrammar [] (input.length+14+extra) (.ref "PosArg" ["False"]) input := by
  dsimp only
  rw [I1_capture word extra safe]
  simpa only [KeywordTrace.erase,Except.map,Option.map] using (word_recognizer word extra safe).symm

#print axioms I1_capture
#print axioms I1_ast
#print axioms I1_erasure
end PosArgEof
