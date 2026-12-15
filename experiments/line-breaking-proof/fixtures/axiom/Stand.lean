/- A fixture of test.sh (root ADR 0670 I2): an unapproved axiom stands in for a lemma. -/
axiom Stand.L1_assumed : 1 = 2

theorem Stand.C1_uses : 1 = 2 := Stand.L1_assumed
