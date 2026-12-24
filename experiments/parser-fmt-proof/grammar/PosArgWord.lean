import PosArgTrace
import ArgumentTrace
variable [PegModel.ParseEnv]
namespace PosArgTrace
open PegModel CstWrapper

private theorem space_safe (word : WordRoundTrip.Word) (tail : List Char)
    (safe : WordRoundTrip.startsComment word.chars = false) :
    WordRoundTrip.startsComment (word.chars ++ ' ' :: tail) = false := by
  cases chars : word.chars with
  | nil => exact False.elim (word.nonempty chars)
  | cons first rest =>
    cases rest with
    | nil => simp [List.append, WordRoundTrip.startsComment]
    | cons second rest =>
      by_cases firstEq : first = '%'
      <;> by_cases secondEq : second = '%'
      <;> simp_all [WordRoundTrip.startsComment]

private theorem bracket_miss (word : WordRoundTrip.Word) (c : Char)
    (member : c ∈ word.chars) : ('[' == c) = false := by
  have valid := word.valid c member
  cases eq : ('[' == c) with
  | false => rfl
  | true =>
    have same : '[' = c := eq_of_beq eq
    subst c
    contradiction

private theorem splat_prefixes_miss (word : WordRoundTrip.Word) (tail : List Char) :
    "*[".toList.isPrefixOf (word.chars ++ ' ' :: tail) = false ∧
    "**[".toList.isPrefixOf (word.chars ++ ' ' :: tail) = false := by
  cases chars : word.chars with
  | nil => exact False.elim (word.nonempty chars)
  | cons first rest =>
    cases rest with
    | nil => simp [List.append, List.isPrefixOf]
    | cons second rest =>
      have secondMiss := bracket_miss word second (by simp [chars])
      cases rest with
      | nil => simp [List.append, List.isPrefixOf, secondMiss]
      | cons third rest =>
        have thirdMiss := bracket_miss word third (by simp [chars])
        simp [List.append, List.isPrefixOf, secondMiss, thirdMiss]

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

private theorem splat_miss (word : WordRoundTrip.Word) (tail : List Char) (fuel : Nat) :
    recognizeEnv Generated.pegGrammar [] (fuel + 3) (.ref "Splat" [])
      (word.chars ++ ' ' :: tail) = .ok none := by
  have prefixes := splat_prefixes_miss word tail
  have first := literal_miss fuel "**[" "'**['" _ prefixes.2
  have second := literal_miss fuel "*[" "'*['" _ prefixes.1
  change runChoices (fun items => runSequence
    (fun scope item source => recognizeEnv Generated.pegGrammar scope (fuel+1) item source)
    _ [] items (word.chars ++ ' ' :: tail)) [[.lit "**[" "'**['"], [.lit "*[" "'*['"]] = _
  simp [runChoices,foldChoice,runSequence,first,second,Except.map] <;> rfl

private theorem sp_on_word_tail (word : WordRoundTrip.Word) (tail : List Char) (fuel : Nat) (env : Params) :
    recognizeEnv Generated.pegGrammar env (fuel + 7) (.ref "Sp" []) (word.chars ++ ' ' :: tail) =
      .ok (some (word.chars ++ ' ' :: tail)) := by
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
        (.charClass [(32, 32), (9, 9)] "[ \\t]") (c :: (rest ++ ' ' :: tail)) = .ok none := by
      conv => lhs; unfold recognizeEnv; dsimp only
      simp [hany]; rfl
    have hws_found : Generated.pegGrammar.rules.find? (fun rule => rule.name == "Ws") =
        some { name := "Ws", line := 275, params := [], templateParams := [], resultType := "()",
               alts := [{ line := 275, items := [.plus (.charClass [(32, 32), (9, 9)] "[ \\t]")],
                          action := some " () ", constructor := none }] } := by rfl
    have hws_step : recognizeEnv Generated.pegGrammar [] (fuel + 4) (.ref "Ws" []) (c :: (rest ++ ' ' :: tail)) =
        recognizeEnv Generated.pegGrammar [] (fuel + 3)
          (.choice [[.plus (.charClass [(32, 32), (9, 9)] "[ \\t]")]]) (c :: (rest ++ ' ' :: tail)) := by
      conv => lhs; unfold recognizeEnv; dsimp only; rw [hws_found]
    have hplus : recognizeEnv Generated.pegGrammar [] (fuel + 2)
        (.plus (.charClass [(32, 32), (9, 9)] "[ \\t]")) (c :: (rest ++ ' ' :: tail)) = .ok none := by
      unfold recognizeEnv; dsimp only; rw [hclass]; rfl
    have hws : recognizeEnv Generated.pegGrammar [] (fuel + 4) (.ref "Ws" []) (c :: (rest ++ ' ' :: tail)) = .ok none := by
      rw [hws_step]
      conv => lhs; unfold recognizeEnv
      simp only [runChoices, foldChoice, List.foldlM, runSequence, Except.map, Except.bind, bind, pure, Except.pure, hplus]
      rfl
    have hsp_found : Generated.pegGrammar.rules.find? (fun rule => rule.name == "Sp") =
        some { name := "Sp", line := 278, params := [], templateParams := [], resultType := "()",
               alts := [{ line := 278, items := [.opt (.ref "Ws" [])],
                          action := some " () ", constructor := none }] } := by rfl
    have hsp_step : recognizeEnv Generated.pegGrammar env (fuel + 7) (.ref "Sp" []) (c :: (rest ++ ' ' :: tail)) =
        recognizeEnv Generated.pegGrammar [] (fuel + 6)
          (.choice [[.opt (.ref "Ws" [])]]) (c :: (rest ++ ' ' :: tail)) := by
      conv => lhs; unfold recognizeEnv; dsimp only; rw [hsp_found]
    have hopt : recognizeEnv Generated.pegGrammar [] (fuel + 5) (.opt (.ref "Ws" [])) (c :: (rest ++ ' ' :: tail)) =
        .ok (some (c :: (rest ++ ' ' :: tail))) := by
      unfold recognizeEnv; dsimp only; rw [hws]; rfl
    rw [List.cons_append, hsp_step]
    conv => lhs; unfold recognizeEnv
    simp only [runChoices, foldChoice, List.foldlM, runSequence, Except.map, Except.bind, bind, pure, Except.pure, hopt]
    rfl

private theorem word_guards (word : WordRoundTrip.Word) (tail : List Char) (extra : Nat)
    (safe : WordRoundTrip.startsComment word.chars = false) :
    let input := word.chars ++ ' ' :: tail
    let budget := input.length+12+extra
    recognizeEnv Generated.pegGrammar [] budget noComment input = .ok (some input) ∧
    recognizeEnv Generated.pegGrammar [] budget noKeyword input = .ok (some input) ∧
    recognizeEnv Generated.pegGrammar [] budget noDoubleSplat input = .ok (some input) ∧
    recognizeEnv Generated.pegGrammar [] budget noSplat input = .ok (some input) ∧
    recognizeEnv Generated.pegGrammar [] budget (.ref "SplatArgument" []) input = .ok none := by
  dsimp only
  let input := word.chars ++ ' ' :: tail
  let n := input.length+extra
  have commentPrefix := WordRoundTrip.safe_comment_prefixes input (space_safe word tail safe)
  have splatPrefix := splat_prefixes_miss word tail
  have comment := literal_miss (n+10) "%%" "'%%'" input commentPrefix.1
  have double := literal_miss (n+10) "**[" "'**['" input splatPrefix.2
  have splat := splat_miss word tail (n+8)
  have wordHit := ArgumentsRoundTrip.canonical_word_at_budget word ' ' tail (n+10) safe (by decide)
    (by dsimp [n,input]; omega)
  have eqMiss : recognizeEnv Generated.pegGrammar [] (n+10) (.ref "Eq" []) (' '::tail) = .ok none := by rfl
  have keywordMiss : recognizeEnv Generated.pegGrammar [] (n+11)
      (.choice [[.ref "Word" [], .ref "Eq" []]]) input = .ok none := by
    change runChoices (fun items => runSequence
      (fun scope item source => recognizeEnv Generated.pegGrammar scope (n+10) item source)
      _ [] items input) [[.ref "Word" [], .ref "Eq" []]] = _
    simp [runChoices,foldChoice,runSequence,wordHit,eqMiss,Except.map] <;> rfl
  have argumentMiss : recognizeEnv Generated.pegGrammar [] (n+12) (.ref "SplatArgument" []) input = .ok none := by
    change runChoices (fun items => runSequence
      (fun scope item source => recognizeEnv Generated.pegGrammar scope (n+10) item source)
      _ [] items input) [[.ref "Splat" [], .ref "ExprBody" [], .label (.choice [[.ref "RBr" []]]) "close"]] = _
    simp only [runChoices,foldChoice,List.foldlM]
    rw [PegModelTest.sequence_head_miss _ _ [] (.ref "Splat" []) _ input
      (splat_miss word tail (n+7))]
    rfl
  have budget : (word.chars ++ ' '::tail).length+12+extra = n+12 := by dsimp [n,input]; omega
  rw [budget]
  exact ⟨negative_miss (n+11) _ _ comment,negative_miss (n+11) _ _ keywordMiss,
    negative_miss (n+11) _ _ double,negative_miss (n+11) _ _ splat,argumentMiss⟩

theorem I1_word_capture_space (word : WordRoundTrip.Word) (tail : List Char) (extra : Nat)
    (safe : WordRoundTrip.startsComment word.chars = false) :
    let input := word.chars ++ ' ' :: tail
    read Generated.pegGrammar (input.length+14+extra) input =
      .ok (some (' ' :: tail,[Element.node "Argument" [Element.token "Word" word.chars]])) := by
  dsimp only
  let input := word.chars ++ ' '::tail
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
  have guards := word_guards word tail extra safe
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
      .ok (some (' '::tail,[Element.node "Argument" [Element.token "Word" word.chars]])) := by
    change ArgumentTrace.read Generated.pegGrammar budget input ["False"] = _
    exact ArgumentTrace.I1_word_capture word ' ' tail extra safe (by decide) (by simp)
  have spHit : reader [("allowSymbol", 0)] "Sp" [] input = .ok (some (input, [])) := by
    have hsp := sp_on_word_tail word tail (input.length + 5 + extra) [("allowSymbol", 0)]
    rw [show input.length + 5 + extra + 7 = budget by dsimp [budget]; omega] at hsp
    dsimp [reader]
    rw [hsp]
    simp; intro h; exact absurd h (by decide)
  have notSplatLeaf : reader [("allowSymbol", 0)] "SplatArgument" [] input = .ok none := missing
  have hcomment : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] budget noComment input = .ok (some input) := by
    rw [show budget = (input.length + 10 + extra) + 2 by dsimp [budget]; omega] at comment ⊢
    unfold noComment recognizeEnv; dsimp only
    simpa [noComment, recognizeEnv] using comment
  have hkeyword : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] budget noKeyword input = .ok (some input) := by
    rw [show budget = (input.length + 10 + extra) + 2 by dsimp [budget]; omega]
    have hword : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (input.length + 10 + extra) (.ref "Word" []) input = .ok (some (' ' :: tail)) := by
      rw [show input.length + 10 + extra = (input.length + 9 + extra) + 1 by omega]
      have h1 : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (input.length + 9 + extra + 1) (.ref "Word" []) input =
          recognizeEnv Generated.pegGrammar [] (input.length + 9 + extra + 1) (.ref "Word" []) input := by
        unfold recognizeEnv; dsimp only
        cases Generated.pegGrammar.rules.find? (fun rule => rule.name == "Word") <;> rfl
      rw [h1]
      exact ArgumentsRoundTrip.canonical_word_at_budget word ' ' tail (input.length + 9 + extra + 1) safe (by decide) (by dsimp [input]; omega) (by simp)
    have heq : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (input.length + 10 + extra) (.ref "Eq" []) (' ' :: tail) = .ok none := by
      rw [show input.length + 10 + extra = (input.length + 5 + extra) + 5 by omega]
      rfl
    have hchoice : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (input.length + 10 + extra + 1)
        (.choice [[.ref "Word" [], .ref "Eq" []]]) input = .ok none := by
      change runChoices (fun items => runSequence
        (fun scope item source => recognizeEnv Generated.pegGrammar scope (input.length + 10 + extra) item source)
        _ [("allowSymbol", 0)] items input) [[.ref "Word" [], .ref "Eq" []]] = _
      simp [runChoices, foldChoice, runSequence, hword, heq, Except.map] <;> rfl
    unfold noKeyword recognizeEnv; dsimp only; rw [hchoice]; rfl
  have hdouble : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] budget noDoubleSplat input = .ok (some input) := by
    rw [show budget = (input.length + 10 + extra) + 2 by dsimp [budget]; omega] at doubleSplat ⊢
    unfold noDoubleSplat recognizeEnv; dsimp only
    simpa [noDoubleSplat, recognizeEnv] using doubleSplat
  have hsplat : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] budget noSplat input = .ok (some input) := by
    rw [show budget = (input.length + 10 + extra) + 2 by dsimp [budget]; omega] at splat ⊢
    have hEq : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (input.length + 10 + extra + 1) (.ref "Splat" []) input =
        recognizeEnv Generated.pegGrammar [] (input.length + 10 + extra + 1) (.ref "Splat" []) input := by
      unfold recognizeEnv; dsimp only
      cases Generated.pegGrammar.rules.find? (fun rule => rule.name == "Splat") <;> rfl
    simpa [noSplat, recognizeEnv, hEq] using splat
  dsimp only [noComment] at hcomment
  dsimp only [noKeyword] at hkeyword
  dsimp only [noDoubleSplat] at hdouble
  dsimp only [noSplat] at hsplat
  unfold read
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
  have hpred : predicate [("allowSymbol", 0)] " allowSymbol " = some false := by rfl
  simp [branches,choicesEnv,sequenceEnv,expressionEnv,hpred,
    noComment,noKeyword,noDoubleSplat,noSplat,hcomment,hkeyword,hdouble,hsplat,
    spHit,notSplatLeaf,argument,KeywordTrace.finish,Except.map,CstWrapper.wrap,posarg_inline]

theorem I1_word_ast_space (word : WordRoundTrip.Word) (tail : List Char) (extra : Nat)
    (safe : WordRoundTrip.startsComment word.chars = false) :
    let input := word.chars ++ ' ' :: tail
    ArgumentTrace.lower (read Generated.pegGrammar (input.length+14+extra) input) =
      .ok (some (' '::tail,[.positional (.word word.chars)])) := by
  dsimp only
  rw [I1_word_capture_space word tail extra safe]
  rfl

private theorem word_recognizer (word : WordRoundTrip.Word) (tail : List Char) (extra : Nat)
    (safe : WordRoundTrip.startsComment word.chars = false) :
    let input := word.chars ++ ' ' :: tail
    recognizeEnv Generated.pegGrammar [] (input.length+14+extra) (.ref "PosArg" ["False"]) input =
      .ok (some (' '::tail)) := by
  dsimp only
  let input := word.chars ++ ' '::tail
  let budget := input.length+12+extra
  have guards := word_guards word tail extra safe
  rcases guards with ⟨comment,keyword,doubleSplat,splat,notSplat⟩
  change recognizeEnv Generated.pegGrammar [] budget noComment input = .ok (some input) at comment
  change recognizeEnv Generated.pegGrammar [] budget noKeyword input = .ok (some input) at keyword
  change recognizeEnv Generated.pegGrammar [] budget noDoubleSplat input = .ok (some input) at doubleSplat
  change recognizeEnv Generated.pegGrammar [] budget noSplat input = .ok (some input) at splat
  change recognizeEnv Generated.pegGrammar [] budget (.ref "SplatArgument" []) input = .ok none at notSplat
  dsimp only [noComment,noKeyword,noDoubleSplat,noSplat] at comment keyword doubleSplat splat
  have argument : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] budget (.ref "Argument" ["False"]) input = .ok (some (' '::tail)) := by
    have hEq : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] budget (.ref "Argument" ["False"]) input =
        recognizeEnv Generated.pegGrammar [] budget (.ref "Argument" ["False"]) input := by
      rw [show budget = (input.length + 11 + extra) + 1 by dsimp [budget]; omega]
      conv => lhs; unfold recognizeEnv; dsimp only; rw [ArgumentTrace.argument_found]
    rw [hEq]
    have projected := ArgumentTrace.I1_word_erasure word ' ' tail extra safe (by decide) (by simp)
    dsimp only at projected
    rw [ArgumentTrace.I1_word_capture word ' ' tail extra safe (by decide) (by simp)] at projected
    simpa only [KeywordTrace.erase,Except.map,Option.map] using projected.symm
  have spHit : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] budget (.ref "Sp" []) input = .ok (some input) := by
    have hsp := sp_on_word_tail word tail (input.length + 5 + extra) [("allowSymbol", 0)]
    rw [show input.length + 5 + extra + 7 = budget by dsimp [budget]; omega] at hsp
    exact hsp
  have hcomment : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] budget noComment input = .ok (some input) := by
    rw [show budget = (input.length + 10 + extra) + 2 by dsimp [budget]; omega] at comment ⊢
    unfold noComment recognizeEnv; dsimp only
    simpa [noComment, recognizeEnv] using comment
  have hkeyword : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] budget noKeyword input = .ok (some input) := by
    rw [show budget = (input.length + 10 + extra) + 2 by dsimp [budget]; omega]
    have hword : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (input.length + 10 + extra) (.ref "Word" []) input = .ok (some (' ' :: tail)) := by
      rw [show input.length + 10 + extra = (input.length + 9 + extra) + 1 by omega]
      have h1 : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (input.length + 9 + extra + 1) (.ref "Word" []) input =
          recognizeEnv Generated.pegGrammar [] (input.length + 9 + extra + 1) (.ref "Word" []) input := by
        unfold recognizeEnv; dsimp only
        cases Generated.pegGrammar.rules.find? (fun rule => rule.name == "Word") <;> rfl
      rw [h1]
      exact ArgumentsRoundTrip.canonical_word_at_budget word ' ' tail (input.length + 9 + extra + 1) safe (by decide) (by dsimp [input]; omega) (by simp)
    have heq : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (input.length + 10 + extra) (.ref "Eq" []) (' ' :: tail) = .ok none := by
      rw [show input.length + 10 + extra = (input.length + 5 + extra) + 5 by omega]
      rfl
    have hchoice : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (input.length + 10 + extra + 1)
        (.choice [[.ref "Word" [], .ref "Eq" []]]) input = .ok none := by
      change runChoices (fun items => runSequence
        (fun scope item source => recognizeEnv Generated.pegGrammar scope (input.length + 10 + extra) item source)
        _ [("allowSymbol", 0)] items input) [[.ref "Word" [], .ref "Eq" []]] = _
      simp [runChoices, foldChoice, runSequence, hword, heq, Except.map] <;> rfl
    unfold noKeyword recognizeEnv; dsimp only; rw [hchoice]; rfl
  have hdouble : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] budget noDoubleSplat input = .ok (some input) := by
    rw [show budget = (input.length + 10 + extra) + 2 by dsimp [budget]; omega] at doubleSplat ⊢
    unfold noDoubleSplat recognizeEnv; dsimp only
    simpa [noDoubleSplat, recognizeEnv] using doubleSplat
  have hsplat : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] budget noSplat input = .ok (some input) := by
    rw [show budget = (input.length + 10 + extra) + 2 by dsimp [budget]; omega] at splat ⊢
    have hEq : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (input.length + 10 + extra + 1) (.ref "Splat" []) input =
        recognizeEnv Generated.pegGrammar [] (input.length + 10 + extra + 1) (.ref "Splat" []) input := by
      unfold recognizeEnv; dsimp only
      cases Generated.pegGrammar.rules.find? (fun rule => rule.name == "Splat") <;> rfl
    simpa [noSplat, recognizeEnv, hEq] using splat
  have hnotSplat : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] budget (.ref "SplatArgument" []) input = .ok none := by
    rw [show budget = (input.length + 11 + extra) + 1 by dsimp [budget]; omega] at notSplat ⊢
    have hEq : recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (input.length + 11 + extra + 1) (.ref "SplatArgument" []) input =
        recognizeEnv Generated.pegGrammar [] (input.length + 11 + extra + 1) (.ref "SplatArgument" []) input := by
      unfold recognizeEnv; dsimp only
      cases Generated.pegGrammar.rules.find? (fun rule => rule.name == "SplatArgument") <;> rfl
    rw [hEq]; exact notSplat
  dsimp only [noComment] at hcomment
  dsimp only [noKeyword] at hkeyword
  dsimp only [noDoubleSplat] at hdouble
  dsimp only [noSplat] at hsplat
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
    rw [show budget = (input.length + 11 + extra) + 1 by dsimp [budget]; omega]
    unfold recognizeEnv; dsimp only; rw [hpred]; rfl
  simp [branches,runChoices,foldChoice,runSequence,hpred_rec,
    noComment,noKeyword,noDoubleSplat,noSplat,
    spHit,hcomment,hkeyword,hdouble,hsplat,hnotSplat,argument,Except.map]
  rfl

theorem I1_word_erasure_space (word : WordRoundTrip.Word) (tail : List Char) (extra : Nat)
    (safe : WordRoundTrip.startsComment word.chars = false) :
    let input := word.chars ++ ' ' :: tail
    KeywordTrace.erase (read Generated.pegGrammar (input.length+14+extra) input) =
      recognizeEnv Generated.pegGrammar [] (input.length+14+extra) (.ref "PosArg" ["False"]) input := by
  dsimp only
  rw [I1_word_capture_space word tail extra safe]
  simpa only [KeywordTrace.erase,Except.map,Option.map] using (word_recognizer word tail extra safe).symm

#print axioms I1_word_capture_space
#print axioms I1_word_ast_space
#print axioms I1_word_erasure_space
end PosArgTrace
