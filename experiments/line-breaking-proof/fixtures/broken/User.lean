/- A fixture of test.sh (root ADR 0670): a module that imports one that does not build. -/
import Broken

theorem User.C1_uses : 1 = 2 := Broken.C1_wrong
