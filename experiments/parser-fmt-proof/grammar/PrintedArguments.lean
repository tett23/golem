import ArgumentsRoundTrip
variable [PegModel.ParseEnv]

namespace ArgumentsRoundTrip

def leadingComments : PegModel.Expr := .star (.choice [[.ref "Sp" [], .ref "ArgComment" []]])

def positionalItem (allowSymbol : String := "allowSymbol") : PegModel.Expr :=
  .choice [[.ref "PosArg" [allowSymbol], leadingComments]]

private theorem recognizeEnv_ref_empty_params (name : String) (f : Nat) (env : PegModel.Params) (s : List Char)
    (noParams : (Generated.pegGrammar.rules.find? (fun r => r.name == name)).map (·.params) = some []) :
    PegModel.recognizeEnv Generated.pegGrammar env f (.ref name []) s =
      PegModel.recognizeEnv Generated.pegGrammar [] f (.ref name []) s := by
  cases f with
  | zero => rfl
  | succ f' =>
    unfold PegModel.recognizeEnv
    cases h : Generated.pegGrammar.rules.find? (fun r => r.name == name) with
    | none => simp [h] at noParams
    | some rule =>
      simp only [h, Option.map_some] at noParams
      simp [noParams]

private theorem recognizeEnv_star_ignore_env (e : PegModel.Expr)
    (step : ∀ env f s, PegModel.recognizeEnv Generated.pegGrammar env f e s =
      PegModel.recognizeEnv Generated.pegGrammar [] f e s) :
    ∀ env f s, PegModel.recognizeEnv Generated.pegGrammar env f (.star e) s =
      PegModel.recognizeEnv Generated.pegGrammar [] f (.star e) s := by
  intro env f s
  have hbound : ∀ bound f s, f ≤ bound →
      PegModel.recognizeEnv Generated.pegGrammar env f (.star e) s =
      PegModel.recognizeEnv Generated.pegGrammar [] f (.star e) s := by
    intro bound
    induction bound with
    | zero =>
      intro f s hf
      have hf0 : f = 0 := Nat.eq_zero_of_le_zero hf
      subst hf0; rfl
    | succ b ih =>
      intro f s hf
      cases f with
      | zero => rfl
      | succ f' =>
        conv => lhs; unfold PegModel.recognizeEnv
        conv => rhs; unfold PegModel.recognizeEnv
        dsimp only
        rw [step env f' s]
        cases PegModel.recognizeEnv Generated.pegGrammar [] f' e s with
        | error err => rfl
        | ok res =>
          cases res with
          | none => rfl
          | some rem =>
            dsimp only
            split
            · exact ih f' rem (Nat.le_of_succ_le_succ hf)
            · rfl
  exact hbound f f s (Nat.le_refl f)

private theorem recognizeEnv_leadingComments_ignore_env (env : PegModel.Params) (f : Nat) (s : List Char) :
    PegModel.recognizeEnv Generated.pegGrammar env f leadingComments s =
      PegModel.recognizeEnv Generated.pegGrammar [] f leadingComments s := by
  apply recognizeEnv_star_ignore_env
  intro env' f' s'
  cases f' with
  | zero => rfl
  | succ f'' =>
    unfold PegModel.recognizeEnv
    dsimp only
    have hSp := recognizeEnv_ref_empty_params "Sp" f'' env' s' (by rfl)
    have hAc : ∀ x, PegModel.recognizeEnv Generated.pegGrammar env' f'' (.ref "ArgComment" []) x =
        PegModel.recognizeEnv Generated.pegGrammar [] f'' (.ref "ArgComment" []) x :=
      fun x => recognizeEnv_ref_empty_params "ArgComment" f'' env' x (by rfl)
    simp only [PegModel.runChoices, PegModel.foldChoice, PegModel.runSequence, List.foldlM, hSp, Except.map]
    cases PegModel.recognizeEnv Generated.pegGrammar [] f'' (.ref "Sp" []) s' with
    | error _ => rfl
    | ok opt =>
      cases opt with
      | none => rfl
      | some rest =>
        dsimp only [bind, Pure.pure, Except.pure, Except.bind]
        simp only [hAc]
        cases PegModel.recognizeEnv Generated.pegGrammar [] f'' (.ref "ArgComment" []) rest with
        | error _ => rfl
        | ok opt2 => cases opt2 <;> rfl

private theorem recognizeEnv_keywordRepetition_ignore_env (env : PegModel.Params) (f : Nat) (s : List Char) :
    PegModel.recognizeEnv Generated.pegGrammar env f (.star keywordRepetitionChild) s =
      PegModel.recognizeEnv Generated.pegGrammar [] f (.star keywordRepetitionChild) s := by
  apply recognizeEnv_star_ignore_env
  intro env' f' s'
  cases f' with
  | zero => rfl
  | succ f'' =>
    unfold PegModel.recognizeEnv
    dsimp only
    have hSp : ∀ x, PegModel.recognizeEnv Generated.pegGrammar env' f'' (.ref "Sp" []) x =
        PegModel.recognizeEnv Generated.pegGrammar [] f'' (.ref "Sp" []) x :=
      fun x => recognizeEnv_ref_empty_params "Sp" f'' env' x (by rfl)
    have hKw : ∀ x, PegModel.recognizeEnv Generated.pegGrammar env' f'' (.ref "KwArg" []) x =
        PegModel.recognizeEnv Generated.pegGrammar [] f'' (.ref "KwArg" []) x :=
      fun x => recognizeEnv_ref_empty_params "KwArg" f'' env' x (by rfl)
    have hLc : ∀ x, PegModel.recognizeEnv Generated.pegGrammar env' f'' leadingComments x =
        PegModel.recognizeEnv Generated.pegGrammar [] f'' leadingComments x :=
      fun x => recognizeEnv_leadingComments_ignore_env env' f'' x
    simp only [keywordRepetitionChild, PegModel.runChoices, PegModel.foldChoice,
      PegModel.runSequence, List.foldlM, hSp, Except.map]
    cases PegModel.recognizeEnv Generated.pegGrammar [] f'' (.ref "Sp" []) s' with
    | error _ => rfl
    | ok opt1 =>
      cases opt1 with
      | none => rfl
      | some rest1 =>
        dsimp only [bind, Pure.pure, Except.pure, Except.bind]
        simp only [hKw]
        cases PegModel.recognizeEnv Generated.pegGrammar [] f'' (.ref "KwArg" []) rest1 with
        | error _ => rfl
        | ok opt2 =>
          cases opt2 with
          | none => rfl
          | some rest2 =>
            dsimp only [bind, Pure.pure, Except.pure, Except.bind]
            unfold leadingComments at hLc
            rw [hLc]
            cases PegModel.recognizeEnv Generated.pegGrammar [] f''
                (PegModel.Expr.star (PegModel.Expr.choice [[PegModel.Expr.ref "Sp" [], PegModel.Expr.ref "ArgComment" []]])) rest2 with
            | error _ => rfl
            | ok opt3 => cases opt3 <;> rfl

theorem printed_leading_comments (fuel : Nat) (args : List (WordRoundTrip.Word × WordRoundTrip.Word))
    (safe : WordRoundTrip.safeNames args) (suffix : List Char) :
    let input := WordRoundTrip.printArgs args ++ suffix
    PegModel.recognizeEnv Generated.pegGrammar [] (fuel + 12) leadingComments input = .ok (some input) := by
  cases args with
  | nil => rfl
  | cons pair rest =>
    rcases pair with ⟨name, value⟩
    have h := WordRoundTrip.comments_before_keyword fuel name
      (value.chars ++ WordRoundTrip.printArgs rest ++ suffix) (safe (name, value) (by simp))
    simpa [leadingComments, WordRoundTrip.printArgs, List.append_assoc] using h

theorem canonical_arguments_from_repetitions (fuel : Nat) (input suffix : List Char)
    (comments : PegModel.recognizeEnv Generated.pegGrammar [] (fuel + 80) leadingComments input =
      .ok (some input))
    (positions : PegModel.recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (fuel + 80)
      (.star (positionalItem "allowSymbol")) input = .ok (some input))
    (keywords : PegModel.recognizeEnv Generated.pegGrammar [] (fuel + 80) (.star keywordRepetitionChild) input =
      .ok (some ('\n' :: suffix))) :
    PegModel.recognizeEnv Generated.pegGrammar [] (fuel + 82) (.ref "Arguments" ["False"]) input =
      .ok (some ('\n' :: suffix)) := by
  have order := canonical_arg_order_accepts_newline fuel suffix
  have comments' : PegModel.recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (fuel + 80) leadingComments input =
      .ok (some input) := by
    rw [recognizeEnv_leadingComments_ignore_env]; exact comments
  have keywords' : PegModel.recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (fuel + 80)
      (.star keywordRepetitionChild) input = .ok (some ('\n' :: suffix)) := by
    rw [recognizeEnv_keywordRepetition_ignore_env]; exact keywords
  change PegModel.runChoices (fun items => PegModel.runSequence
    (fun scope item s => PegModel.recognizeEnv Generated.pegGrammar scope (fuel + 80) item s)
    _ [("allowSymbol", 0)] items input) [[leadingComments, .star (positionalItem "allowSymbol"),
      .star keywordRepetitionChild,
      .label (.choice [[.notPred (.ref "PosArg" ["allowSymbol"])]]) "arg_order"]] = _
  unfold leadingComments at comments' ⊢
  unfold positionalItem at positions ⊢
  simp [PegModel.runChoices, PegModel.foldChoice, PegModel.runSequence, List.foldlM,
    comments', positions, keywords', order, Except.map] <;> rfl

theorem printed_keyword_posarg_miss (name : WordRoundTrip.Word) (tail : List Char) (extra : Nat)
    (safe : WordRoundTrip.startsComment name.chars = false) :
    let input := name.chars ++ '=' :: tail
    PegModel.recognizeEnv Generated.pegGrammar [] (input.length + 12 + extra)
      (.ref "PosArg" ["False"]) input = .ok none := by
  let input := name.chars ++ '=' :: tail
  let base := input.length + 8 + extra
  have word := canonical_word_before_equals name tail extra safe
  have eqHit : PegModel.recognizeEnv Generated.pegGrammar [] base (.ref "Eq" []) ('=' :: tail) =
      .ok (some tail) := by
    dsimp only [base]
    rw [show input.length + 8 + extra = (input.length + extra) + 8 by omega]
    cases tail <;> rfl
  have noSp : PegModel.recognizeEnv Generated.pegGrammar [] (base + 2) (.ref "Sp" []) input =
      .ok (some input) := by
    cases h : name.chars with
    | nil => exact False.elim (name.nonempty h)
    | cons c cs =>
      have vc := name.valid c (by simp [h])
      have hne32 : c.toNat ≠ 32 := by
        intro heq
        have hc : c = ' ' := WordRoundTrip.char_nat_injective c ' ' heq
        subst hc; contradiction
      have hne9 : c.toNat ≠ 9 := by
        intro heq
        have hc : c = '\t' := WordRoundTrip.char_nat_injective c '\t' heq
        subst hc; contradiction
      have guard (n : Nat) (hn : c.toNat ≠ n) : (decide (n ≤ c.toNat) && decide (c.toNat ≤ n)) = false := by
        by_cases a : n ≤ c.toNat
        · have b : ¬ c.toNat ≤ n := by omega
          simp [b]
        · simp [a]
      let cls := PegModel.Expr.charClass [(32, 32), (9, 9)] "[ \\t]"
      have miss' : PegModel.recognizeEnv Generated.pegGrammar [] ((base - 5) + 1) cls (c :: (cs ++ '=' :: tail)) = .ok none := by
        dsimp only [cls]
        unfold PegModel.recognizeEnv; dsimp only
        simp [List.any, guard 32 hne32, guard 9 hne9]; rfl
      have plusMiss : PegModel.recognizeEnv Generated.pegGrammar [] ((base - 5) + 2) (.plus cls) (c :: (cs ++ '=' :: tail)) = .ok none := by
        unfold PegModel.recognizeEnv; dsimp only
        rw [miss']; rfl
      have wsMiss : PegModel.recognizeEnv Generated.pegGrammar [] ((base - 5) + 4) (.ref "Ws" []) (c :: (cs ++ '=' :: tail)) = .ok none := by
        let wsRule := (Generated.pegGrammar.rules.find? (fun r => r.name == "Ws")).getD default
        have foundWs : Generated.pegGrammar.rules.find? (fun r => r.name == "Ws") = some wsRule := by rfl
        have wsBody : wsRule.params = [] ∧ wsRule.alts.map (·.items) = [[.plus cls]] := ⟨rfl, rfl⟩
        have wsTpl : wsRule.templateParams = [] := by rfl
        have wsLeft : List.filterMap (PegModel.directSuffix "Ws") wsRule.alts = [] := by rfl
        conv => lhs; unfold PegModel.recognizeEnv; dsimp only; rw [foundWs]
        simp only [wsBody.1, wsBody.2, wsTpl, wsLeft, List.mapM,
          List.isEmpty, ite_true, ite_false, Id.run]
        unfold PegModel.recognizeEnv; dsimp only
        simp [PegModel.runChoices, PegModel.foldChoice, PegModel.runSequence, List.foldlM, plusMiss, Except.map] <;> rfl
      have optHit : PegModel.recognizeEnv Generated.pegGrammar [] ((base - 5) + 5) (.opt (.ref "Ws" [])) (c :: (cs ++ '=' :: tail)) =
          .ok (some (c :: (cs ++ '=' :: tail))) := by
        unfold PegModel.recognizeEnv; dsimp only
        rw [wsMiss]; rfl
      dsimp only [input]
      rw [h, List.cons_append, show base + 2 = (base - 5) + 7 by dsimp [base]; omega]
      let spRule := (Generated.pegGrammar.rules.find? (fun r => r.name == "Sp")).getD default
      have foundSp : Generated.pegGrammar.rules.find? (fun r => r.name == "Sp") = some spRule := by rfl
      have spBody : spRule.params = [] ∧ spRule.alts.map (·.items) = [[.opt (.ref "Ws" [])]] := ⟨rfl, rfl⟩
      have spTpl : spRule.templateParams = [] := by rfl
      have spLeft : List.filterMap (PegModel.directSuffix "Sp") spRule.alts = [] := by rfl
      conv => lhs; unfold PegModel.recognizeEnv; dsimp only; rw [foundSp]
      simp only [spBody.1, spBody.2, spTpl, spLeft, List.mapM,
        List.isEmpty, ite_true, ite_false, Id.run]
      unfold PegModel.recognizeEnv; dsimp only
      simp [PegModel.runChoices, PegModel.foldChoice, PegModel.runSequence, List.foldlM, optHit, Except.map] <;> rfl
  have guarded := WordRoundTrip.safe_name_before_equals name tail safe
  have missPrefix := (WordRoundTrip.safe_comment_prefixes input guarded).1
  have noComment : PegModel.recognizeEnv Generated.pegGrammar [] (base + 1)
      (.lit "%%" "'%%'") input = .ok none := by
    simp [PegModel.recognizeEnv, missPrefix]; rfl
  have rejected := canonical_posarg_rejects_keyword base input ('=' :: tail) tail noSp noComment word eqHit
  change PegModel.recognizeEnv Generated.pegGrammar [] (input.length + 12 + extra) _ input = _
  simpa only [base, show input.length + 8 + extra + 4 = input.length + 12 + extra by omega] using rejected

theorem printed_spaced_keyword_posarg_miss (name : WordRoundTrip.Word) (tail : List Char) (extra : Nat)
    (safe : WordRoundTrip.startsComment name.chars = false) :
    let body := name.chars ++ '=' :: tail
    PegModel.recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (body.length + 12 + extra)
      (.ref "PosArg" ["allowSymbol"]) (' ' :: body) = .ok none := by
  let body := name.chars ++ '=' :: tail
  let base := body.length + 8 + extra
  have sp : PegModel.recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (base + 2)
      (.ref "Sp" []) (' ' :: body) = .ok (some body) := by
    cases h : name.chars with
    | nil => exact False.elim (name.nonempty h)
    | cons c cs =>
      have hreset := recognizeEnv_ref_empty_params "Sp" (base + 2) [("allowSymbol", 0)] (' ' :: body) (by rfl)
      rw [hreset]
      dsimp only [base, body]
      simpa only [h, List.cons_append,
        show (c :: (cs ++ '=' :: tail)).length + 8 + extra + 2 =
          (c :: (cs ++ '=' :: tail)).length + extra + 10 by omega] using
        (WordRoundTrip.canonical_space_before_word ((c :: (cs ++ '=' :: tail)).length + extra) c (cs ++ '=' :: tail)
          (name.valid c (by simp [h])))
  have guarded := WordRoundTrip.safe_name_before_equals name tail safe
  have missPrefix := (WordRoundTrip.safe_comment_prefixes body guarded).1
  have noCommentNot : PegModel.recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (base + 2)
      (.notPred (.lit "%%" "'%%'")) body = .ok (some body) := by
    unfold PegModel.recognizeEnv; dsimp only
    have nc : PegModel.recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (base + 1)
        (.lit "%%" "'%%'") body = .ok none := by
      simp [PegModel.recognizeEnv, missPrefix]; rfl
    rw [nc]
    rfl
  have notWordEq : PegModel.recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (base + 2)
      (.notPred (.choice [[.ref "Word" [], .ref "Eq" []]])) body = .ok none := by
    unfold PegModel.recognizeEnv; dsimp only
    have we : PegModel.recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (base + 1)
        (.choice [[.ref "Word" [], .ref "Eq" []]]) body = .ok (some tail) := by
      change PegModel.runChoices (fun items => PegModel.runSequence
        (fun scope item s => PegModel.recognizeEnv Generated.pegGrammar scope base item s)
        _ [("allowSymbol", 0)] items body) [[.ref "Word" [], .ref "Eq" []]] = _
      have w0 := canonical_word_before_equals name tail extra safe
      have hreset0 := recognizeEnv_ref_empty_params "Word" base [("allowSymbol", 0)] body (by rfl)
      have w0' : PegModel.recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] base (.ref "Word" []) body =
          .ok (some ('=' :: tail)) := by rw [hreset0]; exact w0
      have e0 : PegModel.recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] base (.ref "Eq" []) ('=' :: tail) =
          .ok (some tail) := by
        dsimp only [base]
        rw [show body.length + 8 + extra = (body.length + extra) + 8 by omega]
        cases tail <;> rfl
      simp [PegModel.runChoices, PegModel.foldChoice, PegModel.runSequence, List.foldlM, w0', e0, Except.map]
      rfl
    rw [we]
    rfl
  dsimp only
  rw [show body.length + 12 + extra = base + 4 by dsimp [base]; omega]
  change PegModel.runChoices (fun items => PegModel.runSequence
    (fun scope item s => PegModel.recognizeEnv Generated.pegGrammar scope (base + 2) item s)
    _ [("allowSymbol", 0)] items (' ' :: body))
    [[.semanticPred true " allowSymbol ", .ref "Ws" [], .andPred (.ref "SymbolLit" []), .ref "Argument" ["True"]],
     [.ref "Sp" [], .notPred (.lit "%%" "'%%'"), .notPred (.choice [[.ref "Word" [], .ref "Eq" []]]),
       .notPred (.lit "**[" "'**['"), .ref "SplatArgument" []],
     [.ref "Sp" [], .notPred (.lit "%%" "'%%'"), .notPred (.choice [[.ref "Word" [], .ref "Eq" []]]),
       .notPred (.ref "Splat" []), .ref "Argument" ["False"]]] = _
  have semMiss : PegModel.recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (base + 2)
      (.semanticPred true " allowSymbol ") (' ' :: body) = .ok none := by rfl
  simp [PegModel.runChoices, PegModel.foldChoice, PegModel.runSequence, List.foldlM,
    semMiss, sp, noCommentNot, notWordEq, Except.map]
  rfl

theorem printed_positional_repetition (extra : Nat) (args : List (WordRoundTrip.Word × WordRoundTrip.Word))
    (safe : WordRoundTrip.safeNames args) (suffix : List Char) :
    let input := WordRoundTrip.printArgs args ++ suffix
    PegModel.recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (input.length + extra + 20)
      (.star (positionalItem "allowSymbol")) input = .ok (some input) := by
  cases args with
  | nil => rfl
  | cons pair rest =>
    rcases pair with ⟨name, value⟩
    let tail := value.chars ++ WordRoundTrip.printArgs rest ++ suffix
    let body := name.chars ++ '=' :: tail
    let fuel := (' ' :: body).length + extra
    have rejected := printed_spaced_keyword_posarg_miss name tail (extra + 7) (safe (name, value) (by simp))
    have pos : PegModel.recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (fuel + 18)
        (.ref "PosArg" ["allowSymbol"]) (' ' :: body) = .ok none := by
      change PegModel.recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (body.length + 12 + (extra + 7)) _ (' ' :: body) = _ at rejected
      simpa only [fuel, List.length_cons, show body.length + 1 + extra + 18 =
        body.length + 12 + (extra + 7) by omega] using rejected
    have miss : PegModel.recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (fuel + 19)
        (positionalItem "allowSymbol") (' ' :: body) = .ok none := by
      change PegModel.runChoices (fun items => PegModel.runSequence
        (fun scope item s => PegModel.recognizeEnv Generated.pegGrammar scope (fuel + 18) item s)
        _ [("allowSymbol", 0)] items (' ' :: body)) [[.ref "PosArg" ["allowSymbol"], leadingComments]] = _
      simp [PegModel.runChoices, PegModel.foldChoice, PegModel.runSequence, List.foldlM, pos, Except.map] <;> rfl
    have star : PegModel.recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (fuel + 20)
        (.star (positionalItem "allowSymbol")) (' ' :: body) = .ok (some (' ' :: body)) := by
      change (match PegModel.recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (fuel + 19) (positionalItem "allowSymbol") (' ' :: body) with
        | .error e => Except.error e
        | .ok none => Except.ok (some (' ' :: body))
        | .ok (some remaining) => if remaining.length < (' ' :: body).length then
            PegModel.recognizeEnv Generated.pegGrammar [("allowSymbol", 0)] (fuel + 19) (.star (positionalItem "allowSymbol")) remaining
          else Except.error "zero-width repetition") = _
      rw [miss]
    simpa [fuel, body, tail, WordRoundTrip.printArgs, List.append_assoc] using star

theorem printed_arguments_from_keyword_hits (extra : Nat)
    (args : List (WordRoundTrip.Word × WordRoundTrip.Word)) (suffix : List Char)
    (safe : WordRoundTrip.safeNames args)
    (hits : CanonicalKeywordHits ((WordRoundTrip.printArgs args ++ suffix).length + extra)
      suffix (printedKeywordChunks args)) :
    let input := WordRoundTrip.printArgs args ++ suffix
    PegModel.recognizeEnv Generated.pegGrammar [] (input.length + extra + args.length + 83)
      (.ref "Arguments" ["False"]) input = .ok (some ('\n' :: suffix)) := by
  let input := WordRoundTrip.printArgs args ++ suffix
  let budget := input.length + extra + args.length + 1
  have comments := printed_leading_comments (budget + 68) args safe suffix
  have positions := printed_positional_repetition (extra + args.length + 61) args safe suffix
  have keywords := canonical_keyword_repetition args (input.length + extra) suffix hits
  change PegModel.recognizeEnv Generated.pegGrammar [] (input.length + extra + args.length + 83) _ input = _
  apply canonical_arguments_from_repetitions budget input suffix
  · exact comments
  · change PegModel.recognizeEnv Generated.pegGrammar [("allowSymbol", 0)]
      (input.length + (extra + args.length + 61) + 20)
      (.star (positionalItem "allowSymbol")) input = .ok (some input) at positions
    rwa [show budget + 80 = input.length + (extra + args.length + 61) + 20 by dsimp [budget]; omega]
  · rwa [show budget + 80 = input.length + extra + 80 + args.length + 1 by dsimp [budget]; omega]

-- The enclosing command receives its newline and the exact original suffix.
theorem I1_generated_word_keywords (args : List (WordRoundTrip.Word × WordRoundTrip.Word))
    (suffix : List Char) (extra : Nat)
    (namesSafe : WordRoundTrip.safeNames args) (valuesSafe : WordRoundTrip.safeValues args)
    (noCr : ∀ pair ∈ args, pair.2.chars.getLast? ≠ some '\r') :
    let input := WordRoundTrip.printArgs args ++ suffix
    PegModel.recognize Generated.pegGrammar (input.length + extra + args.length + 83)
      (.ref "Arguments" ["False"]) input = .ok (some ('\n' :: suffix)) := by
  apply printed_arguments_from_keyword_hits extra args suffix namesSafe
  apply canonical_keyword_hits_of_printed args suffix _ _ namesSafe valuesSafe noCr
  omega

end ArgumentsRoundTrip

namespace ReservedRecovery
open PegModel

-- The closing bracket in each of these bodies has a different lexical role.
example (extra : Nat) :
    recognize Generated.pegGrammar (extra + 80) (.ref "SkipReserved" [])
      ("[![x]]".toList ++ "末\n".toList) = .ok (some "末\n".toList) := by
  rfl
example (extra : Nat) :
    recognize Generated.pegGrammar (extra + 80) (.ref "SkipReserved" [])
      ("[!\\]]".toList ++ "末\n".toList) = .ok (some "末\n".toList) := by
  rfl
example (extra : Nat) :
    recognize Generated.pegGrammar (extra + 80) (.ref "SkipReserved" [])
      ("[!%%]%%]".toList ++ "末\n".toList) = .ok (some "末\n".toList) := by
  rfl

end ReservedRecovery
