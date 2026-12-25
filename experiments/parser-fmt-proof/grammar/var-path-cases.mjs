export const varPaths=[['cinder'],['_'],['true7'],['False'],['cinder','value7'],['cinder','true'],['A','nilBox','_7'],['X_Y','part2','leaf','Z0']];
export const varSuffixes=['',']',' 星'];
export const varCases=varPaths.flatMap(names=>varSuffixes.map(suffix=>({text:names.join('.')+suffix,names,suffix})));
varCases.push(
  {text:'cinder . value7]',names:['cinder','value7'],suffix:']'},
  {text:'cinder %%left%% . %%=right%% value7]',names:['cinder','value7'],suffix:']'},
  {text:'cinder.',names:['cinder'],suffix:'.'},
  {text:'cinder . 7bad]',names:['cinder'],suffix:' . 7bad]'},
);
export const varRejected=['','7cinder','true','false]','nilBox]','星','%'];
export const expectedVar=({names,suffix})=>[names,suffix];
export function varModelProgram(){
  const entries=varCases.map(({text,names,suffix})=>`(${JSON.stringify(text)},[${names.map(JSON.stringify).join(',')}],${JSON.stringify(suffix)})`).join(',');
  return `import VarPathTraceModel
import KeywordTrace
attribute [local instance] PegModel.undeclaredEnv
#eval show IO Unit from do
  let entries : List (String × List String × String) := [${entries}]
  for (text,names,suffix) in entries do
    let input := text.toList
    let fuel := input.length+100
    match VarPathTrace.read fuel input with
    | .ok (some (rest,got)) =>
      if rest != suffix.toList || got != names.map String.toList then
        throw (IO.userError "different variable path names or remaining input")
    | _ => throw (IO.userError "missing variable path names")
    match KeywordTrace.erase (VarPathTrace.capture fuel input),
        PegModel.recognizeEnv Generated.pegGrammar [] fuel (.ref "VarExpr" []) input with
    | .ok (some captured),.ok (some recognized) =>
      if captured != recognized then throw (IO.userError "different variable path erasure")
    | _,_ => throw (IO.userError "missing variable path erasure")
    IO.println s!"[{repr names},{repr suffix}]"
  let rejected : List String := [${varRejected.map(JSON.stringify).join(',')}]
  for text in rejected do
    match VarPathTrace.read (text.length+100) text.toList with
    | .ok none => pure ()
    | _ => throw (IO.userError "unexpected variable path recognition")
`;
}
