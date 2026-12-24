import ArgumentsRoundTrip
variable [PegModel.ParseEnv]
namespace WordEof
set_option autoImplicit false
private theorem generated_ordinary_ranges :
    WordRoundTrip.ordinaryWordRanges =
      [(32, 32), (9, 9), (10, 10), (93, 93), (58, 58),
       (124, 124), (61, 61), (91, 91), (34, 34), (92, 92)] := by rfl
private theorem wordTail_cons_ne_nl (ranges : List (Nat × Nat)) (c second : Char) (rest : List Char)
    (neNl : second ≠ '\n') :
    PegModelTest.wordTail ranges (c :: second :: rest) =
      if ranges.any (fun (lo, hi) => lo ≤ c.toNat && c.toNat ≤ hi) then c :: second :: rest
      else PegModelTest.wordTail ranges (second :: rest) := by
  conv => lhs; unfold PegModelTest.wordTail
  split
  · contradiction
  · next h =>
    have h2 : second = '\n' := by cases h; rfl
    exact absurd h2 neNl
  · next heq => cases heq; rfl

private theorem wordTail_allowed (chars : List Char)
    (valid : ∀ c ∈ chars, WordRoundTrip.allowed c = true) :
    PegModelTest.wordTail WordRoundTrip.ordinaryWordRanges chars = [] := by
  induction chars with
  | nil => rfl
  | cons first rest ih =>
    have firstHit := valid first (by simp)
    have rangeMiss : WordRoundTrip.ordinaryWordRanges.any
        (fun (lo, hi) => lo ≤ first.toNat && first.toNat ≤ hi) = false := by
      rw [WordRoundTrip.ordinary_ranges_allowed, firstHit]; rfl
    have later := ih (by intro c member; exact valid c (List.mem_cons_of_mem _ member))
    cases rest with
    | nil =>
      simp [PegModelTest.wordTail, -List.any_eq_true, rangeMiss]
    | cons second rest' =>
      have secondHit := valid second (by simp)
      have neNl : second ≠ '\n' := by
        intro h; subst h; contradiction
      rw [wordTail_cons_ne_nl _ first second rest' neNl, rangeMiss]
      exact later

theorem I1_word_at_eof (word : WordRoundTrip.Word) (extra : Nat)
    (safe : WordRoundTrip.startsComment word.chars = false) :
    PegModel.recognizeEnv Generated.pegGrammar [] (word.chars.length+8+extra)
      (.ref "Word" []) word.chars = .ok (some []) := by
  have miss := (WordRoundTrip.safe_comment_prefixes word.chars safe).2
  cases chars : word.chars with
  | nil => exact False.elim (word.nonempty chars)
  | cons first rest =>
    have miss' : "%%=".toList.isPrefixOf (first::rest) = false := by simpa [chars] using miss
    have model := PegModelTest.generated_word_ordinary_total (first::rest) extra miss'
    have allowed : WordRoundTrip.allowed first = true := word.valid first (by simp [chars])
    have rangeMiss : WordRoundTrip.ordinaryWordRanges.any
        (fun (lo,hi) => lo ≤ first.toNat && first.toNat ≤ hi) = false := by
      rw [WordRoundTrip.ordinary_ranges_allowed,allowed]
      rfl
    have dropped : PegModelTest.wordTail WordRoundTrip.ordinaryWordRanges rest = [] :=
      wordTail_allowed rest (by intro c member; exact word.valid c (by simp [chars,member]))
    rw [← generated_ordinary_ranges] at model
    cases rest with
    | nil =>
      simpa [-List.any_eq_true, rangeMiss, PegModelTest.wordTail] using model
    | cons second rest' =>
      have secondHit := word.valid second (by simp [chars])
      have neNl : second ≠ '\n' := by
        intro h; subst h; contradiction
      split at model
      · contradiction
      · next h _ =>
        have h2 : second = '\n' := by cases h; rfl
        exact absurd h2 neNl
      · next h _ =>
        cases h
        simpa [-List.any_eq_true, rangeMiss, dropped] using model
#print axioms I1_word_at_eof
end WordEof
