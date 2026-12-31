namespace PegModel

-- The constructors match Peg.Grammar.Expr in the pinned peg-hs release.
-- Haskell actions remain source text. Numeric arguments, boolean predicates,
-- and the bound repetition length handled below have limited semantics;
-- recognition alone does not prove the action's AST or every value.
inductive Expr where
  | lit (value written : String)
  | charClass (ranges : List (Nat × Nat)) (written : String)
  | any
  | ref (name : String) (args : List String)
  | choice (alts : List (List Expr))
  | star (child : Expr)
  | plus (child : Expr)
  | opt (child : Expr)
  | andPred (child : Expr)
  | notPred (child : Expr)
  | capture (child : Expr)
  | label (child : Expr) (name : String)
  | semanticPred (positive : Bool) (source : String)
  | template (name : String) (children : List Expr) (args : List String)
  | discard (child : Expr)
  | bind (name : Option String) (child : Expr)
  deriving Repr, Inhabited

structure Alt where
  line : Nat
  items : List Expr
  action : Option String
  constructor : Option String
  deriving Repr, Inhabited

structure Rule where
  name : String
  line : Nat
  params : List String
  templateParams : List String
  resultType : String
  alts : List Alt
  deriving Repr, Inhabited

structure Grammar where
  start : String
  tokens : List String
  trivia : List String
  inline : List String
  rules : List Rule
  deriving Repr, Inhabited

abbrev ParseResult := Except String (Option (List Char))

-- The value of a rule that counts the spaces it reads: ' ' n:R { n + 1 } /
-- !' ' { 0 }. Such a rule reads every space and always succeeds.
def countsSpaces (rule : Rule) : Bool :=
  rule.resultType.trim == "Int" && rule.params.isEmpty && rule.templateParams.isEmpty &&
  match rule.alts with
  | [more, stop] =>
      more.action.map String.trim == some "n + 1" && stop.action.map String.trim == some "0" &&
      more.constructor.isNone && stop.constructor.isNone &&
      (match more.items, stop.items with
       | [.lit " " _, .bind (some "n") (.ref target [])], [.notPred (.lit " " _)] => target == rule.name
       | _, _ => false)
  | _ => false

def leadingSpaces (input : List Char) : Nat := (input.takeWhile (· == ' ')).length

def isLabelFailure (reason : String) : Bool :=
  "label: ".toList.isPrefixOf reason.toList

abbrev Params := List (String × Nat)

-- The parse environment of the grammar (%env): whether $ and whether $$ is a
-- delimiter of formulas, and whether the source is the value of a caption=
-- (root ADR 0785, 0787). It does not change during a parse, so it is an
-- instance argument: a theorem with [ParseEnv] holds in every environment.
class ParseEnv where
  dollar : Bool
  display : Bool
  nested : Bool

-- The environments in which a string literal is written "…". Only what reads
-- a string literal needs it, and only the value of a caption= is read in
-- another environment (root ADR 0787).
class PlainQuotes [ParseEnv] : Prop where
  plain : ParseEnv.nested = false

-- The environment of a file whose project declares no delimiter.
@[reducible] def undeclaredEnv : ParseEnv where
  dollar := false
  display := false
  nested := false

instance : @PlainQuotes undeclaredEnv := @PlainQuotes.mk undeclaredEnv rfl

-- The helpers of the grammar's Haskell block (root ADR 0459, 0696, 0785): an
-- indentation parameter is the number of spaces, plus fenceBit between :::
-- lines, quoteBit in quotes, proseBit in prose fences, dollarBit where $ and
-- displayBit where $$ is a delimiter.
-- generate.mjs refuses a grammar whose helper block differs from these.
def fenceBit : Nat := 1048576
def quoteBit : Nat := 2097152
def proseBit : Nat := 4194304
def dollarBit : Nat := 8388608
def displayBit : Nat := 16777216

def delimiters (n : Nat) : Nat := n - n % dollarBit

def declared [ParseEnv] : Nat :=
  (if ParseEnv.dollar then dollarBit else 0) + (if ParseEnv.display then displayBit else 0)

def plainAtom (env : Params) (source : String) : Option Nat :=
  match source.trim with
  | "True" => some 1
  | "False" => some 0
  | s => s.toNat?.orElse (fun _ => (env.find? (fun pair => pair.1 == s)).map Prod.snd)

def atom [ParseEnv] (env : Params) (source : String) : Option Nat :=
  match source.splitOn " " with
  | ["declared", "_env"] => some declared
  | ["col", name] => (plainAtom env name).map (· % fenceBit)
  | ["fenced", name] => (plainAtom env name).map (fun n => n % fenceBit + fenceBit + delimiters n)
  | ["quoted", name] => (plainAtom env name).map (fun n => n % quoteBit + quoteBit + delimiters n)
  | ["prosed", name] => (plainAtom env name).map (fun n => n % quoteBit + proseBit + delimiters n)
  | ["deeper", name] => (plainAtom env name).map (fun n => n % fenceBit + 2 + delimiters n)
  | ["delimiters", name] => (plainAtom env name).map delimiters
  | ["undelimited", name] => (plainAtom env name).map (· % dollarBit)
  | ["if", condition, "then", "undelimited", name, "else", other] => do
      let flag ← plainAtom env condition
      let inside ← plainAtom env name
      let outside ← plainAtom env other
      some (if flag ≠ 0 then inside % dollarBit else outside)
  | _ => plainAtom env source

def integer [ParseEnv] (env : Params) (source : String) : Option Nat :=
  match source.splitOn " + " with
  | [name, offset] => do
      let base ← atom env name
      let delta ← plainAtom env offset
      some (base + delta)
  | _ =>
      match source.splitOn " - " with
      | [name, offset] => do
          let base ← atom env name
          let delta ← offset.toNat?
          if delta ≤ base then some (base - delta) else none
      | _ => atom env source

def boolAtom [ParseEnv] (env : Params) (source : String) : Option Bool :=
  match source.trim with
  | "True" => some true
  | "False" => some false
  | "allowSymbol" => (plainAtom env "allowSymbol").map (fun n => decide (n ≠ 0))
  | s =>
      match s.splitOn " " with
      | ["inFence", name] => (plainAtom env name).map (fun n => decide (fenceBit ≤ n % quoteBit))
      | ["inQuote", name] => (plainAtom env name).map (fun n => decide (quoteBit ≤ n % proseBit))
      | ["inProse", name] => (plainAtom env name).map (fun n => decide (proseBit ≤ n % dollarBit))
      | ["dollars", name] => (plainAtom env name).map (fun n => decide (dollarBit ≤ n % displayBit))
      | ["displays", name] => (plainAtom env name).map (fun n => decide (displayBit ≤ n))
      | ["nested", "_env"] => some ParseEnv.nested
      | _ => none

def evalDisj [ParseEnv] (env : Params) (source : String) : Option Bool :=
  match source.splitOn " || " with
  | [a] => boolAtom env a
  | [a, b] => do
      let va ← boolAtom env a
      let vb ← boolAtom env b
      some (va || vb)
  | _ => none

def predicate [ParseEnv] (env : Params) (source : String) : Option Bool :=
  match source.trim with
  | "or (take 1 (reverse cs))" => do
      let value ← plainAtom env "cs"
      if value == 0 then some false else if value == 1 then some true else none
  | "not (or (take 1 (reverse cs)))" => do
      let value ← plainAtom env "cs"
      if value == 0 then some true else if value == 1 then some false else none
  | condition =>
      if condition.startsWith "not (" && condition.endsWith ")" then
        let inner := (condition.drop 5).dropRight 1
        (evalDisj env inner).map (! ·)
      else
        match boolAtom env condition with
        | some b => some b
        | none =>
            match condition.splitOn " == " with
            | [left, right] => do
                let a ← integer env left
                let b ← integer env right
                some (a == b)
            | _ => none

def directSuffix (name : String) (alt : Alt) : Option (List Expr) :=
  match alt.items with
  | .ref target [] :: suffix => if target == name then some suffix else none
  | _ => none

def runSequence (parse : Params → Expr → List Char → ParseResult)
    (boundLength : Params → Expr → List Char → Except String (Option Nat))
    (env : Params) (items : List Expr) (input : List Char) : ParseResult :=
  (items.foldlM (fun state item =>
    match state with
    | none => pure none
    | some (rest, scope) => do
        match parse scope item rest with
        | .error reason => Except.error reason
        | .ok none => pure none
        | .ok (some next) =>
            match item with
            | .bind (some name) _ =>
                match boundLength scope item rest with
                | .error reason => Except.error reason
                | .ok none => pure (some (next, scope))
                | .ok (some value) => pure (some (next, (name, value) :: scope))
            | _ => pure (some (next, scope))) (some (input, env)) :
      Except String (Option (List Char × Params))).map (Option.map Prod.fst)

def foldChoice {α β : Type} (parse : α → Except String (Option β))
    (alts : List α) : Except String (Option β) :=
  alts.foldlM (fun found items =>
    match found with
    | some _ => pure found
    | none => parse items) none

def runChoices (sequence : List Expr → ParseResult) (alts : List (List Expr)) : ParseResult :=
  foldChoice sequence alts

-- Direct left recursion grows the seed by consuming one suffix per iteration.
def growLeftStep (suffix : List Char → ParseResult) : ParseResult × Bool → Nat → ParseResult × Bool
  | (result, true), _ => (result, true)
  | (Except.error reason, false), _ => (.error reason, true)
  | (Except.ok none, false), _ => (.ok none, true)
  | (Except.ok (some rest), false), _ =>
      match suffix rest with
      | .error reason => (.error reason, true)
      | .ok none => (.ok (some rest), true)
      | .ok (some next) =>
          if next.length < rest.length then (.ok (some next), false)
          else (.error "zero-width left recursion", true)

def growLeft (suffix : List Char → ParseResult) (fuel : Nat) (seed : ParseResult) : ParseResult :=
  let grown := (List.range fuel).foldl (growLeftStep suffix) (seed, false)
  if grown.2 then grown.1 else .error "fuel exhausted"

namespace FuelTable
universe u

def get {α : Type u} : (n : Nat) → Nat.below (motive := fun _ => α) n →
    (m : Nat) → m < n → α
  | 0, _, m, bound => False.elim (Nat.not_lt_zero m bound)
  | n+1, lower, m, _ =>
      if small : m < n then get n lower.fst.snd m small else lower.fst.fst

@[reducible] def pack {α : Type u} (step : (n : Nat) → Nat.below (motive := fun _ => α) n → α) :
    (n : Nat) → PProd α (Nat.below (motive := fun _ => α) n)
  | 0 => ⟨step 0 PUnit.unit, PUnit.unit⟩
  | n+1 =>
      let previous := pack step n
      let lower := PProd.mk previous PUnit.unit
      PProd.mk (step (n+1) lower) lower

end FuelTable

namespace BoolPayload
abbrev Read := Params → Nat → Expr → List Char → ParseResult
abbrev FlagResult := Except String (Option (List Char × Bool))
abbrev ValuesResult := Except String (Option (List Char × List Bool))

def walk (read : Expr → List Char → ParseResult) : List Expr → List Char → ParseResult
  | [], input => .ok (some input)
  | item :: items, input =>
      match read item input with
      | .error reason => .error reason
      | .ok none => .ok none
      | .ok (some rest) => walk read items rest

def flag (read : List Char → ParseResult) (input : List Char) : FlagResult :=
  match read input with
  | .error reason => .error reason
  | .ok none => .ok (some (input,false))
  | .ok (some rest) => .ok (some (rest,true))

def optional (read : Read) (env : Params) : Nat → Expr → List Char → FlagResult
  | 0, _, _ => .error "fuel exhausted"
  | 1, _, _ => .error "fuel exhausted"
  | fuel+2, child, input => flag (fun rest => read env fuel child rest) input

def setItems : List Expr := [.ref "Ind" ["ind"], .ref "At" [], .ref "SetIdent" [], .ref "Ws" [], .ref "SetName" [], .ref "Sp" [], .ref "Eq" [], .ref "ExprBody" [], .choice [[.ref "Nl" []], [.notPred .any]]]
def lineTextPrefix : List Expr := [.ref "Ind" ["ind"], .ref "At" [], .andPred (.ref "LineTextName" []), .ref "Ident" [], .opt (.ref "LineText" ["delimiters ind"]), .ref "Sp" [], .choice [[.ref "Nl" []], [.notPred .any]]]
def callPrefix : List Expr := [.ref "Ind" ["ind"], .ref "At" [], .bind (some "symbols") (.ref "BlockSymbolCommand" []), .ref "Ident" [], .ref "Arguments" ["symbols", "delimiters ind"], .opt (.choice [[.ref "Sp" [], .ref "Colon" [], .ref "BlockProse" ["ind"]]]), .ref "Sp" [], .choice [[.ref "Nl" []], [.notPred .any]]]

def walkScope (read : Params → Expr → List Char → ParseResult)
    (bound : Params → Expr → List Char → Except String (Option Nat))
    (env : Params) (items : List Expr) (input : List Char) : Except String (Option (List Char × Params)) :=
  items.foldlM (fun state item =>
    match state with
    | none => pure none
    | some (rest, scope) => do
        match read scope item rest with
        | .error reason => Except.error reason
        | .ok none => pure none
        | .ok (some next) =>
            match item with
            | .bind (some name) _ =>
                match bound scope item rest with
                | .error reason => Except.error reason
                | .ok none => pure (some (next, scope))
                | .ok (some value) => pure (some (next, (name, value) :: scope))
            | _ => pure (some (next, scope))) (some (input, env))

def symCheck (read : Read) (fuel : Nat) : Params → Expr → List Char → Except String (Option Nat)
  | _, .bind (some "symbols") (.ref "BlockSymbolCommand" []), before =>
    match read [] fuel (.choice [[.notPred (.choice [[.notPred (.choice [[.ref "SymbolBlockName" [], .notPred (.charClass [(97, 122), (48, 57), (46, 46), (45, 45)] "[a-z0-9.\\-]")]]), .ref "BuiltinBlockName" [], .notPred (.charClass [(97, 122), (48, 57), (46, 46), (45, 45)] "[a-z0-9.\\-]")]])]]) before with
    | .error reason => .error reason
    | .ok none => .ok (some 0)
    | .ok (some _) => .ok (some 1)
  | _, _, _ => .ok none

def command (read : Read) (ind fuel : Nat) (input : List Char) : FlagResult :=
  let env := [("ind",ind)]
  let child := fun item rest => read env fuel item rest
  foldChoice (fun mode =>
    match mode with
    | 0 => (walk child setItems input).map (Option.map (fun rest => (rest,false)))
    | 1 =>
      match walkScope (fun scope item rest => read scope fuel item rest) (symCheck read fuel) env lineTextPrefix input with
      | .error reason => .error reason
      | .ok none => .ok none
      | .ok (some (rest, scope)) => optional read scope fuel (.ref "CommandBody" ["ind"]) rest
    | _ =>
      match walkScope (fun scope item rest => read scope fuel item rest) (symCheck read fuel) env callPrefix input with
      | .error reason => .error reason
      | .ok none => .ok none
      | .ok (some (rest, scope)) => optional read scope fuel (.ref "CommandBody" ["ind"]) rest) [0, 1, 2]

def reference (read : Read) (ind : Nat) : Nat → List Char → FlagResult
  | 0, _ => .error "fuel exhausted"
  | 1, _ => .error "fuel exhausted"
  | fuel+2, input => command read ind fuel input

def prepend (value : Bool) (result : ValuesResult) : ValuesResult :=
  result.map (Option.map (fun pair => (pair.1,value::pair.2)))

def scan (read : Read) (ind : Nat) : Nat → List Char → ValuesResult
  | 0, _ => .error "fuel exhausted"
  | fuel+1, input =>
      match reference read ind fuel input with
      | .error reason => .error reason
      | .ok none => .ok (some (input,[]))
      | .ok (some (rest,value)) => if rest.length < input.length then prepend value (scan read ind fuel rest)
                                 else .error "zero-width repetition"

def plus (read : Read) (ind fuel : Nat) (input : List Char) : ValuesResult :=
  match reference read ind fuel input with
  | .error reason => .error reason
  | .ok none => .ok none
  | .ok (some (rest,value)) => if rest.length < input.length then prepend value (scan read ind fuel rest)
                             else .error "zero-width repetition"

def captured (read : Read) (ind : Nat) : Nat → List Char → ValuesResult
  | 0, _ => .error "fuel exhausted"
  | 1, _ => .error "fuel exhausted"
  | fuel+2, input => plus read ind fuel input

def value (read : Read) (ind fuel : Nat) (input : List Char) : Except String (Option Nat) :=
  match captured read ind fuel input with
  | .error reason => .error reason
  | .ok none => .ok none
  | .ok (some (_,values)) => .ok (some (if values.reverse.head?.getD false then 1 else 0))

def supported (grammar : Grammar) : Bool :=
  match grammar.rules.find? (fun rule => rule.name == "BlockCommand") with
  | none => false
  | some rule =>
    if rule.params != ["ind"] || !rule.templateParams.isEmpty || rule.resultType != "Bool" then false
    else match rule.alts with
    | [first, second, third] =>
      match first.items, second.items, third.items with
      | [.ref "Ind" ["ind"], .ref "At" [], .ref "SetIdent" [], .ref "Ws" [], .ref "SetName" [], .ref "Sp" [], .ref "Eq" [], .ref "ExprBody" [], .choice [[.ref "Nl" []], [.notPred .any]]],
        [.ref "Ind" ["ind"], .ref "At" [], .andPred (.ref "LineTextName" []), .ref "Ident" [], .opt (.ref "LineText" ["delimiters ind"]), .ref "Sp" [], .choice [[.ref "Nl" []], [.notPred .any]], .bind (some "b") (.opt (.ref "CommandBody" ["ind"]))],
        [.ref "Ind" ["ind"], .ref "At" [], .bind (some "symbols") (.ref "BlockSymbolCommand" []), .ref "Ident" [], .ref "Arguments" ["symbols", "delimiters ind"], .opt (.choice [[.ref "Sp" [], .ref "Colon" [], .ref "BlockProse" ["ind"]]]), .ref "Sp" [], .choice [[.ref "Nl" []], [.notPred .any]], .bind (some "b") (.opt (.ref "CommandBody" ["ind"]))] =>
        first.constructor.isNone && second.constructor.isNone && third.constructor.isNone &&
          first.action.map String.trim == some "False" &&
          second.action.map String.trim == some "maybe False (const True) b" &&
          third.action.map String.trim == some "maybe False (const True) b"
      | _, _, _ => false
    | _ => false
end BoolPayload

-- A bounded recognizer for the PEG operators. Unsupported Haskell expressions
-- and template calls are errors, never accepted input. Fuel exhaustion is
-- distinct from an ordinary PEG failure.
abbrev Interpreter := Params → Expr → List Char → ParseResult
@[reducible] def interpreterStep [ParseEnv] (grammar : Grammar) :
    (fuel : Nat) → Nat.below (motive := fun _ => Interpreter) fuel → Interpreter
  | 0, _ => fun _ _ _ => .error "fuel exhausted"
  | fuel + 1, lower => fun env expr input => Id.run do
      let previous : Interpreter := lower.fst.fst
      let boundLength (scope : Params) (item : Expr) (before : List Char) : Except String (Option Nat) := Id.run do
        match item with
        | .bind (some _) (.plus (.ref "BlockCommand" args)) =>
            if !BoolPayload.supported grammar then return .error "opaque Boolean rule"
            match args.mapM (integer scope) with
            | some [ind] =>
                return BoolPayload.value
                  (fun bindings n item rest => FuelTable.get (fuel+1) lower (min n fuel) (Nat.lt_succ_of_le (Nat.min_le_right _ _)) bindings item rest)
                  ind fuel before
            | _ => return .error "opaque Boolean argument"
        | .bind (some _) (.ref target args) =>
            match grammar.rules.find? (fun rule => rule.name == target) with
            | none => return .ok none
            | some rule =>
                if countsSpaces rule then return .ok (some (leadingSpaces before))
                match args.mapM (integer scope), rule.alts with
                | some values, [alt0, alt1] =>
                    if rule.resultType.trim == "Bool" &&
                       alt0.action.map String.trim == some "True" &&
                       alt1.action.map String.trim == some "False" &&
                       alt1.items.isEmpty then
                      let params := List.zip rule.params values
                      match previous params (.choice [alt0.items]) before with
                      | .error reason => return .error reason
                      | .ok none => return .ok (some 0)
                      | .ok (some _) => return .ok (some 1)
                    else return .ok none
                | some values, [alt] =>
                    match alt.items with
                    | leading :: .bind (some captured) (.plus child) :: _ =>
                        if alt.action.map String.trim != some ("length " ++ captured) then return .ok none
                        let params := List.zip rule.params values
                        match previous params leading before with
                        | .error reason => return .error reason
                        | .ok none => return .error "bound length prefix failed"
                        | .ok (some start) =>
                            let counted := (List.range fuel).foldl (fun (state : Except String (List Char × Nat × Bool)) _ =>
                              match state with
                              | .error reason => .error reason
                              | .ok (rest, count, true) => .ok (rest, count, true)
                              | .ok (rest, count, false) =>
                                  match previous params child rest with
                                  | .error reason => .error reason
                                  | .ok none => .ok (rest, count, true)
                                  | .ok (some next) =>
                                      if next.length < rest.length then .ok (next, count + 1, false)
                                      else .error "zero-width repetition") (.ok (start, 0, false))
                            match counted with
                            | .error reason => return .error reason
                            | .ok (_, count, true) => return .ok (some count)
                            | .ok _ => return .error "fuel exhausted"
                    | _ => return .ok none
                | _, _ => return .ok none
        | _ => return .ok none
      let parseItem : Params → Expr → List Char → ParseResult :=
        fun scope item rest => previous scope item rest
      let sequence : List Expr → ParseResult :=
        fun items => runSequence parseItem boundLength env items input
      let alternatives : List (List Expr) → ParseResult := runChoices sequence
      match expr with
      | .lit value _ =>
          let chars := value.toList
          return pure (if chars.isPrefixOf input then some (input.drop chars.length) else none)
      | .charClass ranges _ =>
          return pure (match input with
            | [] => none
            | c :: rest => if ranges.any (fun (lo, hi) => lo ≤ c.toNat && c.toNat ≤ hi) then some rest else none)
      | .any => return pure (match input with | [] => none | _ :: rest => some rest)
      | .ref name args =>
          match grammar.rules.find? (fun rule => rule.name == name) with
          | none => return .error s!"unknown rule {name}"
          | some rule =>
              if !rule.templateParams.isEmpty then return .error s!"template rule {name}"
              if args.length != rule.params.length then return .error s!"argument count for {name}"
              match args.mapM (integer env) with
              | none => return .error s!"opaque argument for {name}"
              | some values =>
                  let bindings := List.zip rule.params values
                  let recursive := rule.alts.filterMap (directSuffix name)
                  if recursive.isEmpty then
                    return previous bindings (.choice (rule.alts.map Alt.items)) input
                  let bases := rule.alts.filter (fun alt => (directSuffix name alt).isNone)
                  let seed := previous bindings (.choice (bases.map Alt.items)) input
                  return growLeft (fun rest => previous bindings (.choice recursive) rest) fuel seed
      | .choice alts => return alternatives alts
      | .star child =>
          match previous env child input with
          | .error reason => return .error reason
          | .ok none => return .ok (some input)
          | .ok (some rest) =>
              if rest.length < input.length then return previous env (.star child) rest
              return .error "zero-width repetition"
      | .plus child =>
          match previous env child input with
          | .error reason => return .error reason
          | .ok none => return .ok none
          | .ok (some rest) =>
              if rest.length < input.length then return previous env (.star child) rest
              return .error "zero-width repetition"
      | .opt child =>
          match previous env child input with
          | .error reason => return .error reason
          | .ok none => return .ok (some input)
          | .ok hit => return .ok hit
      | .andPred child =>
          match previous env child input with
          | .error reason => return if isLabelFailure reason then .ok none else .error reason
          | .ok none => return .ok none
          | .ok (some _) => return .ok (some input)
      | .notPred child =>
          match previous env child input with
          | .error reason => return if isLabelFailure reason then .ok (some input) else .error reason
          | .ok none => return .ok (some input)
          | .ok (some _) => return .ok none
      | .capture child => return previous env child input
      | .label child name =>
          match previous env child input with
          | .ok none => return .error ("label: " ++ name)
          | result => return result
      | .discard child => return previous env child input
      | .bind _ child => return previous env child input
      | .semanticPred positive source =>
          match predicate env source with
          | none => return .error "opaque semantic predicate"
          | some hit => return .ok (if hit == positive then some input else none)
      | .template name _ _ => return .error s!"opaque template {name}"

def recognizeEnv [ParseEnv] (grammar : Grammar) (env : Params) : Nat → Expr → List Char → ParseResult
  | 0, _, _ => .error "fuel exhausted"
  | fuel + 1, expr, input => Id.run do
      let boundLength (scope : Params) (item : Expr) (before : List Char) : Except String (Option Nat) := Id.run do
        match item with
        | .bind (some _) (.plus (.ref "BlockCommand" args)) =>
            if !BoolPayload.supported grammar then return .error "opaque Boolean rule"
            match args.mapM (integer scope) with
            | some [ind] =>
                return BoolPayload.value
                  (fun bindings n item rest => FuelTable.get (fuel+1) (PProd.mk (FuelTable.pack (interpreterStep grammar) fuel) PUnit.unit) (min n fuel) (Nat.lt_succ_of_le (Nat.min_le_right _ _)) bindings item rest)
                  ind fuel before
            | _ => return .error "opaque Boolean argument"
        | .bind (some _) (.ref target args) =>
            match grammar.rules.find? (fun rule => rule.name == target) with
            | none => return .ok none
            | some rule =>
                if countsSpaces rule then return .ok (some (leadingSpaces before))
                match args.mapM (integer scope), rule.alts with
                | some values, [alt0, alt1] =>
                    if rule.resultType.trim == "Bool" &&
                       alt0.action.map String.trim == some "True" &&
                       alt1.action.map String.trim == some "False" &&
                       alt1.items.isEmpty then
                      let params := List.zip rule.params values
                      match recognizeEnv grammar params fuel (.choice [alt0.items]) before with
                      | .error reason => return .error reason
                      | .ok none => return .ok (some 0)
                      | .ok (some _) => return .ok (some 1)
                    else return .ok none
                | some values, [alt] =>
                    match alt.items with
                    | leading :: .bind (some captured) (.plus child) :: _ =>
                        if alt.action.map String.trim != some ("length " ++ captured) then return .ok none
                        let params := List.zip rule.params values
                        match recognizeEnv grammar params fuel leading before with
                        | .error reason => return .error reason
                        | .ok none => return .error "bound length prefix failed"
                        | .ok (some start) =>
                            let counted := (List.range fuel).foldl (fun (state : Except String (List Char × Nat × Bool)) _ =>
                              match state with
                              | .error reason => .error reason
                              | .ok (rest, count, true) => .ok (rest, count, true)
                              | .ok (rest, count, false) =>
                                  match recognizeEnv grammar params fuel child rest with
                                  | .error reason => .error reason
                                  | .ok none => .ok (rest, count, true)
                                  | .ok (some next) =>
                                      if next.length < rest.length then .ok (next, count + 1, false)
                                      else .error "zero-width repetition") (.ok (start, 0, false))
                            match counted with
                            | .error reason => return .error reason
                            | .ok (_, count, true) => return .ok (some count)
                            | .ok _ => return .error "fuel exhausted"
                    | _ => return .ok none
                | _, _ => return .ok none
        | _ => return .ok none
      let parseItem : Params → Expr → List Char → ParseResult :=
        fun scope item rest => recognizeEnv grammar scope fuel item rest
      let sequence : List Expr → ParseResult :=
        fun items => runSequence parseItem boundLength env items input
      let alternatives : List (List Expr) → ParseResult := runChoices sequence
      match expr with
      | .lit value _ =>
          let chars := value.toList
          return pure (if chars.isPrefixOf input then some (input.drop chars.length) else none)
      | .charClass ranges _ =>
          return pure (match input with
            | [] => none
            | c :: rest => if ranges.any (fun (lo, hi) => lo ≤ c.toNat && c.toNat ≤ hi) then some rest else none)
      | .any => return pure (match input with | [] => none | _ :: rest => some rest)
      | .ref name args =>
          match grammar.rules.find? (fun rule => rule.name == name) with
          | none => return .error s!"unknown rule {name}"
          | some rule =>
              if !rule.templateParams.isEmpty then return .error s!"template rule {name}"
              if args.length != rule.params.length then return .error s!"argument count for {name}"
              match args.mapM (integer env) with
              | none => return .error s!"opaque argument for {name}"
              | some values =>
                  let bindings := List.zip rule.params values
                  let recursive := rule.alts.filterMap (directSuffix name)
                  if recursive.isEmpty then
                    return recognizeEnv grammar bindings fuel (.choice (rule.alts.map Alt.items)) input
                  let bases := rule.alts.filter (fun alt => (directSuffix name alt).isNone)
                  let seed := recognizeEnv grammar bindings fuel (.choice (bases.map Alt.items)) input
                  return growLeft (fun rest => recognizeEnv grammar bindings fuel (.choice recursive) rest) fuel seed
      | .choice alts => return alternatives alts
      | .star child =>
          match recognizeEnv grammar env fuel child input with
          | .error reason => return .error reason
          | .ok none => return .ok (some input)
          | .ok (some rest) =>
              if rest.length < input.length then return recognizeEnv grammar env fuel (.star child) rest
              return .error "zero-width repetition"
      | .plus child =>
          match recognizeEnv grammar env fuel child input with
          | .error reason => return .error reason
          | .ok none => return .ok none
          | .ok (some rest) =>
              if rest.length < input.length then return recognizeEnv grammar env fuel (.star child) rest
              return .error "zero-width repetition"
      | .opt child =>
          match recognizeEnv grammar env fuel child input with
          | .error reason => return .error reason
          | .ok none => return .ok (some input)
          | .ok hit => return .ok hit
      | .andPred child =>
          match recognizeEnv grammar env fuel child input with
          | .error reason => return if isLabelFailure reason then .ok none else .error reason
          | .ok none => return .ok none
          | .ok (some _) => return .ok (some input)
      | .notPred child =>
          match recognizeEnv grammar env fuel child input with
          | .error reason => return if isLabelFailure reason then .ok (some input) else .error reason
          | .ok none => return .ok (some input)
          | .ok (some _) => return .ok none
      | .capture child => return recognizeEnv grammar env fuel child input
      | .label child name =>
          match recognizeEnv grammar env fuel child input with
          | .ok none => return .error ("label: " ++ name)
          | result => return result
      | .discard child => return recognizeEnv grammar env fuel child input
      | .bind _ child => return recognizeEnv grammar env fuel child input
      | .semanticPred positive source =>
          match predicate env source with
          | none => return .error "opaque semantic predicate"
          | some hit => return .ok (if hit == positive then some input else none)
      | .template name _ _ => return .error s!"opaque template {name}"


def recognize [ParseEnv] (grammar : Grammar) (fuel : Nat) (expr : Expr) (input : List Char) : ParseResult :=
  recognizeEnv grammar [] fuel expr input

def recognizeStart [ParseEnv] (grammar : Grammar) (fuel : Nat) (input : List Char) : ParseResult :=
  recognize grammar fuel (.ref grammar.start []) input

theorem label_of_miss [ParseEnv] (grammar : Grammar) (env : Params) (fuel : Nat)
    (child : Expr) (input : List Char) (name : String)
    (miss : recognizeEnv grammar env fuel child input = .ok none) :
    recognizeEnv grammar env (fuel + 1) (.label child name) input =
      .error ("label: " ++ name) := by
  change (match recognizeEnv grammar env fuel child input with
    | .ok none => Except.error ("label: " ++ name)
    | result => result) = _
  rw [miss]

theorem thrown_label_lookahead [ParseEnv] (grammar : Grammar) (env : Params) (fuel : Nat)
    (child : Expr) (input : List Char) (name : String)
    (thrown : recognizeEnv grammar env fuel child input = .error ("label: " ++ name)) :
    recognizeEnv grammar env (fuel + 1) (.andPred child) input = .ok none ∧
    recognizeEnv grammar env (fuel + 1) (.notPred child) input = .ok (some input) := by
  have tagged : isLabelFailure ("label: " ++ name) = true := by
    cases name with
    | mk chars => cases chars <;> rfl
  constructor
  · change (match recognizeEnv grammar env fuel child input with
      | .error reason => if isLabelFailure reason then Except.ok none else Except.error reason
      | .ok none => Except.ok none
      | .ok (some _) => Except.ok (some input)) = _
    rw [thrown]
    simp [tagged]
  · change (match recognizeEnv grammar env fuel child input with
      | .error reason => if isLabelFailure reason then Except.ok (some input) else Except.error reason
      | .ok none => Except.ok (some input)
      | .ok (some _) => Except.ok none) = _
    rw [thrown]
    simp [tagged]

namespace StrictLabelTests

variable [ParseEnv]

private def g : Grammar := ⟨"", [], [], [], []⟩
private def failed := Expr.label (.lit "x" "'x'") "inner"
example : recognize g 20 (.choice [[failed], [.any]]) ['y'] = .error "label: inner" := by rfl
example : recognize g 20 (.opt failed) [] = .error "label: inner" := by rfl
example : recognize g 20 (.star failed) [] = .error "label: inner" := by rfl
example : recognize g 20 (.label failed "outer") [] = .error "label: inner" := by rfl
example : recognize g 20 (.andPred failed) [] = .ok none := by rfl
example : recognize g 20 (.notPred failed) [] = .ok (some []) := by rfl
example : recognize g 1 (.notPred failed) [] = .error "fuel exhausted" := by rfl

end StrictLabelTests

end PegModel
