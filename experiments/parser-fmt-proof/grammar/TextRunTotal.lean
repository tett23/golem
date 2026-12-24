import PrefixBoundaryTotal
variable [PegModel.ParseEnv]

namespace TextRunTotal

open PegModel PegModelTest

structure Run where
  ranges : List (Nat × Nat)
  written : String
  crlf : Bool := true

def forbidden (r : Run) (c : Char) := r.ranges.any (fun (lo, hi) => lo ≤ c.toNat && c.toNat ≤ hi)
def allowed (r : Run) : List Char → Bool
  | [] => false
  | c :: cs => !(forbidden r c || (r.crlf && "\r\n".toList.isPrefixOf (c :: cs)) || "%%".toList.isPrefixOf (c :: cs))

private def items (r : Run) : List Expr :=
  if r.crlf then
    [.notPred (.charClass r.ranges r.written), .notPred (.lit "\r\n" "'\\r\\n'"), .notPred (.lit "%%" "'%%'"), .any]
  else
    [.notPred (.charClass r.ranges r.written), .notPred (.lit "%%" "'%%'"), .any]

private def child (r : Run) := Expr.choice [items r]

private theorem step (r : Run) (input : List Char) (fuel : Nat) :
    recognizeEnv Generated.pegGrammar [] (fuel + 5) (child r) input =
      .ok (if allowed r input then input.tail? else none) := by
  change runChoices (fun xs => runSequence (fun sc item rest => recognizeEnv Generated.pegGrammar sc
    (fuel + 4) item rest) _ [] xs input) [items r] = _
  have cls := not_class Generated.pegGrammar [] (fuel + 2) r.ranges r.written input
  have crlf := not_literal_total Generated.pegGrammar [] (fuel + 2) "\r\n" "'\\r\\n'" input
  have delim := not_literal_total Generated.pegGrammar [] (fuel + 2) "%%" "'%%'" input
  have any : recognizeEnv Generated.pegGrammar [] (fuel + 4) .any input = .ok input.tail? := by cases input <;> rfl
  cases input with
  | nil =>
      cases hcr : r.crlf <;>
        simp [child, items, hcr, allowed, cls, crlf, delim, any,
          runChoices, runSequence, foldChoice, List.foldlM, Bind.bind, Except.bind, pure, Except.pure, Except.map] <;> rfl
  | cons c cs =>
      change _ = .ok (if forbidden r c then none else some (c :: cs)) at cls
      cases hcr : r.crlf <;> cases cl : forbidden r c <;>
        cases cr : "\r\n".toList.isPrefixOf (c :: cs) <;>
        cases de : "%%".toList.isPrefixOf (c :: cs) <;>
        (dsimp only [items]; simp only [hcr, ite_true, ite_false, allowed, cl, cr, de, cls, crlf, delim, any,
          runChoices, runSequence, foldChoice, List.foldlM, Bind.bind, Except.bind, pure, Except.pure, Except.map]; rfl)

def suffix (r : Run) : List Char → List Char
  | [] => []
  | c :: cs => if allowed r (c :: cs) then suffix r cs else c :: cs

def result (r : Run) : List Char → Option (List Char)
  | [] => none
  | c :: cs => if allowed r (c :: cs) then some (suffix r cs) else none

private theorem star (r : Run) (input : List Char) (extra : Nat) :
    recognizeEnv Generated.pegGrammar [] (input.length + 6 + extra) (.star (child r)) input =
      .ok (some (suffix r input)) := by
  induction input with
  | nil =>
      rw [show ([] : List Char).length + 6 + extra = extra + 5 + 1 by simp; omega]
      have hit := step r [] extra
      conv => lhs; unfold recognizeEnv
      simp [hit, suffix, Id.run]
  | cons c cs ih =>
      let inner := cs.length + 6 + extra
      rw [show (c :: cs).length + 6 + extra = inner + 1 by dsimp [inner]; omega]
      have hit := step r (c :: cs) (cs.length + 1 + extra)
      rw [show cs.length + 1 + extra + 5 = inner by dsimp [inner]; omega] at hit
      change recognizeEnv _ [] inner _ cs = _ at ih
      conv => lhs; unfold recognizeEnv
      cases a : allowed r (c :: cs) <;> simp [hit, a, ih, suffix, Id.run]

private theorem plus (r : Run) (input : List Char) (extra : Nat) :
    recognizeEnv Generated.pegGrammar [] (input.length + 6 + extra) (.plus (child r)) input =
      .ok (result r input) := by
  cases input with
  | nil =>
      rw [show ([] : List Char).length + 6 + extra = extra + 5 + 1 by simp; omega]
      have hit := step r [] extra
      conv => lhs; unfold recognizeEnv
      simp [hit, result, Id.run]
  | cons c cs =>
      let inner := cs.length + 6 + extra
      rw [show (c :: cs).length + 6 + extra = inner + 1 by dsimp [inner]; omega]
      have hit := step r (c :: cs) (cs.length + 1 + extra)
      rw [show cs.length + 1 + extra + 5 = inner by dsimp [inner]; omega] at hit
      have tail := star r cs extra
      change recognizeEnv _ [] inner _ cs = _ at tail
      conv => lhs; unfold recognizeEnv
      cases a : allowed r (c :: cs) <;> simp [hit, a, tail, result, Id.run]

inductive TextKind where
  | prose | slot | cell | dollarProse | dollarSlot | dollarCell | dollarWord

def TextKind.ruleName : TextKind → String
  | .prose => "Text" | .slot => "SlotText" | .cell => "CellText"
  | .dollarProse => "DollarText" | .dollarSlot => "DollarSlotText"
  | .dollarCell => "DollarCellText" | .dollarWord => "DollarWord"

def TextKind.run : TextKind → Run
  | .prose => ⟨[(91, 91), (92, 92), (10, 10)], "[\\[\\\\\\n]", true⟩
  | .slot => ⟨[(91, 91), (92, 92), (10, 10), (124, 124), (93, 93)], "[\\[\\\\\\n|\\]]", true⟩
  | .cell => ⟨[(91, 91), (92, 92), (10, 10), (124, 124)], "[\\[\\\\\\n|]", true⟩
  -- the same up to a $ that is a delimiter (root ADR 0785)
  | .dollarProse => ⟨[(91, 91), (92, 92), (10, 10), (36, 36)], "[\\[\\\\\\n$]", true⟩
  | .dollarSlot => ⟨[(91, 91), (92, 92), (10, 10), (124, 124), (93, 93), (36, 36)], "[\\[\\\\\\n|\\]$]", true⟩
  | .dollarCell => ⟨[(91, 91), (92, 92), (10, 10), (124, 124), (36, 36)], "[\\[\\\\\\n|$]", true⟩
  | .dollarWord => ⟨[(32, 32), (9, 9), (10, 10), (91, 91), (92, 92), (36, 36)], "[ \\t\\n\\[\\\\$]", false⟩

theorem generated_text_run (kind : TextKind) (env : Params) (input : List Char) (extra : Nat) :
    recognizeEnv Generated.pegGrammar env (input.length + 8 + extra) (.ref kind.ruleName []) input =
      .ok (result kind.run input) := by
  let inner := input.length + 6 + extra
  rw [show input.length + 8 + extra = inner + 1 + 1 by dsimp [inner]; omega]
  have expand : recognizeEnv Generated.pegGrammar env (inner + 1 + 1) (.ref kind.ruleName []) input =
      recognizeEnv Generated.pegGrammar [] (inner + 1) (.choice [[.plus (child kind.run)]]) input := by
    cases kind <;> (dsimp [TextKind.run, child, items]; rfl)
  rw [expand]
  change runChoices (fun xs => runSequence
    (fun sc item rest => recognizeEnv Generated.pegGrammar sc inner item rest)
    (fun _ _ _ => .ok none) [] xs input) [[.plus (child kind.run)]] = _
  have body := plus kind.run input extra
  change recognizeEnv _ [] inner _ input = _ at body
  cases outcome : result kind.run input <;>
    simp [body, outcome, runChoices, runSequence, foldChoice, List.foldlM, Bind.bind,
      Except.bind, pure, Except.pure, Except.map]

end TextRunTotal
