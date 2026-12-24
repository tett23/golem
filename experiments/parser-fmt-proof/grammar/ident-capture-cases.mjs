export const identNames=['cinder','cinder7','_','_7','A','Z0','truex','nilbox','false_','X_Y','true','nilBox'];
export const identSuffixes=['',']',' 星'];
export const identCases=identNames.flatMap(name=>identSuffixes.map(suffix=>({name,suffix})));
export const identRejected=['','7cinder','星','-cinder',' cinder','%'];
export const expectedIdent=({name,suffix})=>[name,suffix];
export function identModelProgram(){
  const entries=identCases.map(({name,suffix})=>`(${JSON.stringify(name)},${JSON.stringify(suffix)})`).join(',');
  return `import ExprIdentTrace
import ExpressionIdentTotal
import KeywordTrace
attribute [local instance] PegModel.undeclaredEnv
#eval show IO Unit from do
  let entries : List (String × String) := [${entries}]
  for (name,suffix) in entries do
    let chars := name.toList
    if chars.isEmpty || !ExpressionIdentTotal.starts chars.head! ||
        !(chars.drop 1).all ExpressionIdentTotal.continues then
      throw (IO.userError "identifier fixture outside lexical domain")
    if !(suffix.toList.take 1).all (fun c => !ExpressionIdentTotal.continues c) then
      throw (IO.userError "identifier suffix outside lexical boundary")
    let input := (name++suffix).toList
    let fuel := input.length+4
    let parsed := ExprIdentTrace.capture fuel input
    match parsed with
    | .ok (some (rest,[.token "ExprIdent" raw])) =>
      if raw != chars || rest != suffix.toList then
        throw (IO.userError "different raw identifier capture")
    | _ => throw (IO.userError "missing raw identifier capture")
    match KeywordTrace.erase parsed, PegModel.recognizeEnv Generated.pegGrammar [] fuel (.ref "ExprIdent" []) input with
    | .ok (some captured), .ok (some recognized) =>
      if captured != recognized then throw (IO.userError "different identifier erasure")
    | _,_ => throw (IO.userError "missing identifier erasure")
    match ExprIdentTrace.read fuel input with
    | .ok (some (rest,[raw])) =>
      if raw != chars || rest != suffix.toList then
        throw (IO.userError "different identifier lowering")
    | _ => throw (IO.userError "missing identifier lowering")
    IO.println s!"[{repr name},{repr suffix}]"
`;
}
