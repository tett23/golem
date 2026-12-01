import SidenoteArea
open SidenoteArea PageArea
set_option autoImplicit false

/-! Sidenote columns on both sides and pages, and separators with and without spaces. -/
example : placeOn .outside false 0 0 1 ⟨20, 40, 100, 150⟩ = ⟨120, 40, 0, 150⟩ := by decide
example : placeOn .outside false 0 0 1 ⟨-5, 0, 10, 10⟩ = ⟨5, 0, 0, 10⟩ := by decide
example : placeOn .outside false 30 5 1 ⟨20, 40, 100, 150⟩ = ⟨125, 40, 30, 150⟩ := by decide
example : placeOn .outside false 30 5 1 ⟨-5, 0, 10, 10⟩ = ⟨10, 0, 30, 10⟩ := by decide
example : placeOn .outside false 0 0 2 ⟨20, 40, 100, 150⟩ = ⟨20, 40, 0, 150⟩ := by decide
example : placeOn .outside false 0 0 2 ⟨-5, 0, 10, 10⟩ = ⟨-5, 0, 0, 10⟩ := by decide
example : placeOn .outside false 30 5 2 ⟨20, 40, 100, 150⟩ = ⟨-15, 40, 30, 150⟩ := by decide
example : placeOn .outside false 30 5 2 ⟨-5, 0, 10, 10⟩ = ⟨-40, 0, 30, 10⟩ := by decide
example : placeOn .outside true 0 0 1 ⟨20, 40, 100, 150⟩ = ⟨20, 40, 0, 150⟩ := by decide
example : placeOn .outside true 0 0 1 ⟨-5, 0, 10, 10⟩ = ⟨-5, 0, 0, 10⟩ := by decide
example : placeOn .outside true 30 5 1 ⟨20, 40, 100, 150⟩ = ⟨-15, 40, 30, 150⟩ := by decide
example : placeOn .outside true 30 5 1 ⟨-5, 0, 10, 10⟩ = ⟨-40, 0, 30, 10⟩ := by decide
example : placeOn .outside true 0 0 2 ⟨20, 40, 100, 150⟩ = ⟨120, 40, 0, 150⟩ := by decide
example : placeOn .outside true 0 0 2 ⟨-5, 0, 10, 10⟩ = ⟨5, 0, 0, 10⟩ := by decide
example : placeOn .outside true 30 5 2 ⟨20, 40, 100, 150⟩ = ⟨125, 40, 30, 150⟩ := by decide
example : placeOn .outside true 30 5 2 ⟨-5, 0, 10, 10⟩ = ⟨10, 0, 30, 10⟩ := by decide
example : placeOn .left false 0 0 1 ⟨20, 40, 100, 150⟩ = ⟨20, 40, 0, 150⟩ := by decide
example : placeOn .left false 0 0 1 ⟨-5, 0, 10, 10⟩ = ⟨-5, 0, 0, 10⟩ := by decide
example : placeOn .left false 30 5 1 ⟨20, 40, 100, 150⟩ = ⟨-15, 40, 30, 150⟩ := by decide
example : placeOn .left false 30 5 1 ⟨-5, 0, 10, 10⟩ = ⟨-40, 0, 30, 10⟩ := by decide
example : placeOn .left false 0 0 2 ⟨20, 40, 100, 150⟩ = ⟨20, 40, 0, 150⟩ := by decide
example : placeOn .left false 0 0 2 ⟨-5, 0, 10, 10⟩ = ⟨-5, 0, 0, 10⟩ := by decide
example : placeOn .left false 30 5 2 ⟨20, 40, 100, 150⟩ = ⟨-15, 40, 30, 150⟩ := by decide
example : placeOn .left false 30 5 2 ⟨-5, 0, 10, 10⟩ = ⟨-40, 0, 30, 10⟩ := by decide
example : placeOn .left true 0 0 1 ⟨20, 40, 100, 150⟩ = ⟨20, 40, 0, 150⟩ := by decide
example : placeOn .left true 0 0 1 ⟨-5, 0, 10, 10⟩ = ⟨-5, 0, 0, 10⟩ := by decide
example : placeOn .left true 30 5 1 ⟨20, 40, 100, 150⟩ = ⟨-15, 40, 30, 150⟩ := by decide
example : placeOn .left true 30 5 1 ⟨-5, 0, 10, 10⟩ = ⟨-40, 0, 30, 10⟩ := by decide
example : placeOn .left true 0 0 2 ⟨20, 40, 100, 150⟩ = ⟨20, 40, 0, 150⟩ := by decide
example : placeOn .left true 0 0 2 ⟨-5, 0, 10, 10⟩ = ⟨-5, 0, 0, 10⟩ := by decide
example : placeOn .left true 30 5 2 ⟨20, 40, 100, 150⟩ = ⟨-15, 40, 30, 150⟩ := by decide
example : placeOn .left true 30 5 2 ⟨-5, 0, 10, 10⟩ = ⟨-40, 0, 30, 10⟩ := by decide
example : placeOn .right false 0 0 1 ⟨20, 40, 100, 150⟩ = ⟨120, 40, 0, 150⟩ := by decide
example : placeOn .right false 0 0 1 ⟨-5, 0, 10, 10⟩ = ⟨5, 0, 0, 10⟩ := by decide
example : placeOn .right false 30 5 1 ⟨20, 40, 100, 150⟩ = ⟨125, 40, 30, 150⟩ := by decide
example : placeOn .right false 30 5 1 ⟨-5, 0, 10, 10⟩ = ⟨10, 0, 30, 10⟩ := by decide
example : placeOn .right false 0 0 2 ⟨20, 40, 100, 150⟩ = ⟨120, 40, 0, 150⟩ := by decide
example : placeOn .right false 0 0 2 ⟨-5, 0, 10, 10⟩ = ⟨5, 0, 0, 10⟩ := by decide
example : placeOn .right false 30 5 2 ⟨20, 40, 100, 150⟩ = ⟨125, 40, 30, 150⟩ := by decide
example : placeOn .right false 30 5 2 ⟨-5, 0, 10, 10⟩ = ⟨10, 0, 30, 10⟩ := by decide
example : placeOn .right true 0 0 1 ⟨20, 40, 100, 150⟩ = ⟨120, 40, 0, 150⟩ := by decide
example : placeOn .right true 0 0 1 ⟨-5, 0, 10, 10⟩ = ⟨5, 0, 0, 10⟩ := by decide
example : placeOn .right true 30 5 1 ⟨20, 40, 100, 150⟩ = ⟨125, 40, 30, 150⟩ := by decide
example : placeOn .right true 30 5 1 ⟨-5, 0, 10, 10⟩ = ⟨10, 0, 30, 10⟩ := by decide
example : placeOn .right true 0 0 2 ⟨20, 40, 100, 150⟩ = ⟨120, 40, 0, 150⟩ := by decide
example : placeOn .right true 0 0 2 ⟨-5, 0, 10, 10⟩ = ⟨5, 0, 0, 10⟩ := by decide
example : placeOn .right true 30 5 2 ⟨20, 40, 100, 150⟩ = ⟨125, 40, 30, 150⟩ := by decide
example : placeOn .right true 30 5 2 ⟨-5, 0, 10, 10⟩ = ⟨10, 0, 30, 10⟩ := by decide
example : sidenoteAccepted false 1 200 300 ⟨10, 10, 30, 100⟩ ⟨10, 10, 30, 100⟩ = true := by decide
example : sidenoteAccepted false 1 200 300 ⟨-1, 10, 30, 100⟩ ⟨10, 10, 30, 100⟩ = false := by decide
example : sidenoteAccepted false 1 200 300 ⟨180, 10, 30, 100⟩ ⟨10, 10, 30, 100⟩ = false := by decide
example : sidenoteAccepted false 2 200 300 ⟨10, 10, 30, 100⟩ ⟨10, 10, 30, 100⟩ = false := by decide
example : sidenoteAccepted false 2 200 300 ⟨-1, 10, 30, 100⟩ ⟨10, 10, 30, 100⟩ = false := by decide
example : sidenoteAccepted false 2 200 300 ⟨180, 10, 30, 100⟩ ⟨10, 10, 30, 100⟩ = false := by decide
example : sidenoteAccepted true 1 200 300 ⟨10, 10, 30, 100⟩ ⟨10, 10, 30, 100⟩ = false := by decide
example : sidenoteAccepted true 1 200 300 ⟨-1, 10, 30, 100⟩ ⟨10, 10, 30, 100⟩ = false := by decide
example : sidenoteAccepted true 1 200 300 ⟨180, 10, 30, 100⟩ ⟨10, 10, 30, 100⟩ = false := by decide
example : sidenoteAccepted true 2 200 300 ⟨10, 10, 30, 100⟩ ⟨10, 10, 30, 100⟩ = false := by decide
example : sidenoteAccepted true 2 200 300 ⟨-1, 10, 30, 100⟩ ⟨10, 10, 30, 100⟩ = false := by decide
example : sidenoteAccepted true 2 200 300 ⟨180, 10, 30, 100⟩ ⟨10, 10, 30, 100⟩ = false := by decide
example : separatorLines 10 16 0 none none = 1 := by decide
example : separatorLines 10 16 0 none (some 0) = 1 := by decide
example : separatorLines 10 16 0 none (some 5) = 1 := by decide
example : separatorLines 10 16 0 none (some 7) = 1 := by decide
example : separatorLines 10 16 0 none (some 589824) = 36864 := by decide
example : separatorLines 10 16 0 (some 0) none = 1 := by decide
example : separatorLines 10 16 0 (some 0) (some 0) = 1 := by decide
example : separatorLines 10 16 0 (some 0) (some 5) = 1 := by decide
example : separatorLines 10 16 0 (some 0) (some 7) = 1 := by decide
example : separatorLines 10 16 0 (some 0) (some 589824) = 36864 := by decide
example : separatorLines 10 16 0 (some 3) none = 1 := by decide
example : separatorLines 10 16 0 (some 3) (some 0) = 1 := by decide
example : separatorLines 10 16 0 (some 3) (some 5) = 1 := by decide
example : separatorLines 10 16 0 (some 3) (some 7) = 1 := by decide
example : separatorLines 10 16 0 (some 3) (some 589824) = 36864 := by decide
example : separatorLines 10 16 0 (some 6) none = 1 := by decide
example : separatorLines 10 16 0 (some 6) (some 0) = 1 := by decide
example : separatorLines 10 16 0 (some 6) (some 5) = 1 := by decide
example : separatorLines 10 16 0 (some 6) (some 7) = 1 := by decide
example : separatorLines 10 16 0 (some 6) (some 589824) = 36864 := by decide
example : separatorLines 10 16 0 (some 917504) none = 57344 := by decide
example : separatorLines 10 16 0 (some 917504) (some 0) = 57344 := by decide
example : separatorLines 10 16 0 (some 917504) (some 5) = 57344 := by decide
example : separatorLines 10 16 0 (some 917504) (some 7) = 57345 := by decide
example : separatorLines 10 16 0 (some 917504) (some 589824) = 94208 := by decide
example : separatorLines 10 16 1 none none = 1 := by decide
example : separatorLines 10 16 1 none (some 0) = 1 := by decide
example : separatorLines 10 16 1 none (some 5) = 1 := by decide
example : separatorLines 10 16 1 none (some 7) = 1 := by decide
example : separatorLines 10 16 1 none (some 589824) = 36864 := by decide
example : separatorLines 10 16 1 (some 0) none = 1 := by decide
example : separatorLines 10 16 1 (some 0) (some 0) = 1 := by decide
example : separatorLines 10 16 1 (some 0) (some 5) = 1 := by decide
example : separatorLines 10 16 1 (some 0) (some 7) = 1 := by decide
example : separatorLines 10 16 1 (some 0) (some 589824) = 36864 := by decide
example : separatorLines 10 16 1 (some 3) none = 1 := by decide
example : separatorLines 10 16 1 (some 3) (some 0) = 1 := by decide
example : separatorLines 10 16 1 (some 3) (some 5) = 1 := by decide
example : separatorLines 10 16 1 (some 3) (some 7) = 1 := by decide
example : separatorLines 10 16 1 (some 3) (some 589824) = 36864 := by decide
example : separatorLines 10 16 1 (some 6) none = 1 := by decide
example : separatorLines 10 16 1 (some 6) (some 0) = 1 := by decide
example : separatorLines 10 16 1 (some 6) (some 5) = 1 := by decide
example : separatorLines 10 16 1 (some 6) (some 7) = 1 := by decide
example : separatorLines 10 16 1 (some 6) (some 589824) = 36865 := by decide
example : separatorLines 10 16 1 (some 917504) none = 57344 := by decide
example : separatorLines 10 16 1 (some 917504) (some 0) = 57344 := by decide
example : separatorLines 10 16 1 (some 917504) (some 5) = 57344 := by decide
example : separatorLines 10 16 1 (some 917504) (some 7) = 57345 := by decide
example : separatorLines 10 16 1 (some 917504) (some 589824) = 94208 := by decide
example : separatorLines 10 16 19661 none none = 1 := by decide
example : separatorLines 10 16 19661 none (some 0) = 1229 := by decide
example : separatorLines 10 16 19661 none (some 5) = 1229 := by decide
example : separatorLines 10 16 19661 none (some 7) = 1229 := by decide
example : separatorLines 10 16 19661 none (some 589824) = 38093 := by decide
example : separatorLines 10 16 19661 (some 0) none = 1229 := by decide
example : separatorLines 10 16 19661 (some 0) (some 0) = 1229 := by decide
example : separatorLines 10 16 19661 (some 0) (some 5) = 1229 := by decide
example : separatorLines 10 16 19661 (some 0) (some 7) = 1229 := by decide
example : separatorLines 10 16 19661 (some 0) (some 589824) = 38093 := by decide
example : separatorLines 10 16 19661 (some 3) none = 1229 := by decide
example : separatorLines 10 16 19661 (some 3) (some 0) = 1229 := by decide
example : separatorLines 10 16 19661 (some 3) (some 5) = 1229 := by decide
example : separatorLines 10 16 19661 (some 3) (some 7) = 1230 := by decide
example : separatorLines 10 16 19661 (some 3) (some 589824) = 38093 := by decide
example : separatorLines 10 16 19661 (some 6) none = 1229 := by decide
example : separatorLines 10 16 19661 (some 6) (some 0) = 1229 := by decide
example : separatorLines 10 16 19661 (some 6) (some 5) = 1230 := by decide
example : separatorLines 10 16 19661 (some 6) (some 7) = 1230 := by decide
example : separatorLines 10 16 19661 (some 6) (some 589824) = 38093 := by decide
example : separatorLines 10 16 19661 (some 917504) none = 58573 := by decide
example : separatorLines 10 16 19661 (some 917504) (some 0) = 58573 := by decide
example : separatorLines 10 16 19661 (some 917504) (some 5) = 58573 := by decide
example : separatorLines 10 16 19661 (some 917504) (some 7) = 58573 := by decide
example : separatorLines 10 16 19661 (some 917504) (some 589824) = 95437 := by decide
example : separatorLines 10 16 65536 none none = 1 := by decide
example : separatorLines 10 16 65536 none (some 0) = 4096 := by decide
example : separatorLines 10 16 65536 none (some 5) = 4096 := by decide
example : separatorLines 10 16 65536 none (some 7) = 4097 := by decide
example : separatorLines 10 16 65536 none (some 589824) = 40960 := by decide
example : separatorLines 10 16 65536 (some 0) none = 4096 := by decide
example : separatorLines 10 16 65536 (some 0) (some 0) = 4096 := by decide
example : separatorLines 10 16 65536 (some 0) (some 5) = 4096 := by decide
example : separatorLines 10 16 65536 (some 0) (some 7) = 4097 := by decide
example : separatorLines 10 16 65536 (some 0) (some 589824) = 40960 := by decide
example : separatorLines 10 16 65536 (some 3) none = 4096 := by decide
example : separatorLines 10 16 65536 (some 3) (some 0) = 4096 := by decide
example : separatorLines 10 16 65536 (some 3) (some 5) = 4097 := by decide
example : separatorLines 10 16 65536 (some 3) (some 7) = 4097 := by decide
example : separatorLines 10 16 65536 (some 3) (some 589824) = 40960 := by decide
example : separatorLines 10 16 65536 (some 6) none = 4096 := by decide
example : separatorLines 10 16 65536 (some 6) (some 0) = 4096 := by decide
example : separatorLines 10 16 65536 (some 6) (some 5) = 4097 := by decide
example : separatorLines 10 16 65536 (some 6) (some 7) = 4097 := by decide
example : separatorLines 10 16 65536 (some 6) (some 589824) = 40960 := by decide
example : separatorLines 10 16 65536 (some 917504) none = 61440 := by decide
example : separatorLines 10 16 65536 (some 917504) (some 0) = 61440 := by decide
example : separatorLines 10 16 65536 (some 917504) (some 5) = 61440 := by decide
example : separatorLines 10 16 65536 (some 917504) (some 7) = 61441 := by decide
example : separatorLines 10 16 65536 (some 917504) (some 589824) = 98304 := by decide
example : separatorLines 10 10 0 none none = 1 := by decide
example : separatorLines 10 10 0 none (some 0) = 1 := by decide
example : separatorLines 10 10 0 none (some 5) = 1 := by decide
example : separatorLines 10 10 0 none (some 7) = 1 := by decide
example : separatorLines 10 10 0 none (some 589824) = 58983 := by decide
example : separatorLines 10 10 0 (some 0) none = 1 := by decide
example : separatorLines 10 10 0 (some 0) (some 0) = 1 := by decide
example : separatorLines 10 10 0 (some 0) (some 5) = 1 := by decide
example : separatorLines 10 10 0 (some 0) (some 7) = 1 := by decide
example : separatorLines 10 10 0 (some 0) (some 589824) = 58983 := by decide
example : separatorLines 10 10 0 (some 3) none = 1 := by decide
example : separatorLines 10 10 0 (some 3) (some 0) = 1 := by decide
example : separatorLines 10 10 0 (some 3) (some 5) = 1 := by decide
example : separatorLines 10 10 0 (some 3) (some 7) = 1 := by decide
example : separatorLines 10 10 0 (some 3) (some 589824) = 58983 := by decide
example : separatorLines 10 10 0 (some 6) none = 1 := by decide
example : separatorLines 10 10 0 (some 6) (some 0) = 1 := by decide
example : separatorLines 10 10 0 (some 6) (some 5) = 2 := by decide
example : separatorLines 10 10 0 (some 6) (some 7) = 2 := by decide
example : separatorLines 10 10 0 (some 6) (some 589824) = 58983 := by decide
example : separatorLines 10 10 0 (some 917504) none = 91751 := by decide
example : separatorLines 10 10 0 (some 917504) (some 0) = 91751 := by decide
example : separatorLines 10 10 0 (some 917504) (some 5) = 91751 := by decide
example : separatorLines 10 10 0 (some 917504) (some 7) = 91752 := by decide
example : separatorLines 10 10 0 (some 917504) (some 589824) = 150733 := by decide
example : separatorLines 10 10 1 none none = 1 := by decide
example : separatorLines 10 10 1 none (some 0) = 1 := by decide
example : separatorLines 10 10 1 none (some 5) = 1 := by decide
example : separatorLines 10 10 1 none (some 7) = 1 := by decide
example : separatorLines 10 10 1 none (some 589824) = 58983 := by decide
example : separatorLines 10 10 1 (some 0) none = 1 := by decide
example : separatorLines 10 10 1 (some 0) (some 0) = 1 := by decide
example : separatorLines 10 10 1 (some 0) (some 5) = 1 := by decide
example : separatorLines 10 10 1 (some 0) (some 7) = 1 := by decide
example : separatorLines 10 10 1 (some 0) (some 589824) = 58983 := by decide
example : separatorLines 10 10 1 (some 3) none = 1 := by decide
example : separatorLines 10 10 1 (some 3) (some 0) = 1 := by decide
example : separatorLines 10 10 1 (some 3) (some 5) = 1 := by decide
example : separatorLines 10 10 1 (some 3) (some 7) = 2 := by decide
example : separatorLines 10 10 1 (some 3) (some 589824) = 58983 := by decide
example : separatorLines 10 10 1 (some 6) none = 1 := by decide
example : separatorLines 10 10 1 (some 6) (some 0) = 1 := by decide
example : separatorLines 10 10 1 (some 6) (some 5) = 2 := by decide
example : separatorLines 10 10 1 (some 6) (some 7) = 2 := by decide
example : separatorLines 10 10 1 (some 6) (some 589824) = 58984 := by decide
example : separatorLines 10 10 1 (some 917504) none = 91751 := by decide
example : separatorLines 10 10 1 (some 917504) (some 0) = 91751 := by decide
example : separatorLines 10 10 1 (some 917504) (some 5) = 91751 := by decide
example : separatorLines 10 10 1 (some 917504) (some 7) = 91752 := by decide
example : separatorLines 10 10 1 (some 917504) (some 589824) = 150733 := by decide
example : separatorLines 10 10 19661 none none = 1 := by decide
example : separatorLines 10 10 19661 none (some 0) = 1967 := by decide
example : separatorLines 10 10 19661 none (some 5) = 1967 := by decide
example : separatorLines 10 10 19661 none (some 7) = 1967 := by decide
example : separatorLines 10 10 19661 none (some 589824) = 60949 := by decide
example : separatorLines 10 10 19661 (some 0) none = 1967 := by decide
example : separatorLines 10 10 19661 (some 0) (some 0) = 1967 := by decide
example : separatorLines 10 10 19661 (some 0) (some 5) = 1967 := by decide
example : separatorLines 10 10 19661 (some 0) (some 7) = 1967 := by decide
example : separatorLines 10 10 19661 (some 0) (some 589824) = 60949 := by decide
example : separatorLines 10 10 19661 (some 3) none = 1967 := by decide
example : separatorLines 10 10 19661 (some 3) (some 0) = 1967 := by decide
example : separatorLines 10 10 19661 (some 3) (some 5) = 1967 := by decide
example : separatorLines 10 10 19661 (some 3) (some 7) = 1968 := by decide
example : separatorLines 10 10 19661 (some 3) (some 589824) = 60949 := by decide
example : separatorLines 10 10 19661 (some 6) none = 1967 := by decide
example : separatorLines 10 10 19661 (some 6) (some 0) = 1967 := by decide
example : separatorLines 10 10 19661 (some 6) (some 5) = 1968 := by decide
example : separatorLines 10 10 19661 (some 6) (some 7) = 1968 := by decide
example : separatorLines 10 10 19661 (some 6) (some 589824) = 60950 := by decide
example : separatorLines 10 10 19661 (some 917504) none = 93717 := by decide
example : separatorLines 10 10 19661 (some 917504) (some 0) = 93717 := by decide
example : separatorLines 10 10 19661 (some 917504) (some 5) = 93717 := by decide
example : separatorLines 10 10 19661 (some 917504) (some 7) = 93718 := by decide
example : separatorLines 10 10 19661 (some 917504) (some 589824) = 152699 := by decide
example : separatorLines 10 10 65536 none none = 1 := by decide
example : separatorLines 10 10 65536 none (some 0) = 6554 := by decide
example : separatorLines 10 10 65536 none (some 5) = 6555 := by decide
example : separatorLines 10 10 65536 none (some 7) = 6555 := by decide
example : separatorLines 10 10 65536 none (some 589824) = 65536 := by decide
example : separatorLines 10 10 65536 (some 0) none = 6554 := by decide
example : separatorLines 10 10 65536 (some 0) (some 0) = 6554 := by decide
example : separatorLines 10 10 65536 (some 0) (some 5) = 6555 := by decide
example : separatorLines 10 10 65536 (some 0) (some 7) = 6555 := by decide
example : separatorLines 10 10 65536 (some 0) (some 589824) = 65536 := by decide
example : separatorLines 10 10 65536 (some 3) none = 6554 := by decide
example : separatorLines 10 10 65536 (some 3) (some 0) = 6554 := by decide
example : separatorLines 10 10 65536 (some 3) (some 5) = 6555 := by decide
example : separatorLines 10 10 65536 (some 3) (some 7) = 6555 := by decide
example : separatorLines 10 10 65536 (some 3) (some 589824) = 65537 := by decide
example : separatorLines 10 10 65536 (some 6) none = 6555 := by decide
example : separatorLines 10 10 65536 (some 6) (some 0) = 6555 := by decide
example : separatorLines 10 10 65536 (some 6) (some 5) = 6555 := by decide
example : separatorLines 10 10 65536 (some 6) (some 7) = 6555 := by decide
example : separatorLines 10 10 65536 (some 6) (some 589824) = 65537 := by decide
example : separatorLines 10 10 65536 (some 917504) none = 98304 := by decide
example : separatorLines 10 10 65536 (some 917504) (some 0) = 98304 := by decide
example : separatorLines 10 10 65536 (some 917504) (some 5) = 98305 := by decide
example : separatorLines 10 10 65536 (some 917504) (some 7) = 98305 := by decide
example : separatorLines 10 10 65536 (some 917504) (some 589824) = 157287 := by decide
example : separatorLines 589824 1048576 0 none none = 1 := by decide
example : separatorLines 589824 1048576 0 none (some 0) = 1 := by decide
example : separatorLines 589824 1048576 0 none (some 5) = 1 := by decide
example : separatorLines 589824 1048576 0 none (some 7) = 1 := by decide
example : separatorLines 589824 1048576 0 none (some 589824) = 1 := by decide
example : separatorLines 589824 1048576 0 (some 0) none = 1 := by decide
example : separatorLines 589824 1048576 0 (some 0) (some 0) = 1 := by decide
example : separatorLines 589824 1048576 0 (some 0) (some 5) = 1 := by decide
example : separatorLines 589824 1048576 0 (some 0) (some 7) = 1 := by decide
example : separatorLines 589824 1048576 0 (some 0) (some 589824) = 1 := by decide
example : separatorLines 589824 1048576 0 (some 3) none = 1 := by decide
example : separatorLines 589824 1048576 0 (some 3) (some 0) = 1 := by decide
example : separatorLines 589824 1048576 0 (some 3) (some 5) = 1 := by decide
example : separatorLines 589824 1048576 0 (some 3) (some 7) = 1 := by decide
example : separatorLines 589824 1048576 0 (some 3) (some 589824) = 1 := by decide
example : separatorLines 589824 1048576 0 (some 6) none = 1 := by decide
example : separatorLines 589824 1048576 0 (some 6) (some 0) = 1 := by decide
example : separatorLines 589824 1048576 0 (some 6) (some 5) = 1 := by decide
example : separatorLines 589824 1048576 0 (some 6) (some 7) = 1 := by decide
example : separatorLines 589824 1048576 0 (some 6) (some 589824) = 1 := by decide
example : separatorLines 589824 1048576 0 (some 917504) none = 1 := by decide
example : separatorLines 589824 1048576 0 (some 917504) (some 0) = 1 := by decide
example : separatorLines 589824 1048576 0 (some 917504) (some 5) = 1 := by decide
example : separatorLines 589824 1048576 0 (some 917504) (some 7) = 1 := by decide
example : separatorLines 589824 1048576 0 (some 917504) (some 589824) = 1 := by decide
example : separatorLines 589824 1048576 1 none none = 1 := by decide
example : separatorLines 589824 1048576 1 none (some 0) = 1 := by decide
example : separatorLines 589824 1048576 1 none (some 5) = 1 := by decide
example : separatorLines 589824 1048576 1 none (some 7) = 1 := by decide
example : separatorLines 589824 1048576 1 none (some 589824) = 1 := by decide
example : separatorLines 589824 1048576 1 (some 0) none = 1 := by decide
example : separatorLines 589824 1048576 1 (some 0) (some 0) = 1 := by decide
example : separatorLines 589824 1048576 1 (some 0) (some 5) = 1 := by decide
example : separatorLines 589824 1048576 1 (some 0) (some 7) = 1 := by decide
example : separatorLines 589824 1048576 1 (some 0) (some 589824) = 1 := by decide
example : separatorLines 589824 1048576 1 (some 3) none = 1 := by decide
example : separatorLines 589824 1048576 1 (some 3) (some 0) = 1 := by decide
example : separatorLines 589824 1048576 1 (some 3) (some 5) = 1 := by decide
example : separatorLines 589824 1048576 1 (some 3) (some 7) = 1 := by decide
example : separatorLines 589824 1048576 1 (some 3) (some 589824) = 1 := by decide
example : separatorLines 589824 1048576 1 (some 6) none = 1 := by decide
example : separatorLines 589824 1048576 1 (some 6) (some 0) = 1 := by decide
example : separatorLines 589824 1048576 1 (some 6) (some 5) = 1 := by decide
example : separatorLines 589824 1048576 1 (some 6) (some 7) = 1 := by decide
example : separatorLines 589824 1048576 1 (some 6) (some 589824) = 1 := by decide
example : separatorLines 589824 1048576 1 (some 917504) none = 1 := by decide
example : separatorLines 589824 1048576 1 (some 917504) (some 0) = 1 := by decide
example : separatorLines 589824 1048576 1 (some 917504) (some 5) = 1 := by decide
example : separatorLines 589824 1048576 1 (some 917504) (some 7) = 1 := by decide
example : separatorLines 589824 1048576 1 (some 917504) (some 589824) = 2 := by decide
example : separatorLines 589824 1048576 19661 none none = 1 := by decide
example : separatorLines 589824 1048576 19661 none (some 0) = 1 := by decide
example : separatorLines 589824 1048576 19661 none (some 5) = 1 := by decide
example : separatorLines 589824 1048576 19661 none (some 7) = 1 := by decide
example : separatorLines 589824 1048576 19661 none (some 589824) = 1 := by decide
example : separatorLines 589824 1048576 19661 (some 0) none = 1 := by decide
example : separatorLines 589824 1048576 19661 (some 0) (some 0) = 1 := by decide
example : separatorLines 589824 1048576 19661 (some 0) (some 5) = 1 := by decide
example : separatorLines 589824 1048576 19661 (some 0) (some 7) = 1 := by decide
example : separatorLines 589824 1048576 19661 (some 0) (some 589824) = 1 := by decide
example : separatorLines 589824 1048576 19661 (some 3) none = 1 := by decide
example : separatorLines 589824 1048576 19661 (some 3) (some 0) = 1 := by decide
example : separatorLines 589824 1048576 19661 (some 3) (some 5) = 1 := by decide
example : separatorLines 589824 1048576 19661 (some 3) (some 7) = 1 := by decide
example : separatorLines 589824 1048576 19661 (some 3) (some 589824) = 1 := by decide
example : separatorLines 589824 1048576 19661 (some 6) none = 1 := by decide
example : separatorLines 589824 1048576 19661 (some 6) (some 0) = 1 := by decide
example : separatorLines 589824 1048576 19661 (some 6) (some 5) = 1 := by decide
example : separatorLines 589824 1048576 19661 (some 6) (some 7) = 1 := by decide
example : separatorLines 589824 1048576 19661 (some 6) (some 589824) = 1 := by decide
example : separatorLines 589824 1048576 19661 (some 917504) none = 1 := by decide
example : separatorLines 589824 1048576 19661 (some 917504) (some 0) = 1 := by decide
example : separatorLines 589824 1048576 19661 (some 917504) (some 5) = 1 := by decide
example : separatorLines 589824 1048576 19661 (some 917504) (some 7) = 1 := by decide
example : separatorLines 589824 1048576 19661 (some 917504) (some 589824) = 2 := by decide
example : separatorLines 589824 1048576 65536 none none = 1 := by decide
example : separatorLines 589824 1048576 65536 none (some 0) = 1 := by decide
example : separatorLines 589824 1048576 65536 none (some 5) = 1 := by decide
example : separatorLines 589824 1048576 65536 none (some 7) = 1 := by decide
example : separatorLines 589824 1048576 65536 none (some 589824) = 1 := by decide
example : separatorLines 589824 1048576 65536 (some 0) none = 1 := by decide
example : separatorLines 589824 1048576 65536 (some 0) (some 0) = 1 := by decide
example : separatorLines 589824 1048576 65536 (some 0) (some 5) = 1 := by decide
example : separatorLines 589824 1048576 65536 (some 0) (some 7) = 1 := by decide
example : separatorLines 589824 1048576 65536 (some 0) (some 589824) = 1 := by decide
example : separatorLines 589824 1048576 65536 (some 3) none = 1 := by decide
example : separatorLines 589824 1048576 65536 (some 3) (some 0) = 1 := by decide
example : separatorLines 589824 1048576 65536 (some 3) (some 5) = 1 := by decide
example : separatorLines 589824 1048576 65536 (some 3) (some 7) = 1 := by decide
example : separatorLines 589824 1048576 65536 (some 3) (some 589824) = 1 := by decide
example : separatorLines 589824 1048576 65536 (some 6) none = 1 := by decide
example : separatorLines 589824 1048576 65536 (some 6) (some 0) = 1 := by decide
example : separatorLines 589824 1048576 65536 (some 6) (some 5) = 1 := by decide
example : separatorLines 589824 1048576 65536 (some 6) (some 7) = 1 := by decide
example : separatorLines 589824 1048576 65536 (some 6) (some 589824) = 1 := by decide
example : separatorLines 589824 1048576 65536 (some 917504) none = 1 := by decide
example : separatorLines 589824 1048576 65536 (some 917504) (some 0) = 1 := by decide
example : separatorLines 589824 1048576 65536 (some 917504) (some 5) = 1 := by decide
example : separatorLines 589824 1048576 65536 (some 917504) (some 7) = 1 := by decide
example : separatorLines 589824 1048576 65536 (some 917504) (some 589824) = 2 := by decide

example (fs pitch weight : Nat) (before after : Option Nat) (hp : 0 < pitch) (hs : before.isSome ∨ after.isSome) :
    1 ≤ separatorLines fs pitch weight before after :=
  (root_adr0352_i5_separator_fewest fs pitch weight before after hp hs).1
example (pw ph : Nat) (top : Int) (w h : Nat) (bindingRight : Bool) (d : Int) (sw g : Nat) :
    (placeOn .outside bindingRight sw g 1 (areaOn pw ph top w h bindingRight (.gutter d) 1)).x +
        (placeOn .outside bindingRight sw g 2 (areaOn pw ph top w h bindingRight (.gutter d) 2)).x + sw = pw :=
  (root_adr0352_i5_sidenote_mirror pw ph top w h bindingRight d sw g).1
