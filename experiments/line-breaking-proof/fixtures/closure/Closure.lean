/- A fixture of test.sh (root ADR 0670 I2): a hole two levels down, a hole in
an unused lemma, and the word sorry in a comment and a string. -/
namespace Fx

theorem L1_leaf : 1 = 1 := by sorry

theorem L2_mid : 1 = 1 := L1_leaf

theorem C1_top : 1 = 1 := L2_mid

theorem L3_unused : 2 = 2 := by sorry

-- sorry here is a comment
/- and admit /- nested sorry -/ here -/
def word : String := "sorry \" admit"

theorem C2_done : 3 = 3 := rfl

end Fx
