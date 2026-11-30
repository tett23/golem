import WrappedNumbering
open WrappedNumbering NumberOtherEvents PhysicalPagination
set_option autoImplicit false

/-! One wrapped figure: paragraph lengths, every cut up to past the end, two states. -/
example : WrappedNumbering.apply { extent := 30, paras := [], cut := 0, keep := defaultKeep } ⟨0, []⟩ = ⟨1, [Flow.wrapped 0 30 []]⟩ := rfl
example : WrappedNumbering.apply { extent := 30, paras := [], cut := 1, keep := defaultKeep } ⟨0, []⟩ = ⟨1, [Flow.wrapped 0 30 []]⟩ := rfl
example : WrappedNumbering.apply { extent := 30, paras := [[([], 0)]], cut := 0, keep := defaultKeep } ⟨0, []⟩ = ⟨2, [Flow.wrapped 0 30 [], Flow.continued defaultKeep [⟨1, [], 0⟩]]⟩ := rfl
example : WrappedNumbering.apply { extent := 30, paras := [[([], 0)]], cut := 1, keep := defaultKeep } ⟨0, []⟩ = ⟨2, [Flow.wrapped 0 30 [⟨1, [], 0⟩]]⟩ := rfl
example : WrappedNumbering.apply { extent := 30, paras := [[([], 0)]], cut := 2, keep := defaultKeep } ⟨0, []⟩ = ⟨2, [Flow.wrapped 0 30 [⟨1, [], 0⟩]]⟩ := rfl
example : WrappedNumbering.apply { extent := 30, paras := [[([], 0), ([], 1)]], cut := 0, keep := defaultKeep } ⟨0, []⟩ = ⟨3, [Flow.wrapped 0 30 [], Flow.continued defaultKeep [⟨1, [], 0⟩, ⟨2, [], 1⟩]]⟩ := rfl
example : WrappedNumbering.apply { extent := 30, paras := [[([], 0), ([], 1)]], cut := 1, keep := defaultKeep } ⟨0, []⟩ = ⟨3, [Flow.wrapped 0 30 [⟨1, [], 0⟩], Flow.continued defaultKeep [⟨2, [], 1⟩]]⟩ := rfl
example : WrappedNumbering.apply { extent := 30, paras := [[([], 0), ([], 1)]], cut := 2, keep := defaultKeep } ⟨0, []⟩ = ⟨3, [Flow.wrapped 0 30 [⟨1, [], 0⟩, ⟨2, [], 1⟩]]⟩ := rfl
example : WrappedNumbering.apply { extent := 30, paras := [[([], 0), ([], 1)]], cut := 3, keep := defaultKeep } ⟨0, []⟩ = ⟨3, [Flow.wrapped 0 30 [⟨1, [], 0⟩, ⟨2, [], 1⟩]]⟩ := rfl
example : WrappedNumbering.apply { extent := 30, paras := [[([], 0)], [([], 1), ([], 2)]], cut := 0, keep := defaultKeep } ⟨0, []⟩ = ⟨4, [Flow.wrapped 0 30 [], Flow.continued defaultKeep [⟨1, [], 0⟩, ⟨2, [], 1⟩, ⟨3, [], 2⟩]]⟩ := rfl
example : WrappedNumbering.apply { extent := 30, paras := [[([], 0)], [([], 1), ([], 2)]], cut := 1, keep := defaultKeep } ⟨0, []⟩ = ⟨4, [Flow.wrapped 0 30 [⟨1, [], 0⟩], Flow.continued defaultKeep [⟨2, [], 1⟩, ⟨3, [], 2⟩]]⟩ := rfl
example : WrappedNumbering.apply { extent := 30, paras := [[([], 0)], [([], 1), ([], 2)]], cut := 2, keep := defaultKeep } ⟨0, []⟩ = ⟨4, [Flow.wrapped 0 30 [⟨1, [], 0⟩, ⟨2, [], 1⟩], Flow.continued defaultKeep [⟨3, [], 2⟩]]⟩ := rfl
example : WrappedNumbering.apply { extent := 30, paras := [[([], 0)], [([], 1), ([], 2)]], cut := 3, keep := defaultKeep } ⟨0, []⟩ = ⟨4, [Flow.wrapped 0 30 [⟨1, [], 0⟩, ⟨2, [], 1⟩, ⟨3, [], 2⟩]]⟩ := rfl
example : WrappedNumbering.apply { extent := 30, paras := [[([], 0)], [([], 1), ([], 2)]], cut := 4, keep := defaultKeep } ⟨0, []⟩ = ⟨4, [Flow.wrapped 0 30 [⟨1, [], 0⟩, ⟨2, [], 1⟩, ⟨3, [], 2⟩]]⟩ := rfl
example : WrappedNumbering.apply { extent := 30, paras := [[([], 0), ([], 1)], [], [([], 2)]], cut := 0, keep := defaultKeep } ⟨0, []⟩ = ⟨4, [Flow.wrapped 0 30 [], Flow.continued defaultKeep [⟨1, [], 0⟩, ⟨2, [], 1⟩, ⟨3, [], 2⟩]]⟩ := rfl
example : WrappedNumbering.apply { extent := 30, paras := [[([], 0), ([], 1)], [], [([], 2)]], cut := 1, keep := defaultKeep } ⟨0, []⟩ = ⟨4, [Flow.wrapped 0 30 [⟨1, [], 0⟩], Flow.continued defaultKeep [⟨2, [], 1⟩, ⟨3, [], 2⟩]]⟩ := rfl
example : WrappedNumbering.apply { extent := 30, paras := [[([], 0), ([], 1)], [], [([], 2)]], cut := 2, keep := defaultKeep } ⟨0, []⟩ = ⟨4, [Flow.wrapped 0 30 [⟨1, [], 0⟩, ⟨2, [], 1⟩], Flow.continued defaultKeep [⟨3, [], 2⟩]]⟩ := rfl
example : WrappedNumbering.apply { extent := 30, paras := [[([], 0), ([], 1)], [], [([], 2)]], cut := 3, keep := defaultKeep } ⟨0, []⟩ = ⟨4, [Flow.wrapped 0 30 [⟨1, [], 0⟩, ⟨2, [], 1⟩, ⟨3, [], 2⟩]]⟩ := rfl
example : WrappedNumbering.apply { extent := 30, paras := [[([], 0), ([], 1)], [], [([], 2)]], cut := 4, keep := defaultKeep } ⟨0, []⟩ = ⟨4, [Flow.wrapped 0 30 [⟨1, [], 0⟩, ⟨2, [], 1⟩, ⟨3, [], 2⟩]]⟩ := rfl
example : WrappedNumbering.apply { extent := 30, paras := [], cut := 0, keep := defaultKeep } ⟨4, [Flow.paragraph defaultKeep [⟨3, [], 0⟩]]⟩ = ⟨5, [Flow.paragraph defaultKeep [⟨3, [], 0⟩], Flow.wrapped 4 30 []]⟩ := rfl
example : WrappedNumbering.apply { extent := 30, paras := [], cut := 1, keep := defaultKeep } ⟨4, [Flow.paragraph defaultKeep [⟨3, [], 0⟩]]⟩ = ⟨5, [Flow.paragraph defaultKeep [⟨3, [], 0⟩], Flow.wrapped 4 30 []]⟩ := rfl
example : WrappedNumbering.apply { extent := 30, paras := [[([], 0)]], cut := 0, keep := defaultKeep } ⟨4, [Flow.paragraph defaultKeep [⟨3, [], 0⟩]]⟩ = ⟨6, [Flow.paragraph defaultKeep [⟨3, [], 0⟩], Flow.wrapped 4 30 [], Flow.continued defaultKeep [⟨5, [], 0⟩]]⟩ := rfl
example : WrappedNumbering.apply { extent := 30, paras := [[([], 0)]], cut := 1, keep := defaultKeep } ⟨4, [Flow.paragraph defaultKeep [⟨3, [], 0⟩]]⟩ = ⟨6, [Flow.paragraph defaultKeep [⟨3, [], 0⟩], Flow.wrapped 4 30 [⟨5, [], 0⟩]]⟩ := rfl
example : WrappedNumbering.apply { extent := 30, paras := [[([], 0)]], cut := 2, keep := defaultKeep } ⟨4, [Flow.paragraph defaultKeep [⟨3, [], 0⟩]]⟩ = ⟨6, [Flow.paragraph defaultKeep [⟨3, [], 0⟩], Flow.wrapped 4 30 [⟨5, [], 0⟩]]⟩ := rfl
example : WrappedNumbering.apply { extent := 30, paras := [[([], 0), ([], 1)]], cut := 0, keep := defaultKeep } ⟨4, [Flow.paragraph defaultKeep [⟨3, [], 0⟩]]⟩ = ⟨7, [Flow.paragraph defaultKeep [⟨3, [], 0⟩], Flow.wrapped 4 30 [], Flow.continued defaultKeep [⟨5, [], 0⟩, ⟨6, [], 1⟩]]⟩ := rfl
example : WrappedNumbering.apply { extent := 30, paras := [[([], 0), ([], 1)]], cut := 1, keep := defaultKeep } ⟨4, [Flow.paragraph defaultKeep [⟨3, [], 0⟩]]⟩ = ⟨7, [Flow.paragraph defaultKeep [⟨3, [], 0⟩], Flow.wrapped 4 30 [⟨5, [], 0⟩], Flow.continued defaultKeep [⟨6, [], 1⟩]]⟩ := rfl
example : WrappedNumbering.apply { extent := 30, paras := [[([], 0), ([], 1)]], cut := 2, keep := defaultKeep } ⟨4, [Flow.paragraph defaultKeep [⟨3, [], 0⟩]]⟩ = ⟨7, [Flow.paragraph defaultKeep [⟨3, [], 0⟩], Flow.wrapped 4 30 [⟨5, [], 0⟩, ⟨6, [], 1⟩]]⟩ := rfl
example : WrappedNumbering.apply { extent := 30, paras := [[([], 0), ([], 1)]], cut := 3, keep := defaultKeep } ⟨4, [Flow.paragraph defaultKeep [⟨3, [], 0⟩]]⟩ = ⟨7, [Flow.paragraph defaultKeep [⟨3, [], 0⟩], Flow.wrapped 4 30 [⟨5, [], 0⟩, ⟨6, [], 1⟩]]⟩ := rfl
example : WrappedNumbering.apply { extent := 30, paras := [[([], 0)], [([], 1), ([], 2)]], cut := 0, keep := defaultKeep } ⟨4, [Flow.paragraph defaultKeep [⟨3, [], 0⟩]]⟩ = ⟨8, [Flow.paragraph defaultKeep [⟨3, [], 0⟩], Flow.wrapped 4 30 [], Flow.continued defaultKeep [⟨5, [], 0⟩, ⟨6, [], 1⟩, ⟨7, [], 2⟩]]⟩ := rfl
example : WrappedNumbering.apply { extent := 30, paras := [[([], 0)], [([], 1), ([], 2)]], cut := 1, keep := defaultKeep } ⟨4, [Flow.paragraph defaultKeep [⟨3, [], 0⟩]]⟩ = ⟨8, [Flow.paragraph defaultKeep [⟨3, [], 0⟩], Flow.wrapped 4 30 [⟨5, [], 0⟩], Flow.continued defaultKeep [⟨6, [], 1⟩, ⟨7, [], 2⟩]]⟩ := rfl
example : WrappedNumbering.apply { extent := 30, paras := [[([], 0)], [([], 1), ([], 2)]], cut := 2, keep := defaultKeep } ⟨4, [Flow.paragraph defaultKeep [⟨3, [], 0⟩]]⟩ = ⟨8, [Flow.paragraph defaultKeep [⟨3, [], 0⟩], Flow.wrapped 4 30 [⟨5, [], 0⟩, ⟨6, [], 1⟩], Flow.continued defaultKeep [⟨7, [], 2⟩]]⟩ := rfl
example : WrappedNumbering.apply { extent := 30, paras := [[([], 0)], [([], 1), ([], 2)]], cut := 3, keep := defaultKeep } ⟨4, [Flow.paragraph defaultKeep [⟨3, [], 0⟩]]⟩ = ⟨8, [Flow.paragraph defaultKeep [⟨3, [], 0⟩], Flow.wrapped 4 30 [⟨5, [], 0⟩, ⟨6, [], 1⟩, ⟨7, [], 2⟩]]⟩ := rfl
example : WrappedNumbering.apply { extent := 30, paras := [[([], 0)], [([], 1), ([], 2)]], cut := 4, keep := defaultKeep } ⟨4, [Flow.paragraph defaultKeep [⟨3, [], 0⟩]]⟩ = ⟨8, [Flow.paragraph defaultKeep [⟨3, [], 0⟩], Flow.wrapped 4 30 [⟨5, [], 0⟩, ⟨6, [], 1⟩, ⟨7, [], 2⟩]]⟩ := rfl
example : WrappedNumbering.apply { extent := 30, paras := [[([], 0), ([], 1)], [], [([], 2)]], cut := 0, keep := defaultKeep } ⟨4, [Flow.paragraph defaultKeep [⟨3, [], 0⟩]]⟩ = ⟨8, [Flow.paragraph defaultKeep [⟨3, [], 0⟩], Flow.wrapped 4 30 [], Flow.continued defaultKeep [⟨5, [], 0⟩, ⟨6, [], 1⟩, ⟨7, [], 2⟩]]⟩ := rfl
example : WrappedNumbering.apply { extent := 30, paras := [[([], 0), ([], 1)], [], [([], 2)]], cut := 1, keep := defaultKeep } ⟨4, [Flow.paragraph defaultKeep [⟨3, [], 0⟩]]⟩ = ⟨8, [Flow.paragraph defaultKeep [⟨3, [], 0⟩], Flow.wrapped 4 30 [⟨5, [], 0⟩], Flow.continued defaultKeep [⟨6, [], 1⟩, ⟨7, [], 2⟩]]⟩ := rfl
example : WrappedNumbering.apply { extent := 30, paras := [[([], 0), ([], 1)], [], [([], 2)]], cut := 2, keep := defaultKeep } ⟨4, [Flow.paragraph defaultKeep [⟨3, [], 0⟩]]⟩ = ⟨8, [Flow.paragraph defaultKeep [⟨3, [], 0⟩], Flow.wrapped 4 30 [⟨5, [], 0⟩, ⟨6, [], 1⟩], Flow.continued defaultKeep [⟨7, [], 2⟩]]⟩ := rfl
example : WrappedNumbering.apply { extent := 30, paras := [[([], 0), ([], 1)], [], [([], 2)]], cut := 3, keep := defaultKeep } ⟨4, [Flow.paragraph defaultKeep [⟨3, [], 0⟩]]⟩ = ⟨8, [Flow.paragraph defaultKeep [⟨3, [], 0⟩], Flow.wrapped 4 30 [⟨5, [], 0⟩, ⟨6, [], 1⟩, ⟨7, [], 2⟩]]⟩ := rfl
example : WrappedNumbering.apply { extent := 30, paras := [[([], 0), ([], 1)], [], [([], 2)]], cut := 4, keep := defaultKeep } ⟨4, [Flow.paragraph defaultKeep [⟨3, [], 0⟩]]⟩ = ⟨8, [Flow.paragraph defaultKeep [⟨3, [], 0⟩], Flow.wrapped 4 30 [⟨5, [], 0⟩, ⟨6, [], 1⟩, ⟨7, [], 2⟩]]⟩ := rfl

example (w : Wrapped) (s : State) :
    sourceText (WrappedNumbering.apply w s).flow = sourceText s.flow ++ ids s.next ((WrappedNumbering.apply w s).next - s.next) :=
  root_adr0352_i5_wrapped_text w s
example (w : Wrapped) (s : State) :
    bodyLines (WrappedNumbering.apply w s).flow = bodyLines s.flow ++ numberParas (s.next + 1) w.paras :=
  root_adr0352_i5_wrapped_lines w s
example (next : Nat) (paras : List (List (List Note × Int))) :
    (numberParas next paras).map (fun l => (l.notes, l.overhang)) = paras.join :=
  root_adr0352_i5_wrapped_payload next paras
example (events : List WrappedNumbering.Event) (s : State) (hw : ∀ e ∈ events, e.WellFormed)
    (hi : Inc 0 (sourceText s.flow)) (hb : ∀ x ∈ sourceText s.flow, x < s.next) :
    Inc 0 (sourceText (WrappedNumbering.run events s).flow) ∧
      ∀ x ∈ sourceText (WrappedNumbering.run events s).flow, x < (WrappedNumbering.run events s).next :=
  root_adr0352_i5_wrapped_run events s hw hi hb
