/-
Root ADR 0352 (invariants 3, 4, and 5): bridge uniting `JobsRunsStanza`
(stanza flow joining and job preservation), `CausalStanzaEntries`
(recursive stanza/accept wrap-readiness), and `CausalProbeEntries`
(probe/chain wrap-readiness).

All bridge lemmas and theorems are proved with no extra assumptions and no placeholders.
-/
import JobsRunsStanza
import CausalStanzaEntries
import CausalProbeEntries

namespace CausalWrapBridge
open PhysicalPagination
open JobsRunsStanza
open JobsRunsFlow (isContinued)
open JobsRunsOwners (CA)

set_option autoImplicit false

/-- Combined wrap-readiness contract for one wrapped figure job crossing
    stanza entry, accept entry, and probe entry checks. No global assumption. -/
structure CausalWrapSpec where
  /-- Pagination environment in free mode. -/
  env : Env
  /-- Causal measurement parameters. -/
  ms : CausalBoundary.Ms
  /-- Figure job index. -/
  job : Nat
  /-- Origin coordinate of the wrapped figure. -/
  origin : Int
  /-- Initial wrap region obtained from `beginWrap`. -/
  region : Region
  /-- State before `beginWrap`. -/
  stBefore : St
  /-- Cursor immediately after `beginWrap`. -/
  cursor : St
  /-- Identifier and extent passed to `beginWrap`. -/
  ident : Nat
  extent : Int
  /-- Evidence that `beginWrap` produced `(cursor, region)`. -/
  begun : beginWrap env stBefore ident extent = .ok (cursor, region)

/-- Lemma: the initial cursor of `CausalWrapSpec` is `WrapReady` for its region. -/
theorem spec_cursor_ready (spec : CausalWrapSpec) :
    WrapReady spec.region spec.cursor :=
  root_adr0352_i3_begin_wrap_ready spec.env spec.stBefore spec.cursor spec.ident spec.extent
    spec.region spec.begun

/-- Invariant 3 (stanza + accept entries): every recursive stanza and accept
    entry reached from `spec.cursor` remains `WrapReady`. -/
theorem I3_causal_wrap_stanza_safe (spec : CausalWrapSpec)
    (later : List Nat) (keep : Keep) (isStart : Bool) (indices : List Nat) :
    stanzaEntriesSafe spec.env spec.region
      (CausalBoundary.beside spec.ms spec.region spec.origin)
      (CausalBoundary.stanzaArgs spec.env spec.ms spec.job spec.region spec.origin)
      later keep isStart spec.cursor indices :=
  root_adr0352_i3_causal_stanza_entries_safe spec.env spec.ms spec.job spec.region spec.origin
    later keep isStart spec.cursor indices (spec_cursor_ready spec)

/-- Invariant 3 (probe entries): every probe and probe-chain entry reached
    from `spec.cursor` remains `WrapReady`. -/
theorem I3_causal_wrap_probe_safe (spec : CausalWrapSpec)
    (index : Nat) (later : List Nat) (wanted : Nat) :
    probeEntriesSafe spec.env spec.region
      (CausalBoundary.beside spec.ms spec.region spec.origin)
      (CausalBoundary.probe spec.env spec.ms spec.job spec.region spec.origin)
      index later spec.cursor wanted :=
  root_adr0352_i3_causal_probe_entries_safe spec.env spec.ms spec.job spec.region spec.origin
    index later spec.cursor wanted (spec_cursor_ready spec)

/-- Invariant 5 (stanza join preserves flow relation and `CA`): joining
    continuation verse lines into their preceding stanza preserves the `Joined`
    relation and keeps all item flows contiguous (`CA`). -/
theorem I5_stanza_join_keeps_wrapped {α : Type} (m : JobsRunsFlow.FlowModel α)
    (sd : (Nat → Option α) → Nat → Nat) (cont : Nat → Bool)
    (ok : m.Ok)
    (hcont : ∀ a b c key, a < b → b < c → m.keyOf a = some key → m.keyOf c = some key → m.keyOf b = some key)
    (hsd : ∀ t u, u ≤ sd t u)
    (hgap : ∀ t i u n c, i < u → u < sd t i → m.emit t u n c = [])
    (hlast : ∀ t i n c, sd t i ≠ i → ∀ U f V g, m.emit t i n c = U ++ f :: V → isContinued f = true → g ∈ V →
      isContinued g = true)
    (hsdW : ∀ t i, sd t i ≠ i → m.Wr i)
    (hjk : ∀ t, JoinKeys cont (tags m sd t))
    (t : Nat → Option α) :
    Joined (JobsRunsSide.sideFlow m sd t) (stanzaFlow m sd cont t) ∧
      CA (stanzaFlow m sd cont t) :=
  ⟨root_adr0352_i5_stanza_joined m sd cont t (hjk t),
   root_adr0352_i5_stanza_ca m sd cont hcont hsd hgap hlast hjk t⟩

/-- Invariant 3 + 5 (combined wrap/stanza bridge): ties wrap-readiness of
    stanza/probe entries together with `Joined` and `CA` preservation for the
    stanza-joined flow stream. -/
theorem I3_I5_causal_wrap_bridge {α : Type} (spec : CausalWrapSpec)
    (later : List Nat) (keep : Keep) (isStart : Bool) (indices : List Nat)
    (probeIndex wanted : Nat)
    (m : JobsRunsFlow.FlowModel α)
    (sd : (Nat → Option α) → Nat → Nat) (cont : Nat → Bool)
    (ok : m.Ok)
    (hcont : ∀ a b c key, a < b → b < c → m.keyOf a = some key → m.keyOf c = some key → m.keyOf b = some key)
    (hsd : ∀ t u, u ≤ sd t u)
    (hgap : ∀ t i u n c, i < u → u < sd t i → m.emit t u n c = [])
    (hlast : ∀ t i n c, sd t i ≠ i → ∀ U f V g, m.emit t i n c = U ++ f :: V → isContinued f = true → g ∈ V →
      isContinued g = true)
    (hsdW : ∀ t i, sd t i ≠ i → m.Wr i)
    (hjk : ∀ t, JoinKeys cont (tags m sd t))
    (t : Nat → Option α) :
    stanzaEntriesSafe spec.env spec.region
      (CausalBoundary.beside spec.ms spec.region spec.origin)
      (CausalBoundary.stanzaArgs spec.env spec.ms spec.job spec.region spec.origin)
      later keep isStart spec.cursor indices ∧
    probeEntriesSafe spec.env spec.region
      (CausalBoundary.beside spec.ms spec.region spec.origin)
      (CausalBoundary.probe spec.env spec.ms spec.job spec.region spec.origin)
      probeIndex later spec.cursor wanted ∧
    Joined (JobsRunsSide.sideFlow m sd t) (stanzaFlow m sd cont t) ∧
    CA (stanzaFlow m sd cont t) :=
  let hst := I5_stanza_join_keeps_wrapped m sd cont ok hcont hsd hgap hlast hsdW hjk t
  ⟨I3_causal_wrap_stanza_safe spec later keep isStart indices,
   I3_causal_wrap_probe_safe spec probeIndex later wanted,
   hst.1, hst.2⟩

end CausalWrapBridge
