/- Root ADR 0352 I5, root ADR 0662: the paragraphs beside a wrapped figure
   that `buildFlowCached` takes from the disk (`reusedBesideDisk`), the
   third source after the round before (`reusedBeside`) and before
   `composeBeside`.  The pairs from the disk are those a run of
   `composePayloads` gives whose state says that it reads the disk, so a
   round with the three sources is a round of `collectPayloads`, and the
   theorems of its keys and its table hold of it as they are. -/
import PayloadRounds

namespace BesideDisk
open BesideOwnership BesideProducer BesideReuse BesideStore BesidePayload BesidePayloadRounds

/-! ### The disk -/

/-- `afterIds`: the units after the figure up to the first that is a figure,
    a table or a gap, or is not there (`stops`). -/
def diskRun (stops : Nat → Bool) (start : Nat) : Nat → List Nat
  | 0 => []
  | fuel + 1 => if stops start then [] else start :: diskRun stops (start + 1) fuel

/-- `not (null cached) && length cached == length afterIds`. -/
def diskReady (keys : List Nat) (disk : Nat → Option α) : Bool :=
  !(readPairs keys disk).isEmpty && decide ((readPairs keys disk).length = keys.length)

theorem readPairs_length_le (keys : List Nat) (disk : Nat → Option α) :
    (readPairs keys disk).length ≤ keys.length := by
  induction keys with
  | nil => exact Nat.le_refl 0
  | cons key later ih =>
    cases found : disk key with
    | none => simp only [readPairs, found, List.length_cons]; exact Nat.le_succ_of_le ih
    | some value => simp only [readPairs, found, List.length_cons]; exact Nat.succ_le_succ ih

theorem readPairs_none (keys : List Nat) (disk : Nat → Option α) (empty : ∀ key, disk key = none) :
    readPairs keys disk = [] := by
  induction keys with
  | nil => rfl
  | cons key later ih => simp only [readPairs, empty key, ih]

theorem full_present (keys : List Nat) (disk : Nat → Option α)
    (full : (readPairs keys disk).length = keys.length) : ∀ key, key ∈ keys → (disk key).isSome = true := by
  induction keys with
  | nil => intro key member; cases member
  | cons key later ih =>
    cases found : disk key with
    | none =>
      simp only [readPairs, found, List.length_cons] at full
      have bound := readPairs_length_le later disk
      rw [full] at bound
      exact absurd bound (Nat.not_succ_le_self _)
    | some value =>
      simp only [readPairs, found, List.length_cons] at full
      intro wanted member
      rcases List.mem_cons.mp member with same | rest
      · simp [same, found]
      · exact ih (Nat.succ.inj full) wanted rest

theorem ready_full (keys : List Nat) (disk : Nat → Option α) (ready : diskReady keys disk = true) :
    (readPairs keys disk).length = keys.length := by
  unfold diskReady at ready
  simp only [Bool.and_eq_true, decide_eq_true_eq] at ready
  exact ready.2

/-! ### The disk as a run of `composePayloads`

The state is paired with whether the job reads the disk. -/

def liftHalt (halt : σ → Bool) (s : Bool × σ) : Bool := !s.1 && halt s.2

def liftAllowed (disk : Nat → Option α) (allowed : Nat → σ → Bool) (key : Nat) (s : Bool × σ) : Bool :=
  if s.1 then (disk key).isSome else allowed key s.2

def liftStep (step : Nat → σ → σ) (key : Nat) (s : Bool × σ) : Bool × σ := (s.1, step key s.2)

def liftPayload (disk : Nat → Option α) (payload : Nat → σ → α) (key : Nat) (s : Bool × σ) : α :=
  if s.1 then (disk key).getD (payload key s.2) else payload key s.2

theorem composed_lift (disk : Nat → Option α) (free : Bool) (halt : σ → Bool) (allowed : Nat → σ → Bool)
    (paraStep controlStep : Nat → σ → σ) (kindAt : Nat → Option Kind) (payload : Nat → σ → α)
    (start fuel : Nat) (state : σ) :
    composePayloads free (liftHalt halt) (liftAllowed disk allowed) (liftStep paraStep) (liftStep controlStep)
        kindAt (liftPayload disk payload) start (false, state) fuel =
      composePayloads free halt allowed paraStep controlStep kindAt payload start state fuel := by
  induction fuel generalizing start state with
  | zero => rfl
  | succ fuel ih =>
    cases stopped : halt state with
    | true => simp [composePayloads, liftHalt, stopped]
    | false =>
      cases found : kindAt start with
      | none => simp [composePayloads, liftHalt, stopped, found]
      | some kind =>
        cases kind with
        | paragraph =>
          cases grant : allowed start state <;>
            simp [composePayloads, liftHalt, liftAllowed, liftStep, liftPayload, stopped, found, grant, ih]
        | control =>
          cases free <;> simp [composePayloads, liftHalt, liftStep, stopped, found, ih]
        | figure => simp [composePayloads, liftHalt, stopped, found]
        | other => simp [composePayloads, liftHalt, stopped, found]

/-- The premises of the disk: what it holds is of paragraphs (`typed`), and
    a unit the run stops at is none (`barrier`). -/
theorem disk_lift (stops : Nat → Bool) (disk : Nat → Option α) (halt : σ → Bool) (allowed : Nat → σ → Bool)
    (paraStep controlStep : Nat → σ → σ) (kindAt : Nat → Option Kind) (payload : Nat → σ → α)
    (typed : ∀ key, (disk key).isSome = true → kindAt key = some .paragraph)
    (barrier : ∀ key, stops key = true → kindAt key ≠ some .paragraph)
    (start fuel : Nat) (state : σ)
    (present : ∀ key, key ∈ diskRun stops start fuel → (disk key).isSome = true) :
    composePayloads false (liftHalt halt) (liftAllowed disk allowed) (liftStep paraStep) (liftStep controlStep)
        kindAt (liftPayload disk payload) start (true, state) fuel =
      readPairs (diskRun stops start fuel) disk := by
  induction fuel generalizing start state with
  | zero => rfl
  | succ fuel ih =>
    cases stop : stops start with
    | true =>
      have notParagraph := barrier start stop
      cases found : kindAt start with
      | none => simp [composePayloads, liftHalt, diskRun, readPairs, stop, found]
      | some kind =>
        cases kind with
        | paragraph => exact absurd found notParagraph
        | control => simp [composePayloads, liftHalt, diskRun, readPairs, stop, found]
        | figure => simp [composePayloads, liftHalt, diskRun, readPairs, stop, found]
        | other => simp [composePayloads, liftHalt, diskRun, readPairs, stop, found]
    | false =>
      have here : (disk start).isSome = true := present start (by simp [diskRun, stop])
      have found := typed start here
      have later : ∀ key, key ∈ diskRun stops (start + 1) fuel → (disk key).isSome = true :=
        fun key member => present key (by simp [diskRun, stop, member])
      have rest := ih (start + 1) (paraStep start state) later
      cases value : disk start with
      | none => rw [value] at here; cases here
      | some v =>
        simp [composePayloads, liftHalt, liftAllowed, liftStep, liftPayload, diskRun, readPairs, stop, found, value, rest]

/-! ### The three sources -/

/-- `maybe (maybe (composeBeside ..) pure (reusedBesideDisk i)) pure (reusedBeside i)`. -/
def chooseStored (stops : Nat → Bool) (disk : Nat → Option α)
    (available widthsSame : Bool) (oldCount count owner : Nat)
    (body : Nat → Option α) (before current : Nat → Option Kind) (extra : Nat → Bool)
    (free : Bool) (halt : σ → Bool) (allowed : Nat → σ → Bool) (paraStep controlStep : Nat → σ → σ)
    (payload : Nat → σ → α) (fuel : Nat) (state : σ) : List (Nat × α) :=
  if reuseAllowed available widthsSame oldCount count owner body before current extra then
    readPairs (candidateKeys body current owner count) body
  else if diskReady (diskRun stops (owner + 1) fuel) disk then
    readPairs (diskRun stops (owner + 1) fuel) disk
  else composePayloads free halt allowed paraStep controlStep current payload (owner + 1) state fuel

/-- The state of a job with whether it reads the disk. -/
def jobState (stops : Nat → Bool) (disk : Nat → Option α) (owner fuel : Nat) (state : σ) : Bool × σ :=
  (diskReady (diskRun stops (owner + 1) fuel) disk, state)

/-- `grid`: nothing is kept on the disk for figures in the free placement
    (`free && not (null jobs)` saves nothing). -/
theorem root_adr0352_i5_stored_choice (stops : Nat → Bool) (disk : Nat → Option α)
    (available widthsSame : Bool) (oldCount count owner : Nat)
    (body : Nat → Option α) (before current : Nat → Option Kind) (extra : Nat → Bool)
    (free : Bool) (halt : σ → Bool) (allowed : Nat → σ → Bool) (paraStep controlStep : Nat → σ → σ)
    (payload : Nat → σ → α) (fuel : Nat) (state : σ)
    (typed : ∀ key, (disk key).isSome = true → current key = some .paragraph)
    (barrier : ∀ key, stops key = true → current key ≠ some .paragraph)
    (grid : free = true → ∀ key, disk key = none) :
    chooseStored stops disk available widthsSame oldCount count owner body before current extra
        free halt allowed paraStep controlStep payload fuel state =
      choosePayloads available widthsSame oldCount count owner body before current extra
        free (liftHalt halt) (liftAllowed disk allowed) (liftStep paraStep) (liftStep controlStep)
        (liftPayload disk payload) fuel (jobState stops disk owner fuel state) := by
  unfold chooseStored choosePayloads jobState
  cases reuseAllowed available widthsSame oldCount count owner body before current extra with
  | true => rw [if_pos (show true = true from rfl), if_pos (show true = true from rfl)]
  | false =>
    rw [if_neg (show ¬ (false = true) by decide), if_neg (show ¬ (false = true) by decide)]
    cases ready : diskReady (diskRun stops (owner + 1) fuel) disk with
    | false =>
      rw [if_neg (show ¬ (false = true) by decide)]
      exact (composed_lift disk free halt allowed paraStep controlStep current payload (owner + 1) fuel state).symm
    | true =>
      rw [if_pos (show true = true from rfl)]
      cases free with
      | true =>
        have empty := readPairs_none (diskRun stops (owner + 1) fuel) disk (grid rfl)
        simp [diskReady, empty, List.isEmpty] at ready
      | false =>
        exact (disk_lift stops disk halt allowed paraStep controlStep current payload typed barrier (owner + 1) fuel state
          (full_present _ disk (ready_full _ disk ready))).symm

def collectStored (stops : Nat → Bool) (disk : Nat → Option α)
    (available widthsSame : Bool) (oldCount count : Nat)
    (body : Nat → Option α) (before current : Nat → Option Kind) (extra : Nat → Bool)
    (free : Bool) (halt : σ → Bool) (allowed : Nat → σ → Bool) (paraStep controlStep : Nat → σ → σ)
    (payload : Nat → σ → α) : List (ReuseJob σ) → List (Nat × α)
  | [] => []
  | job :: later => chooseStored stops disk available widthsSame oldCount count job.owner body before current extra
      free halt allowed paraStep controlStep payload job.fuel job.state ++
    collectStored stops disk available widthsSame oldCount count body before current extra
      free halt allowed paraStep controlStep payload later

def liftJobs (stops : Nat → Bool) (disk : Nat → Option α) : List (ReuseJob σ) → List (ReuseJob (Bool × σ))
  | [] => []
  | job :: later => ⟨job.owner, job.fuel, jobState stops disk job.owner job.fuel job.state⟩ :: liftJobs stops disk later

theorem root_adr0352_i5_stored_collection (stops : Nat → Bool) (disk : Nat → Option α)
    (available widthsSame : Bool) (oldCount count : Nat)
    (body : Nat → Option α) (before current : Nat → Option Kind) (extra : Nat → Bool)
    (free : Bool) (halt : σ → Bool) (allowed : Nat → σ → Bool) (paraStep controlStep : Nat → σ → σ)
    (payload : Nat → σ → α) (jobs : List (ReuseJob σ))
    (typed : ∀ key, (disk key).isSome = true → current key = some .paragraph)
    (barrier : ∀ key, stops key = true → current key ≠ some .paragraph)
    (grid : free = true → ∀ key, disk key = none) :
    collectStored stops disk available widthsSame oldCount count body before current extra
        free halt allowed paraStep controlStep payload jobs =
      collectPayloads available widthsSame oldCount count body before current extra
        free (liftHalt halt) (liftAllowed disk allowed) (liftStep paraStep) (liftStep controlStep)
        (liftPayload disk payload) (liftJobs stops disk jobs) := by
  induction jobs with
  | nil => rfl
  | cons job later ih =>
    simp only [collectStored, liftJobs, collectPayloads, ih]
    rw [root_adr0352_i5_stored_choice stops disk available widthsSame oldCount count job.owner body before current extra
      free halt allowed paraStep controlStep payload job.fuel job.state typed barrier grid]

/-! ### Rounds with the disk -/

/-- A round whose figures also read the disk, as a round of `PayloadRounds`. -/
def storedRound (stops : Nat → Bool) (disk : Nat → Option α) (round : PayloadRound σ α) : PayloadRound (Bool × σ) α :=
  { control :=
      { kindAt := round.control.kindAt, count := round.control.count, widthsSame := round.control.widthsSame,
        extra := round.control.extra, free := round.control.free, halt := liftHalt round.control.halt,
        allowed := liftAllowed disk round.control.allowed, paraStep := liftStep round.control.paraStep,
        controlStep := liftStep round.control.controlStep, jobs := liftJobs stops disk round.control.jobs },
    payload := liftPayload disk round.payload }

theorem lift_member (stops : Nat → Bool) (disk : Nat → Option α) (jobs : List (ReuseJob σ)) (next : ReuseJob (Bool × σ))
    (member : next ∈ liftJobs stops disk jobs) : ∃ job, job ∈ jobs ∧ job.owner = next.owner := by
  induction jobs with
  | nil => simp [liftJobs] at member
  | cons job later ih =>
    simp only [liftJobs, List.mem_cons] at member
    rcases member with same | rest
    · subst same; exact ⟨job, List.mem_cons_self job later, rfl⟩
    · obtain ⟨found, inside, owner⟩ := ih rest
      exact ⟨found, List.mem_cons_of_mem job inside, owner⟩

theorem lift_ordered (stops : Nat → Bool) (disk : Nat → Option α) (jobs : List (ReuseJob σ))
    (ordered : jobsOrdered jobs) : jobsOrdered (liftJobs stops disk jobs) := by
  induction jobs with
  | nil => exact True.intro
  | cons job later ih =>
    refine And.intro ?_ (ih ordered.2)
    intro next member
    obtain ⟨found, inside, owner⟩ := lift_member stops disk later next member
    have less := ordered.1 found inside
    rw [owner] at less
    exact less

/-- The figures and their order are those of the round, so `PayloadRounds`
    (the typing, the unique keys and the readback of its tables) holds of
    the rounds with the disk. -/
theorem root_adr0352_i5_stored_round_legal (stops : Nat → Bool) (disk : Nat → Option α) (round : PayloadRound σ α)
    (legal : roundJobsLegal round.control) : roundJobsLegal (storedRound stops disk round).control := by
  refine And.intro (lift_ordered stops disk round.control.jobs legal.1) ?_
  intro job member
  obtain ⟨found, inside, owner⟩ := lift_member stops disk round.control.jobs job member
  have figure := legal.2 found inside
  rw [owner] at figure
  exact figure

/-- The table after a round with the disk is that of the three sources. -/
theorem root_adr0352_i5_stored_round_pairs (stops : Nat → Bool) (disk : Nat → Option α)
    (cache : PayloadCache α) (round : PayloadRound σ α)
    (typed : ∀ key, (disk key).isSome = true → round.control.kindAt key = some .paragraph)
    (barrier : ∀ key, stops key = true → round.control.kindAt key ≠ some .paragraph)
    (grid : round.control.free = true → ∀ key, disk key = none) :
    (nextPayloadCache (some cache) (storedRound stops disk round)).pairs =
      collectStored stops disk true round.control.widthsSame cache.count round.control.count
        (fromPairs cache.pairs) cache.kindAt round.control.kindAt round.control.extra
        round.control.free round.control.halt round.control.allowed round.control.paraStep round.control.controlStep
        round.payload round.control.jobs :=
  (root_adr0352_i5_stored_collection stops disk true round.control.widthsSame cache.count round.control.count
    (fromPairs cache.pairs) cache.kindAt round.control.kindAt round.control.extra
    round.control.free round.control.halt round.control.allowed round.control.paraStep round.control.controlStep
    round.payload round.control.jobs typed barrier grid).symm

/-- `typed` of a table kept on the disk by an earlier round for units of the
    same kinds, as the key of the file is of the units (`chapterFlowKey`). -/
theorem root_adr0352_i5_saved_table_typed (cache : PayloadCache α) (kindAt : Nat → Option Kind)
    (saved : payloadTyped cache) (same : ∀ key, cache.kindAt key = kindAt key) :
    ∀ key, (fromPairs cache.pairs key).isSome = true → kindAt key = some .paragraph := by
  intro key present
  rw [← same key]
  exact saved key present

end BesideDisk
