/- A fixture of test.sh (root ADR 0670 I1): an approved design of one
definition, two lemmas and a conclusion that uses one of them. -/
namespace St

def double (n : Nat) : Nat := n + n

theorem L1_double (n : Nat) : double n = n + n := rfl

theorem L2_unused (n : Nat) : n + 0 = n := rfl

theorem C1_top (n : Nat) (h : 0 < n) : double n = 2 * n := by
  rw [L1_double]
  omega

end St
