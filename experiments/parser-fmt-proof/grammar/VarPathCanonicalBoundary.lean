import VarPathCanonical
attribute [local instance] PegModel.undeclaredEnv
namespace VarPathCanonicalBoundary
open VarPathLexical
set_option autoImplicit false

theorem root_adr0351_i1_names (first : Name) (rest : List Name) (suffix : List Char) (extra : Nat)
    (safe : VarPathKeyword.startsKeyword (spelling first rest suffix) = false) :
    VarPathTrace.read ((spelling first rest suffix).length+25+extra) (spelling first rest suffix) =
      .ok (some (']'::suffix,chars first :: rest.map chars)) :=
  VarPathCanonical.I1_names first rest suffix extra safe

theorem root_adr0351_i1_capture (first : Name) (rest : List Name) (suffix : List Char) (extra : Nat)
    (safe : VarPathKeyword.startsKeyword (spelling first rest suffix) = false) :
    VarPathTrace.capture ((spelling first rest suffix).length+25+extra) (spelling first rest suffix) =
      .ok (some (']'::suffix,[.node "VarExpr"
        (.token "ExprIdent" (chars first) :: VarPathCanonical.fields rest)])) :=
  VarPathCanonical.I1_capture first rest suffix extra safe

private def cinder : Name := ⟨'c',"inder".toList,by decide,by
  intro c member
  simp only [String.toList,List.mem_cons,List.not_mem_nil,or_false] at member
  rcases member with h | h | h | h | h <;> subst c <;> decide⟩
private def value7 : Name := ⟨'v',"alue7".toList,by decide,by
  intro c member
  simp only [String.toList,List.mem_cons,List.not_mem_nil,or_false] at member
  rcases member with h | h | h | h | h <;> subst c <;> decide⟩
private def tiny : Name := ⟨'_',[],by decide,by simp⟩

theorem root_adr0351_i1_zero_repetitions :
    VarPathTrace.read 32 "cinder]".toList = .ok (some ([']'],["cinder".toList])) :=
  VarPathCanonical.I1_names cinder [] [] 0 (by decide)

theorem root_adr0351_i1_one_repetition :
    VarPathTrace.read 39 "cinder.value7]".toList =
      .ok (some ([']'],["cinder".toList,"value7".toList])) :=
  VarPathCanonical.I1_names cinder [value7] [] 0 (by decide)

theorem root_adr0351_i1_two_repetitions_unicode_suffix :
    VarPathTrace.read 42 "cinder.value7._]星".toList =
      .ok (some ("]星".toList,["cinder".toList,"value7".toList,['_']])) :=
  VarPathCanonical.I1_names cinder [value7,tiny] ['星'] 0 (by decide)

theorem root_adr0351_i1_direct_capture_control :
    VarPathTrace.capture 42 "cinder.value7._]星".toList =
      .ok (some ("]星".toList,[.node "VarExpr" [
        .token "ExprIdent" "cinder".toList, .token "Dot" ['.'],
        .token "ExprIdent" "value7".toList, .token "Dot" ['.'],
        .token "ExprIdent" ['_']]])) := by rfl
end VarPathCanonicalBoundary
