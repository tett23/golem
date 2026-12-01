import JobsRunsAdvance
open JobsRunsAdvance PartsFirstIds PhysicalPagination BesideProducer BesideOwnership BesideReuse
set_option autoImplicit false

/-! The first ids of the paragraphs beside a figure after one of them stores
a composition.  The figure 1 owns the paragraphs 2, 3 and 4 of 2, 0 and 5
rows (the value is the number of rows), after a unit of 10 ids; the owner's
first id is 10 and the paragraph 2 starts at 12.  The expected ids are
written from `besideFirsts`: the owner's first id plus one plus the rows of
the owned paragraphs before the key, in the table after the change. -/

def kinds : Nat → Option Kind
  | 0 => some .other
  | 1 => some .figure
  | 2 => some .paragraph
  | 3 => some .paragraph
  | 4 => some .paragraph
  | 5 => some .figure
  | 6 => some .paragraph
  | _ => none

def body : Nat → Option Nat := fun k => match k with | 2 => some 2 | 3 => some 0 | 4 => some 5 | 6 => some 1 | _ => none

def firstOf (b : Nat → Option Nat) (before after : List Nat) (key : Nat) : Option Nat :=
  besideFirst b kinds 7 id [(1, none)] [] before after key 10

-- the next key moves by the rows the paragraph stored
example : firstOf (adjustBeside (fun _ => 7) 2 body) [2] [4] 3 = some 19 := by decide
example : firstOf (adjustBeside (fun _ => 7) 3 body) [2, 3] [] 4 = some 21 := by decide
-- a paragraph that stored no rows leaves the next key at its own first id
example : firstOf (adjustBeside (fun _ => 0) 2 body) [2] [4] 3 = some 12 := by decide
-- a key two after the paragraph moves by the same rows
example : firstOf (adjustBeside (fun _ => 7) 2 body) [2, 3] [] 4 = some 19 := by decide
-- the paragraph itself and the keys before it do not move
example : firstOf (adjustBeside (fun _ => 7) 2 body) [] [3, 4] 2 = some 12 := by decide
example : firstOf (adjustBeside (fun _ => 7) 3 body) [] [3, 4] 2 = some 12 := by decide
-- contrast: in the table before the change, the next key counts the old rows
example : firstOf body [2] [4] 3 = some 14 := by decide

/-- The general theorem on this table. -/
example : (firstOf (adjustBeside (fun _ => 7) 2 body) [2] [4] 3).getD 0 =
    (firstOf body [] [3, 4] 2).getD 0 + rowCount id (adjustBeside (fun _ => 7) 2 body) 2 :=
  root_adr0352_i5_first_advance body kinds 7 1 id (fun _ => 7) [(1, none)] [] [] [] [4] 2 3 10
    (by intro k hk; revert hk; unfold body; split <;> first | decide | (intro h; simp at h))
    rfl
    (by intro fixed prior h; simp at h)
    (by decide)
