import PosArgLossless
attribute [local instance] PegModel.undeclaredEnv
example (grammar : PegModel.Grammar) (ind fuel : Nat) (input : List Char) :
    CstTokenLossless.Lossless input (PosArgTrace.read grammar ind fuel input) :=
  PosArgLossless.read_lossless grammar ind fuel input
example : PosArgTrace.read Generated.pegGrammar 0 100 "cinder]".toList =
    .ok (some ([']'],[.node "Argument" [.token "Word" "cinder".toList]])) := by rfl
example : PosArgTrace.read Generated.pegGrammar 0 100 "key=cinder]".toList = .ok none := by rfl
example : PosArgTrace.read Generated.pegGrammar 0 100 "%%comment%%]".toList = .ok none := by rfl
example : PosArgTrace.read Generated.pegGrammar 0 100 "*[cinder]]".toList =
    .error "unmodeled non-token capture" := by rfl
example : PosArgTrace.read Generated.pegGrammar 0 0 [] = .error "fuel" := by rfl
